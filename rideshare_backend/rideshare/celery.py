"""
Background work: emails, and the timed jobs once a minute.
Start it with `scripts/start.sh` (server and worker together) or
`celery -A rideshare worker -B`.
"""
import os

from celery import Celery
from celery.signals import heartbeat_sent

os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'rideshare.settings')

app = Celery('rideshare')
app.config_from_object('django.conf:settings', namespace='CELERY')
app.autodiscover_tasks()


@heartbeat_sent.connect
def _still_here(**kwargs):
    """Lets the server know that somebody is reading the queue (notifications.mail)."""
    from django.core.cache import cache
    cache.set('worker-alive', 1, 15)
