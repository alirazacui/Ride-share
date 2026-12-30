"""
Disputes (UC-21, FR-10). Users report and answer; only admins decide, with a note.
What the two people wrote is never shown to the other one.
"""
from datetime import timedelta

from django.conf import settings
from django.db import IntegrityError, transaction
from django.db.models import Q
from django.utils import timezone
from rest_framework.exceptions import ValidationError

from bookings.services import can_report
from notifications.models import Notification
from notifications.services import notify

from .models import Dispute, DisputeEvent

CONF = settings.RIDESHARE
Status, Party, Action = Dispute.Status, Dispute.Party, DisputeEvent.Action


def _error(detail, code, **extra):
    return ValidationError({'detail': detail, 'code': code, **extra})


def visible_to(user):
    """The respondent sees nothing until an admin involves them."""
    return Dispute.objects.filter(
        Q(reporter=user) | Q(respondent=user, respondent_involved=True))


def _log(dispute, action, actor=None, audience='', text='', image=None):
    return DisputeEvent.objects.create(dispute=dispute, action=action, actor=actor,
                                       audience=audience, text=text, image=image or '')


def _tell(dispute, party, title, message):
    user = dispute.reporter if party == Party.REPORTER else dispute.respondent
    notify(user, title, message, Notification.Type.DISPUTE, {'dispute_id': dispute.id})


def _lock(dispute):
    return (Dispute.objects.select_for_update(of=('self',))
            .select_related('reporter', 'respondent').get(pk=dispute.pk))


def open_dispute(user, booking, category, text, image=None):
    if not can_report(booking):
        raise _error('This ride can no longer be reported.', 'cannot_report')
    other = booking.passenger if user.pk == booking.trip.driver_id else booking.trip.driver
    try:
        with transaction.atomic():
            dispute = Dispute.objects.create(booking=booking, reporter=user, respondent=other,
                                             category=category)
            _log(dispute, Action.OPENED, user, Party.REPORTER, text, image)
    except IntegrityError as error:
        current = Dispute.objects.exclude(status=Status.RESOLVED).get(
            booking=booking, reporter=user)
        raise _error('You already reported this ride. Our team is working on it.',
                     'already_open', dispute=current.id) from error
    return dispute


@transaction.atomic
def answer(dispute, user, text, image=None):
    dispute = _lock(dispute)
    party = dispute.party_of(user)
    if dispute.status != Status.WAITING or dispute.waiting_for != party:
        raise _error('Nothing to answer right now.', 'not_your_turn')
    _log(dispute, Action.ANSWERED, user, party, text, image)
    _back_to_review(dispute)
    return dispute


def _back_to_review(dispute):
    dispute.status, dispute.waiting_for, dispute.waiting_since = Status.OPEN, '', None
    dispute.save(update_fields=['status', 'waiting_for', 'waiting_since'])


def can_appeal(dispute, user):
    """The person the decision went against may ask once for a second look."""
    if (dispute.status != Status.RESOLVED or dispute.appealed or dispute.decided_at is None
            or timezone.now() - dispute.decided_at
            > timedelta(days=CONF['DISPUTE_APPEAL_DAYS'])):
        return False
    lost = Party.RESPONDENT if dispute.decision == Dispute.Decision.UPHELD else Party.REPORTER
    return dispute.party_of(user) == lost


@transaction.atomic
def appeal(dispute, user, text, image=None):
    dispute = _lock(dispute)
    if not can_appeal(dispute, user):
        raise _error('This decision can no longer be changed.', 'cannot_appeal')
    if Dispute.objects.filter(booking=dispute.booking_id, reporter=dispute.reporter_id).exclude(
            status=Status.RESOLVED).exists():
        raise _error('There is a newer report about this ride.', 'already_open')
    _log(dispute, Action.APPEALED, user, dispute.party_of(user), text, image)
    dispute.appealed, dispute.decision, dispute.decided_at = True, '', None
    dispute.save(update_fields=['appealed', 'decision', 'decided_at'])
    _back_to_review(dispute)
    return dispute


# ---- admin ----
@transaction.atomic
def ask(dispute, admin, party, question):
    dispute = _lock(dispute)
    if dispute.status != Status.OPEN:
        raise _error('You can ask only while the dispute is with the team.', 'invalid_status')
    dispute.status, dispute.waiting_for = Status.WAITING, party
    dispute.waiting_since = timezone.now()
    dispute.respondent_involved = dispute.respondent_involved or party == Party.RESPONDENT
    dispute.save()
    _log(dispute, Action.ASKED, admin, party, question)
    _tell(dispute, party, 'Our team has a question about a ride',
          f'Please answer within {CONF["DISPUTE_ANSWER_HOURS"]} hours: {question[:150]}')


@transaction.atomic
def decide(dispute, admin, upheld, note):
    """`note` is read by both people."""
    dispute = _lock(dispute)
    if dispute.status == Status.RESOLVED:
        raise _error('This dispute is already decided.', 'invalid_status')
    dispute.status, dispute.waiting_for, dispute.waiting_since = Status.RESOLVED, '', None
    dispute.decision = Dispute.Decision.UPHELD if upheld else Dispute.Decision.DISMISSED
    dispute.decided_by, dispute.decided_at = admin, timezone.now()
    dispute.respondent_involved = dispute.respondent_involved or upheld
    dispute.save()
    _log(dispute, Action.DECIDED, admin, '', note)
    _tell(dispute, Party.REPORTER, 'Your report is decided',
          'Our team accepted your report.' if upheld
          else 'Our team could not accept your report. Tap to read why.')
    if dispute.respondent_involved:
        _tell(dispute, Party.RESPONDENT, 'A report about you is decided',
              'Our team accepted a report about you. Tap to read it.' if upheld
              else 'Our team did not accept the report about you.')


def stop_waiting():
    """Nobody answers for two days: the admin decides without the answer."""
    cutoff = timezone.now() - timedelta(hours=CONF['DISPUTE_ANSWER_HOURS'])
    for dispute in Dispute.objects.filter(status=Status.WAITING, waiting_since__lt=cutoff):
        with transaction.atomic():
            dispute = _lock(dispute)
            if dispute.status == Status.WAITING:
                _log(dispute, Action.NO_ANSWER, audience=dispute.waiting_for)
                _back_to_review(dispute)
