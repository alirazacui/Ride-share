from django.conf import settings
from django.core.validators import RegexValidator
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


class EmailTemplate(models.Model):
    """An email as an admin wrote it. Without a row our own text is used (emails.py)."""

    key = models.CharField(max_length=30, unique=True)
    subject = models.CharField(max_length=150)
    heading = models.CharField(max_length=120)
    body = models.TextField(max_length=60_000)
    enabled = models.BooleanField(default=True)
    updated_by = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.SET_NULL, null=True,
                                   blank=True, related_name='+')
    updated_at = models.DateTimeField(auto_now=True)

    def __str__(self):
        return self.key


class EmailBrand(models.Model):
    """The look all emails share. There is one row."""

    class Design(models.TextChoices):
        FOREST = 'FOREST', 'Forest: green header'
        CLEAN = 'CLEAN', 'Clean: white header'
        NIGHT = 'NIGHT', 'Night: dark header'

    colour = RegexValidator(r'^#[0-9a-fA-F]{6}$', 'Use a colour like #055842.')

    design = models.CharField(max_length=10, choices=Design.choices, default=Design.FOREST)
    primary = models.CharField('Main colour', max_length=7, default='#055842', validators=[colour])
    accent = models.CharField('Second colour', max_length=7, default='#84F4BC',
                              validators=[colour])
    name = models.CharField('App name', max_length=40, default='RideShare')
    tagline = models.CharField(max_length=80, default='Safe, affordable, route matched', blank=True)
    footer = models.TextField(max_length=400, blank=True, default=(
        'RideShare, share the way across Pakistan.\n'
        'You get this email because you use the RideShare app.'))
    updated_at = models.DateTimeField(auto_now=True)

    def __str__(self):
        return 'Email design'

    @classmethod
    def load(cls):
        return cls.objects.filter(pk=1).first() or cls(pk=1)

    def look(self, danger=False):
        """Colours for the email frame."""
        look = {'primary': self.primary, 'accent': self.accent, 'tint': '#edf7f2',
                'page': '#e2f3eb', 'header': self.primary,
                'gradient': f'linear-gradient(135deg,{self.primary},#0f8a6a)',
                'on_header': '#ffffff', 'on_header_soft': '#d9f7ea'}
        if self.design == self.Design.CLEAN:
            look |= {'header': '#ffffff', 'gradient': 'none', 'on_header': self.primary,
                     'on_header_soft': '#5f6b66'}
        elif self.design == self.Design.NIGHT:
            look |= {'header': '#0b1f1a', 'page': '#10231c',
                     'gradient': f'linear-gradient(135deg,#0b1f1a,{self.primary})'}
        if danger:
            look |= {'primary': '#b3261e', 'accent': '#ffb4ab', 'tint': '#fff1ef',
                     'page': '#fdecea', 'header': '#b3261e', 'on_header': '#ffffff',
                     'on_header_soft': '#ffdad6',
                     'gradient': 'linear-gradient(135deg,#8c1d18,#d3382f)'}
        return look
