from datetime import timedelta

from django.test import Client
from django.utils import timezone
from rest_framework.test import APITestCase

from accounts import services as account_services
from accounts.models import User
from common.testing import STOPS, client_for, future, image, make_user, make_vehicle
from notifications.models import Notification
from rides.models import Route, Trip

from .models import (
    Booking, ChatMessage, Payment, PaymentEvent, PickupCode, Review,
)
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

    def test_my_rides_sections(self):
        """My Rides screen: upcoming/past lists and the driver's request count."""
        booking_id = self.book().data['id']
        mine = '/api/v1/rides/mine/'

        ride = self.driver_client.get(mine, {'section': 'upcoming'}).data['results'][0]
        self.assertEqual(ride['pending_requests'], 1)
        self.assertEqual(self.driver_client.get(mine, {'section': 'past'}).data['count'], 0)
        self.assertEqual(
            self.client.get('/api/v1/bookings/', {'section': 'upcoming'}).data['count'], 1)

        self.driver_client.post(f'/api/v1/bookings/requests/{booking_id}/accept/')
        ride = self.driver_client.get(mine, {'section': 'upcoming'}).data['results'][0]
        self.assertEqual(ride['pending_requests'], 0)

        self.driver_client.post(f'{mine}{self.trip.id}/cancel/', {'reason': 'Car trouble'})
        self.assertEqual(self.driver_client.get(mine, {'section': 'upcoming'}).data['count'], 0)
        self.assertEqual(self.driver_client.get(mine, {'section': 'past'}).data['count'], 1)
        for section, count in (('upcoming', 0), ('past', 1)):
            res = self.client.get('/api/v1/bookings/', {'section': section})
            self.assertEqual(res.data['count'], count, section)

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
        res = self.driver_client.post(f'/api/v1/rides/mine/{self.trip.id}/start/')
        self.assertEqual(res.data['code'], 'pickup_code_required')
        code = self.client.post(f'/api/v1/bookings/{booking_id}/pickup-code/').data['code']
        self.driver_client.post(f'/api/v1/bookings/requests/{booking_id}/verify-pickup/',
                                {'code': code})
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
        self.assertEqual(res.data['fare_rules']['min_fare'], 30)
        self.book_points((31.4697, 74.2405), (31.5100, 74.3440))
        res = self.client.get(f'/api/v1/rides/browse/{self.trip.id}/')
        self.assertEqual(res.data['my_booking']['status'], 'REQUESTED')


class BackendCheckTests(APITestCase):
    """Problems found while testing the running server end to end."""

    def setUp(self):
        self.driver = make_user('driver@example.com', driver=True)
        self.vehicle = make_vehicle(self.driver)
        res = client_for(self.driver).post('/api/v1/rides/mine/', {
            'vehicle': self.vehicle.id, 'departure_time': future(), 'total_seats': 1,
            'stops': STOPS}, format='json')
        self.trip = Trip.objects.get(pk=res.data['id'])
        self.passenger = make_user('p@example.com')
        self.client = client_for(self.passenger)
        self.last_stop = self.trip.route.stops.last()

    def book(self):
        return self.client.post('/api/v1/bookings/', {
            'trip': self.trip.id, 'pickup_latitude': '31.483400', 'pickup_longitude': '74.322000',
            'pickup_name': 'Near Model Town', 'to_stop': self.last_stop.id, 'male_seats': 1})

    def test_panel_ride_page_with_a_point_picked_on_the_map(self):
        self.assertEqual(self.book().status_code, 201)
        admin = make_user('admin@example.com')
        admin.is_staff = True
        admin.save()
        web = Client()
        web.force_login(admin)
        res = web.get(f'/panel/rides/{self.trip.id}/')
        self.assertContains(res, 'Near Model Town')

    def test_banning_a_driver_cancels_their_rides(self):
        booking_id = self.book().data['id']
        account_services.ban_user(self.driver, None, 'fraud')
        self.trip.refresh_from_db()
        self.assertEqual(self.trip.status, 'CANCELLED')
        self.assertEqual(Booking.objects.get(pk=booking_id).status, 'CANCELLED')
        self.assertTrue(Notification.objects.filter(
            user=self.passenger, title='Ride cancelled').exists())

    def test_banning_a_passenger_frees_their_seat(self):
        self.book()
        account_services.ban_user(self.passenger, None, 'fraud')
        self.trip.refresh_from_db()
        self.assertEqual(self.trip.available_seats, 1)

    def test_browsing_frees_seats_of_unanswered_requests(self):
        self.book()
        other = client_for(make_user('q@example.com'))
        self.assertEqual(other.get('/api/v1/rides/browse/').data['count'], 0)
        Booking.objects.update(updated_at=timezone.now() - timedelta(minutes=31))
        self.assertEqual(other.get('/api/v1/rides/browse/').data['count'], 1)


