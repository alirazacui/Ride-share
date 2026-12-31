"""
Watches rides without anyone pressing a button.

* Late (FR-16.8): ask the person, then email their emergency contact, then the admin.
* Suspicious (FR-16.9): patterns an admin should look at. A flag is never a verdict.
"""
from datetime import timedelta

from django.conf import settings
from django.db.models import Count, F
from django.utils import timezone

from bookings.models import Booking, PickupCode
from bookings.services import route_path
from common.geo import project_on_path
from notifications.models import Notification
from notifications.services import notify
from rides.models import Trip
from rides.services import close_missed_trips, estimated_duration

from .models import EmergencyContact, SafetyAlert
from .services import _send, ride_lines

CONF = settings.RIDESHARE
Kind = SafetyAlert.Kind


def scan():
    close_missed_trips()
    _late_people()
    _suspicious()


def flag(kind, user, trip, details, for_admin=True):
    return SafetyAlert.objects.get_or_create(
        kind=kind, user=user, trip=trip,
        defaults={'details': details[:300], 'for_admin': for_admin})


# ---------------------------------------------------------------------------
# Late
# ---------------------------------------------------------------------------
def _late_people():
    now = timezone.now()
    # Arrived meanwhile: nothing left to follow.
    open_late = SafetyAlert.objects.filter(kind__in=SafetyAlert.LATE, closed_at=None)
    open_late.filter(kind=Kind.LATE_DRIVER).exclude(trip__status=Trip.Status.IN_PROGRESS).update(
        closed_at=now)
    on_board = Booking.objects.filter(status=Booking.Status.IN_PROGRESS)
    travelling = set(on_board.values_list('trip_id', 'passenger_id'))
    for alert in open_late.filter(kind=Kind.LATE_PASSENGER):
        if (alert.trip_id, alert.user_id) not in travelling:
            alert.closed_at = now
            alert.save(update_fields=['closed_at'])

    for booking in on_board.filter(picked_up_at__isnull=False).select_related(
            'passenger', 'trip__route', 'trip__driver', 'trip__vehicle'):
        km = float((booking.dropoff_km or 0) - (booking.pickup_km or 0))
        due = booking.picked_up_at + timedelta(minutes=estimated_duration(max(km, 0)))
        _follow(Kind.LATE_PASSENGER, booking.passenger, booking.trip, due,
                CONF['LATE_PASSENGER_CONTACT_HOURS'], 'Have you arrived?',
                f'You should have reached {booking.dropoff_name or "your drop-off"} by now. Tap '
                '"I have arrived" if you are there. If something is wrong, press SOS.',
                {'booking_id': booking.id, 'trip_id': booking.trip_id, 'role': 'passenger'})
    for trip in Trip.objects.filter(status=Trip.Status.IN_PROGRESS,
                                    started_at__isnull=False).select_related(
            'driver', 'route', 'vehicle'):
        due = trip.started_at + timedelta(minutes=trip.route.estimated_duration_minutes)
        _follow(Kind.LATE_DRIVER, trip.driver, trip, due, CONF['LATE_DRIVER_CONTACT_HOURS'],
                'Is your ride finished?',
                f'{trip.route.name} should be over by now. Tap "Complete ride" if you are done. '
                'If something is wrong, press SOS.', {'trip_id': trip.id, 'role': 'driver'})


def _follow(kind, user, trip, due, contact_hours, title, message, data):
    late = timezone.now() - due
    if late < timedelta(hours=CONF['LATE_ASK_HOURS']):
        return
    alert, created = flag(kind, user, trip, f'Expected by {timezone.localtime(due):%d %b, %I:%M %p}',
                          for_admin=False)
    if created:
        notify(user, title, message, Notification.Type.RIDE, data)
    if alert.closed_at:
        return
    if late >= timedelta(hours=contact_hours) and alert.contact_told_at is None:
        # Whoever sets the time first writes, so the contact gets one email.
        if SafetyAlert.objects.filter(pk=alert.pk, contact_told_at=None).update(
                contact_told_at=timezone.now()):
            _email_contact(user, trip)
    if late >= timedelta(hours=CONF['LATE_ADMIN_HOURS']) and not alert.for_admin:
        SafetyAlert.objects.filter(pk=alert.pk).update(for_admin=True)


def _email_contact(user, trip):
    contact = EmergencyContact.objects.filter(user=user).first()
    if contact is None:
        return
    _send('check_on', contact.email, {
        'contact': contact.name, 'name': user.full_name,
        'details': '\n'.join([f'Phone: {user.phone or "no number saved"}', *ride_lines(trip)])})


