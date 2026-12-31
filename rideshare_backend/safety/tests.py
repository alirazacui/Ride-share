from datetime import timedelta
from unittest import mock

from django.core import mail
from django.test import Client
from django.utils import timezone
from rest_framework.test import APITestCase

from common.testing import STOPS, client_for, future, make_user, make_vehicle
from notifications.models import Notification
from rides.models import Trip

from accounts.models import EmailOTP, User
from bookings.models import Block, Booking, Payment, PickupCode
from common.testing import image
from rides.models import LiveLocation, Route, RouteStop

from . import disputes, watch
from .models import Dispute, EmergencyContact, SafetyAlert, SOSIncident

CONTACT = {'name': 'Bilal Khan', 'relation': 'Brother', 'phone': '03217654321',
           'email': 'bilal@example.com'}
HERE = {'latitude': '31.504000', 'longitude': '74.331000', 'accuracy_m': 12}


class SOSTests(APITestCase):
    def setUp(self):
        self.user = make_user('sara@example.com')
        self.client = client_for(self.user)
        self.admin = make_user('admin@example.com')
        self.admin.is_staff = True
        self.admin.save()
        self.panel = Client()
        self.panel.force_login(self.admin)

    def add_contact(self, **changes):
        return self.client.put('/api/v1/emergency-contact/', {**CONTACT, **changes})

    def press(self, **data):
        return self.client.post('/api/v1/sos/', {**HERE, **data})

    def test_contact(self):
        self.assertEqual(self.client.get('/api/v1/emergency-contact/').data['code'], 'no_contact')
        self.assertEqual(self.add_contact().status_code, 200)
        self.assertEqual(self.add_contact(name='Bilal').data['name'], 'Bilal')
        self.assertIn('phone', self.add_contact(phone='123').data)
        self.assertIn('email', self.add_contact(email=self.user.email).data)
        self.assertEqual(self.client.delete('/api/v1/emergency-contact/').status_code, 204)

    def test_sos_emails_the_contact_with_location_and_ride(self):
        self.add_contact()
        driver = make_user('driver@example.com', driver=True)
        driver_client = client_for(driver)
        trip_id = driver_client.post('/api/v1/rides/mine/', {
            'vehicle': make_vehicle(driver).id, 'departure_time': future(), 'total_seats': 2,
            'stops': STOPS}, format='json').data['id']
        trip = Trip.objects.get(pk=trip_id)
        stops = list(trip.route.stops.all())
        booking = self.client.post('/api/v1/bookings/', {
            'trip': trip_id, 'from_stop': stops[0].id, 'to_stop': stops[1].id,
            'male_seats': 1}).data['id']
        driver_client.post(f'/api/v1/bookings/requests/{booking}/accept/')
        Trip.objects.filter(pk=trip_id).update(departure_time=timezone.now())

        res = self.press()
        self.assertEqual(res.status_code, 201)
        self.assertEqual((res.data['trip'], res.data['role']), (trip_id, 'PASSENGER'))
        self.assertTrue(res.data['contact_emailed'])
        message = next(m for m in mail.outbox if m.to == [CONTACT['email']])
        for text in ('31.504000,74.331000', self.user.phone, trip.vehicle.plate_number):
            self.assertIn(text, message.body)
        self.assertNotIn(self.user.cnic, message.body)
        self.assertTrue(any(self.admin.email in m.to for m in mail.outbox))
        # The driver may be the danger, so they are never told.
        self.assertFalse(Notification.objects.filter(user=driver, title__icontains='SOS').exists())

    def test_pressing_twice_is_one_emergency(self):
        self.add_contact()
        self.press()
        sent = len(mail.outbox)
        res = self.press(latitude='31.600000')
        self.assertEqual((res.status_code, res.data['latitude']), (200, '31.600000'))
        self.assertEqual(SOSIncident.objects.count(), 1)
        self.assertEqual(len(mail.outbox), sent)

    def test_works_without_location_contact_or_verified_profile(self):
        new = make_user('new@example.com', verified=False)
        res = client_for(new).post('/api/v1/sos/', {})
        self.assertEqual(res.status_code, 201)
        self.assertFalse(res.data['contact_emailed'])
        self.assertContains(self.panel.get('/panel/sos/'), 'No emergency contact saved')

    def test_a_broken_mail_server_does_not_lose_the_sos(self):
        self.add_contact()
        with mock.patch('notifications.emails.send_now', side_effect=OSError('down')), \
                self.assertLogs('safety.services', 'ERROR'):
            res = self.press()
        self.assertEqual(res.status_code, 201)
        self.assertFalse(res.data['contact_emailed'])
        self.assertContains(self.panel.get('/panel/sos/'), 'email not sent')

    def test_admin_handles_it(self):
        pk = self.press().data['id']
        self.assertEqual(self.panel.get('/panel/sos/open/').json(), {'open': 1, 'latest': pk})
        self.assertContains(self.panel.get('/panel/sos/'), f'tel:{self.user.phone}')
        self.panel.post(f'/panel/sos/{pk}/acknowledge/')
        self.assertEqual(self.client.get('/api/v1/sos/active/').data['status'], 'ACKNOWLEDGED')
        self.panel.post(f'/panel/sos/{pk}/resolve/')  # a note is required
        self.assertEqual(SOSIncident.objects.get().status, 'ACKNOWLEDGED')
        self.panel.post(f'/panel/sos/{pk}/resolve/', {'reason': 'Called, all fine.'})
        incident = SOSIncident.objects.get()
        self.assertEqual((incident.status, incident.handled_by), ('RESOLVED', self.admin))
        self.assertEqual(self.client.get('/api/v1/sos/active/').data['code'], 'no_active_sos')
        self.assertEqual(Notification.objects.filter(
            user=self.user, notification_type='SAFETY').count(), 2)

    def test_mark_safe(self):
        self.add_contact()
        pk = self.press().data['id']
        other = client_for(make_user('other@example.com'))
        self.assertEqual(other.post(f'/api/v1/sos/{pk}/mark-safe/').status_code, 404)
        self.assertEqual(self.client.post(f'/api/v1/sos/{pk}/mark-safe/').data['status'],
                         'CANCELLED')
        self.assertIn('is safe', mail.outbox[-1].subject)
        self.assertEqual(self.client.post(f'/api/v1/sos/{pk}/location/', HERE).data['code'],
                         'invalid_status')

    def test_panel_is_for_staff_only(self):
        self.press()
        web = Client()
        web.force_login(self.user)
        self.assertEqual(web.get('/panel/sos/open/').status_code, 302)

    def test_tracking_link_works_only_while_the_emergency_is_open(self):
        self.add_contact()
        res = self.press().data
        body = next(m for m in mail.outbox if m.to == [CONTACT['email']]).body
        self.assertIn(res['share_url'], body)
        path = res['share_url'].split('8000')[1]
        public = Client()
        page = public.get(path)
        self.assertContains(page, 'sara')
        self.assertEqual(page['Referrer-Policy'], 'no-referrer')
        self.assertNotContains(page, self.user.phone)
        self.assertNotContains(page, self.user.cnic)
        data = public.get(f'{path}data/').json()
        self.assertEqual((data['active'], data['position']['latitude']), (True, 31.504))
        self.assertEqual(public.get('/track/wrong/').status_code, 404)
        self.client.post(f"/api/v1/sos/{res['id']}/mark-safe/")
        data = public.get(f'{path}data/').json()
        self.assertEqual((data['active'], data['position']), (False, None))

    def test_what_the_problem_is_goes_to_the_admin_only(self):
        sos = self.press().data
        url = f"/api/v1/sos/{sos['id']}/problem/"
        self.assertEqual(self.client.post(url, {'problem': 'x'}).status_code, 400)
        self.assertEqual(self.client.post(url, {'problem': 'DRIVER'}).data['problem'], 'DRIVER')
        self.assertContains(self.panel.get('/panel/sos/'), 'The driver')
        stranger = client_for(make_user('b@example.com'))
        self.assertEqual(stranger.post(url, {'problem': 'DRIVER'}).status_code, 404)


