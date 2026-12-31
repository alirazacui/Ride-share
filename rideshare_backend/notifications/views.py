from drf_spectacular.utils import extend_schema, inline_serializer
from rest_framework import mixins, serializers, viewsets
from rest_framework.decorators import action
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response

from .mail import worker_alive
from .models import Notification
from .permissions import IsNotificationOwner
from .serializers import NotificationSerializer


class NotificationViewSet(mixins.ListModelMixin,
                          mixins.RetrieveModelMixin,
                          viewsets.GenericViewSet):
    """The logged-in user's notifications. Filter with `?is_read=false`."""

    serializer_class = NotificationSerializer
    queryset = Notification.objects.none()  # real queryset comes from get_queryset()
    permission_classes = (IsAuthenticated, IsNotificationOwner)
    filterset_fields = ('is_read', 'notification_type')

    def get_queryset(self):
        return Notification.objects.filter(user=self.request.user)

    @extend_schema(request=None)
    @action(detail=True, methods=['post'], url_path='read')
    def mark_read(self, request, pk=None):
        notification = self.get_object()
        notification.is_read = True
        notification.save(update_fields=['is_read'])
        return Response(self.get_serializer(notification).data)

    @extend_schema(request=None, responses=inline_serializer(
        'MarkAllRead', {'updated': serializers.IntegerField()}))
    @action(detail=False, methods=['post'], url_path='read-all')
    def mark_all_read(self, request):
        updated = self.get_queryset().filter(is_read=False).update(is_read=True)
        return Response({'updated': updated})

    @extend_schema(responses=inline_serializer(
        'UnreadCount', {'unread': serializers.IntegerField(),
                        'newest': serializers.IntegerField()}))
    @action(detail=False, methods=['get'], url_path='unread-count')
    def unread_count(self, request):
        # Without a worker, the apps asking regularly is a good moment for timed work.
        if not worker_alive():
            from bookings.services import run_due_jobs  # local: bookings depends on this app
            run_due_jobs()
        newest = self.get_queryset().order_by('-id').values_list('id', flat=True).first()
        return Response({'unread': self.get_queryset().filter(is_read=False).count(),
                         'newest': newest or 0})
