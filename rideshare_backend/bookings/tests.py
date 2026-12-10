from datetime import timedelta

from django.utils import timezone
from rest_framework.test import APITestCase

from common.testing import STOPS, client_for, future, make_user, make_vehicle
from notifications.models import Notification
from rides.models import Trip

from .models import Booking
from .services import expire_stale_bookings


class BookingFlowTests(APITestCase):
    def setUp(self):
        self.driver = make_user('driver@example.com', driver=True)
        vehicle = make_vehicle(self.driver)
        self.driver_client = client_for(self.driver)
        res = self.driver_client.post('/api/v1/rides/mine/', {
            'vehicle': vehicle.id, 'departure_time': future(), 'total_seats': 3,
            'stops': STOPS}, format='json')
        self.trip = Trip.objects.get(pk=res.data['id'])
        self.stops = list(self.trip.route.stops.all())
        self.passenger = make_user('p@example.com')
        self.client = client_for(self.passenger)

    def book(self, client=None, male=1, female=0, from_index=1, to_index=3):
        return (client or self.client).post('/api/v1/bookings/', {
            'trip': self.trip.id, 'from_stop': self.stops[from_index].id,
            'to_stop': self.stops[to_index].id, 'male_seats': male, 'female_seats': female})

    def test_unverified_profile_cannot_book(self):
        user = make_user('new@example.com', verified=False)
        res = self.book(client_for(user))
        self.assertEqual(res.status_code, 403)
        self.assertEqual(res.data['code'], 'profile_not_verified')

    def test_full_flow(self):
        res = self.book(male=2)
        self.assertEqual(res.status_code, 201, res.data)
        booking_id = res.data['id']
        self.assertEqual(res.data['status'], 'REQUESTED')
        self.assertNotIn('phone', res.data['driver'])           # contact hidden until accepted
        self.trip.refresh_from_db()
        self.assertEqual(self.trip.available_seats, 1)           # seats locked at request
        self.assertTrue(Notification.objects.filter(user=self.driver).exists())

        # Duplicate booking blocked
        self.assertEqual(self.book().data['code'], 'duplicate_booking')

        # Driver sees and accepts the request
        res = self.driver_client.get('/api/v1/bookings/requests/', {'status': 'REQUESTED'})
        self.assertEqual(res.data['count'], 1)
        res = self.driver_client.post(f'/api/v1/bookings/requests/{booking_id}/accept/')
        self.assertEqual(res.data['status'], 'ACCEPTED')
        self.assertIn('phone', res.data['passenger'])

        res = self.client.get(f'/api/v1/bookings/{booking_id}/')
        self.assertIn('phone', res.data['driver'])

        # Ride with bookings cannot be edited
        res = self.driver_client.patch(f'/api/v1/rides/mine/{self.trip.id}/', {'notes': 'x'})
        self.assertEqual(res.data['code'], 'ride_has_bookings')

        # Start and complete the ride -> booking goes to history
        Trip.objects.filter(pk=self.trip.pk).update(departure_time=timezone.now())
        self.driver_client.post(f'/api/v1/rides/mine/{self.trip.id}/start/')
        self.driver_client.post(f'/api/v1/rides/mine/{self.trip.id}/complete/')
        res = self.client.get('/api/v1/bookings/', {'status': 'COMPLETED'})
        self.assertEqual(res.data['count'], 1)

    def test_seat_limit_and_gender(self):
        self.assertEqual(self.book(male=4).data['code'], 'not_enough_seats')
        Trip.objects.filter(pk=self.trip.pk).update(gender_preference='FEMALE_ONLY')
        self.assertEqual(self.book(male=1).data['code'], 'gender_restricted')

    def test_wrong_direction(self):
        self.assertEqual(self.book(from_index=3, to_index=1).data['code'], 'invalid_points')

    def test_reject_and_cancel_release_seats(self):
        booking_id = self.book(male=2).data['id']
        self.driver_client.post(f'/api/v1/bookings/requests/{booking_id}/reject/',
                                {'reason': 'Full'})
        self.trip.refresh_from_db()
        self.assertEqual(self.trip.available_seats, 3)

        booking_id = self.book(male=1).data['id']
        self.client.post(f'/api/v1/bookings/{booking_id}/cancel/', {'reason': 'Plans changed'})
        self.trip.refresh_from_db()
        self.assertEqual(self.trip.available_seats, 3)

    def test_driver_cancels_ride(self):
        booking_id = self.book().data['id']
        res = self.driver_client.post(f'/api/v1/rides/mine/{self.trip.id}/cancel/',
                                      {'reason': 'Car broke down'})
        self.assertEqual(res.data['status'], 'CANCELLED')
        self.assertEqual(Booking.objects.get(pk=booking_id).status, 'CANCELLED')

    def test_unanswered_request_expires(self):
        booking_id = self.book().data['id']
        Booking.objects.filter(pk=booking_id).update(
            updated_at=timezone.now() - timedelta(hours=1))
        self.assertEqual(expire_stale_bookings(), 1)
        self.trip.refresh_from_db()
        self.assertEqual(self.trip.available_seats, 3)

    def test_other_driver_cannot_accept(self):
        booking_id = self.book().data['id']
        other = make_user('other@example.com', driver=True)
        res = client_for(other).post(f'/api/v1/bookings/requests/{booking_id}/accept/')
        self.assertEqual(res.status_code, 404)