class RideCase(APITestCase):
    """A driver with passengers on a 20 km ride."""

    def setUp(self):
        self.driver = make_user('driver@example.com', driver=True)
        self.sara, self.omer = make_user('sara@example.com'), make_user('omer@example.com')
        self.route = Route.objects.create(created_by=self.driver, name='A to B',
                                          total_distance_km=20, estimated_duration_minutes=40)
        for order, lng in enumerate(('74.200000', '74.410000')):
            RouteStop.objects.create(route=self.route, order=order, name=f'S{order}',
                                     latitude='31.500000', longitude=lng,
                                     distance_from_start_km=20 * order)
        self.vehicle = make_vehicle(self.driver)
        self.trip = self.make_trip()
        self.booking = self.make_booking(self.sara)
        self.d, self.s = client_for(self.driver), client_for(self.sara)
        self.admin = User.objects.create_superuser(email='admin@example.com',
                                                   password='Strong#Pass1')
        self.panel = Client()
        self.panel.force_login(self.admin)

    def make_trip(self, **changes):
        return Trip.objects.create(**{
            'driver': self.driver, 'vehicle': self.vehicle, 'route': self.route,
            'departure_time': timezone.now(), 'total_seats': 4, 'available_seats': 3,
            'fare_per_seat': 100, 'suggested_fare_per_seat': 100, **changes})

    def make_booking(self, user, trip=None, **changes):
        return Booking.objects.create(**{
            'trip': trip or self.trip, 'passenger': user, 'male_seats': 1, 'number_of_seats': 1,
            'fare_per_seat': 100, 'total_fare': 100, 'status': 'ACCEPTED',
            'responded_at': timezone.now(), 'pickup_km': 0, 'dropoff_km': 20, **changes})

    def titles(self, user):
        return list(Notification.objects.filter(user=user).values_list('title', flat=True))


