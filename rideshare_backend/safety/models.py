import secrets
import uuid

from django.conf import settings
from django.db import models

from common.validators import phone_validator, validate_image_file


class EmergencyContact(models.Model):
    """The person we email when the user presses SOS (one per user)."""

    user = models.OneToOneField(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='emergency_contact')
    name = models.CharField(max_length=100)
    relation = models.CharField(max_length=50, help_text='e.g. Father, Friend')
    phone = models.CharField(max_length=13, validators=[phone_validator])
    email = models.EmailField()
    updated_at = models.DateTimeField(auto_now=True)

    def __str__(self):
        return f'{self.name} ({self.relation}) for {self.user}'


def new_share_token():
    return secrets.token_urlsafe(24)


class SOSIncident(models.Model):
    """
    One press of the SOS button. Kept forever, so the people involved are
    PROTECTed and the contact's details are copied as they were at that moment.
    """

    class Status(models.TextChoices):
        OPEN = 'OPEN', 'Needs a call'
        ACKNOWLEDGED = 'ACKNOWLEDGED', 'Being handled'
        RESOLVED = 'RESOLVED', 'Resolved'
        CANCELLED = 'CANCELLED', 'Marked safe by user'

    ACTIVE = (Status.OPEN, Status.ACKNOWLEDGED)

    class Problem(models.TextChoices):
        """Asked after the alert is sent. Never shown to the others on the ride."""
        DRIVER = 'DRIVER', 'The driver'
        PASSENGER = 'PASSENGER', 'Another passenger'
        OUTSIDE = 'OUTSIDE', 'Someone outside the car'
        ACCIDENT = 'ACCIDENT', 'An accident or breakdown'
        HEALTH = 'HEALTH', 'A health problem'

    class Role(models.TextChoices):
        PASSENGER = 'PASSENGER', 'Passenger'
        DRIVER = 'DRIVER', 'Driver'

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.PROTECT, related_name='sos_incidents')
    trip = models.ForeignKey(
        'rides.Trip', on_delete=models.SET_NULL, null=True, blank=True,
        related_name='sos_incidents')
    role = models.CharField(max_length=10, choices=Role.choices, blank=True)
    status = models.CharField(max_length=12, choices=Status.choices, default=Status.OPEN)

    # Empty when the phone could not get its position: the alert is sent anyway.
    latitude = models.DecimalField(max_digits=9, decimal_places=6, null=True, blank=True)
    longitude = models.DecimalField(max_digits=9, decimal_places=6, null=True, blank=True)
    accuracy_m = models.PositiveIntegerField(null=True, blank=True)
    located_at = models.DateTimeField(null=True, blank=True)
    device = models.CharField(max_length=200, blank=True)
    problem = models.CharField(max_length=10, choices=Problem.choices, blank=True)
    # Opens the public tracking page (Algorithm 4). It works only while the SOS is open.
    share_token = models.CharField(max_length=43, unique=True, default=new_share_token,
                                   editable=False)

    contact_name = models.CharField(max_length=100, blank=True)
    contact_relation = models.CharField(max_length=50, blank=True)
    contact_phone = models.CharField(max_length=13, blank=True)
    contact_email = models.EmailField(blank=True)
    contact_emailed = models.BooleanField(default=False)

    handled_by = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.SET_NULL, null=True, blank=True,
        related_name='+')
    admin_note = models.TextField(blank=True)
    acknowledged_at = models.DateTimeField(null=True, blank=True)
    closed_at = models.DateTimeField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('-created_at',)
        constraints = [
            # Pressing the button repeatedly must not create several emergencies.
            models.UniqueConstraint(
                fields=['user'], condition=models.Q(status__in=('OPEN', 'ACKNOWLEDGED')),
                name='one_active_sos_per_user'),
        ]

    def __str__(self):
        return f'SOS #{self.pk} ({self.status}) - {self.user}'

    @property
    def is_active(self):
        return self.status in self.ACTIVE

    @property
    def share_url(self):
        return f'{settings.SITE_URL}/track/{self.share_token}/'

    @property
    def map_url(self):
        if self.latitude is None:
            return ''
        return f'https://www.google.com/maps?q={self.latitude},{self.longitude}'


def dispute_image_path(instance, filename):
    return f'disputes/{instance.dispute_id}/{uuid.uuid4().hex}.{filename.rsplit(".", 1)[-1].lower()}'


