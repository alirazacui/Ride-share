import smtplib

from celery import shared_task

from .mail import send_now


@shared_task(autoretry_for=(smtplib.SMTPException, OSError), retry_backoff=5, max_retries=4)
def send_email(subject, message, recipients, html=''):
    send_now(subject, message, recipients, html)


@shared_task(expires=50)
def due_jobs():
    from bookings.services import run_due_jobs  # local: bookings depends on this app
    run_due_jobs()
