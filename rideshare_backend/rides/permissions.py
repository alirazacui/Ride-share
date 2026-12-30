from rest_framework.permissions import BasePermission


class IsTravelling(BasePermission):
    """The driver, or a passenger with a confirmed seat (see rides.tracking)."""

    message = {'detail': 'Only people on this ride can see it live.', 'code': 'not_on_ride'}

    def has_object_permission(self, request, view, obj):
        from .tracking import TRAVELLING
        return (obj.driver_id == request.user.id
                or obj.bookings.filter(passenger=request.user, status__in=TRAVELLING).exists())


class IsTripDriver(BasePermission):
    message = {'detail': 'Only the driver of this ride can do this.', 'code': 'not_trip_driver'}

    def has_object_permission(self, request, view, obj):
        return obj.driver_id == request.user.id
