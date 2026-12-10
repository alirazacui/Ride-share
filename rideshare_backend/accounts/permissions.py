"""
Account-level permissions, reused by the other apps.

Every denial returns {"detail": "...", "code": "..."} so the Flutter app can
show the right screen (e.g. "Complete your profile").
"""
from rest_framework.permissions import BasePermission


class IsProfileVerified(BasePermission):
    """Browse is open to every logged-in user; booking needs a verified profile."""

    message = {
        'detail': 'Complete your profile and wait for admin verification to use this feature.',
        'code': 'profile_not_verified',
    }

    def has_permission(self, request, view):
        user = request.user
        return bool(user and user.is_authenticated and user.is_profile_verified)


class HasDriverDetails(BasePermission):
    """Driver details submitted (pending or verified) — enough to register vehicles."""

    message = {
        'detail': 'Add and submit your driving license details first.',
        'code': 'driver_details_required',
    }

    def has_permission(self, request, view):
        user = request.user
        return bool(
            user and user.is_authenticated
            and user.driver_status in (user.DriverStatus.PENDING, user.DriverStatus.VERIFIED)
        )


class IsVerifiedDriver(BasePermission):
    """Profile and driver details both verified by admin — required to offer rides."""

    message = {
        'detail': 'Your profile and driver details must be verified before you can offer rides.',
        'code': 'driver_not_verified',
    }

    def has_permission(self, request, view):
        user = request.user
        return bool(user and user.is_authenticated and user.is_verified_driver)