class DisputeTests(RideCase):
    def report(self, client=None, **changes):
        return (client or self.s).post('/api/v1/disputes/', {
            'booking': self.booking.id, 'category': 'DRIVING', 'text': 'He drove very fast',
            **changes})

    def act(self, dispute_id, action, reason='Looked at the chat'):
        return self.panel.post(f'/panel/disputes/{dispute_id}/{action}/', {'reason': reason})

    def test_report_question_decision(self):
        res = self.report(image=image())
        self.assertEqual(res.status_code, 201, res.data)
        pk = res.data['id']
        self.assertEqual((res.data['other'], res.data['status'], res.data['is_reporter']),
                         ('driver', 'OPEN', True))
        again = self.report()
        self.assertEqual((again.data['code'], int(again.data['dispute'])), ('already_open', pk))
        # The driver knows nothing yet.
        self.assertEqual(self.d.get('/api/v1/disputes/').data['count'], 0)
        self.assertEqual(self.titles(self.driver), [])
        self.assertContains(self.panel.get('/panel/disputes/'), 'He drove very fast')

        self.act(pk, 'ask-respondent', 'How fast did you drive?')
        seen = self.d.get(f'/api/v1/disputes/{pk}/').data
        self.assertTrue(seen['must_answer'])
        self.assertEqual([e['text'] for e in seen['events']], ['How fast did you drive?'])
        self.assertFalse(self.s.get(f'/api/v1/disputes/{pk}/').data['must_answer'])
        self.assertEqual(self.s.post(f'/api/v1/disputes/{pk}/answer/', {'text': 'x'})
                         .data['code'], 'not_your_turn')
        self.assertEqual(self.d.post(f'/api/v1/disputes/{pk}/answer/', {'text': 'Normal speed'})
                         .data['status'], 'OPEN')
        # Neither reads the other's words.
        mine = str(self.s.get(f'/api/v1/disputes/{pk}/').data)
        self.assertNotIn('Normal speed', mine)
        self.assertNotIn('How fast', mine)

        self.act(pk, 'accept', '')  # a note is required
        self.assertEqual(Dispute.objects.get().status, 'OPEN')
        self.act(pk, 'accept', 'GPS shows 110 km/h')
        self.assertEqual(self.s.get(f'/api/v1/disputes/{pk}/').data['decision'], 'UPHELD')
        self.assertIn('A report about you is decided', self.titles(self.driver))
        # Only the person it went against may ask for a second look, once.
        appeal = f'/api/v1/disputes/{pk}/appeal/'
        self.assertEqual(self.s.post(appeal, {'text': 'x'}).data['code'], 'cannot_appeal')
        self.assertEqual(self.d.post(appeal, {'text': 'Check again'}).data['status'], 'OPEN')
        self.act(pk, 'accept', 'Same result')
        self.assertFalse(self.d.get(f'/api/v1/disputes/{pk}/').data['can_appeal'])
        self.assertContains(self.panel.get('/panel/disputes/?tab=RESOLVED'), 'Second look')
        self.assertContains(self.panel.get(f'/panel/users/{self.driver.id}/'), 'Concerns')

    def test_who_and_when(self):
        self.assertEqual(self.report(client_for(self.omer)).status_code, 404)
        Booking.objects.update(status='REQUESTED')
        self.assertEqual(self.report().data['code'], 'cannot_report')
        Booking.objects.update(status='COMPLETED')
        self.assertTrue(self.s.get(f'/api/v1/bookings/{self.booking.id}/').data['can_report'])
        Trip.objects.update(departure_time=timezone.now() - timedelta(days=15))
        self.assertEqual(self.report().data['code'], 'cannot_report')

    def test_dismissed_reports_stay_private_and_silence_does_not_block(self):
        pk = self.report().data['id']
        self.act(pk, 'ask-reporter', 'When was it?')
        Dispute.objects.update(waiting_since=timezone.now() - timedelta(hours=49))
        disputes.stop_waiting()
        self.assertEqual(Dispute.objects.get().status, 'OPEN')
        self.act(pk, 'dismiss')
        self.assertEqual(self.titles(self.driver), [])
        self.assertEqual(self.d.get(f'/api/v1/disputes/{pk}/').status_code, 404)
        self.assertTrue(self.s.get(f'/api/v1/disputes/{pk}/').data['can_appeal'])


