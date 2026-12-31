import hashlib
import uuid
from datetime import timedelta

from django.conf import settings
from django.contrib.auth.models import AbstractUser, BaseUserManager
from django.db import models
from django.utils import timezone

from common.validators import (
    account_number_validator, cnic_validator, phone_validator, validate_image_file,
)


def user_upload_path(instance, filename):
    ext = filename.rsplit('.', 1)[-1].lower()
    return f'users/{instance.pk or "new"}/{uuid.uuid4().hex}.{ext}'


class UserManager(BaseUserManager):
    use_in_migrations = True

    def _create_user(self, email, password, **extra_fields):
        if not email:
            raise ValueError('Email is required.')
        email = self.normalize_email(email).lower()
        user = self.model(email=email, **extra_fields)
        user.set_password(password)
        user.save(using=self._db)
        return user

    def create_user(self, email, password=None, **extra_fields):
        extra_fields.setdefault('is_staff', False)
        extra_fields.setdefault('is_superuser', False)
        return self._create_user(email, password, **extra_fields)

    def create_superuser(self, email, password=None, **extra_fields):
        extra_fields.update(
            is_staff=True,
            is_superuser=True,
            is_email_verified=True,
            status=User.Status.VERIFIED,
        )
        return self._create_user(email, password, **extra_fields)


class User(AbstractUser):
    """
    One account for both passenger and driver.

    Lifecycle:
      register (first_name, email, password, CNIC) -> email OTP -> can log in & browse
      -> complete profile + submit -> PENDING -> admin VERIFIED -> can book rides
      -> add driver details + submit -> driver PENDING -> admin VERIFIED -> can offer rides
    """

    class Status(models.TextChoices):
        INCOMPLETE = 'INCOMPLETE', 'Profile incomplete'
        PENDING = 'PENDING', 'Pending admin verification'
        VERIFIED = 'VERIFIED', 'Verified'
        REJECTED = 'REJECTED', 'Rejected'
        BANNED = 'BANNED', 'Banned'

    class DriverStatus(models.TextChoices):
        NONE = 'NONE', 'Not a driver'
        PENDING = 'PENDING', 'Pending admin verification'
        VERIFIED = 'VERIFIED', 'Verified'
        REJECTED = 'REJECTED', 'Rejected'

    class Gender(models.TextChoices):
        MALE = 'MALE', 'Male'
        FEMALE = 'FEMALE', 'Female'

    # Needed before the profile can be sent for admin review (then booking unlocks).
    # Address, profile photo and live photo are optional extras.
    PROFILE_REQUIRED_FIELDS = ('first_name', 'phone', 'gender', 'cnic_front', 'cnic_back')
    # Needed before driver details can be sent for review (license number is optional;
    # the admin reads it from the pictures).
    DRIVER_REQUIRED_FIELDS = ('license_front', 'license_back')

    username = None  # login is by email
    email = models.EmailField('email address', unique=True)
    cnic = models.CharField(
        'CNIC', max_length=15, unique=True, null=True, blank=True, validators=[cnic_validator],
    )
    is_email_verified = models.BooleanField(default=False)

    # ---- Profile (completed after signup) ----
    phone = models.CharField(max_length=13, blank=True, validators=[phone_validator])
    gender = models.CharField(max_length=6, choices=Gender.choices, blank=True)
    address = models.TextField(blank=True)
    profile_photo = models.ImageField(
        upload_to=user_upload_path, blank=True, validators=[validate_image_file])
    live_photo = models.ImageField(
        upload_to=user_upload_path, blank=True, validators=[validate_image_file])
    cnic_front = models.ImageField(
        upload_to=user_upload_path, blank=True, validators=[validate_image_file])
    cnic_back = models.ImageField(
        upload_to=user_upload_path, blank=True, validators=[validate_image_file])

    status = models.CharField(max_length=10, choices=Status.choices, default=Status.INCOMPLETE)
    rejection_reason = models.TextField(blank=True)
    submitted_at = models.DateTimeField(null=True, blank=True)
    verified_at = models.DateTimeField(null=True, blank=True)

    # ---- Driver details ----
    driving_license_no = models.CharField(max_length=30, blank=True)
    license_front = models.ImageField(
        upload_to=user_upload_path, blank=True, validators=[validate_image_file])
    license_back = models.ImageField(
        upload_to=user_upload_path, blank=True, validators=[validate_image_file])
    driver_status = models.CharField(
        max_length=10, choices=DriverStatus.choices, default=DriverStatus.NONE)
    driver_rejection_reason = models.TextField(blank=True)
    driver_submitted_at = models.DateTimeField(null=True, blank=True)
    driver_verified_at = models.DateTimeField(null=True, blank=True)

    # ---- Payment details (shown to passenger after the ride) ----
    bank_name = models.CharField(max_length=100, blank=True)
    account_title = models.CharField(max_length=100, blank=True)  # name on the account
    account_number = models.CharField('account number / IBAN', max_length=34, blank=True,
                                      validators=[account_number_validator])
    account_qr = models.ImageField(
        upload_to=user_upload_path, blank=True, validators=[validate_image_file])

    # ---- Ratings (kept up to date by bookings.services.rate) ----
    passenger_rating = models.DecimalField(max_digits=3, decimal_places=2, default=0)
    passenger_rating_count = models.PositiveIntegerField(default=0)
    driver_rating = models.DecimalField(max_digits=3, decimal_places=2, default=0)
    driver_rating_count = models.PositiveIntegerField(default=0)

    personal_recommendations = models.BooleanField(
        default=True, help_text='Use past rides and searches for "Rides for you"')
    fcm_token = models.TextField(blank=True)

    # ---- Pause after a last-minute cancellation (bookings.pauses) ----
    booking_paused_until = models.DateTimeField(null=True, blank=True)
    offering_paused_until = models.DateTimeField(null=True, blank=True)

    @property
    def has_bank_details(self):
        return bool(self.account_number or self.account_qr)
    updated_at = models.DateTimeField(auto_now=True)

    objects = UserManager()

    USERNAME_FIELD = 'email'
    REQUIRED_FIELDS = ['first_name']

    class Meta:
        ordering = ('-date_joined',)
        indexes = [
            models.Index(fields=('status',)),
            models.Index(fields=('driver_status',)),
        ]

    def __str__(self):
        return f'{self.full_name} <{self.email}>'

    # ---- Helpers used by permissions and serializers ----
    @property
    def full_name(self):
        return self.get_full_name() or self.first_name

    def missing_profile_fields(self):
        return [f for f in self.PROFILE_REQUIRED_FIELDS if not getattr(self, f)]

    def missing_driver_fields(self):
        return [f for f in self.DRIVER_REQUIRED_FIELDS if not getattr(self, f)]

    @property
    def is_profile_verified(self):
        return self.status == self.Status.VERIFIED

    @property
    def is_verified_driver(self):
        return self.is_profile_verified and self.driver_status == self.DriverStatus.VERIFIED

    @property
    def can_book(self):
        return self.is_profile_verified

    @property
    def can_offer_rides(self):
        return self.is_verified_driver

    @property
    def is_verification_overdue(self):
        """Pending longer than the SLA (24h by default) — highlighted in admin."""
        sla = timedelta(hours=settings.RIDESHARE['VERIFICATION_SLA_HOURS'])
        pending_since = None
        if self.status == self.Status.PENDING:
            pending_since = self.submitted_at
        elif self.driver_status == self.DriverStatus.PENDING:
            pending_since = self.driver_submitted_at
        return bool(pending_since and timezone.now() - pending_since > sla)