class PickupCodeTests(APITestCase):
    def setUp(self):
        self.driver = make_user('driver@example.com', driver=True)
        self.driver_client = client_for(self.driver)
        res = self.driver_client.post('/api/v1/rides/mine/', {
            'vehicle': make_vehicle(self.driver).id, 'departure_time': future(),
            'total_seats': 3, 'stops': STOPS}, format='json')
        self.trip = Trip.objects.get(pk=res.data['id'])
        self.stops = list(self.trip.route.stops.all())
        self.sara, self.omer = make_user('sara@example.com'), make_user('omer@example.com')
        self.a, self.b = self.book(self.sara), self.book(self.omer)
        self.leave_in(20)

    def leave_in(self, minutes):
        Trip.objects.filter(pk=self.trip.pk).update(
            departure_time=timezone.now() + timedelta(minutes=minutes))

    def book(self, user):
        pk = client_for(user).post('/api/v1/bookings/', {
            'trip': self.trip.id, 'from_stop': self.stops[0].id, 'to_stop': self.stops[3].id,
            'male_seats': 1}).data['id']
        self.driver_client.post(f'/api/v1/bookings/requests/{pk}/accept/')
        return pk

    def code(self, user, pk):
        return client_for(user).post(f'/api/v1/bookings/{pk}/pickup-code/')

    def verify(self, pk, code, client=None):
        return (client or self.driver_client).post(
            f'/api/v1/bookings/requests/{pk}/verify-pickup/', {'code': code})

    def status(self, pk):
        return Booking.objects.get(pk=pk).status

    @staticmethod
    def wrong(code):
        return f'{(int(code) + 1) % 1000000:06d}'

    def titles(self, user):
        return list(Notification.objects.filter(user=user).values_list('title', flat=True))

    def test_first_code_starts_the_ride_and_each_passenger_has_their_own(self):
        code_a, code_b = self.code(self.sara, self.a).data, self.code(self.omer, self.b).data
        self.assertRegex(code_a['code'], r'^\d{6}$')
        res = self.verify(self.a, code_a['code'])
        self.assertEqual(res.data['status'], 'IN_PROGRESS')
        self.trip.refresh_from_db()
        self.assertEqual(self.trip.status, 'IN_PROGRESS')
        self.assertEqual(self.status(self.b), 'ACCEPTED')  # still waiting at the next stop
        self.assertIn('Ride started', self.titles(self.sara))
        self.assertIn('Your driver has set off', self.titles(self.omer))
        self.assertIn('sara@example.com'.split('@')[0] + ' is on board', self.titles(self.driver))
        self.assertEqual(self.verify(self.b, code_b['code']).data['status'], 'IN_PROGRESS')
        self.assertEqual(self.verify(self.b, code_b['code']).data['code'], 'already_picked_up')

    def test_another_drivers_try_and_another_passengers_code_fail(self):
        code = self.code(self.sara, self.a).data['code']
        other = client_for(make_user('other@example.com', driver=True))
        self.assertEqual(self.verify(self.a, code, other).status_code, 404)
        self.assertEqual(self.code(self.omer, self.a).status_code, 404)
        self.assertEqual(self.verify(self.b, code).data['code'], 'pickup_code_missing')

    def test_the_driver_never_receives_the_code(self):
        code = self.code(self.sara, self.a).data['code']
        res = self.driver_client.get(f'/api/v1/bookings/requests/{self.a}/')
        self.assertNotIn(code, str(res.data))
        self.assertFalse(Notification.objects.filter(
            user=self.driver, message__contains=code).exists())

    def test_three_wrong_tries_lock_the_code(self):
        code = self.code(self.sara, self.a).data['code']
        codes = [self.verify(self.a, self.wrong(code)).data['code'] for _ in range(3)]
        self.assertEqual(codes, ['pickup_code_invalid'] * 2 + ['pickup_code_locked'])
        self.assertEqual(self.verify(self.a, code).data['code'], 'pickup_code_locked')
        self.assertEqual(self.status(self.a), 'ACCEPTED')
        self.assertIn('Pickup code locked', self.titles(self.sara))
        fresh = self.code(self.sara, self.a).data['code']  # a new code works again
        self.assertEqual(self.verify(self.a, fresh).status_code, 200)

    def test_same_code_until_it_expires(self):
        first = self.code(self.sara, self.a).data
        self.assertEqual(self.code(self.sara, self.a).data, first)
        PickupCode.objects.update(expires_at=timezone.now())
        self.assertEqual(self.verify(self.a, first['code']).data['code'], 'pickup_code_missing')
        self.assertGreater(self.code(self.sara, self.a).data['expires_at'], first['expires_at'])

    def test_too_early(self):
        self.leave_in(60)
        self.assertEqual(self.code(self.sara, self.a).data['code'], 'too_early')

    def test_passenger_who_was_never_picked_up(self):
        self.verify(self.a, self.code(self.sara, self.a).data['code'])
        self.driver_client.post(f'/api/v1/rides/mine/{self.trip.id}/complete/')
        self.assertEqual(self.status(self.a), 'COMPLETED')
        self.assertEqual(self.status(self.b), 'CANCELLED')
        self.assertIn('Ride finished without you', self.titles(self.omer))

    def test_reminder_is_sent_once(self):
        self.leave_in(8)
        for _ in range(2):
            client_for(self.sara).get('/api/v1/notifications/unread-count/')
        for user in (self.driver, self.sara, self.omer):
            self.assertEqual(self.titles(user).count('Your ride leaves soon'), 1)


