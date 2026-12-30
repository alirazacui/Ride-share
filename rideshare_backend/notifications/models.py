from django.conf import settings
from django.db import models


class Notification(models.Model):
    """In-app notification. Push (FCM) delivery will be added on top of this later."""

    class Type(models.TextChoices):
        ACCOUNT = 'ACCOUNT', 'Account'
        BOOKING = 'BOOKING', 'Booking'
        RIDE = 'RIDE', 'Ride'
        VEHICLE = 'VEHICLE', 'Vehicle'
        SAFETY = 'SAFETY', 'Safety'
        CHAT = 'CHAT', 'Chat'
        DISPUTE = 'DISPUTE', 'Dispute'
        SUPPORT = 'SUPPORT', 'Support'
        SYSTEM = 'SYSTEM', 'System'

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='notifications',
    )
    notification_type = models.CharField(max_length=20, choices=Type.choices, default=Type.SYSTEM)
    title = models.CharField(max_length=150)
    message = models.TextField()
    # Extra info for the app to open the right screen, e.g. {"booking_id": 5}
    data = models.JSONField(default=dict, blank=True)
    is_read = models.BooleanField(default=False)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('-created_at',)
        indexes = [models.Index(fields=('user', 'is_read'))]

    def __str__(self):
        return f'{self.user} - {self.title}'
