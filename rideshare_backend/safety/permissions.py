from rest_framework.permissions import BasePermission


class IsIncidentOwner(BasePermission):
    message = {'detail': 'This is not your SOS.', 'code': 'not_owner'}

    def has_object_permission(self, request, view, obj):
        return obj.user_id == request.user.id
