"""
One way to send email for all apps. With a Celery worker running, the user does
not wait for the mail server and a failed email is tried again. Without one the
email is sent right away, so nothing stays in a queue that nobody reads.
"""
import logging
from email.message import MIMEPart
from pathlib import Path

from django.conf import settings
from django.core.cache import cache
from django.core.mail import EmailMultiAlternatives
from kombu.exceptions import OperationalError

logger = logging.getLogger(__name__)

LOGO = Path(__file__).parent / 'assets' / 'email_logo.png'


def worker_alive():
    return bool(settings.REDIS_URL and cache.get('worker-alive'))


def in_background(task, *args):
    """Run a task on the worker, or right here when there is none."""
    if worker_alive():
        try:
            task.apply_async(args)
            return
        except OperationalError:
            logger.exception('Queue is not reachable, running directly')
    task(*args)


def send_now(subject, message, recipients, html=''):
    # Test people (common.test_people): the mail server would only bounce these.
    recipients = [r for r in recipients if not r.lower().endswith('.invalid')]
    if not recipients:
        return 0
    email = EmailMultiAlternatives(subject, message, settings.DEFAULT_FROM_EMAIL,
                                   recipients)
    if html:
        email.attach_alternative(html, 'text/html')
        if 'cid:logo' in html:  # travels with the email, so it needs no public server
            logo = MIMEPart()
            logo.set_content(LOGO.read_bytes(), maintype='image', subtype='png',
                             disposition='inline', filename='logo.png', cid='<logo>')
            email.attach(logo)
    return email.send()


def deliver(subject, message, recipients, expires=None, html=''):
    """
    Queue the email or, without a worker, send it now (then mail errors are raised).
    `expires`: seconds after which it is no longer worth sending.
    """
    if worker_alive():
        from .tasks import send_email
        try:
            send_email.apply_async((subject, message, list(recipients), html), expires=expires)
            return
        except OperationalError:
            logger.exception('Email queue is not reachable, sending directly')
    send_now(subject, message, recipients, html)