class PointsAndNegotiationTests(APITestCase):
    """Pickup/drop-off anywhere on the route + counter-offers."""

    def setUp(self):
        self.driver = make_user('driver@example.com', driver=True)
        vehicle = make_vehicle(self.driver)
        self.driver_client = client_for(self.driver)
        res = self.driver_client.post('/api/v1/rides/mine/', {
            'vehicle': vehicle.id, 'departure_time': future(), 'total_seats': 3,
            'stops': STOPS, 'is_negotiable': True, 'fare_per_seat': 200}, format='json')
        self.trip = Trip.objects.get(pk=res.data['id'])
        self.passenger = make_user('p@example.com')
        self.client = client_for(self.passenger)

    def book_points(self, pickup, dropoff, **extra):
        return self.client.post('/api/v1/bookings/', {
            'trip': self.trip.id,
            'pickup_latitude': pickup[0], 'pickup_longitude': pickup[1], 'pickup_name': 'Near Wapda',
            'dropoff_latitude': dropoff[0], 'dropoff_longitude': dropoff[1],
            'dropoff_name': 'Near Kalma', 'male_seats': 1, **extra}, format='json')

    def test_points_on_route_are_snapped_and_priced(self):
        # Halfway between stop 0 and stop 1, slightly off the line (~100 m).
        pickup = (31.4775, 74.2810)
        dropoff = (31.5040, 74.3310)  # Kalma Chowk
        res = self.book_points(pickup, dropoff)
        self.assertEqual(res.status_code, 201, res.data)
        km_from = float(res.data['pickup']['km_from_start'])
        km_to = float(res.data['dropoff']['km_from_start'])
        self.assertGreater(km_from, 2)
        self.assertLess(km_from, km_to)
        # Fare = share of distance of the 200 full fare.
        total = float(self.trip.route.total_distance_km)
        expected = round(200 * (km_to - km_from) / total / 10) * 10
        self.assertEqual(res.data['fare_per_seat'], max(expected, 50))
        self.assertEqual(res.data['pickup']['name'], 'Near Wapda')

    def test_point_off_route_rejected(self):
        res = self.book_points((31.60, 74.40), (31.5040, 74.3310))
        self.assertEqual(res.data['code'], 'off_route')

    def test_negotiation_round_trip(self):
        res = self.book_points((31.4697, 74.2405), (31.5100, 74.3440),
                               proposed_fare_per_seat=150)
        self.assertEqual(res.status_code, 201, res.data)
        booking_id = res.data['id']
        self.assertEqual(res.data['listed_fare_per_seat'], 200)
        self.assertEqual(res.data['fare_per_seat'], 150)
        self.assertEqual(res.data['waiting_for'], 'DRIVER')

        # Passenger cannot answer their own offer; offers above listed are refused.
        self.assertEqual(self.client.post(f'/api/v1/bookings/{booking_id}/accept-offer/')
                         .data['code'], 'not_your_turn')

        # Driver counters with 180 -> waiting for passenger.
        res = self.driver_client.post(f'/api/v1/bookings/requests/{booking_id}/counter/',
                                      {'fare_per_seat': 180})
        self.assertEqual(res.data['waiting_for'], 'PASSENGER')
        self.assertEqual(self.driver_client.post(
            f'/api/v1/bookings/requests/{booking_id}/accept/').data['code'], 'not_your_turn')
        self.assertTrue(Notification.objects.filter(
            user=self.passenger, data__role='passenger').exists())

        # Passenger counters 160, driver accepts -> confirmed at 160.
        res = self.client.post(f'/api/v1/bookings/{booking_id}/counter/', {'fare_per_seat': 160})
        self.assertEqual(res.data['waiting_for'], 'DRIVER')
        res = self.driver_client.post(f'/api/v1/bookings/requests/{booking_id}/accept/')
        self.assertEqual(res.data['status'], 'ACCEPTED')
        self.assertEqual(res.data['total_fare'], 160)
        self.assertEqual([o['fare_per_seat'] for o in res.data['offers']], [150, 180, 160])

    def test_passenger_accepts_driver_counter(self):
        booking_id = self.book_points((31.4697, 74.2405), (31.5100, 74.3440),
                                      proposed_fare_per_seat=120).data['id']
        self.driver_client.post(f'/api/v1/bookings/requests/{booking_id}/counter/',
                                {'fare_per_seat': 170})
        res = self.client.post(f'/api/v1/bookings/{booking_id}/accept-offer/')
        self.assertEqual(res.data['status'], 'ACCEPTED')
        self.assertEqual(res.data['fare_per_seat'], 170)

    def test_offers_need_negotiable_ride_and_valid_amount(self):
        res = self.book_points((31.4697, 74.2405), (31.5100, 74.3440),
                               proposed_fare_per_seat=999)
        self.assertEqual(res.data['code'], 'invalid_offer')
        Trip.objects.filter(pk=self.trip.pk).update(is_negotiable=False)
        res = self.book_points((31.4697, 74.2405), (31.5100, 74.3440),
                               proposed_fare_per_seat=150)
        self.assertEqual(res.data['code'], 'not_negotiable')

    def test_ride_details_show_fare_rules_and_my_booking(self):
        res = self.client.get(f'/api/v1/rides/browse/{self.trip.id}/')
        self.assertIsNone(res.data['my_booking'])
        self.assertEqual(res.data['fare_rules']['min_fare'], 50)
        self.book_points((31.4697, 74.2405), (31.5100, 74.3440))
        res = self.client.get(f'/api/v1/rides/browse/{self.trip.id}/')
        self.assertEqual(res.data['my_booking']['status'], 'REQUESTED')