class RatingTests(APITestCase):
    def setUp(self):
        self.driver = make_user('driver@example.com', driver=True)
        self.sara = make_user('sara@example.com', User.Gender.FEMALE)
        self.omer = make_user('omer@example.com')
        route = Route.objects.create(created_by=self.driver, name='A to B', total_distance_km=10,
                                     estimated_duration_minutes=20)
        self.trip = Trip.objects.create(
            driver=self.driver, vehicle=make_vehicle(self.driver), route=route,
            departure_time=timezone.now(), total_seats=4, available_seats=2, fare_per_seat=100,
            suggested_fare_per_seat=100, status=Trip.Status.IN_PROGRESS)
        self.a, self.b = (Booking.objects.create(
            trip=self.trip, passenger=user, male_seats=1, number_of_seats=1, fare_per_seat=100,
            total_fare=100, status=Booking.Status.IN_PROGRESS) for user in (self.sara, self.omer))
        self.driver_client = client_for(self.driver)

    def finish(self):
        res = self.driver_client.post(f'/api/v1/rides/mine/{self.trip.id}/complete/')
        self.assertEqual(res.status_code, 200)
        for user, booking in ((self.sara, self.a), (self.omer, self.b)):
            client_for(user).post(f'/api/v1/bookings/{booking.id}/pay/', {'method': 'CASH'})
            self.driver_client.post(f'/api/v1/bookings/requests/{booking.id}/confirm-payment/',
                                    {'received': True})

    def rate_driver(self, user, booking, score, comment=''):
        return client_for(user).post(f'/api/v1/bookings/{booking.id}/rate/',
                                     {'score': score, 'comment': comment})

    def rate_passenger(self, booking, score, client=None):
        return (client or self.driver_client).post(
            f'/api/v1/bookings/requests/{booking.id}/rate/', {'score': score})

    def test_both_sides_rate_once_after_the_ride(self):
        self.assertEqual(self.rate_driver(self.sara, self.a, 5).data['code'], 'ride_not_completed')
        self.finish()
        mine = client_for(self.sara).get(f'/api/v1/bookings/{self.a.id}/').data
        self.assertTrue(mine['can_rate'])
        self.assertIsNone(mine['my_rating'])

        res = self.rate_driver(self.sara, self.a, 5, '  Careful driver ')
        self.assertEqual(res.status_code, 200, res.data)
        self.assertFalse(res.data['can_rate'])
        self.assertEqual(res.data['my_rating'], {'score': 5, 'comment': 'Careful driver'})
        self.assertEqual(self.rate_driver(self.sara, self.a, 1).data['code'], 'already_rated')
        self.rate_driver(self.omer, self.b, 4)
        self.driver.refresh_from_db()
        self.assertEqual((str(self.driver.driver_rating), self.driver.driver_rating_count),
                         ('4.50', 2))
        self.assertEqual(self.driver.passenger_rating_count, 0)

        res = self.rate_passenger(self.a, 3)
        self.assertEqual(res.data['my_rating']['score'], 3)
        self.assertEqual(res.data['passenger']['passenger_rating'], '3.00')
        self.sara.refresh_from_db()
        self.assertEqual((self.sara.passenger_rating_count, self.sara.driver_rating_count), (1, 0))

    def test_the_other_side_is_not_told_who_rated(self):
        self.finish()
        self.rate_driver(self.sara, self.a, 1, 'Drove too fast')
        booking = self.driver_client.get(f'/api/v1/bookings/requests/{self.a.id}/').data
        self.assertTrue(booking['can_rate'])
        self.assertNotIn('Drove too fast', str(booking))
        reviews = client_for(self.omer).get(
            f'/api/v1/reviews/?user={self.driver.id}&role=driver').data['results']
        self.assertEqual(set(reviews[0]), {'id', 'score', 'comment', 'created_at'})
        self.assertEqual(self.driver_client.get('/api/v1/reviews/').data['count'], 1)
        self.assertEqual(self.driver_client.get('/api/v1/reviews/?role=passenger').data['count'], 0)
        self.assertEqual(client_for(self.omer).get('/api/v1/reviews/').data['count'], 0)

    def test_strangers_and_wrong_scores(self):
        self.finish()
        self.assertEqual(self.rate_driver(self.omer, self.a, 5).status_code, 404)
        other = client_for(make_user('other@example.com', driver=True))
        self.assertEqual(self.rate_passenger(self.a, 1, other).status_code, 404)
        for score in (0, 6, '', 'x', 4.5):
            self.assertEqual(self.rate_driver(self.sara, self.a, score).status_code, 400, score)
        self.assertEqual(Review.objects.count(), 0)

    def test_passenger_who_did_not_travel_cannot_be_rated(self):
        Booking.objects.filter(pk=self.b.id).update(status=Booking.Status.ACCEPTED)
        self.finish()  # closes the booking of the passenger who never came
        self.assertEqual(self.rate_passenger(self.b, 1).data['code'], 'ride_not_completed')
        self.assertEqual(self.rate_driver(self.omer, self.b, 1).data['code'], 'ride_not_completed')

    def test_admin_sees_who_rated_and_can_remove_it(self):
        User.objects.filter(pk=self.driver.pk).update(driver_rating='4.80', driver_rating_count=9)
        self.finish()
        self.rate_driver(self.sara, self.a, 1, 'Rude words')
        self.driver.refresh_from_db()
        self.assertEqual(str(self.driver.driver_rating), '4.42')
        url = f'/panel/ratings/{Review.objects.get().pk}/remove/'
        self.assertEqual(self.client.post(url).status_code, 302)  # login page
        self.assertEqual(Review.objects.count(), 1)

        admin = User.objects.create_superuser(email='admin@example.com', password='Strong#Pass1')
        self.client.force_login(admin)
        for page in ('/panel/ratings/?tab=low', f'/panel/users/{self.driver.pk}/'):
            self.assertContains(self.client.get(page), 'Rude words')
        self.assertContains(self.client.get('/panel/ratings/?tab=low'), 'sara')
        self.assertNotContains(self.client.get('/panel/ratings/?tab=passengers'), 'Rude words')
        self.client.post(url)
        self.driver.refresh_from_db()
        self.assertEqual((str(self.driver.driver_rating), self.driver.driver_rating_count),
                         ('4.80', 9))


