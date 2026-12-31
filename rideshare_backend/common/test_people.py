"""
The made-up people of `manage.py add_test_rides`. Their address ends in .invalid,
which can never belong to anyone, so no email ever leaves for them (notifications.mail).
"""
DOMAIN = 'test.rideshare.invalid'


def finish_rides(before):
    """
    Nobody really drives the test rides. Once their time is over they count as done,
    unless a real person booked a seat: then the normal rules apply.
    """
    from bookings.models import Booking  # local: bookings and rides depend on this app
    from rides.models import Trip

    ours = f'@{DOMAIN}'
    waiting = Booking.objects.filter(status__in=Booking.ACTIVE_STATUSES)
    real = waiting.exclude(passenger__email__endswith=ours).values('trip')
    over = list(Trip.objects.filter(
        status=Trip.Status.SCHEDULED, departure_time__lt=before, driver__email__endswith=ours,
    ).exclude(pk__in=real).values_list('pk', flat=True))
    if over:
        waiting.filter(trip__in=over).update(
            status=Booking.Status.COMPLETED, payment_status=Booking.PaymentStatus.COMPLETED)
        Trip.objects.filter(pk__in=over).update(
            status=Trip.Status.COMPLETED, completed_at=before)
    return len(over)
