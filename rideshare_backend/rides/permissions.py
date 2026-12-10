from rest_framework.permissions import BasePermission


class IsTripDriver(BasePermission):
    message = {'detail': 'Only the driver of this ride can do this.', 'code': 'not_trip_driver'}

    def has_object_permission(self, request, view, obj):
        return obj.driver_id == request.user.id
