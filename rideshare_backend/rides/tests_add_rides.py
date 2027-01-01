import tempfile
from datetime import timedelta
from io import StringIO
from pathlib import Path
from unittest.mock import patch

from django.core import mail
from django.core.management import CommandError, call_command
from django.test import TestCase, override_settings
from django.utils import timezone

from accounts.models import User
from bookings.models import Booking
from common.geo import haversine_km
from common.test_people import DOMAIN
from common.testing import client_for, make_user, make_vehicle
from notifications.mail import send_now
from notifications.models import Notification

from .management.commands.add_test_rides import CITIES, ROADS, TOWNS
from .models import Route, RouteStop, Trip
from .services import close_missed_trips


@override_settings(MEDIA_ROOT=tempfile.mkdtemp())
class AddTestRidesTests(TestCase):
    def setUp(self):
        # Tests use the saved roads and never the internet.
        ask = patch('rides.test_roads.Roads._ask', side_effect=OSError('no internet in tests'))
        pause = patch('rides.test_roads.time.sleep')
        for each in (ask, pause):
            each.start()
            self.addCleanup(each.stop)
        self.real = make_user('real@x.pk')
        make_vehicle(self.real)
        day = timezone.localtime() + timedelta(days=2)
        self.day, self.date = day.date(), f'{day:%d-%m-%Y}'

    def add(self, rides=60, drivers=40, **more):
        out = StringIO()
        call_command('add_test_rides', **{
            'start': f'{self.date} 07:00', 'end': f'{self.date} 20:00', 'rides': str(rides),
            'drivers': str(drivers), 'yes': True, 'stdout': out, **more})
        return out.getvalue()

    def people(self):
        return User.objects.filter(email__endswith=DOMAIN)

    def test_rides_are_inside_the_chosen_time(self):
        self.add()
        self.assertEqual(Trip.objects.count(), 60)
        for trip in Trip.objects.select_related('vehicle'):
            at = timezone.localtime(trip.departure_time)
            self.assertEqual(at.date(), self.day)
            self.assertTrue(7 <= at.hour <= 20)
            booked = trip.bookings.count()
            self.assertEqual(trip.available_seats, trip.total_seats - booked)
            self.assertLessEqual(trip.total_seats, trip.vehicle.passenger_seats)
        self.assertTrue(all(p.can_book and p.can_offer_rides and not p.missing_profile_fields()
                            for p in self.people()))
        self.assertFalse(Booking.objects.filter(passenger=self.real).exists())
        self.assertFalse(Notification.objects.exists())

    def test_again_uses_the_same_people_and_nobody_is_in_two_cars(self):
        self.add()
        self.add(drivers=40)
        self.assertEqual(self.people().count(), 40)
        self.assertEqual(Trip.objects.count(), 120)
        times = {}
        for trip in Trip.objects.select_related('route').prefetch_related('bookings'):
            end = trip.departure_time + timedelta(minutes=trip.route.estimated_duration_minutes)
            for who in [trip.driver_id, *(b.passenger_id for b in trip.bookings.all())]:
                times.setdefault(who, []).append((trip.departure_time, end))
        for busy in times.values():
            busy.sort()
            for one, two in zip(busy, busy[1:]):
                self.assertLessEqual(one[1], two[0])

    def test_asks_and_asks_again_after_a_wrong_answer(self):
        answers = ['tomorrow', f'{self.date} 08:00', self.date, '5', '12', '4', '1', 'Paris',
                   'vehari', 'y']
        with patch('builtins.input', side_effect=answers):
            out = StringIO()
            call_command('add_test_rides', stdout=out)
        self.assertIn('Write it like', out.getvalue())
        self.assertIn('Choose from', out.getvalue())
        self.assertEqual(Trip.objects.count(), 5)
        names = set(RouteStop.objects.values_list('name', flat=True))
        self.assertLessEqual(names, set(CITIES['Vehari'][1]))

    def test_between_cities_with_stops_on_the_way(self):
        self.add(kind='2')
        longest = 0
        for route in Route.objects.prefetch_related('stops'):
            km = [s.distance_from_start_km for s in route.stops.all()]
            self.assertEqual(km, sorted(km))
            longest = max(longest, len(km))
        self.assertGreater(longest, 3)
        self.assertTrue(RouteStop.objects.filter(name__in=TOWNS).exists())
        for booking in Booking.objects.select_related('trip'):
            self.assertGreater(booking.dropoff_km, booking.pickup_km)
            self.assertLessEqual(booking.total_fare, booking.trip.fare_per_seat)

    def test_lines_follow_saved_roads_and_are_straight_without(self):
        self.add(cities='Vehari', kind='1')
        bends = [len(r.geometry) for r in Route.objects.all()]
        self.assertGreater(max(bends), 5)
        for trip in Trip.objects.select_related('route').prefetch_related('route__stops'):
            if trip.route.geometry:
                line = trip.route.geometry
                for stop, end in zip((trip.route.stops.first(), trip.route.stops.last()),
                                     (line[0], line[-1])):
                    self.assertLess(haversine_km(stop.latitude, stop.longitude, *end), .5)
        with patch('rides.test_roads.FILE', Path('/nowhere/roads.gz')):
            Trip.objects.all().delete()
            Route.objects.all().delete()
            self.assertIn('straight', self.add(cities='Vehari', kind='1'))
        self.assertEqual({len(r.geometry) for r in Route.objects.all()}, {0})

    def test_every_road_uses_known_places(self):
        for road in ROADS:
            self.assertLessEqual(set(road), set(CITIES) | set(TOWNS))
        self.assertTrue(all(any(city in road for road in ROADS) for city in CITIES))

    def test_refuses_the_past(self):
        with self.assertRaisesMessage(CommandError, 'in the future'):
            self.add(start='01-01-2020', end='02-01-2020')
        self.assertFalse(self.people().exists())

    def test_the_app_shows_them(self):
        self.add()
        res = client_for(self.real).get('/api/v1/rides/browse/')
        self.assertEqual(res.status_code, 200)
        self.assertGreater(res.data['count'], 20)

    def test_search_by_place_names(self):
        self.add()
        trip = Trip.objects.filter(gender_preference='ANY').first()
        a, *_, b = trip.route.stops.all()
        res = client_for(self.real).get('/api/v1/rides/browse/', {'from_q': a.name.upper(),
                                                                  'to_q': b.name})
        self.assertIn(trip.id, [r['id'] for r in res.data['results']])
        res = client_for(self.real).get('/api/v1/rides/browse/', {'from_q': 'Nowhere'})
        self.assertEqual(res.data['count'], 0)

    def test_over_rides_are_finished_quietly_but_not_with_a_real_passenger(self):
        self.add()
        with_real, *_ = Trip.objects.filter(available_seats__gt=0)
        Booking.objects.create(trip=with_real, passenger=self.real, number_of_seats=1,
                               fare_per_seat=50, total_fare=50, status='ACCEPTED')
        Trip.objects.update(departure_time=timezone.now() - timedelta(hours=5))
        with self.captureOnCommitCallbacks(execute=True):
            close_missed_trips()
        with_real.refresh_from_db()
        self.assertEqual(with_real.status, 'CANCELLED')
        self.assertEqual(Trip.objects.filter(status='COMPLETED').count(), 59)
        self.assertFalse(Booking.objects.filter(
            trip__status='COMPLETED').exclude(status='COMPLETED').exists())
        self.assertEqual({r for m in mail.outbox for r in m.to}, {'real@x.pk'})

    def test_no_email_to_test_people(self):
        send_now('Hi', 'x', [f'person1@{DOMAIN}'])
        self.assertEqual(len(mail.outbox), 0)
        send_now('Hi', 'x', [f'person1@{DOMAIN}', 'real@x.pk'])
        self.assertEqual(mail.outbox[0].to, ['real@x.pk'])

    def test_clear_leaves_real_people(self):
        self.add()
        call_command('add_test_rides', clear=True, yes=True, stdout=StringIO())
        self.assertEqual(list(User.objects.all()), [self.real])
        self.assertFalse(Trip.objects.exists() or Route.objects.exists())
        self.assertEqual(self.real.vehicles.count(), 1)
