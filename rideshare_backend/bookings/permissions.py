from rest_framework.permissions import BasePermission


class IsBookingPassenger(BasePermission):
    def has_object_permission(self, request, view, obj):
        return obj.passenger_id == request.user.id


class IsBookingDriver(BasePermission):
    message = {'detail': 'Only the driver of this ride can do this.', 'code': 'not_trip_driver'}

    def has_object_permission(self, request, view, obj):
        return obj.trip.driver_id == request.user.id