# ---------------------------------------------------------------------------
# Suspicious
# ---------------------------------------------------------------------------
def check_route(trip, location):
    """Called with every position of the driver during a ride."""
    if (location.accuracy_m or 0) > 200:  # too vague to accuse anyone
        return
    off_km, _, _ = project_on_path(location.latitude, location.longitude, route_path(trip))
    if off_km < CONF['OFF_ROUTE_KM']:
        return
    _, created = flag(Kind.OFF_ROUTE, trip.driver, trip,
                      f'{off_km:.1f} km from the planned route at '
                      f'{location.latitude:.5f}, {location.longitude:.5f}')
    if created:
        for booking in trip.bookings.filter(
                status=Booking.Status.IN_PROGRESS).select_related('passenger'):
            notify(booking.passenger, 'The car left the planned route',
                   'It may be a detour. Ask your driver, and press SOS if you feel unsafe.',
                   Notification.Type.SAFETY,
                   {'booking_id': booking.id, 'trip_id': trip.id, 'role': 'passenger'})


def _suspicious():
    now = timezone.now()
    day, week = now - timedelta(days=1), now - timedelta(days=7)

    wrong = (PickupCode.objects.filter(
        created_at__gt=day, used_at=None, attempts__gte=CONF['PICKUP_CODE_MAX_ATTEMPTS'])
        .values('booking').annotate(n=Count('id')).filter(n__gte=2))
    for booking in Booking.objects.filter(pk__in=[w['booking'] for w in wrong]).select_related(
            'trip__driver', 'passenger'):
        flag(Kind.WRONG_CODES, booking.trip.driver, booking.trip,
             f'The pickup code of {booking.passenger.full_name} was locked several times')

    done = Booking.objects.filter(status=Booking.Status.COMPLETED, payment__created_at__gt=day)
    for booking in done.filter(picked_up_at__isnull=False).select_related(
            'trip__driver', 'passenger', 'payment'):
        km = float((booking.dropoff_km or 0) - (booking.pickup_km or 0))
        hours = max((booking.payment.created_at - booking.picked_up_at).total_seconds(), 1) / 3600
        if km >= 3 and km / hours > CONF['MAX_PLAUSIBLE_KMH']:
            flag(Kind.TOO_FAST, booking.trip.driver, booking.trip,
                 f'{km:.1f} km with {booking.passenger.full_name} in '
                 f'{max(1, round(hours * 60))} min')

    pairs = (done.values('passenger', driver=F('trip__driver')).annotate(n=Count('id'))
             .filter(n__gte=4))
    for pair in pairs:
        last = done.filter(passenger=pair['passenger'], trip__driver=pair['driver']).select_related(
            'trip__driver', 'passenger').latest('id')
        _flag_person(Kind.SAME_PAIR, last.trip.driver,
                     f'{pair["n"]} rides with {last.passenger.full_name} in 24 hours', week)

    cancelled = Booking.objects.filter(status=Booking.Status.CANCELLED, updated_at__gt=week,
                                       responded_at__isnull=False)
    for side, key, limit, count in (
            ('PASSENGER', 'passenger', 5, Count('id')),
            ('DRIVER', 'trip__driver', 4, Count('trip', distinct=True))):
        often = cancelled.filter(cancelled_by=side).values(key).annotate(n=count).filter(
            n__gte=limit)
        for row in often:
            booking = cancelled.filter(**{key: row[key]}).select_related(
                'passenger', 'trip__driver').first()
            user = booking.passenger if side == 'PASSENGER' else booking.trip.driver
            _flag_person(Kind.CANCELS, user,
                         f'{row["n"]} confirmed rides cancelled in 7 days as '
                         f'{side.lower()}', week)


def photo_changed(user):
    """The new photo was never compared with the CNIC, so an admin should look at it."""
    if not SafetyAlert.objects.filter(kind=Kind.NEW_PHOTO, user=user, closed_at=None).exists():
        SafetyAlert.objects.create(
            kind=Kind.NEW_PHOTO, user=user, for_admin=True,
            details='Please compare the new photo with the CNIC and the live photo')


def _flag_person(kind, user, details, since):
    """About a person, not one ride: at most once a week."""
    if not SafetyAlert.objects.filter(kind=kind, user=user, created_at__gt=since).exists():
        SafetyAlert.objects.create(kind=kind, user=user, details=details[:300], for_admin=True)
