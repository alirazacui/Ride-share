from django.core.cache import cache
from django.db import transaction

from notifications.models import Notification
from notifications.services import notify

from . import actions, answers, brain, ride_request, slots
from . import spelling
from .models import Question, Ticket, TicketMessage


# The details of the last question are kept this long, for "and tomorrow?".
REMEMBER = 10 * 60
FOLLOWED = ('find_rides', 'route_rides', 'route_people')


def _topic(user, text):
    """(topic, confidence, others, details of the question)"""
    found, key = slots.read(text), f'assistant-last:{user.pk}'
    journey = found['from'] or found['to']
    last = cache.get(key)
    asks_how = actions.HOW.search(text)
    if slots.is_only_details(text) and journey and slots.RIDE.search(text) and not asks_how:
        # "Rides from Multan to Lahore tomorrow" starts again, whatever came before.
        if brain.understand(text)[0] != 'create_ride':
            cache.set(key, ('find_rides', found), REMEMBER)
            return 'find_rides', 1.0, [], found
    elif last and slots.is_only_details(text):
        topic, before = last
        cache.set(key, (topic, merged := {
            name: found[name] if found[name] is not None else before[name] for name in found}),
            REMEMBER)
        return topic, 1.0, [], merged
    topic, confidence, maybe = brain.understand(text)
    # "Seat chahiye Multan se Lahore": show the rides, not how booking works.
    if journey and topic in ('', 'book_ride', 'fare') and not asks_how:
        if topic or found['from'] and found['to']:
            topic, maybe = 'find_rides', []
    if topic in FOLLOWED:
        cache.set(key, (topic, found), REMEMBER)
    else:
        cache.delete(key)
    return topic, confidence, maybe, found


def ask(user, text):
    written, text = text, spelling.tidy(text)
    topic, confidence, maybe, found = _topic(user, text)
    question = Question.objects.create(user=user, text=written, topic=topic,
                                       confidence=round(confidence, 3))
    if topic == 'send_message' and actions.said_to(written)[1]:
        text = written  # the other person gets exactly what was written
    result = {'id': question.id, 'topic': topic,
              **answers.answer(user, topic, text, found, maybe)}
    if result['screen'] == answers.CREATE:
        result['ride'] = ride_request.read(text)
    return result


@transaction.atomic
def write_to_team(user, text):
    """Adds to the running conversation, or starts one."""
    ticket = Ticket.objects.select_for_update().filter(user=user).exclude(
        status=Ticket.Status.CLOSED).first() or Ticket.objects.create(user=user)
    TicketMessage.objects.create(ticket=ticket, text=text)
    ticket.status = Ticket.Status.OPEN
    ticket.save(update_fields=['status', 'updated_at'])
    return ticket


@transaction.atomic
def reply(ticket, admin, text, close=False):
    TicketMessage.objects.create(ticket=ticket, admin=admin, from_team=True, text=text)
    ticket.status = Ticket.Status.CLOSED if close else Ticket.Status.ANSWERED
    ticket.save(update_fields=['status', 'updated_at'])
    notify(ticket.user, 'Our team answered you', text[:200], Notification.Type.SUPPORT,
           {'ticket_id': ticket.id})
