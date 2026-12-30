from datetime import timedelta

from django.test import Client
from django.utils import timezone
from rest_framework.test import APITestCase

from common.testing import STOPS, client_for, future, make_user, make_vehicle
from notifications.models import Notification

from . import services
from .models import LiveLocation, Trip


def ride_payload(vehicle, **extra):
    return {'vehicle': vehicle.id, 'departure_time': future(), 'total_seats': 3,
            'gender_preference': 'ANY', 'stops': STOPS, **extra}


class CreateRideTests(APITestCase):
    def setUp(self):
        self.driver = make_user('driver@example.com', driver=True)
        self.vehicle = make_vehicle(self.driver)
        self.client = client_for(self.driver)

    def test_fare_estimate(self):
        res = self.client.post('/api/v1/rides/mine/fare-estimate/',
                               {'vehicle': self.vehicle.id, 'stops': STOPS}, format='json')
        self.assertEqual(res.status_code, 200, res.data)
        self.assertGreater(res.data['total_distance_km'], 10)
        self.assertEqual(res.data['max_passenger_seats'], 4)
        self.assertEqual(res.data['suggested_fare_per_seat'] % 5, 0)

    def test_create_ride(self):
        res = self.client.post('/api/v1/rides/mine/', ride_payload(self.vehicle), format='json')
        self.assertEqual(res.status_code, 201, res.data)
        self.assertEqual(len(res.data['route']['stops']), 4)
        self.assertEqual(res.data['available_seats'], 3)
        self.assertEqual(res.data['fare_per_seat'], res.data['suggested_fare_per_seat'])

        # Driver override of fare
        res = self.client.post('/api/v1/rides/mine/',
                               ride_payload(self.vehicle, fare_per_seat=150), format='json')
        self.assertEqual(res.data['fare_per_seat'], 150)

        # Absurd fares are refused
        res = self.client.post('/api/v1/rides/mine/',
                               ride_payload(self.vehicle, fare_per_seat=99999), format='json')
        self.assertIn('fare_per_seat', res.data)

    def test_ride_rules(self):
        cases = [
            ({'stops': STOPS[:1]}, 'stops'),
            ({'departure_time': '2020-01-01T10:00:00Z'}, 'departure_time'),
            ({'departure_time': future(hours=0.1)}, 'departure_time'),   # < 15 min ahead
            ({'departure_time': future(hours=24 * 40)}, 'departure_time'),  # > 30 days
            ({'gender_preference': 'FEMALE_ONLY'}, 'gender_preference'),  # male driver
            ({'total_seats': 5}, 'total_seats'),   # 5-seat car -> max 4 passengers
        ]
        for override, field in cases:
            res = self.client.post('/api/v1/rides/mine/', ride_payload(self.vehicle, **override),
                                   format='json')
            self.assertEqual(res.status_code, 400, override)
            self.assertIn(field, res.data)

    def test_unverified_vehicle_or_driver(self):
        pending = make_vehicle(make_user('x@example.com', driver=True), verified=False)
        pending.owner = self.driver
        pending.save()
        res = self.client.post('/api/v1/rides/mine/', ride_payload(pending), format='json')
        self.assertIn('vehicle', res.data)

        passenger = make_user('p@example.com')
        res = client_for(passenger).post('/api/v1/rides/mine/', ride_payload(self.vehicle),
                                         format='json')
        self.assertEqual(res.status_code, 403)
        self.assertEqual(res.data['code'], 'driver_not_verified')


