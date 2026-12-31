from django.contrib.auth import password_validation
from django.contrib.auth.models import update_last_login
from django.core.exceptions import ValidationError as DjangoValidationError
from rest_framework import serializers
from rest_framework.exceptions import AuthenticationFailed, PermissionDenied
from rest_framework_simplejwt.serializers import TokenObtainPairSerializer
from rest_framework_simplejwt.tokens import RefreshToken

from common.validators import cnic_validator

from .models import BlockedCNIC, User

OTP_FIELD = serializers.RegexField(r'^\d{6}$', error_messages={'invalid': 'Enter the 6 digit code.'})


# ---------------------------------------------------------------------------
# Auth
# ---------------------------------------------------------------------------
class RegisterSerializer(serializers.Serializer):
    """Minimal signup: first name, email, password, CNIC."""

    first_name = serializers.CharField(max_length=150)
    email = serializers.EmailField()
    password = serializers.CharField(write_only=True, style={'input_type': 'password'})
    cnic = serializers.CharField(max_length=15, validators=[cnic_validator])

    def validate_email(self, value):
        value = value.lower()
        if User.objects.filter(email=value, is_email_verified=True).exists():
            raise serializers.ValidationError('An account with this email already exists.')
        return value

    def validate_cnic(self, value):
        if BlockedCNIC.objects.filter(cnic=value).exists():
            raise serializers.ValidationError('This CNIC is banned and cannot be registered.')
        return value

    def validate(self, attrs):
        # An unverified signup with the same email is replaced (user abandoned OTP step).
        existing = User.objects.filter(email=attrs['email'], is_email_verified=False).first()
        cnic_taken = User.objects.filter(cnic=attrs['cnic'])
        if existing:
            cnic_taken = cnic_taken.exclude(pk=existing.pk)
        if cnic_taken.exists():
            raise serializers.ValidationError({'cnic': 'An account with this CNIC already exists.'})

        try:
            password_validation.validate_password(
                attrs['password'], User(email=attrs['email'], first_name=attrs['first_name']))
        except DjangoValidationError as error:
            # Attach to the password field so the app can show it under that input.
            raise serializers.ValidationError({'password': list(error.messages)})
        attrs['existing_user'] = existing
        return attrs

    def create(self, validated_data):
        user = validated_data.pop('existing_user') or User(email=validated_data['email'])
        user.first_name = validated_data['first_name']
        user.cnic = validated_data['cnic']
        user.set_password(validated_data['password'])
        user.save()
        return user


class VerifyEmailSerializer(serializers.Serializer):
    email = serializers.EmailField()
    otp = OTP_FIELD


class EmailSerializer(serializers.Serializer):
    email = serializers.EmailField()


class ResetPasswordSerializer(serializers.Serializer):
    email = serializers.EmailField()
    otp = OTP_FIELD
    new_password = serializers.CharField(write_only=True, style={'input_type': 'password'})

    def validate_new_password(self, value):
        password_validation.validate_password(value)
        return value


class ChangePasswordSerializer(serializers.Serializer):
    old_password = serializers.CharField(write_only=True, style={'input_type': 'password'})
    new_password = serializers.CharField(write_only=True, style={'input_type': 'password'})

    def validate_old_password(self, value):
        if not self.context['request'].user.check_password(value):
            raise serializers.ValidationError('Old password is incorrect.')
        return value

    def validate_new_password(self, value):
        password_validation.validate_password(value, self.context['request'].user)
        return value


class LogoutSerializer(serializers.Serializer):
    refresh = serializers.CharField()


class LoginSerializer(TokenObtainPairSerializer):
    """Email + password -> access/refresh tokens + the user's profile."""

    default_error_messages = {
        'no_active_account': 'Invalid email or password.',
    }

    def validate(self, attrs):
        email = attrs.get('email', '').lower()
        attrs['email'] = email
        user = User.objects.filter(email=email).first()
        if user is None:
            return super().validate(attrs)  # raises "Invalid email or password."
        # The password is checked only once: hashing is slow on purpose.
        if user.check_password(attrs.get('password', '')):
            if user.status == User.Status.BANNED:
                # PermissionDenied (not ValidationError) keeps the {"detail", "code"} shape flat.
                raise PermissionDenied(
                    {'detail': 'This account has been banned.', 'code': 'account_banned'})
            if not user.is_email_verified:
                raise PermissionDenied(
                    {'detail': 'Please verify your email first.', 'code': 'email_not_verified'})
            if user.is_active:
                update_last_login(None, user)
                return {**tokens_for(user),
                        'user': UserSerializer(user, context=self.context).data}
        raise AuthenticationFailed(self.error_messages['no_active_account'], 'no_active_account')