class Dispute(models.Model):
    """
    A problem one person of a booking reports about the other (UC-21, FR-10).
    The other person hears about it only when an admin asks them something or
    decides against them.
    """

    class Category(models.TextChoices):
        PAYMENT = 'PAYMENT', 'Fare or payment'
        DRIVING = 'DRIVING', 'Dangerous driving'
        BEHAVIOUR = 'BEHAVIOUR', 'Rude or unsafe behaviour'
        NO_SHOW = 'NO_SHOW', 'Did not come'
        IDENTITY = 'IDENTITY', 'Different person or car'
        LOST_ITEM = 'LOST_ITEM', 'Something left behind'
        OTHER = 'OTHER', 'Something else'

    class Status(models.TextChoices):
        OPEN = 'OPEN', 'With our team'
        WAITING = 'WAITING', 'Waiting for an answer'
        RESOLVED = 'RESOLVED', 'Decided'

    class Decision(models.TextChoices):
        UPHELD = 'UPHELD', 'Report accepted'
        DISMISSED = 'DISMISSED', 'Report not accepted'

    class Party(models.TextChoices):
        REPORTER = 'REPORTER', 'Reporter'
        RESPONDENT = 'RESPONDENT', 'Other person'

    booking = models.ForeignKey('bookings.Booking', on_delete=models.PROTECT,
                                related_name='disputes')
    reporter = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.PROTECT,
                                 related_name='disputes_made')
    respondent = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.PROTECT,
                                   related_name='disputes_received')
    category = models.CharField(max_length=10, choices=Category.choices)
    status = models.CharField(max_length=8, choices=Status.choices, default=Status.OPEN)
    waiting_for = models.CharField(max_length=10, choices=Party.choices, blank=True)
    waiting_since = models.DateTimeField(null=True, blank=True)
    respondent_involved = models.BooleanField(default=False)
    decision = models.CharField(max_length=9, choices=Decision.choices, blank=True)
    decided_by = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.SET_NULL,
                                   null=True, blank=True, related_name='+')
    decided_at = models.DateTimeField(null=True, blank=True)
    appealed = models.BooleanField(default=False)  # once per dispute
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('-created_at',)
        constraints = [
            models.UniqueConstraint(
                fields=('booking', 'reporter'), condition=models.Q(status__in=('OPEN', 'WAITING')),
                name='one_open_dispute_per_booking'),
        ]

    def __str__(self):
        return f'Dispute #{self.pk} ({self.get_category_display()})'

    def party_of(self, user):
        return self.Party.REPORTER if user.pk == self.reporter_id else self.Party.RESPONDENT


class DisputeEvent(models.Model):
    """Everything said and decided. Never edited or deleted."""

    class Action(models.TextChoices):
        OPENED = 'OPENED', 'Reported'
        ASKED = 'ASKED', 'Our team asked'
        ANSWERED = 'ANSWERED', 'Answered'
        NO_ANSWER = 'NO_ANSWER', 'No answer in time'
        DECIDED = 'DECIDED', 'Decision'
        APPEALED = 'APPEALED', 'Asked for a second look'

    dispute = models.ForeignKey(Dispute, on_delete=models.PROTECT, related_name='events')
    action = models.CharField(max_length=9, choices=Action.choices)
    actor = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.PROTECT, null=True,
                              blank=True, related_name='+')
    # Who may read it, besides the admins. Empty: both people.
    audience = models.CharField(max_length=10, choices=Dispute.Party.choices, blank=True)
    text = models.TextField(max_length=2000, blank=True)
    image = models.ImageField(upload_to=dispute_image_path, blank=True,
                              validators=[validate_image_file])
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('id',)

    def __str__(self):
        return f'{self.get_action_display()} on dispute #{self.dispute_id}'


class SafetyAlert(models.Model):
    """Found by the system, not reported by anyone (FR-16.8, FR-16.9)."""

    class Kind(models.TextChoices):
        LATE_PASSENGER = 'LATE_PASSENGER', 'Passenger never confirmed arrival'
        LATE_DRIVER = 'LATE_DRIVER', 'Driver never finished the ride'
        OFF_ROUTE = 'OFF_ROUTE', 'Car far from the planned route'
        WRONG_CODES = 'WRONG_CODES', 'Many wrong pickup codes'
        TOO_FAST = 'TOO_FAST', 'Ride finished impossibly fast'
        SAME_PAIR = 'SAME_PAIR', 'Same two people, many rides in a day'
        CANCELS = 'CANCELS', 'Cancels confirmed rides often'
        EARLY_DROP = 'EARLY_DROP', 'Passenger dropped off far from the destination'
        NEW_PHOTO = 'NEW_PHOTO', 'Verified person changed the profile photo'

    LATE = (Kind.LATE_PASSENGER, Kind.LATE_DRIVER)

    kind = models.CharField(max_length=14, choices=Kind.choices)
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE,
                             related_name='safety_alerts')
    trip = models.ForeignKey('rides.Trip', on_delete=models.CASCADE, null=True, blank=True,
                             related_name='safety_alerts')
    details = models.CharField(max_length=300)
    # Late rides: the person is asked, then their contact emailed, then the admin sees it.
    contact_told_at = models.DateTimeField(null=True, blank=True)
    for_admin = models.BooleanField(default=False)
    closed_at = models.DateTimeField(null=True, blank=True)
    handled_by = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.SET_NULL,
                                   null=True, blank=True, related_name='+')
    note = models.CharField(max_length=500, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('-created_at',)
        constraints = [
            models.UniqueConstraint(fields=('kind', 'user', 'trip'), name='one_alert_per_ride'),
        ]

    def __str__(self):
        return f'{self.get_kind_display()} - {self.user}'