class BrowseTests(APITestCase):
    def setUp(self):
        self.driver = make_user('driver@example.com', driver=True)
        vehicle = make_vehicle(self.driver)
        client_for(self.driver).post('/api/v1/rides/mine/', ride_payload(vehicle), format='json')
        # Women-only rides can only be offered by a female driver.
        self.female_driver = make_user('fdriver@example.com', gender='FEMALE', driver=True)
        client_for(self.female_driver).post(
            '/api/v1/rides/mine/',
            ride_payload(make_vehicle(self.female_driver), gender_preference='FEMALE_ONLY'),
            format='json')
        self.passenger = make_user('p@example.com', verified=False)  # browsing needs no verification

    def test_browse_all(self):
        res = client_for(self.passenger).get('/api/v1/rides/browse/')
        self.assertEqual(res.status_code, 200)
        self.assertEqual(res.data['count'], 1)   # female-only ride hidden from a male user

        woman = make_user('w@example.com', gender='FEMALE')
        self.assertEqual(client_for(woman).get('/api/v1/rides/browse/').data['count'], 2)

    def test_search_by_location(self):
        client = client_for(self.passenger)
        # Near Model Town -> near Liberty: matches the middle of the route
        res = client.get('/api/v1/rides/browse/', {
            'from_lat': 31.4840, 'from_lng': 74.3225, 'to_lat': 31.5095, 'to_lng': 74.3435})
        self.assertEqual(res.data['count'], 1)
        ride = res.data['results'][0]
        self.assertEqual(ride['pickup_stop']['name'], 'Model Town')
        self.assertEqual(ride['dropoff_stop']['name'], 'Liberty Market')
        self.assertLess(ride['fare_for_segment'], ride['fare_per_seat'])

        # Wrong direction (Liberty -> Thokar) does not match
        res = client.get('/api/v1/rides/browse/', {
            'from_lat': 31.5100, 'from_lng': 74.3440, 'to_lat': 31.4697, 'to_lng': 74.2405})
        self.assertEqual(res.data['count'], 0)

        # Text search
        self.assertEqual(client.get('/api/v1/rides/browse/', {'q': 'kalma'}).data['count'], 1)

        # Pickup / drop-off typed as text (the two search boxes on Home)
        res = client.get('/api/v1/rides/browse/', {'from_q': 'model town', 'to_q': 'liberty'})
        self.assertEqual(res.data['count'], 1)
        self.assertEqual(res.data['results'][0]['pickup_stop']['name'], 'Model Town')
        res = client.get('/api/v1/rides/browse/', {'from_q': 'liberty', 'to_q': 'model town'})
        self.assertEqual(res.data['count'], 0)   # wrong direction

        # Filters
        self.assertEqual(client.get('/api/v1/rides/browse/', {'ac': 'true'}).data['count'], 0)
        self.assertEqual(client.get('/api/v1/rides/browse/', {'negotiable': 'true'}).data['count'], 0)

    def test_driver_does_not_see_own_rides(self):
        res = client_for(self.driver).get('/api/v1/rides/browse/')
        self.assertEqual(res.data['count'], 0)
        self.assertEqual(client_for(self.driver).get('/api/v1/rides/mine/').data['count'], 1)
        self.assertEqual(Trip.objects.count(), 2)


class FareFormulaTests(APITestCase):
    """per seat = base + km / mileage * fuel price * (1 + wear%) / seats, rounded to 5."""

    def setUp(self):
        from django.core.cache import cache
        cache.clear()  # start from the default fare settings
        self.addCleanup(cache.clear)
        self.driver = make_user('driver@example.com', driver=True)
        self.car = make_vehicle(self.driver)  # 5-seat petrol car

    def test_formula_and_breakdown(self):
        from rides.services import fare_breakdown
        b = fare_breakdown(10, self.car)
        # 10 km / 13 km/l * 300 = 230.8 ; * 1.2 = 276.9 ; / 5 seats = 55.4 ; + 30 base = 85.4 -> 85
        self.assertEqual(b['trip_fuel_cost'], 231)
        self.assertEqual(b['trip_cost'], 277)
        self.assertEqual(b['base_fare'], 30)
        self.assertEqual(b['distance_cost_per_seat'], 55)
        self.assertEqual(b['per_seat'], 85)

        # Admin changes the fuel price -> fares follow
        from rides.models import FareSettings
        fs = FareSettings.load()
        fs.fuel_price_per_litre = 600
        fs.save()
        self.assertEqual(fare_breakdown(10, self.car)['per_seat'], 140)

    def test_short_trips_do_not_all_cost_the_same(self):
        """Regression: every trip under ~10 km used to be lifted to the Rs. 50 minimum."""
        from rides.services import suggested_fare
        fares = [suggested_fare(km, self.car) for km in (2, 4, 6, 8, 10)]
        self.assertEqual(fares, [40, 50, 65, 75, 85])

    def test_estimate_shows_partial_fares(self):
        res = client_for(self.driver).post(
            '/api/v1/rides/mine/fare-estimate/',
            {'vehicle': self.car.id, 'stops': STOPS}, format='json')
        self.assertEqual(res.status_code, 200, res.data)
        fares = res.data['fares_from_start']
        self.assertEqual([f['to'] for f in fares], [s['name'] for s in STOPS[1:]])
        # Further stops never cost less; the last stop costs the full fare.
        values = [f['fare'] for f in fares]
        self.assertEqual(values, sorted(values))
        self.assertEqual(values[-1], res.data['suggested_fare_per_seat'])
        self.assertIn('fuel_price_per_litre', res.data['breakdown'])

    def test_partial_fare_is_proportional(self):
        from rides.services import proportional_fare
        self.assertEqual(proportional_fare(200, 6, 10), 120)   # A->B
        self.assertEqual(proportional_fare(200, 4, 10), 80)    # B->C
        self.assertEqual(proportional_fare(200, 10, 10), 200)  # A->C
        self.assertEqual(proportional_fare(200, 0.5, 10), 30)  # never below minimum


