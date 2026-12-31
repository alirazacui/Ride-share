import random
import time

from django.core.management.base import BaseCommand
from django.db.models import Count
from django.utils import timezone

from accounts.models import User
from rides.models import Trip
from rides.recommendations import recommend


class Command(BaseCommand):
    help = 'Measures how long "Rides for you" takes with the people in this database.'

    def add_arguments(self, parser):
        parser.add_argument('--people', type=int, default=60)

    def handle(self, *args, **options):
        regular = list(User.objects.annotate(n=Count('bookings')).filter(n__gte=3)
                       .order_by('pk').values_list('pk', flat=True)[:5000])
        if not regular:
            self.stderr.write('Nobody has 3 bookings yet.')
            return
        chosen = random.Random(5).sample(regular, min(options['people'], len(regular)))
        times, found = [], 0
        for user in User.objects.filter(pk__in=chosen):
            open_rides = (Trip.objects.filter(status='SCHEDULED', departure_time__gt=timezone.now())
                          .exclude(driver=user)
                          .select_related('route', 'driver', 'vehicle')
                          .prefetch_related('route__stops'))
            begin = time.perf_counter()
            _, picked = recommend(user, open_rides)
            times.append((time.perf_counter() - begin) * 1000)
            found += bool(picked)
        times.sort()
        self.stdout.write(
            f'{User.objects.count()} people, {Trip.objects.count()} rides: "Rides for you" takes '
            f'{times[len(times) // 2]:.0f} ms (half of the people), '
            f'{times[int(len(times) * .95)]:.0f} ms (95 %). '
            f'{found} of {len(times)} people got suggestions.')
