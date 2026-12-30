"""
Business logic for accounts. Views and admin call these functions so the
rules live in one place.
"""
import logging
import secrets
import smtplib
from datetime import timedelta

from django.conf import settings
from django.core.mail import send_mail
from django.db import transaction
from django.utils import timezone
from rest_framework.exceptions import APIException, ValidationError
from rest_framework_simplejwt.token_blacklist.models import BlacklistedToken, OutstandingToken

from notifications.models import Notification
from notifications.services import notify

from .models import BlockedCNIC, EmailOTP, User, VerificationLog

logger = logging.getLogger(__name__)
CONF = settings.RIDESHARE


class EmailNotSent(APIException):
    status_code = 503
    default_detail = {'detail': 'We could not send the email right now. Please try again in a minute.',
                      'code': 'email_not_sent'}


OTP_EMAIL_SUBJECTS = {
    EmailOTP.Purpose.VERIFY_EMAIL: 'Verify your RideShare email',
    EmailOTP.Purpose.RESET_PASSWORD: 'Reset your RideShare password',
}


# ---------------------------------------------------------------------------
# OTP
# ---------------------------------------------------------------------------
def _generate_code():
    return ''.join(secrets.choice('0123456789') for _ in range(CONF['OTP_LENGTH']))


def send_otp(user, purpose, enforce_cooldown=True):
    """Create a fresh OTP (old ones are invalidated) and email it."""
    latest = EmailOTP.objects.filter(user=user, purpose=purpose).first()
    if enforce_cooldown and latest:
        wait = CONF['OTP_RESEND_COOLDOWN_SECONDS'] - (timezone.now() - latest.created_at).total_seconds()
        if wait > 0:
            raise ValidationError(
                {'detail': f'Please wait {int(wait) + 1} seconds before requesting a new code.',
                 'code': 'otp_cooldown'})

    EmailOTP.objects.filter(user=user, purpose=purpose, is_used=False).update(is_used=True)
    code = _generate_code()
    otp = EmailOTP.objects.create(
        user=user,
        purpose=purpose,
        code_hash=EmailOTP.hash_code(code),
        expires_at=timezone.now() + timedelta(minutes=CONF['OTP_EXPIRY_MINUTES']),
    )

    try:
        send_mail(
            subject=OTP_EMAIL_SUBJECTS[purpose],
            message=(
                f'Hi {user.first_name},\n\n'
                f'Your RideShare code is: {code}\n'
                f'It expires in {CONF["OTP_EXPIRY_MINUTES"]} minutes.\n\n'
                'If you did not request this, you can ignore this email.'
            ),
            from_email=settings.DEFAULT_FROM_EMAIL,
            recipient_list=[user.email],
        )
    except (smtplib.SMTPException, OSError) as error:
        logger.exception('OTP email could not be sent')
        otp.delete()  # nobody received it, so the user may ask again at once
        raise EmailNotSent() from error
    if settings.DEBUG:
        # Easy to spot in the runserver console while testing.
        print(f'\n{"=" * 50}\n  OTP for {user.email} ({purpose}): {code}\n{"=" * 50}\n', flush=True)
    return code


def verify_otp(user, purpose, code):
    """Validate an OTP and mark it used. Raises ValidationError on failure."""
    otp = EmailOTP.objects.filter(user=user, purpose=purpose, is_used=False).first()
    if otp is None or otp.is_expired:
        raise ValidationError({'detail': 'Code has expired. Please request a new one.',
                               'code': 'otp_expired'})
    if otp.attempts >= CONF['OTP_MAX_ATTEMPTS']:
        raise ValidationError({'detail': 'Too many wrong attempts. Please request a new code.',
                               'code': 'otp_attempts_exceeded'})
    if otp.code_hash != EmailOTP.hash_code(code):
        otp.attempts += 1
        otp.save(update_fields=['attempts'])
        remaining = CONF['OTP_MAX_ATTEMPTS'] - otp.attempts
        raise ValidationError({'detail': f'Invalid code. {remaining} attempt(s) left.',
                               'code': 'otp_invalid'})
    otp.is_used = True
    otp.save(update_fields=['is_used'])


def set_new_password(user, password):
    """Save it and sign out every phone, in case someone else knew the old one."""
    user.set_password(password)
    user.save(update_fields=['password', 'updated_at'])
    BlacklistedToken.objects.bulk_create(
        [BlacklistedToken(token=t) for t in OutstandingToken.objects.filter(
            user=user, blacklistedtoken=None, expires_at__gt=timezone.now())],
        ignore_conflicts=True)


# ---------------------------------------------------------------------------
# Profile submission (user side)
# ---------------------------------------------------------------------------
def submit_profile(user):
    if user.status not in (User.Status.INCOMPLETE, User.Status.REJECTED):
        raise ValidationError({'detail': f'Profile is already {user.get_status_display().lower()}.',
                               'code': 'invalid_status'})
    missing = user.missing_profile_fields()
    if missing:
        raise ValidationError({'detail': 'Please complete your profile first.',
                               'code': 'profile_incomplete', 'missing_fields': missing})
    user.status = User.Status.PENDING
    user.submitted_at = timezone.now()
    user.rejection_reason = ''
    user.save(update_fields=['status', 'submitted_at', 'rejection_reason', 'updated_at'])


