from django.conf import settings
from django.db import models


class Question(models.Model):
    """What people really ask: shows the team what to add to data/questions.txt."""

    IGNORE = 'ignore'

    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE,
                             related_name='assistant_questions')
    text = models.CharField(max_length=300)
    topic = models.CharField(max_length=20, blank=True)  # empty: not understood
    confidence = models.FloatField(default=0)
    helped = models.BooleanField(null=True, blank=True)
    # Chosen by an admin: the right topic, or IGNORE. Used for the next training.
    right_topic = models.CharField(max_length=20, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('-id',)

    def __str__(self):
        return self.text


class Ticket(models.Model):
    """A conversation with our team, for what the assistant cannot answer."""

    class Status(models.TextChoices):
        OPEN = 'OPEN', 'Needs a reply'
        ANSWERED = 'ANSWERED', 'Answered'
        CLOSED = 'CLOSED', 'Closed'

    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE,
                             related_name='tickets')
    status = models.CharField(max_length=8, choices=Status.choices, default=Status.OPEN)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ('-updated_at',)
        constraints = [
            models.UniqueConstraint(fields=('user',), name='one_running_ticket_per_user',
                                    condition=~models.Q(status='CLOSED')),
        ]

    def __str__(self):
        return f'Ticket #{self.pk}'


class TicketMessage(models.Model):
    ticket = models.ForeignKey(Ticket, on_delete=models.CASCADE, related_name='messages')
    # Which admin wrote it, when it is from our team.
    admin = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.SET_NULL, null=True,
                              blank=True, related_name='+')
    from_team = models.BooleanField(default=False)
    text = models.TextField(max_length=2000)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('id',)

    def __str__(self):
        return self.text[:60]