class RoundingTests(APITestCase):
    def test_halves_round_up_like_the_app(self):
        # 50% of Rs. 225 is 112.5, which is 22.5 steps of Rs. 5.
        self.assertEqual(services.proportional_fare(225, 5, 10), 115)


class VehicleTypeSeatTests(APITestCase):
    def test_seat_limits(self):
        from common.testing import image
        driver = make_user('d@example.com', driver=True)
        client = client_for(driver)

        def add(vehicle_type, seats, plate):
            return client.post('/api/v1/vehicles/', {
                'company': 'Toyota', 'model_name': 'Hiace', 'plate_number': plate,
                'vehicle_type': vehicle_type, 'color': 'White', 'seats': seats,
                'fuel_type': 'DIESEL', 'front_image': image(), 'registration_image': image(),
            }, format='multipart')

        self.assertEqual(add('VAN', 15, 'V-1').status_code, 201)
        self.assertIn('seats', add('VAN', 30, 'V-2').data)
        self.assertEqual(add('FW', 7, 'C-1').status_code, 201)   # 7-seater car
        self.assertIn('seats', add('FW', 8, 'C-2').data)
        self.assertEqual(add('BUS', 40, 'B-1').status_code, 201)


class LiveTrackingTests(APITestCase):
    def setUp(self):
        self.driver = make_user('driver@example.com', driver=True)
        self.driver_client = client_for(self.driver)
        res = self.driver_client.post('/api/v1/rides/mine/', {
            'vehicle': make_vehicle(self.driver).id, 'departure_time': future(),
            'total_seats': 3, 'stops': STOPS}, format='json')
        self.trip = Trip.objects.get(pk=res.data['id'])
        self.stops = list(self.trip.route.stops.all())
        self.sara, self.omer = make_user('sara@example.com'), make_user('omer@example.com')
        self.a = self.book(self.sara, 1, 2)  # Model Town -> Kalma Chowk
        self.b = self.book(self.omer, 1, 3)  # Model Town -> Liberty
        self.leave_in(20)
        self.url = f'/api/v1/rides/live/{self.trip.id}/'

    def leave_in(self, minutes):
        Trip.objects.filter(pk=self.trip.pk).update(
            departure_time=timezone.now() + timedelta(minutes=minutes))

    def book(self, user, start, end, accept=True):
        pk = client_for(user).post('/api/v1/bookings/', {
            'trip': self.trip.id, 'from_stop': self.stops[start].id,
            'to_stop': self.stops[end].id, 'male_seats': 1}).data['id']
        if accept:
            self.driver_client.post(f'/api/v1/bookings/requests/{pk}/accept/')
        return pk

    def send(self, client, stop, **extra):
        return client.post(self.url + 'location/', {
            'latitude': stop.latitude, 'longitude': stop.longitude, **extra})

    def board(self, user, pk):
        code = client_for(user).post(f'/api/v1/bookings/{pk}/pickup-code/').data['code']
        self.driver_client.post(f'/api/v1/bookings/requests/{pk}/verify-pickup/', {'code': code})

    def arrived(self, user):
        return Notification.objects.filter(user=user, title='Your driver is here').count()

    def test_everyone_sees_only_who_they_should(self):
        sara = client_for(self.sara)
        self.send(client_for(self.omer), self.stops[1])
        self.send(sara, self.stops[1], accuracy_m=8)
        seen = self.send(self.driver_client, self.stops[0], heading=90, speed_kmh=30).data
        self.assertEqual([p['name'] for p in seen['passengers']], ['omer', 'sara'])
        self.assertTrue(all(p['location'] for p in seen['passengers']))

        mine = sara.get(self.url).data
        self.assertEqual([p['name'] for p in mine['passengers']], ['sara'])
        self.assertEqual(mine['driver']['location']['heading'], 90)
        self.assertEqual(mine['target']['kind'], 'pickup')
        self.assertAlmostEqual(mine['distance_km'], float(self.stops[1].distance_from_start_km), 1)
        self.assertGreater(mine['eta_minutes'], 5)
        self.assertEqual(len(mine['route']['stops']), 4)
        self.assertNotIn('omer', str(mine))

    def test_strangers_and_unconfirmed_passengers_are_kept_out(self):
        new = make_user('new@example.com')
        self.assertEqual(client_for(new).get(self.url).status_code, 404)
        self.book(new, 0, 1, accept=False)
        self.assertEqual(client_for(new).get(self.url).status_code, 404)
        self.assertEqual(self.send(client_for(new), self.stops[0]).status_code, 404)
        self.assertFalse(LiveLocation.objects.exists())

    def test_closed_long_before_departure_and_after_the_ride(self):
        self.leave_in(90)
        self.assertEqual(self.send(self.driver_client, self.stops[0]).status_code, 404)
        self.leave_in(20)
        self.send(self.driver_client, self.stops[0])
        self.send(client_for(self.sara), self.stops[1])
        self.board(self.sara, self.a)
        self.driver_client.post(f'/api/v1/rides/mine/{self.trip.id}/complete/')
        self.assertFalse(LiveLocation.objects.exists())  # nobody is tracked any more
        self.assertEqual(self.send(self.driver_client, self.stops[0]).status_code, 404)

    def test_cancelled_booking_loses_access(self):
        sara = client_for(self.sara)
        self.send(sara, self.stops[1])
        sara.post(f'/api/v1/bookings/{self.a}/cancel/', {'reason': ''})
        self.assertEqual(sara.get(self.url).status_code, 404)
        self.assertNotIn('sara', str(self.driver_client.get(self.url).data))

    def test_driver_target_moves_from_pickups_to_dropoffs_to_the_end(self):
        kinds = lambda i: (lambda t: (t['kind'], t['name']))(
            self.send(self.driver_client, self.stops[i]).data['target'])
        self.assertEqual(kinds(0), ('pickup', 'Model Town'))
        self.board(self.sara, self.a)
        self.assertEqual(kinds(1), ('pickup', 'Model Town'))  # Omer still waits here
        self.board(self.omer, self.b)
        self.assertEqual(kinds(1), ('dropoff', 'Kalma Chowk'))
        past = self.driver_client.post(self.url + 'location/', {
            'latitude': '31.507000', 'longitude': '74.337500'}).data
        self.assertEqual(past['target']['name'], 'Liberty Market')
        on_board = client_for(self.sara).get(self.url).data
        self.assertEqual(on_board['target']['kind'], 'dropoff')
        self.assertIsNone(on_board['passengers'][0]['location'])

    def test_driver_arrival_is_notified_once(self):
        self.send(self.driver_client, self.stops[0])
        self.assertEqual(self.arrived(self.sara), 0)
        self.send(self.driver_client, self.stops[1])
        self.send(self.driver_client, self.stops[1])
        self.assertEqual((self.arrived(self.sara), self.arrived(self.omer)), (1, 1))

    def test_bad_position_and_stop_sharing(self):
        bad = self.driver_client.post(self.url + 'location/', {'latitude': 95, 'longitude': 74})
        self.assertEqual(bad.status_code, 400)
        self.send(self.driver_client, self.stops[0])
        self.assertEqual(self.driver_client.post(self.url + 'stop-sharing/').status_code, 204)
        self.assertIsNone(client_for(self.sara).get(self.url).data['driver']['location'])

    def test_admin_map_shows_every_live_ride(self):
        admin = make_user('admin@example.com')
        admin.is_staff = True
        admin.save()
        panel = Client()
        panel.force_login(admin)
        url = '/panel/live/data/'
        ride = panel.get(url).json()['rides'][0]
        self.assertFalse(ride['driver']['live'])  # nobody shared a position yet
        self.send(self.driver_client, self.stops[1])
        self.send(client_for(self.sara), self.stops[1])
        client_for(self.sara).post('/api/v1/sos/', {})
        ride = panel.get(url).json()['rides'][0]
        self.assertEqual((ride['sos'], ride['waiting'], ride['on_board']), (True, 2, 0))
        self.assertEqual([p['name'] for p in ride['passengers']], ['sara'])
        self.assertTrue(ride['driver']['live'])
        self.assertEqual(len(panel.get(f'{url}{self.trip.id}/').json()['stops']), 4)
        for page in ('live/', f'live/?ride={self.trip.id}', 'rides/', '', f'rides/{self.trip.id}/'):
            self.assertEqual(panel.get('/panel/' + page).status_code, 200)
        panel.force_login(self.sara)
        self.assertEqual(panel.get(url).status_code, 302)
        self.leave_in(90)
        panel.force_login(admin)
        self.assertEqual(panel.get(url).json()['rides'], [])