class BlockTests(RideCase):
    def test_block_hides_rides_and_ends_requests(self):
        later = self.make_trip(departure_time=timezone.now() + timedelta(hours=5),
                               available_seats=3)
        request = self.make_booking(self.sara, later, status='REQUESTED', responded_at=None)
        browse = '/api/v1/rides/browse/'
        self.assertEqual(client_for(self.sara).get(browse).data['count'], 1)
        res = self.d.post('/api/v1/blocks/', {'booking': self.booking.id, 'reason': 'Rude'})
        self.assertEqual((res.status_code, res.data['user']['full_name']), (201, 'sara'))
        request.refresh_from_db()
        later.refresh_from_db()
        self.assertEqual((request.status, later.available_seats), ('REJECTED', 4))
        self.booking.refresh_from_db()
        self.assertEqual(self.booking.status, 'ACCEPTED')  # a confirmed seat stays
        self.assertEqual(self.s.get(browse).data['count'], 0)
        self.assertEqual(client_for(self.omer).get(browse).data['count'], 1)
        stops = self.route.stops.all()
        self.assertEqual(self.s.post('/api/v1/bookings/', {
            'trip': later.id, 'from_stop': stops[0].id, 'to_stop': stops[1].id,
            'male_seats': 1}).data['code'], 'ride_unavailable')
        # The blocked person is not told and cannot see or undo it.
        self.assertNotIn('block', str(self.titles(self.sara)).lower())
        self.assertEqual(self.s.get('/api/v1/blocks/').data['count'], 0)
        self.assertEqual(self.s.delete(f"/api/v1/blocks/{res.data['id']}/").status_code, 404)
        self.assertEqual(self.d.delete(f"/api/v1/blocks/{res.data['id']}/").status_code, 204)
        self.assertEqual(self.s.get(browse).data['count'], 1)

    def test_only_people_you_met(self):
        res = client_for(self.omer).post('/api/v1/blocks/', {'booking': self.booking.id})
        self.assertEqual(res.data['code'], 'wrong_booking')
        self.assertFalse(Block.objects.exists())