class PaymentTests(APITestCase):
    def setUp(self):
        self.driver = make_user('driver@example.com', driver=True)
        self.sara = make_user('sara@example.com', User.Gender.FEMALE)
        self.omer = make_user('omer@example.com')
        route = Route.objects.create(created_by=self.driver, name='A to B', total_distance_km=10,
                                     estimated_duration_minutes=20)
        self.trip = Trip.objects.create(
            driver=self.driver, vehicle=make_vehicle(self.driver), route=route,
            departure_time=timezone.now(), total_seats=4, available_seats=2, fare_per_seat=100,
            suggested_fare_per_seat=100, status=Trip.Status.IN_PROGRESS)
        self.a, self.b = (Booking.objects.create(
            trip=self.trip, passenger=user, male_seats=1, number_of_seats=1, fare_per_seat=fare,
            total_fare=fare, status=Booking.Status.IN_PROGRESS)
            for user, fare in ((self.sara, 90), (self.omer, 150)))
        self.driver_client = client_for(self.driver)
        self.sara_client = client_for(self.sara)

    def reach(self, booking=None):
        booking = booking or self.a
        return client_for(booking.passenger).post(f'/api/v1/bookings/{booking.id}/reached/')

    def pay(self, booking=None, method='CASH', **extra):
        booking = booking or self.a
        return client_for(booking.passenger).post(
            f'/api/v1/bookings/{booking.id}/pay/', {'method': method, **extra},
            format='multipart')

    def answer(self, received, booking=None):
        return self.driver_client.post(
            f'/api/v1/bookings/requests/{(booking or self.a).id}/confirm-payment/',
            {'received': received})

    def summary(self, user, role):
        return client_for(user).get(f'/api/v1/payments/summary/?role={role}').data

    def titles(self, user):
        return list(Notification.objects.filter(user=user).values_list('title', flat=True))

    def test_passenger_gets_off_early_and_pays_cash(self):
        self.assertEqual(self.pay().data['code'], 'payment_not_open')
        res = self.reach()
        self.assertEqual((res.data['status'], res.data['payment']['amount']), ('COMPLETED', 90))
        self.assertEqual(self.reach().data['code'], 'not_on_board')
        self.trip.refresh_from_db()
        self.b.refresh_from_db()
        self.assertEqual((self.trip.status, self.b.status), ('IN_PROGRESS', 'IN_PROGRESS'))

        self.assertEqual(self.answer(True).data['code'], 'passenger_first')
        self.assertFalse(res.data['can_rate'])  # pay first
        self.assertEqual(self.sara_client.post(f'/api/v1/bookings/{self.a.id}/rate/',
                                               {'score': 5}).data['code'], 'confirm_payment_first')
        res = self.pay()
        self.assertEqual((res.data['payment_status'], res.data['can_rate']),
                         ('PASSENGER_CONFIRMED', True))
        self.assertEqual(self.pay().data['code'], 'already_paid')
        self.assertIn('Did you receive Rs. 90?', self.titles(self.driver))
        self.assertEqual(self.summary(self.driver, 'driver')['total'], 0)  # only confirmed money

        res = self.answer(True)
        self.assertEqual((res.data['payment_status'], res.data['can_rate']), ('COMPLETED', True))
        self.assertEqual(self.answer(True).data['code'], 'already_confirmed')
        self.assertIn('Payment confirmed', self.titles(self.sara))

        # The driver ends the ride: the first passenger is not asked to pay twice.
        self.driver_client.post(f'/api/v1/rides/mine/{self.trip.id}/complete/')
        self.assertEqual(Payment.objects.count(), 2)
        self.a.refresh_from_db()
        self.assertEqual(self.a.payment_status, 'COMPLETED')

    def test_bank_details_only_for_the_passenger_who_must_pay(self):
        self.driver_client.post(f'/api/v1/bookings/requests/{self.a.id}/reached/')
        self.assertIsNone(self.sara_client.get(
            f'/api/v1/bookings/{self.a.id}/').data['payment']['pay_to'])
        self.assertEqual(self.pay(method='BANK').data['code'], 'no_bank_details')

        res = self.driver_client.patch('/api/v1/profile/', {
            'bank_name': 'HBL', 'account_title': 'Hamza', 'account_number': 'PK36SCBL0000001123456702',
            'account_qr': image('qr.jpg')}, format='multipart')
        self.assertEqual(res.status_code, 200, res.data)
        to = self.sara_client.get(f'/api/v1/bookings/{self.a.id}/').data['payment']['pay_to']
        self.assertEqual((to['bank_name'], to['account_title']), ('HBL', 'Hamza'))
        self.assertTrue(to['account_qr'])
        on_board = client_for(self.omer).get(f'/api/v1/bookings/{self.b.id}/').data
        self.assertNotIn('PK36', str(on_board))
        res = self.pay(method='BANK', receipt=image('receipt.jpg'))
        self.assertIn('receipts/', res.data['payment']['receipt'])
        self.assertNotIn('PK36', str(res.data))
        self.assertEqual(self.answer(True).status_code, 200)
        res = self.driver_client.patch('/api/v1/profile/', {'remove_account_qr': True})
        self.assertFalse(res.data['account_qr'])
        self.assertEqual(res.data['account_title'], 'Hamza')

    def test_bad_account_number(self):
        res = self.driver_client.patch('/api/v1/profile/',
                                       {'bank_name': 'HBL', 'account_number': '12 34'})
        self.assertIn('account_number', res.data)

    def test_disagreement_goes_to_the_admin(self):
        self.reach()
        self.pay()
        res = self.answer(False)
        self.assertEqual((res.data['payment_status'], res.data['can_rate']), ('NOT_RECEIVED', True))
        self.assertEqual(self.answer(False).data['code'], 'already_answered')
        self.pay()
        self.assertEqual(self.answer(False).data['payment_status'], 'IN_REVIEW')
        self.assertIn('Our team is checking a payment', self.titles(self.sara))
        self.assertEqual(self.pay().data['code'], 'already_paid')

        admin = User.objects.create_superuser(email='admin@example.com', password='Strong#Pass1')
        payment = Payment.objects.get(booking=self.a)
        url = f'/panel/payments/{payment.pk}/unpaid/'
        self.assertEqual(self.client.post(url, {'reason': 'x'}).status_code, 302)
        self.client.force_login(admin)
        page = self.client.get('/panel/payments/')
        self.assertContains(page, 'Driver did not receive it', count=2)
        self.client.post(url)  # a note is needed
        self.a.refresh_from_db()
        self.assertEqual(self.a.payment_status, 'IN_REVIEW')
        self.client.post(url, {'reason': 'Called both. No transfer found.'})
        self.a.refresh_from_db()
        self.assertEqual(self.a.payment_status, 'UNPAID')
        self.assertEqual(self.summary(self.sara, 'passenger')['total'], 0)
        self.assertContains(self.client.get('/panel/payments/?tab=UNPAID'), 'No transfer found')
        # The passenger pays after all.
        self.assertEqual(self.answer(True).data['payment_status'], 'COMPLETED')

    def test_silence_brings_reminders_then_the_admin(self):
        self.reach()

        def wait(hours):
            Payment.objects.update(waiting_since=timezone.now() - timedelta(hours=hours),
                                   reminded_at=None)
            for _ in range(2):
                self.sara_client.get('/api/v1/notifications/unread-count/')
            self.a.refresh_from_db()

        wait(1)
        self.assertNotIn('Did you pay for your ride?', self.titles(self.sara))
        wait(4)
        self.assertEqual(self.titles(self.sara).count('Did you pay for your ride?'), 1)
        self.pay()
        wait(4)
        self.assertEqual(self.titles(self.driver).count('Did you receive Rs. 90?'), 2)
        wait(25)
        self.assertEqual(self.a.payment_status, 'IN_REVIEW')
        self.assertIn('No answer from the driver',
                      PaymentEvent.objects.get(action='SENT_TO_ADMIN').note)

    def test_the_driver_can_rate_while_the_passenger_is_silent(self):
        self.reach()
        res = self.driver_client.post(f'/api/v1/bookings/requests/{self.a.id}/rate/', {'score': 2})
        self.assertEqual(res.status_code, 200)

    def test_strangers(self):
        self.reach()
        omer, other = client_for(self.omer), client_for(make_user('x@example.com', driver=True))
        self.assertEqual(omer.post(f'/api/v1/bookings/{self.a.id}/pay/',
                                   {'method': 'CASH'}).status_code, 404)
        self.assertEqual(omer.post(f'/api/v1/bookings/{self.b.id}/pay/',
                                   {'method': 'CARD'}).status_code, 400)
        for path in ('confirm-payment', 'reached'):
            self.assertEqual(other.post(f'/api/v1/bookings/requests/{self.a.id}/{path}/',
                                        {'received': True}).status_code, 404)

    def test_earnings_and_spending_are_separate(self):
        for booking, method in ((self.a, 'CASH'), (self.b, 'BANK')):
            self.driver.account_number = '03001234567'
            self.driver.save()
            self.reach(booking)
            self.pay(booking, method)
            self.answer(True, booking)
        # The driver was a passenger last month, and owes money for another ride.
        other = Trip.objects.create(
            driver=self.omer, vehicle=self.trip.vehicle, route=self.trip.route,
            departure_time=timezone.now(), total_seats=4, available_seats=2, fare_per_seat=1,
            suggested_fare_per_seat=1, status=Trip.Status.COMPLETED)
        old = timezone.localtime().replace(day=1) - timedelta(days=2)
        for fare, status, at in ((70, 'COMPLETED', old), (40, 'PENDING', None)):
            booking = Booking.objects.create(
                trip=other, passenger=self.driver, number_of_seats=1, fare_per_seat=fare,
                total_fare=fare, status='COMPLETED', payment_status=status)
            Payment.objects.create(booking=booking, amount=fare, method='CASH', settled_at=at,
                                   waiting_since=timezone.now())

        earned = self.summary(self.driver, 'driver')
        self.assertEqual({k: earned[k] for k in ('total', 'today', 'this_month', 'cash', 'bank',
                                                 'rides', 'waiting')},
                         {'total': 240, 'today': 240, 'this_month': 240, 'cash': 90, 'bank': 150,
                          'rides': 2, 'waiting': 0})
        self.assertEqual([m['amount'] for m in earned['months']], [0, 0, 0, 0, 0, 240])
        spent = self.summary(self.driver, 'passenger')
        self.assertEqual((spent['total'], spent['this_month'], spent['waiting']), (70, 0, 40))
        self.assertEqual([m['amount'] for m in spent['months']][-2:], [70, 0])
        self.assertEqual(self.summary(self.sara, 'passenger')['total'], 90)
        rows = self.driver_client.get('/api/v1/payments/?role=driver').data['results']
        self.assertEqual({r['other'] for r in rows}, {'sara', 'omer'})
        rows = self.driver_client.get('/api/v1/payments/').data['results']
        self.assertEqual({r['other'] for r in rows}, {'omer'})


