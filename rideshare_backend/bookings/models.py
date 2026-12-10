from django.conf import settings
from django.db import models
from django.db.models import Q


class Booking(models.Model):
    """
    A passenger's seat request on a trip.

    REQUESTED -> ACCEPTED | REJECTED | CANCELLED | EXPIRED
    ACCEPTED  -> IN_PROGRESS -> COMPLETED   (or CANCELLED before the ride starts)
    Seats are locked as soon as the request is made and released on
    REJECTED / CANCELLED / EXPIRED.
    """

    class Status(models.TextChoices):
        REQUESTED = 'REQUESTED', 'Requested'
        ACCEPTED = 'ACCEPTED', 'Accepted'
        REJECTED = 'REJECTED', 'Rejected'
        CANCELLED = 'CANCELLED', 'Cancelled'
        EXPIRED = 'EXPIRED', 'Expired'
        IN_PROGRESS = 'IN_PROGRESS', 'In progress'
        COMPLETED = 'COMPLETED', 'Completed'

    class PaymentStatus(models.TextChoices):
        PENDING = 'PENDING', 'Pending'
        PASSENGER_CONFIRMED = 'PASSENGER_CONFIRMED', 'Paid (awaiting driver confirmation)'
        COMPLETED = 'COMPLETED', 'Completed'

    class CancelledBy(models.TextChoices):
        PASSENGER = 'PASSENGER', 'Passenger'
        DRIVER = 'DRIVER', 'Driver'
        SYSTEM = 'SYSTEM', 'System'

    ACTIVE_STATUSES = (Status.REQUESTED, Status.ACCEPTED)
    SEAT_HOLDING_STATUSES = (Status.REQUESTED, Status.ACCEPTED, Status.IN_PROGRESS,
                             Status.COMPLETED)

    class Party(models.TextChoices):
        PASSENGER = 'PASSENGER', 'Passenger'
        DRIVER = 'DRIVER', 'Driver'

    MAX_OFFERS = 6  # fare offers + counter-offers per booking

    trip = models.ForeignKey('rides.Trip', on_delete=models.CASCADE, related_name='bookings')
    passenger = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='bookings')

    # Where the passenger joins and leaves. Either a stop of the route, or any
    # point snapped onto the route line (coordinates + km from the start).
    from_stop = models.ForeignKey(
        'rides.RouteStop', on_delete=models.SET_NULL, null=True, blank=True, related_name='+')
    to_stop = models.ForeignKey(
        'rides.RouteStop', on_delete=models.SET_NULL, null=True, blank=True, related_name='+')
    pickup_name = models.CharField(max_length=200, blank=True)
    pickup_latitude = models.DecimalField(max_digits=9, decimal_places=6, null=True)
    pickup_longitude = models.DecimalField(max_digits=9, decimal_places=6, null=True)
    pickup_km = models.DecimalField(max_digits=8, decimal_places=2, null=True,
                                    help_text='Distance along the route from its start')
    dropoff_name = models.CharField(max_length=200, blank=True)
    dropoff_latitude = models.DecimalField(max_digits=9, decimal_places=6, null=True)
    dropoff_longitude = models.DecimalField(max_digits=9, decimal_places=6, null=True)
    dropoff_km = models.DecimalField(max_digits=8, decimal_places=2, null=True)

    male_seats = models.PositiveSmallIntegerField(default=0)
    female_seats = models.PositiveSmallIntegerField(default=0)
    number_of_seats = models.PositiveSmallIntegerField()

    # Driver's price for this part of the route, and the price currently on the
    # table (equal unless someone made a counter-offer).
    listed_fare_per_seat = models.PositiveIntegerField(default=0)
    fare_per_seat = models.PositiveIntegerField()
    total_fare = models.PositiveIntegerField()
    # Whose fare offer is waiting for an answer (blank = plain request at listed fare).
    offer_by = models.CharField(max_length=10, choices=Party.choices, blank=True)
    special_request = models.TextField(blank=True)

    status = models.CharField(max_length=12, choices=Status.choices, default=Status.REQUESTED)
    payment_status = models.CharField(
        max_length=20, choices=PaymentStatus.choices, default=PaymentStatus.PENDING)
    rejection_reason = models.TextField(blank=True)
    cancellation_reason = models.TextField(blank=True)
    cancelled_by = models.CharField(max_length=10, choices=CancelledBy.choices, blank=True)

    responded_at = models.DateTimeField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ('-created_at',)
        constraints = [
            # A passenger can hold only one active booking per trip.
            models.UniqueConstraint(
                fields=('trip', 'passenger'),
                condition=Q(status__in=('REQUESTED', 'ACCEPTED')),
                name='one_active_booking_per_trip',
            ),
        ]
        indexes = [models.Index(fields=('status', 'created_at'))]

    def __str__(self):
        return f'Booking #{self.pk} ({self.status}) - {self.passenger}'


class FareOffer(models.Model):
    """Every fare offer / counter-offer made on a booking (kept for disputes)."""

    booking = models.ForeignKey(Booking, on_delete=models.CASCADE, related_name='offers')
    made_by = models.CharField(max_length=10, choices=Booking.Party.choices)
    fare_per_seat = models.PositiveIntegerField()
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('created_at',)

    def __str__(self):
        return f'{self.made_by} offered Rs. {self.fare_per_seat} on booking #{self.booking_id}'
