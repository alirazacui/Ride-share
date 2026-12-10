from django.core.management.base import BaseCommand

from bookings.services import expire_stale_bookings


class Command(BaseCommand):
    help = 'Expire booking requests the driver did not answer in time (run from cron).'

    def handle(self, *args, **options):
        count = expire_stale_bookings()
        self.stdout.write(self.style.SUCCESS(f'Expired {count} booking request(s).'))