class WatchTests(RideCase):
    def on_board(self, hours_ago):
        at = timezone.now() - timedelta(hours=hours_ago)
        Trip.objects.filter(pk=self.trip.pk).update(status='IN_PROGRESS', started_at=at)
        Booking.objects.filter(pk=self.booking.pk).update(status='IN_PROGRESS', picked_up_at=at)

    def test_late_arrival_ask_contact_admin(self):
        for user in (self.sara, self.driver):
            EmergencyContact.objects.create(user=user, **{**CONTACT, 'email': f'c{user.id}@x.pk'})
        self.on_board(1)  # 40 minutes of driving
        watch.scan()
        self.assertEqual(self.titles(self.sara), [])
        self.on_board(1.5)
        watch.scan()
        watch.scan()
        self.assertEqual(self.titles(self.sara), ['Have you arrived?'])
        self.assertEqual(self.titles(self.driver), ['Is your ride finished?'])
        self.assertEqual(mail.outbox, [])
        self.on_board(3)
        watch.scan()
        watch.scan()
        self.assertEqual([m.to for m in mail.outbox], [[f'c{self.sara.id}@x.pk']])
        self.assertIn(self.vehicle.plate_number, mail.outbox[0].body)
        self.on_board(4)
        watch.scan()
        self.assertEqual(len(mail.outbox), 2)  # the driver has an hour more
        self.assertNotContains(self.panel.get('/panel/safety/'), 'never confirmed')
        self.on_board(13)
        watch.scan()
        self.assertContains(self.panel.get('/panel/safety/'), 'Passenger never confirmed arrival')
        self.s.post(f'/api/v1/bookings/{self.booking.id}/reached/')
        watch.scan()
        self.assertEqual(SafetyAlert.objects.filter(closed_at=None).get().kind, 'LATE_DRIVER')

    def test_leaving_the_route_warns_the_passengers(self):
        self.on_board(0.1)
        url = f'/api/v1/rides/live/{self.trip.id}/location/'
        self.d.post(url, {'latitude': '31.505000', 'longitude': '74.300000', 'accuracy_m': 10})
        self.d.post(url, {'latitude': '31.900000', 'longitude': '74.300000', 'accuracy_m': 900})
        self.assertFalse(SafetyAlert.objects.exists())
        for _ in range(2):
            self.d.post(url, {'latitude': '31.560000', 'longitude': '74.300000',
                              'accuracy_m': 10})
        self.assertEqual(SafetyAlert.objects.get().kind, 'OFF_ROUTE')
        self.assertEqual(self.titles(self.sara), ['The car left the planned route'])
        self.assertEqual(LiveLocation.objects.count(), 1)

    def test_suspicious_patterns(self):
        now = timezone.now()
        for _ in range(2):
            PickupCode.objects.create(booking=self.booking, code='111111', attempts=3,
                                      expires_at=now)
        # Four finished rides of the same pair, one of them 20 km in 3 minutes.
        for i in range(4):
            done = self.make_booking(self.omer, self.make_trip(status='COMPLETED'),
                                     status='COMPLETED',
                                     picked_up_at=now - timedelta(minutes=3 if i == 0 else 40))
            Payment.objects.create(booking=done, amount=100, waiting_since=now)
        for _ in range(5):
            self.make_booking(self.sara, self.make_trip(status='COMPLETED'), status='CANCELLED',
                              cancelled_by='PASSENGER')
        watch.scan()
        watch.scan()
        self.assertEqual(sorted(SafetyAlert.objects.values_list('kind', flat=True)),
                         ['CANCELS', 'SAME_PAIR', 'TOO_FAST', 'WRONG_CODES'])
        alert = SafetyAlert.objects.get(kind='CANCELS')
        self.assertEqual(alert.user, self.sara)
        self.panel.post(f'/panel/safety/{alert.id}/close/', {'reason': 'Called her, all fine'})
        self.assertContains(self.panel.get('/panel/safety/?tab=all'), 'Called her, all fine')

    def test_a_ride_nobody_started_is_closed(self):
        Trip.objects.update(departure_time=timezone.now() - timedelta(hours=2))
        watch.scan()
        self.trip.refresh_from_db()
        self.assertEqual(self.trip.status, 'SCHEDULED')
        Trip.objects.update(departure_time=timezone.now() - timedelta(hours=4))
        watch.scan()
        self.trip.refresh_from_db()
        self.booking.refresh_from_db()
        self.assertEqual((self.trip.status, self.booking.cancelled_by), ('CANCELLED', 'SYSTEM'))
        self.assertEqual(self.titles(self.driver),
                         ['Your ride was closed', 'Late cancellation'])


