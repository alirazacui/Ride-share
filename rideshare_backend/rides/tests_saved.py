from datetime import datetime, time, timedelta
from unittest.mock import patch

from django.core import mail
from django.test import TestCase
from django.utils import timezone

from bookings.models import Block, Booking, Payment
from common.testing import STOPS, client_for, make_user, make_vehicle
from notifications.models import Notification
from safety.models import EmergencyContact

from . import recommendations, saved, tracking
from .models import LiveLocation, SafePlace, SavedRoute, Trip

HOME_UNI = {'name': 'Uni', 'from_name': 'Thokar', 'from_latitude': '31.4700',
            'from_longitude': '74.2410', 'to_name': 'Liberty', 'to_latitude': '31.5102',
            'to_longitude': '74.3435', 'leave_at': '08:00', 'days': []}


class SavedTestCase(TestCase):
    def setUp(self):
        self.driver = make_user('driver@x.pk', driver=True)
        self.car = make_vehicle(self.driver)
        self.sara = make_user('sara@x.pk', gender='FEMALE')
        self.day = timezone.localdate() + timedelta(days=2)

    def at(self, hour, minute=0, day=None):
        return timezone.make_aware(datetime.combine(day or self.day, time(hour, minute)))

    def save(self, user=None, **change):
        r = client_for(user or self.sara).post(
            '/api/v1/saved-routes/', {**HOME_UNI, **change}, format='json')
        self.assertEqual(r.status_code, 201, r.data)
        return r.data

    def offer(self, when=None, stops=STOPS, **change):
        with self.captureOnCommitCallbacks(execute=True):
            r = client_for(self.driver).post('/api/v1/rides/mine/', {
                'vehicle': self.car.id, 'departure_time': (when or self.at(8, 20)).isoformat(),
                'total_seats': 3, 'stops': stops, **change}, format='json')
        self.assertEqual(r.status_code, 201, r.data)
        return r.data['id']

    def told(self, user=None):
        return Notification.objects.filter(user=user or self.sara, title__startswith='A ride for')


class SavedRouteTests(SavedTestCase):
    def test_a_new_ride_on_the_way_is_announced(self):
        self.save()
        trip = self.offer()
        note = self.told().get()
        self.assertEqual(note.data, {'trip_id': trip, 'role': 'passenger'})
        self.assertIn('"Uni"', note.title)

    def test_not_for_the_way_back_another_time_or_another_place(self):
        self.save()
        self.offer(stops=STOPS[::-1])
        self.offer(when=self.at(12))
        self.offer(stops=STOPS[1:3])
        self.assertFalse(self.told().exists())

    def test_only_on_the_chosen_days_and_midnight_is_close_to_eleven(self):
        self.save(days=[(self.day.weekday() + 1) % 7])
        self.offer()
        self.assertFalse(self.told().exists())
        self.save(leave_at='23:50')
        self.offer(when=self.at(0, 10))
        self.assertEqual(self.told().count(), 1)

    def test_switched_off_blocked_men_only_and_own_rides_are_silent(self):
        first = self.save()
        client_for(self.sara).patch(f'/api/v1/saved-routes/{first["id"]}/', {'alerts': False})
        self.offer()
        client_for(self.sara).patch(f'/api/v1/saved-routes/{first["id"]}/', {'alerts': True})
        self.offer(gender_preference='MALE_ONLY')
        Block.objects.create(blocker=self.sara, blocked=self.driver)
        self.offer()
        self.save(user=self.driver)
        self.offer()
        self.assertFalse(Notification.objects.filter(title__startswith='A ride for').exists())

    def test_a_repeated_ride_and_two_routes_tell_once(self):
        self.save()
        self.save(name='Second', leave_at=None)
        self.offer(repeat_dates=[str(self.day + timedelta(days=n)) for n in (1, 2)])
        self.assertEqual(self.told().count(), 1)
        self.assertIn('repeats', self.told().get().message)

    def test_rules(self):
        c = client_for(self.sara)
        same = {**HOME_UNI, 'to_latitude': '31.4701', 'to_longitude': '74.2411'}
        self.assertEqual(c.post('/api/v1/saved-routes/', same, format='json').status_code, 400)
        self.assertEqual(c.post('/api/v1/saved-routes/', {**HOME_UNI, 'days': [7]},
                                format='json').status_code, 400)
        for _ in range(10):
            route = self.save()
        r = c.post('/api/v1/saved-routes/', HOME_UNI, format='json')
        self.assertEqual((r.status_code, r.data['code']), (400, 'too_many'))
        other = client_for(self.driver)
        self.assertEqual(other.get('/api/v1/saved-routes/').data['results'], [])
        self.assertEqual(other.delete(f'/api/v1/saved-routes/{route["id"]}/').status_code, 404)

    def test_recommendations_learn_from_it(self):
        self.save()
        self.offer(stops=[{**s, 'latitude': str(float(s['latitude']) + .06)} for s in STOPS])
        right = self.offer()
        r = client_for(self.sara).get('/api/v1/rides/browse/recommended/')
        self.assertTrue(r.data['personal'])
        self.assertEqual(r.data['results'][0]['id'], right)
        self.assertIn('On your usual way', r.data['results'][0]['reasons'])

    def test_no_time_and_mixed_days_do_not_break_the_model(self):
        self.save(leave_at=None, days=[4, 5])
        self.offer()
        taste = recommendations.taste_of(self.sara)
        x = recommendations.features(taste, recommendations.trip_facts(Trip.objects.first()))
        self.assertEqual(dict(zip(recommendations.FEATURES, x))['usual_hour'], 0)


