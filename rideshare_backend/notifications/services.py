from .models import Notification


def notify(user, title, message, notification_type=Notification.Type.SYSTEM, data=None):
    """Create an in-app notification for a user (single entry point for all apps)."""
    return Notification.objects.create(
        user=user,
        title=title,
        message=message,
        notification_type=notification_type,
        data=data or {},
    )
