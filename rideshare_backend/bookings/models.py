import uuid

from django.conf import settings
from django.db import models
from django.db.models import Q

from common.validators import validate_image_file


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
        NOT_RECEIVED = 'NOT_RECEIVED', 'Driver did not receive it'
        IN_REVIEW = 'IN_REVIEW', 'Admin is checking'
        COMPLETED = 'COMPLETED', 'Completed'
        UNPAID = 'UNPAID', 'Not paid (decided by admin)'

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

    driver_arrived_at = models.DateTimeField(null=True, blank=True)  # near the pickup point
    picked_up_at = models.DateTimeField(null=True, blank=True)  # pickup code matched
    dropped_off_at = models.DateTimeField(null=True, blank=True)
    dropped_off_by = models.CharField(max_length=10, choices=Party.choices, blank=True)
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


class PickupCode(models.Model):
    """
    One-time code the passenger reads out to the driver when they meet.
    Every code and the number of tries is kept, as evidence for disputes.
    """

    booking = models.ForeignKey(Booking, on_delete=models.CASCADE, related_name='pickup_codes')
    code = models.CharField(max_length=8)
    attempts = models.PositiveSmallIntegerField(default=0)
    expires_at = models.DateTimeField()
    used_at = models.DateTimeField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('-created_at', '-id')

    def __str__(self):
        return f'Pickup code for booking #{self.booking_id}'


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


class Review(models.Model):
    """
    Stars after a finished ride: the passenger rates the driver and the driver
    rates each passenger, once per booking.
    """

    booking = models.ForeignKey(Booking, on_delete=models.CASCADE, related_name='reviews')
    reviewer = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='reviews_given')
    reviewee = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='reviews_received')
    reviewee_role = models.CharField(max_length=10, choices=Booking.Party.choices)
    score = models.PositiveSmallIntegerField()
    comment = models.CharField(max_length=500, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('-created_at', '-id')
        constraints = [
            models.UniqueConstraint(fields=('booking', 'reviewee_role'),
                                    name='one_review_per_side'),
            models.CheckConstraint(condition=Q(score__gte=1, score__lte=5),
                                   name='review_score_1_to_5'),
        ]
        indexes = [models.Index(fields=('reviewee', 'reviewee_role'))]

    def __str__(self):
        return f'{self.score} stars for {self.reviewee} on booking #{self.booking_id}'


def receipt_upload_path(instance, filename):
    """Unguessable name: receipts show bank details."""
    return f'receipts/{uuid.uuid4().hex}.{filename.rsplit(".", 1)[-1].lower()}'


class Payment(models.Model):
    """
    The fare of one finished booking. The app never holds money: the passenger
    pays the driver in cash or to their bank, and both confirm it here. Where it
    stands is `Booking.payment_status`:

    PENDING -> PASSENGER_CONFIRMED -> COMPLETED
                      |  ^
                      v  |
                 NOT_RECEIVED -> IN_REVIEW -> COMPLETED | UNPAID (admin)
    """

    class Method(models.TextChoices):
        CASH = 'CASH', 'Cash'
        BANK = 'BANK', 'Bank or wallet'

    booking = models.OneToOneField(Booking, on_delete=models.CASCADE, related_name='payment')
    amount = models.PositiveIntegerField()
    method = models.CharField(max_length=4, choices=Method.choices, blank=True)
    receipt = models.ImageField(
        upload_to=receipt_upload_path, blank=True, validators=[validate_image_file])
    times_denied = models.PositiveSmallIntegerField(default=0)

    waiting_since = models.DateTimeField()  # restarts with every answer
    reminded_at = models.DateTimeField(null=True, blank=True)
    settled_at = models.DateTimeField(null=True, blank=True, db_index=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('-created_at', '-id')

    def __str__(self):
        return f'Rs. {self.amount} for booking #{self.booking_id}'


class PaymentEvent(models.Model):
    """Everything that happened to a payment (document: UC-17, BR-3)."""

    class Action(models.TextChoices):
        PAID = 'PAID', 'Passenger says paid'
        RECEIVED = 'RECEIVED', 'Driver received it'
        NOT_RECEIVED = 'NOT_RECEIVED', 'Driver did not receive it'
        SENT_TO_ADMIN = 'SENT_TO_ADMIN', 'Sent to admin'
        ADMIN_PAID = 'ADMIN_PAID', 'Admin: paid'
        ADMIN_UNPAID = 'ADMIN_UNPAID', 'Admin: not paid'

    payment = models.ForeignKey(Payment, on_delete=models.CASCADE, related_name='events')
    action = models.CharField(max_length=15, choices=Action.choices)
    actor = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.SET_NULL, null=True,
                              blank=True, related_name='+')  # empty = the system
    method = models.CharField(max_length=4, choices=Payment.Method.choices, blank=True)
    note = models.CharField(max_length=500, blank=True)
    device = models.CharField(max_length=200, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('created_at', 'id')

    def __str__(self):
        return f'{self.get_action_display()} (payment #{self.payment_id})'


class ChatMessage(models.Model):
    """
    Chat between the driver and one passenger, so it belongs to a booking
    (document: FR-16.1). A broadcast is one row per chosen passenger: each sees it
    in their own chat, and nobody sees the others or their answers.
    """

    booking = models.ForeignKey(Booking, on_delete=models.CASCADE, related_name='messages')
    sender = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE,
                               related_name='sent_messages')
    text = models.CharField(max_length=1000)
    is_broadcast = models.BooleanField(default=False)
    read_at = models.DateTimeField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('id',)
        indexes = [models.Index(fields=('booking', 'id')),
                   models.Index(fields=('sender', 'created_at'))]

    def __str__(self):
        return f'Message #{self.pk} on booking #{self.booking_id}'


class Block(models.Model):
    """`blocker` never meets `blocked` again: rides are hidden both ways (Algorithm 5)."""

    blocker = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE,
                                related_name='blocks_made')
    blocked = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE,
                                related_name='blocks_received')
    reason = models.CharField(max_length=300, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('-created_at',)
        constraints = [
            models.UniqueConstraint(fields=('blocker', 'blocked'), name='one_block_per_pair'),
        ]

    def __str__(self):
        return f'{self.blocker} blocked {self.blocked}'