class EmailOTP(models.Model):
    """One-time code sent by email. Only the hash is stored."""

    class Purpose(models.TextChoices):
        VERIFY_EMAIL = 'VERIFY_EMAIL', 'Verify email'
        RESET_PASSWORD = 'RESET_PASSWORD', 'Reset password'

    user = models.ForeignKey(User, on_delete=models.CASCADE, related_name='otps')
    purpose = models.CharField(max_length=20, choices=Purpose.choices)
    code_hash = models.CharField(max_length=64)
    expires_at = models.DateTimeField()
    attempts = models.PositiveSmallIntegerField(default=0)
    is_used = models.BooleanField(default=False)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        verbose_name = 'email OTP'
        ordering = ('-created_at',)
        indexes = [models.Index(fields=('user', 'purpose', 'is_used'))]

    @staticmethod
    def hash_code(code):
        return hashlib.sha256(code.encode()).hexdigest()

    @property
    def is_expired(self):
        return timezone.now() >= self.expires_at


class BlockedCNIC(models.Model):
    """CNICs banned by admin — cannot register again."""

    cnic = models.CharField(max_length=15, unique=True, validators=[cnic_validator])
    reason = models.TextField()
    blocked_by = models.ForeignKey(
        User, on_delete=models.SET_NULL, null=True, blank=True, related_name='+')
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        verbose_name = 'blocked CNIC'
        verbose_name_plural = 'blocked CNICs'

    def __str__(self):
        return self.cnic


class VerificationLog(models.Model):
    """Audit trail of every admin decision (who, what, why, when)."""

    class Action(models.TextChoices):
        VERIFY = 'VERIFY', 'Profile verified'
        REJECT = 'REJECT', 'Profile rejected'
        DRIVER_VERIFY = 'DRIVER_VERIFY', 'Driver verified'
        DRIVER_REJECT = 'DRIVER_REJECT', 'Driver rejected'
        BAN = 'BAN', 'Banned'
        UNBAN = 'UNBAN', 'Unbanned'
        CREATE = 'CREATE', 'Account created by an admin'

    user = models.ForeignKey(User, on_delete=models.CASCADE, related_name='verification_logs')
    admin = models.ForeignKey(
        User, on_delete=models.SET_NULL, null=True, related_name='+')
    action = models.CharField(max_length=20, choices=Action.choices)
    reason = models.TextField(blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('-created_at',)

    def __str__(self):
        return f'{self.get_action_display()} - {self.user.email}'
