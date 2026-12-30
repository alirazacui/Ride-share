from django.db import transaction
from drf_spectacular.utils import extend_schema, inline_serializer
from rest_framework import mixins, serializers, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import ValidationError
from rest_framework.parsers import FormParser, JSONParser, MultiPartParser
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.response import Response
from rest_framework_simplejwt.exceptions import TokenError
from rest_framework_simplejwt.tokens import RefreshToken

from . import services
from .models import EmailOTP, User
from .serializers import (
    ChangePasswordSerializer, EmailSerializer, LoginSerializer, LogoutSerializer,
    RegisterSerializer, ResetPasswordSerializer, UserSerializer, VerifyEmailSerializer,
    tokens_for,
)

MessageResponse = inline_serializer('Message', {'detail': serializers.CharField()})
AuthResponse = inline_serializer('AuthTokens', {
    'access': serializers.CharField(),
    'refresh': serializers.CharField(),
    'user': UserSerializer(),
})


class AuthViewSet(viewsets.GenericViewSet):
    """
    Registration, email OTP, login/logout and password reset.

    Flow: register -> verify-email (OTP printed in console) -> login.
    """

    permission_classes = (AllowAny,)
    serializer_classes = {
        'register': RegisterSerializer,
        'verify_email': VerifyEmailSerializer,
        'resend_otp': EmailSerializer,
        'login': LoginSerializer,
        'logout': LogoutSerializer,
        'forgot_password': EmailSerializer,
        'reset_password': ResetPasswordSerializer,
    }

    def get_serializer_class(self):
        return self.serializer_classes[self.action]

    def get_permissions(self):
        if self.action == 'logout':
            return [IsAuthenticated()]
        return super().get_permissions()

    @extend_schema(responses={201: MessageResponse})
    @action(detail=False, methods=['post'])
    def register(self, request):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        with transaction.atomic():
            user = serializer.save()
        # After saving: a slow mail server must not keep the database locked. If the
        # email fails, signing up again with the same email simply sends a new code.
        services.send_otp(user, EmailOTP.Purpose.VERIFY_EMAIL, enforce_cooldown=False)
        return Response(
            {'detail': 'Account created. Enter the code sent to your email.', 'email': user.email},
            status=status.HTTP_201_CREATED,
        )

    @extend_schema(responses={200: AuthResponse})
    @action(detail=False, methods=['post'], url_path='verify-email')
    def verify_email(self, request):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        user = self._get_user(serializer.validated_data['email'])
        if user.is_email_verified:
            return Response({'detail': 'Email is already verified. Please log in.',
                             'code': 'already_verified'}, status=status.HTTP_400_BAD_REQUEST)
        services.verify_otp(user, EmailOTP.Purpose.VERIFY_EMAIL, serializer.validated_data['otp'])
        user.is_email_verified = True
        user.save(update_fields=['is_email_verified', 'updated_at'])
        # Log the user straight in after verifying the email.
        return Response({**tokens_for(user),
                         'user': UserSerializer(user, context={'request': request}).data})

    @extend_schema(responses={200: MessageResponse})
    @action(detail=False, methods=['post'], url_path='resend-otp')
    def resend_otp(self, request):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        user = self._get_user(serializer.validated_data['email'])
        if user.is_email_verified:
            return Response({'detail': 'Email is already verified. Please log in.',
                             'code': 'already_verified'}, status=status.HTTP_400_BAD_REQUEST)
        services.send_otp(user, EmailOTP.Purpose.VERIFY_EMAIL)
        return Response({'detail': 'A new code has been sent to your email.'})

    @extend_schema(responses={200: AuthResponse})
    @action(detail=False, methods=['post'])
    def login(self, request):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        return Response(serializer.validated_data)

    @extend_schema(responses={200: MessageResponse})
    @action(detail=False, methods=['post'])
    def logout(self, request):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        try:
            RefreshToken(serializer.validated_data['refresh']).blacklist()
        except TokenError:
            return Response({'detail': 'Invalid or expired refresh token.', 'code': 'token_invalid'},
                            status=status.HTTP_400_BAD_REQUEST)
        return Response({'detail': 'Logged out.'})

    @extend_schema(responses={200: MessageResponse})
    @action(detail=False, methods=['post'], url_path='forgot-password')
    def forgot_password(self, request):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        user = User.objects.filter(email=serializer.validated_data['email'].lower(),
                                   is_email_verified=True, is_active=True).first()
        if user:
            try:
                services.send_otp(user, EmailOTP.Purpose.RESET_PASSWORD)
            except (ValidationError, services.EmailNotSent):
                pass  # asked again too soon, or the mail server is down (logged)
        # Same answer either way so emails cannot be probed.
        return Response({'detail': 'If this email is registered, a reset code has been sent.'})

    @extend_schema(responses={200: MessageResponse})
    @action(detail=False, methods=['post'], url_path='reset-password')
    def reset_password(self, request):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        user = User.objects.filter(email=serializer.validated_data['email'].lower()).first()
        if user is None:  # same answer as for an old code, so emails cannot be probed
            raise ValidationError({'detail': 'Code has expired. Please request a new one.',
                                   'code': 'otp_expired'})
        services.verify_otp(user, EmailOTP.Purpose.RESET_PASSWORD, serializer.validated_data['otp'])
        services.set_new_password(user, serializer.validated_data['new_password'])
        return Response({'detail': 'Password has been reset. Please log in.'})

    @staticmethod
    def _get_user(email):
        user = User.objects.filter(email=email.lower()).first()
        if user is None:
            raise serializers.ValidationError(
                {'detail': 'No account found with this email.', 'code': 'user_not_found'})
        return user


class ProfileViewSet(mixins.RetrieveModelMixin,
                     mixins.UpdateModelMixin,
                     viewsets.GenericViewSet):
    """
    The logged-in user's profile.

    GET/PATCH /profile/  (multipart for images)
    POST /profile/submit/         -> send profile for admin verification
    POST /profile/submit-driver/  -> send driver details for admin verification
    POST /profile/change-password/
    """

    serializer_class = UserSerializer
    permission_classes = (IsAuthenticated,)
    parser_classes = (JSONParser, MultiPartParser, FormParser)

    def get_object(self):
        return self.request.user

    def get_serializer_class(self):
        if self.action == 'change_password':
            return ChangePasswordSerializer
        return super().get_serializer_class()

    @extend_schema(request=None, responses={200: UserSerializer})
    @action(detail=False, methods=['post'])
    def submit(self, request):
        services.submit_profile(request.user)
        return Response(UserSerializer(request.user, context={'request': request}).data)

    @extend_schema(request=None, responses={200: UserSerializer})
    @action(detail=False, methods=['post'], url_path='submit-driver')
    def submit_driver(self, request):
        services.submit_driver_profile(request.user)
        return Response(UserSerializer(request.user, context={'request': request}).data)

    @extend_schema(responses={200: MessageResponse})
    @action(detail=False, methods=['post'], url_path='change-password')
    def change_password(self, request):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        services.set_new_password(request.user, serializer.validated_data['new_password'])
        # This phone stays signed in with new tokens.
        return Response({'detail': 'Password changed.', **tokens_for(request.user)})