def tokens_for(user):
    refresh = RefreshToken.for_user(user)
    return {'refresh': str(refresh), 'access': str(refresh.access_token)}


# ---------------------------------------------------------------------------
# Profile
# ---------------------------------------------------------------------------
# Identity fields: editable only before the profile is verified.
# The profile photo is not one of them: people may change it, and the admin is told.
IDENTITY_FIELDS = ('first_name', 'last_name', 'gender', 'live_photo',
                   'cnic_front', 'cnic_back')
# License fields: editable only before driver details are verified.
LICENSE_FIELDS = ('driving_license_no', 'license_front', 'license_back')


class UserSerializer(serializers.ModelSerializer):
    """The logged-in user's own profile (GET / PATCH /profile/)."""

    full_name = serializers.CharField(read_only=True)
    missing_profile_fields = serializers.SerializerMethodField()
    missing_driver_fields = serializers.SerializerMethodField()
    can_book = serializers.BooleanField(read_only=True)
    can_offer_rides = serializers.BooleanField(read_only=True)
    remove_account_qr = serializers.BooleanField(write_only=True, required=False)

    class Meta:
        model = User
        fields = (
            'id', 'email', 'first_name', 'last_name', 'full_name', 'cnic', 'is_email_verified',
            # profile
            'phone', 'gender', 'address',
            'profile_photo', 'live_photo', 'cnic_front', 'cnic_back',
            'status', 'rejection_reason', 'submitted_at', 'verified_at',
            # driver
            'driving_license_no', 'license_front', 'license_back',
            'driver_status', 'driver_rejection_reason', 'driver_submitted_at', 'driver_verified_at',
            # payment
            'bank_name', 'account_title', 'account_number', 'account_qr',
            'remove_account_qr', 'personal_recommendations',
            # ratings
            'passenger_rating', 'passenger_rating_count', 'driver_rating', 'driver_rating_count',
            # computed
            'missing_profile_fields', 'missing_driver_fields', 'can_book', 'can_offer_rides',
            'booking_paused_until', 'offering_paused_until', 'date_joined',
        )
        read_only_fields = (
            'id', 'email', 'cnic', 'is_email_verified',
            'status', 'rejection_reason', 'submitted_at', 'verified_at',
            'driver_status', 'driver_rejection_reason', 'driver_submitted_at', 'driver_verified_at',
            'passenger_rating', 'passenger_rating_count', 'driver_rating', 'driver_rating_count',
            'booking_paused_until', 'offering_paused_until', 'date_joined',
        )

    def get_missing_profile_fields(self, obj) -> list[str]:
        return obj.missing_profile_fields()

    def get_missing_driver_fields(self, obj) -> list[str]:
        return obj.missing_driver_fields()

    def validate(self, attrs):
        user = self.instance
        errors = {}

        if user.status not in (User.Status.INCOMPLETE, User.Status.REJECTED):
            for field in IDENTITY_FIELDS:
                if field in attrs:
                    errors[field] = 'Cannot be changed after the profile is submitted.'

        if user.driver_status not in (User.DriverStatus.NONE, User.DriverStatus.REJECTED):
            for field in LICENSE_FIELDS:
                if field in attrs:
                    errors[field] = 'Cannot be changed after driver details are submitted.'

        # Bank name and account number must be given together.
        bank_name = attrs.get('bank_name', user.bank_name)
        account_number = attrs.get('account_number', user.account_number)
        if bool(bank_name) != bool(account_number):
            errors['bank_name'] = 'Bank name and account number must be provided together.'

        if errors:
            raise serializers.ValidationError(errors)
        if attrs.pop('remove_account_qr', False):
            attrs['account_qr'] = ''
        if attrs.get('personal_recommendations') is False:
            user.ride_searches.all().delete()  # switched off: forget them now
        return attrs

    def update(self, user, validated_data):
        changed = user.profile_photo and 'profile_photo' in validated_data
        user = super().update(user, validated_data)
        if changed and user.status == User.Status.VERIFIED:
            from safety.watch import photo_changed  # local: safety depends on this app
            photo_changed(user)
        return user


class PublicUserSerializer(serializers.ModelSerializer):
    """What other users can see (ride cards, booking requests). No CNIC/contact."""

    full_name = serializers.CharField(read_only=True)

    class Meta:
        model = User
        fields = ('id', 'full_name', 'gender', 'profile_photo',
                  'driver_rating', 'driver_rating_count',
                  'passenger_rating', 'passenger_rating_count')
        read_only_fields = fields


class ContactUserSerializer(PublicUserSerializer):
    """Public info + phone. Only shared after a booking is accepted."""

    class Meta(PublicUserSerializer.Meta):
        fields = PublicUserSerializer.Meta.fields + ('phone',)
        read_only_fields = fields
