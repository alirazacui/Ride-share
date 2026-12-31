"""
Fair cancellation: whoever drops out of a confirmed ride shortly before it leaves
cannot book (passenger) or offer (driver) for a while. Never money. Drivers get the
longer pause, because several people rely on them. Admins can lift a pause.
"""
from datetime import timedelta

from django.conf import settings
from django.utils import timezone
from rest_framework.exceptions import ValidationError

from notifications.models import Notification
from notifications.services import notify

from .models import Booking

CONF = settings.RIDESHARE


def _is_late(trip):
    return trip.departure_time - timezone.now() < timedelta(hours=CONF['LATE_CANCEL_HOURS'])


def passenger_hours(booking):
    """How long cancelling this booking now would pause the passenger (0 = free)."""
    if booking.status != Booking.Status.ACCEPTED or booking.trip.status != 'SCHEDULED':
        return 0
    now = timezone.now()
    if now > booking.trip.departure_time:  # the driver is the one who is late
        return 0
    if booking.responded_at and now - booking.responded_at < timedelta(
            minutes=CONF['CANCEL_GRACE_MINUTES']):
        return 0
    return CONF['PASSENGER_PAUSE_HOURS'] if _is_late(booking.trip) else 0


def driver_hours(trip):
    if trip.status != 'SCHEDULED' or not _is_late(trip):
        return 0
    confirmed = trip.bookings.filter(status=Booking.Status.ACCEPTED).exists()
    return CONF['DRIVER_PAUSE_HOURS'] if confirmed else 0


def pause(user, field, hours):
    """`field`: booking_paused_until or offering_paused_until."""
    if not hours:
        return
    until = timezone.now() + timedelta(hours=hours)
    if (getattr(user, field) or timezone.now()) < until:
        setattr(user, field, until)
        user.save(update_fields=[field, 'updated_at'])
    what = 'book rides' if field == 'booking_paused_until' else 'offer new rides'
    notify(user, 'Late cancellation',
           f'You cancelled a confirmed ride at the last minute, so you cannot {what} until '
           f'{_when(until)}. If it was an emergency, write to our support team.',
           Notification.Type.ACCOUNT)


def ensure_not_paused(user, field):
    until = getattr(user, field)
    if until and until > timezone.now():
        what = 'book' if field == 'booking_paused_until' else 'offer'
        raise ValidationError({
            'detail': f'You can {what} rides again from {_when(until)}, because of a '
                      'last-minute cancellation.', 'code': 'paused'})


def lift(user):
    user.booking_paused_until = user.offering_paused_until = None
    user.save(update_fields=['booking_paused_until', 'offering_paused_until', 'updated_at'])
    notify(user, 'You can use RideShare again', 'Our team removed the pause on your account.',
           Notification.Type.ACCOUNT)


def _when(at):
    return f'{timezone.localtime(at):%d %b, %I:%M %p}'
