from django.db import transaction

from notifications.models import Notification
from notifications.services import notify

from . import answers, brain, ride_request
from .models import Question, Ticket, TicketMessage


def ask(user, text):
    topic, confidence, maybe = brain.understand(text)
    question = Question.objects.create(user=user, text=text, topic=topic,
                                       confidence=round(confidence, 3))
    result = {'id': question.id, 'topic': topic, **answers.answer(user, topic, maybe)}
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