def submit_driver_profile(user):
    if user.status not in (User.Status.PENDING, User.Status.VERIFIED):
        raise ValidationError({'detail': 'Submit your personal profile before driver details.',
                               'code': 'profile_not_submitted'})
    if user.driver_status not in (User.DriverStatus.NONE, User.DriverStatus.REJECTED):
        raise ValidationError(
            {'detail': f'Driver details are already {user.get_driver_status_display().lower()}.',
             'code': 'invalid_status'})
    missing = user.missing_driver_fields()
    if missing:
        raise ValidationError({'detail': 'Please complete your driver details first.',
                               'code': 'driver_profile_incomplete', 'missing_fields': missing})
    user.driver_status = User.DriverStatus.PENDING
    user.driver_submitted_at = timezone.now()
    user.driver_rejection_reason = ''
    user.save(update_fields=['driver_status', 'driver_submitted_at',
                             'driver_rejection_reason', 'updated_at'])


# ---------------------------------------------------------------------------
# Admin decisions (used by Django admin; can be reused by an admin API later)
# ---------------------------------------------------------------------------
def _log(user, admin, action, reason=''):
    VerificationLog.objects.create(user=user, admin=admin, action=action, reason=reason)


def _email_after_saving(user, subject, message):
    """Sent once the decision is saved, so a slow mail server never locks the database."""
    transaction.on_commit(lambda: send_mail(
        subject, message, settings.DEFAULT_FROM_EMAIL, [user.email], fail_silently=True))


def _account_notice(user, title, message):
    notify(user, title, message, Notification.Type.ACCOUNT)
    _email_after_saving(user, title, message)


@transaction.atomic
def verify_profile(user, admin):
    user.status = User.Status.VERIFIED
    user.verified_at = timezone.now()
    user.rejection_reason = ''
    user.save()
    _log(user, admin, VerificationLog.Action.VERIFY)
    _account_notice(user, 'Profile verified',
                    'Your profile has been verified. You can now book rides.')


@transaction.atomic
def reject_profile(user, admin, reason):
    user.status = User.Status.REJECTED
    user.rejection_reason = reason
    user.save()
    _log(user, admin, VerificationLog.Action.REJECT, reason)
    _account_notice(user, 'Profile rejected',
                    f'Your profile was rejected: {reason}. Please update it and submit again.')


@transaction.atomic
def verify_driver(user, admin):
    user.driver_status = User.DriverStatus.VERIFIED
    user.driver_verified_at = timezone.now()
    user.driver_rejection_reason = ''
    user.save()
    _log(user, admin, VerificationLog.Action.DRIVER_VERIFY)
    _account_notice(user, 'Driver verified',
                    'Your driver details have been verified. Add a vehicle to start offering rides.')


@transaction.atomic
def reject_driver(user, admin, reason):
    user.driver_status = User.DriverStatus.REJECTED
    user.driver_rejection_reason = reason
    user.save()
    _log(user, admin, VerificationLog.Action.DRIVER_REJECT, reason)
    _account_notice(user, 'Driver details rejected',
                    f'Your driver details were rejected: {reason}. Please update and submit again.')


@transaction.atomic
def ban_user(user, admin, reason):
    """
    Ban the account and blacklist its CNIC so it cannot register again.
    Their upcoming rides and bookings are cancelled, so nobody waits for them.
    """
    from bookings import services as booking_services  # local: these apps depend on accounts
    from bookings.models import Booking
    from rides.models import Trip
    from rides.services import cancel_trip
    user.status = User.Status.BANNED
    user.is_active = False          # blocks login and existing JWTs
    user.rejection_reason = reason
    user.save()
    if user.cnic:
        BlockedCNIC.objects.update_or_create(
            cnic=user.cnic, defaults={'reason': reason, 'blocked_by': admin})
    for trip in user.trips.filter(status=Trip.Status.SCHEDULED):
        cancel_trip(trip, 'The driver is no longer available.')
    for booking in user.bookings.filter(status__in=Booking.ACTIVE_STATUSES):
        booking_services.cancel_by_passenger(booking, 'The passenger is no longer available.')
    _log(user, admin, VerificationLog.Action.BAN, reason)
    _email_after_saving(
        user, 'Account banned', f'Your RideShare account has been banned: {reason}')


@transaction.atomic
def unban_user(user, admin, reason=''):
    user.status = User.Status.PENDING if not user.missing_profile_fields() else User.Status.INCOMPLETE
    user.is_active = True
    user.save()
    if user.cnic:
        BlockedCNIC.objects.filter(cnic=user.cnic).delete()
    _log(user, admin, VerificationLog.Action.UNBAN, reason)


@transaction.atomic
def create_account(user, admin):
    """
    An admin fills in the form for someone (FR-2.2). Nobody knows a password: the
    person chooses one with "Forgot password", which also proves the email is theirs.
    """
    user.set_unusable_password()
    user.is_email_verified = True
    if user.missing_profile_fields():
        user.status = User.Status.INCOMPLETE
    else:
        user.status, user.submitted_at = User.Status.PENDING, timezone.now()
    user.save()
    _log(user, admin, VerificationLog.Action.CREATE)
    _email_after_saving(
        user, 'Your RideShare account is ready',
        f'Hi {user.first_name},\n\nOur team created a RideShare account for {user.email}.\n'
        'Open the app, tap "Forgot password?" on the login page and enter this email to choose '
        'your password.\n\nIf you did not ask for this, please ignore this email.')
    return user