class SafePlaceTests(SavedTestCase):
    def ride(self):
        trip = Trip.objects.get(pk=self.offer())
        trip.status = 'IN_PROGRESS'
        trip.save()
        Booking.objects.create(
            trip=trip, passenger=self.sara, number_of_seats=1, fare_per_seat=100, total_fare=100,
            status='IN_PROGRESS', pickup_latitude='31.4697', pickup_longitude='74.2405',
            dropoff_latitude='31.5100', dropoff_longitude='74.3440')
        return trip

    def move(self, trip, lat, lng):
        tracking.save_location(trip, self.sara, {'latitude': lat, 'longitude': lng})

    def test_the_contact_hears_it_once(self):
        EmergencyContact.objects.create(user=self.sara, name='Bilal', relation='Brother',
                                        phone='03001234567', email='bilal@x.pk')
        SafePlace.objects.create(user=self.sara, name='Home', latitude='31.5101',
                                 longitude='74.3441')
        # Where she got in is a safe place too, but leaving is no arrival.
        SafePlace.objects.create(user=self.sara, name='Uni', latitude='31.4697',
                                 longitude='74.2405')
        trip = self.ride()
        self.move(trip, '31.4697', '74.2405')
        self.move(trip, '31.4900', '74.3200')
        self.assertEqual(mail.outbox, [])
        self.move(trip, '31.5100', '74.3440')
        self.move(trip, '31.5101', '74.3441')
        self.assertEqual([m.to for m in mail.outbox], [['bilal@x.pk']])
        self.assertIn('Home', mail.outbox[0].subject)
        self.assertEqual(Notification.objects.filter(title='You arrived at Home').count(), 1)

    def test_without_a_contact_only_the_user_hears_it(self):
        SafePlace.objects.create(user=self.sara, name='Home', latitude='31.5101',
                                 longitude='74.3441')
        trip = self.ride()
        self.move(trip, '31.5100', '74.3440')
        self.assertEqual(mail.outbox, [])
        self.assertIn('Add an emergency contact',
                      Notification.objects.get(title='You arrived at Home').message)


class AnalyticsTests(SavedTestCase):
    def test_numbers_and_route_history(self):
        trips = [self.offer(when=self.at(8, day=self.day + timedelta(days=n))) for n in range(2)]
        trips.append(self.offer(when=self.at(17), stops=STOPS[::-1]))
        self.offer(when=self.at(20))  # still planned: does not count
        Trip.objects.filter(pk__in=trips).update(status='COMPLETED')
        for pk, seats in zip(trips, (2, 1, 0)):
            if seats:
                b = Booking.objects.create(
                    trip_id=pk, passenger=self.sara, number_of_seats=seats, fare_per_seat=100,
                    total_fare=100 * seats, status='COMPLETED', payment_status='COMPLETED')
                Payment.objects.create(booking=b, amount=100 * seats, method='CASH',
                                       waiting_since=timezone.now(), settled_at=timezone.now())
        data = client_for(self.driver).get('/api/v1/rides/mine/analytics/').data
        self.assertEqual((data['rides'], data['passengers'], data['earned'], data['per_ride']),
                         (3, 3, 300, 100))
        self.assertEqual(data['seats_filled_percent'], 33)
        self.assertEqual(sum(data['weekdays']), 3)
        top = data['routes'][0]
        self.assertEqual((top['from'], top['to'], top['rides'], top['earned']),
                         ('Thokar Niaz Baig', 'Liberty Market', 2, 300))
        self.assertEqual(len(data['routes']), 2)
        self.assertEqual(client_for(self.sara).get('/api/v1/rides/mine/analytics/').data['rides'], 0)


class CandidateTests(SavedTestCase):
    def test_usual_places_come_before_sooner_rides_elsewhere(self):
        far = [dict(s, latitude=str(float(s['latitude']) - 1.5)) for s in STOPS]
        for hour in (6, 9):
            self.offer(when=self.at(hour), stops=far)
        near = self.offer(when=self.at(20))
        start = (float(STOPS[0]['latitude']), float(STOPS[0]['longitude']))
        taste = recommendations.Taste(journeys=[{'weight': 1, 'from': start, 'to': None}])
        trips = Trip.objects.order_by('departure_time')
        self.assertEqual(recommendations.candidates(trips, taste)[0].pk, near)
        with patch.object(recommendations, 'MAX_CANDIDATES', 4):
            self.assertIn(near, [t.pk for t in recommendations.candidates(trips, taste)])
