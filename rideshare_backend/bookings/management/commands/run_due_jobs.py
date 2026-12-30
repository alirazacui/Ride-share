from django.core.management.base import BaseCommand

from bookings.services import run_due_jobs


class Command(BaseCommand):
    help = 'Expires unanswered requests and sends ride reminders. Run every minute (e.g. cron).'

    def handle(self, *args, **options):
        run_due_jobs()