class AccountByAdminTests(RideCase):
    FORM = {'first_name': 'Nadia', 'email': 'Nadia@example.com', 'cnic': '35202-9999999-1',
            'phone': '03009999999', 'gender': 'FEMALE'}

    def test_admin_creates_the_account_and_the_person_the_password(self):
        with self.captureOnCommitCallbacks(execute=True):
            self.panel.post('/panel/users/new/', {**self.FORM, 'cnic_front': image(),
                                                  'cnic_back': image()})
        user = User.objects.get(email='nadia@example.com')
        self.assertEqual((user.status, user.has_usable_password()), ('PENDING', False))
        self.assertIn('Forgot password', mail.outbox[0].body)
        self.assertEqual(user.verification_logs.get().action, 'CREATE')
        self.assertContains(self.panel.post('/panel/users/new/', self.FORM), 'already exists')

        self.client.post('/api/v1/auth/forgot-password/', {'email': user.email})
        code = mail.outbox[-1].body.split('code is: ')[1][:6]
        self.assertEqual(EmailOTP.objects.filter(user=user).count(), 1)
        self.assertEqual(self.client.post('/api/v1/auth/reset-password/', {
            'email': user.email, 'otp': code, 'new_password': 'Nadia#Pass1'}).status_code, 200)
        login = self.client.post('/api/v1/auth/login/', {'email': user.email,
                                                         'password': 'Nadia#Pass1'})
        self.assertEqual(login.status_code, 200)

        # Changing it signs out other phones, not this one.
        refresh = '/api/v1/auth/token/refresh/'
        old = self.client.post(refresh, {'refresh': login.data['refresh']}).data['refresh']
        user.refresh_from_db()
        client = client_for(user)
        res = client.post('/api/v1/profile/change-password/',
                          {'old_password': 'Nadia#Pass1', 'new_password': 'Nadia#Pass2'})
        self.assertEqual(res.status_code, 200, res.data)
        self.assertEqual(self.client.post(refresh, {'refresh': old}).status_code, 401)
        self.assertEqual(self.client.post(refresh, {'refresh': res.data['refresh']}).status_code,
                         200)
        self.assertEqual(self.client.post('/api/v1/auth/reset-password/', {
            'email': 'no@example.com', 'otp': '123456', 'new_password': 'Nadia#Pass1'})
            .data['code'], 'otp_expired')