class ChatTests(APITestCase):
    def setUp(self):
        self.driver = make_user('driver@example.com', driver=True)
        route = Route.objects.create(created_by=self.driver, name='A to B', total_distance_km=10,
                                     estimated_duration_minutes=20)
        self.trip = Trip.objects.create(
            driver=self.driver, vehicle=make_vehicle(self.driver), route=route,
            departure_time=future(), total_seats=4, available_seats=0, fare_per_seat=100,
            suggested_fare_per_seat=100)
        self.people = [make_user(f'p{i}@example.com') for i in range(4)]
        self.bookings = [Booking.objects.create(
            trip=self.trip, passenger=user, male_seats=1, number_of_seats=1, fare_per_seat=100,
            total_fare=100, status=Booking.Status.ACCEPTED) for user in self.people]
        self.driver_client = client_for(self.driver)
        self.p0 = client_for(self.people[0])
        self.mine = f'/api/v1/bookings/{self.bookings[0].id}/messages/'
        self.theirs = f'/api/v1/bookings/requests/{self.bookings[0].id}/messages/'

    def notices(self, user):
        return Notification.objects.filter(user=user, notification_type='CHAT')

    def broadcast(self, bookings, text='Leaving in 5 minutes', client=None, trip=None):
        return (client or self.driver_client).post('/api/v1/bookings/requests/broadcast/', {
            'trip': (trip or self.trip).id, 'bookings': [b.id for b in bookings], 'text': text,
        }, format='json')

    def test_one_to_one(self):
        self.assertEqual(self.p0.post(self.mine, {'text': '  '}).status_code, 400)
        res = self.p0.post(self.mine, {'text': 'I am at the gate'})
        self.assertEqual((res.status_code, res.data['is_mine'], res.data['read_at']),
                         (201, True, None))
        self.p0.post(self.mine, {'text': 'Blue shirt'})
        notice, = self.notices(self.driver)  # one per chat, about the newest message
        self.assertEqual((notice.message, notice.data['role']), ('Blue shirt', 'driver'))
        count = self.driver_client.get('/api/v1/notifications/unread-count/').data
        self.assertEqual(count, {'unread': 1, 'newest': notice.id})
        booking_url = f'/api/v1/bookings/requests/{self.bookings[0].id}/'
        self.assertEqual(self.driver_client.get(booking_url).data['unread_messages'], 2)
        self.assertEqual(self.p0.get(f'/api/v1/bookings/{self.bookings[0].id}/')
                         .data['unread_messages'], 0)  # own messages are not unread

        self.assertEqual(self.p0.get(self.mine).data['seen_up_to'], 0)
        chat = self.driver_client.get(self.theirs).data
        self.assertEqual([m['text'] for m in chat['results']], ['I am at the gate', 'Blue shirt'])
        self.assertEqual((chat['other'], chat['can_send'], chat['has_more']), ('p0', True, False))
        self.assertFalse(chat['results'][0]['is_mine'])
        self.assertTrue(self.notices(self.driver).get().is_read)
        self.assertEqual(self.driver_client.get(booking_url).data['unread_messages'], 0)

        last = chat['results'][-1]['id']
        self.driver_client.post(self.theirs, {'text': 'Two minutes'})
        news = self.p0.get(f'{self.mine}?after={last}').data
        self.assertEqual([m['text'] for m in news['results']], ['Two minutes'])
        self.assertEqual(news['seen_up_to'], last)
        self.assertEqual(self.p0.get(f'{self.mine}?after=x').status_code, 400)

    def test_long_chats_load_in_pages(self):
        ChatMessage.objects.bulk_create(ChatMessage(
            booking=self.bookings[0], sender=self.driver, text=str(i)) for i in range(60))
        first = self.p0.get(self.mine).data
        self.assertEqual((first['has_more'], first['results'][0]['text'],
                          first['results'][-1]['text']), (True, '10', '59'))
        older = self.p0.get(f"{self.mine}?before={first['results'][0]['id']}").data
        self.assertEqual((older['has_more'], len(older['results'])), (False, 10))

    def test_broadcast_reaches_only_the_chosen_passengers(self):
        self.assertEqual(self.broadcast(self.bookings[:3]).data, {'sent': 3})
        for i, user in enumerate(self.people):
            res = client_for(user).get(f'/api/v1/bookings/{self.bookings[i].id}/messages/').data
            self.assertEqual([m['is_broadcast'] for m in res['results']], [True] * (i < 3))
            self.assertEqual(self.notices(user).count(), int(i < 3))
        # An answer goes to the driver alone.
        self.p0.post(self.mine, {'text': 'OK'})
        other = client_for(self.people[1]).get(
            f'/api/v1/bookings/{self.bookings[1].id}/messages/').data
        self.assertEqual(len(other['results']), 1)

    def test_who_may_not_write(self):
        stranger = client_for(make_user('x@example.com', driver=True))
        for client, url in ((stranger, self.mine), (stranger, self.theirs),
                            (client_for(self.people[1]), self.mine), (self.p0, self.theirs)):
            self.assertEqual(client.get(url).status_code, 404)
            self.assertEqual(client.post(url, {'text': 'hi'}).status_code, 404)
        self.assertEqual(self.broadcast(self.bookings, client=stranger).data['code'],
                         'wrong_passengers')
        self.assertEqual(self.broadcast([]).status_code, 400)
        # One passenger without a seat stops the whole broadcast.
        self.bookings[1].status = Booking.Status.CANCELLED
        self.bookings[1].save()
        self.assertEqual(self.broadcast(self.bookings).data['code'], 'chat_closed')
        self.assertEqual(ChatMessage.objects.count(), 0)

    def test_chat_opens_with_the_seat_and_closes_a_day_after_the_ride(self):
        booking = self.bookings[0]

        def answer(status):
            Booking.objects.filter(pk=booking.pk).update(status=status)
            can = self.p0.get(f'/api/v1/bookings/{booking.id}/').data['can_chat']
            code = self.p0.post(self.mine, {'text': 'hi'}).status_code
            self.assertEqual(can, code == 201)
            return can

        self.assertFalse(answer('REQUESTED'))
        self.assertTrue(answer('IN_PROGRESS'))
        payment = Payment.objects.create(booking=booking, amount=100, waiting_since=timezone.now())
        self.assertTrue(answer('COMPLETED'))
        Payment.objects.filter(pk=payment.pk).update(
            created_at=timezone.now() - timedelta(hours=25))
        self.assertFalse(answer('COMPLETED'))
        self.assertEqual(len(self.p0.get(self.mine).data['results']), 2)  # still readable

    def test_flood_is_stopped(self):
        for _ in range(15):
            self.assertEqual(self.broadcast(self.bookings).status_code, 201)
        self.assertEqual(self.broadcast(self.bookings).data['code'], 'too_fast')

    def test_admin_can_read_the_chat(self):
        self.p0.post(self.mine, {'text': '<b>hello</b>'})
        url = f'/panel/bookings/{self.bookings[0].id}/chat/'
        self.assertEqual(self.client.get(url).status_code, 302)
        self.client.force_login(
            User.objects.create_superuser(email='admin@example.com', password='Strong#Pass1'))
        self.assertContains(self.client.get(url), '&lt;b&gt;hello')
        self.assertContains(self.client.get(f'/panel/rides/{self.trip.id}/'), '1 message<')