class DropOffTests(RideCase):
    """A wrong "dropped off" is noticed, can be taken back, and never blocks a real one."""

    def setUp(self):
        super().setUp()
        self.trip.status = 'IN_PROGRESS'
        self.trip.save()
        self.board(self.booking)

    def board(self, booking, minutes=1):
        Booking.objects.filter(pk=booking.pk).update(
            status='IN_PROGRESS', dropoff_name='S1', dropoff_latitude='31.500000',
            dropoff_longitude='74.410000',
            picked_up_at=timezone.now() - timedelta(minutes=minutes))

    def car_at(self, longitude):
        LiveLocation.objects.update_or_create(trip=self.trip, user=self.driver, defaults={
            'latitude': '31.500000', 'longitude': longitude, 'accuracy_m': 10})

    def drop(self, client=None, **data):
        side = 'requests/' if client is None else ''
        return (client or self.d).post(
            f'/api/v1/bookings/{side}{self.booking.id}/reached/', data, format='json')

    def undo(self, client=None):
        side = 'requests/' if client is None else ''
        return (client or self.d).post(
            f'/api/v1/bookings/{side}{self.booking.id}/undo-reached/')

    def test_the_place_decides(self):
        self.car_at('74.350000')
        res = self.drop(sure=False)
        self.assertEqual((res.status_code, res.data['code']), (400, 'not_there_yet'))
        self.assertIn('km from S1', str(res.data['detail']))
        # Near the drop-off the clock does not matter: a fast driver is fine.
        self.car_at('74.408000')
        self.assertEqual(self.drop(sure=False).status_code, 200)
        self.assertFalse(SafetyAlert.objects.filter(kind='EARLY_DROP').exists())

    def test_without_a_position_the_clock_decides(self):
        res = self.drop(self.s, sure=False)
        self.assertEqual(res.data['code'], 'not_there_yet')
        self.assertIn('only 1 minute has passed', str(res.data['detail']))
        self.board(self.booking, minutes=30)
        self.assertEqual(self.drop(self.s, sure=False).status_code, 200)

    def test_sure_is_never_blocked_and_the_admin_sees_it(self):
        self.car_at('74.300000')
        self.assertEqual(self.drop(sure=True).status_code, 200)
        alert = SafetyAlert.objects.get(kind='EARLY_DROP')
        self.assertTrue(alert.for_admin)
        self.assertContains(self.panel.get('/panel/safety/'), 'dropped off')

    def test_the_driver_takes_it_back(self):
        self.assertTrue(self.drop().data['can_undo_drop'])
        res = self.undo()
        self.assertEqual((res.status_code, res.data['status'], res.data['payment']),
                         (200, 'IN_PROGRESS', None))
        self.assertIn('You are still on board', self.titles(self.sara))
        self.assertEqual(self.drop().status_code, 200)  # and can do it again later

    def test_the_passenger_is_still_in_the_car(self):
        self.drop()
        self.assertEqual(self.undo(self.s).data['status'], 'IN_PROGRESS')
        self.assertIn('Sara is still in the car'.lower(),
                      [t.lower() for t in self.titles(self.driver)])

    def test_when_it_is_too_late(self):
        # The driver cannot overrule the passenger.
        self.drop(self.s)
        self.assertEqual(self.undo().data['code'], 'too_late')
        # Not after the money, nor after some minutes, nor after the ride.
        for changes in ({'payment_status': 'PASSENGER_CONFIRMED'},
                        {'dropped_off_at': timezone.now() - timedelta(minutes=11)}):
            old = Booking.objects.values(*changes).get(pk=self.booking.pk)
            Booking.objects.filter(pk=self.booking.pk).update(**changes)
            self.assertEqual(self.undo(self.s).data['code'], 'too_late')
            Booking.objects.filter(pk=self.booking.pk).update(**old)
        self.d.post(f'/api/v1/rides/mine/{self.trip.id}/complete/')
        self.assertEqual(self.undo(self.s).data['code'], 'too_late')

    def test_completing_asks_about_people_in_the_car(self):
        self.car_at('74.300000')
        url = f'/api/v1/rides/mine/{self.trip.id}/complete/'
        res = self.d.post(url, {'sure': False}, format='json')
        self.assertEqual(res.data['code'], 'not_there_yet')
        self.assertIn('Still in the car:', str(res.data['detail']))
        self.assertEqual(self.d.post(url, {'sure': True}, format='json').status_code, 200)
        self.assertTrue(SafetyAlert.objects.filter(kind='EARLY_DROP').exists())
