"""The assistant answers from live data and offers buttons that use the normal API."""
from datetime import datetime, time, timedelta

from django.core.cache import cache
from django.test import SimpleTestCase
from django.utils import timezone

from bookings.models import Booking, ChatMessage, Payment
from common.testing import client_for, make_user
from notifications.models import Notification
from rides.models import SafePlace, SavedRoute
from safety.tests import RideCase

from . import actions, brain, slots

NOW = timezone.make_aware(datetime(2026, 12, 31, 14, 0))  # a Thursday


class SlotTests(SimpleTestCase):
    def test_places_times_and_wishes(self):
        for text, start, end, when, extra in (
            ('hey buddy look how many rides are on my route', None, None, None, ''),
            ('how many people are going right now', None, None, 'in the next hour', ''),
            ('rides from Multan to Lahore tomorrow morning', 'Multan', 'Lahore',
             'tomorrow in the morning', ''),
            ('sasti AC rides Multan se Lahore kal', 'Multan', 'Lahore', 'tomorrow', 'cheap ac'),
            ('Lahore ki rides dikhao', None, 'Lahore', None, ''),
            ('ملتان سے لاہور کی سستی رائیڈ دکھاؤ', 'Multan', 'Lahore', None, 'cheap'),
            ('کل لاہور کی کتنی رائیڈز ہیں', None, 'Lahore', 'tomorrow', ''),
            ('ladies only rides to DHA', None, 'DHA', None, 'women'),
            ('ghar se university ride mil sakti hai', 'home', 'university', None, ''),
            ('2 seats from vehari to multan friday 7 pm', 'Vehari', 'Multan',
             'tomorrow around 7:00 PM', 'seats'),
        ):
            with self.subTest(text):
                r = slots.read(text, NOW)
                self.assertEqual((r['from'], r['to'], r['window'] and r['window'][2]),
                                 (start, end, when))
                self.assertEqual({k for k in ('cheap', 'ac', 'women', 'seats') if r[k]},
                                 set(extra.split()))

    def test_only_details_continue_the_last_question(self):
        for text in ('and tomorrow?', 'aur kal', 'with ac', 'from Multan to Karachi', 'اور کل؟'):
            self.assertTrue(slots.is_only_details(text, NOW), text)
        for text in ('when is my next ride tomorrow', 'hello', 'cancel my ride tomorrow'):
            self.assertFalse(slots.is_only_details(text, NOW), text)

    def test_messages(self):
        for text, who, words in (
            ('tell my driver I am 5 minutes late', 'DRIVER', 'I am 5 minutes late'),
            ('please let my passengers know that I am here.', 'PASSENGER', 'I am here'),
            ('driver ko batao ke main late hoon', 'DRIVER', 'main late hoon'),
            ('sab ko bata do 10 minute late hoon', 'PASSENGER', '10 minute late hoon'),
            ('ڈرائیور کو بتا دو میں آ رہا ہوں', 'DRIVER', 'میں آ رہا ہوں'),
            ('send a message to my driver', 'DRIVER', ''),
            ('what is new', None, ''),
        ):
            self.assertEqual(actions.said_to(text), (who, words), text)

    def test_exam(self):
        """New sentences, never trained on: most are understood, hardly any wrongly."""
        exam = brain.examples(brain.EXAMS['exam'])
        self.assertFalse({t for t, _ in exam} & {t for t, _ in brain.examples()})
        first = sum(brain.classifier().predict(t)[0][0] == topic for t, topic in exam)
        self.assertGreaterEqual(first / len(exam), .85)
        wrong = [t for t, topic in exam if brain.understand(t)[0] not in ('', topic)]
        self.assertLessEqual(len(wrong) / len(exam), .1, wrong)


class LiveTests(RideCase):
    """Sara has a seat on the driver's ride A to B; Omer has none."""

    def setUp(self):
        super().setUp()
        cache.clear()
        self.o = client_for(self.omer)
        self.leave(timezone.now() + timedelta(days=1))
        self.start, self.end = (self.trip.route.stops.first(), self.trip.route.stops.last())

    def ask(self, text, client=None):
        res = (client or self.s).post('/api/v1/assistant/ask/', {'text': text})
        self.assertEqual(res.status_code, 200, res.data)
        return res.data

    def tap(self, action, client):
        """What the app does when a button is tapped."""
        res = getattr(client, action['method'].lower())(
            f'/api/v1{action["path"]}', action['data'], format='json')
        self.assertLess(res.status_code, 300, res.data)
        return res.data

    def save_route(self, user, **more):
        return SavedRoute.objects.create(**{
            'user': user, 'name': 'University', 'from_name': 'Hostel gate',
            'from_latitude': self.start.latitude, 'from_longitude': self.start.longitude,
            'to_name': 'Main campus', 'to_latitude': self.end.latitude,
            'to_longitude': self.end.longitude, **more})

    def leave(self, moment, trip=None):
        trip = trip or self.trip
        trip.departure_time = moment
        trip.save()

    # ---- live questions ----
    def test_rides_on_my_route(self):
        text = 'hey buddy look how many rides are on my route'
        r = self.ask(text, self.o)
        self.assertEqual((r['topic'], r['screen']), ('route_rides', 'saved_routes'))
        leaves = timezone.localtime() + timedelta(days=2)
        self.leave(leaves)
        self.save_route(self.omer, leave_at=time(leaves.hour, leaves.minute))
        r = self.ask(text, self.o)
        self.assertIn('"University": 1 ride in the next 7 days. 1 at your usual time', r['text'])
        self.assertEqual([x['id'] for x in r['rides']], [self.trip.id])
        # The question goes on.
        r = self.ask('and tomorrow?', self.o)
        self.assertEqual(r['topic'], 'route_rides')
        self.assertIn('"University": no ride tomorrow.', r['text'])
        # The other direction is another way.
        SavedRoute.objects.update(from_longitude=self.end.longitude,
                                  to_longitude=self.start.longitude)
        self.assertIn('no ride', self.ask(text, self.o)['text'])

    def test_a_whole_question_starts_again(self):
        self.ask('how many people are travelling now', self.o)
        r = self.ask('rides from Multan to Lahore tomorrow', self.o)
        self.assertEqual(r['topic'], 'find_rides')
        # Multan belonged to the question before.
        r = self.ask('sasti ride chahiye islamabad ke liye', self.o)
        self.assertEqual(r['topic'], 'find_rides')
        self.assertNotIn('Multan', r['text'])
        self.assertIn('Islamabad', r['text'])

    def test_people_are_only_counted(self):
        self.leave(timezone.now() + timedelta(minutes=40))
        self.save_route(self.omer)
        r = self.ask('how many people are going on the right time right now', self.o)
        self.assertEqual(r['topic'], 'route_people')
        people = 1 + self.trip.booked_seats
        self.assertIn(f'{people} people in 1 car', r['text'])
        self.assertIn(f'On "University": {people} people', r['text'])
        self.assertNotIn(self.driver.first_name, r['text'].lower())
        self.assertEqual(r['rides'], [])

    def test_find_rides(self):
        tomorrow = (timezone.localtime() + timedelta(days=1)).replace(hour=9, minute=0)
        self.leave(tomorrow)
        self.start.name, self.end.name = 'Johar Town', 'Liberty Market'
        self.start.save(), self.end.save()
        for text in ('are there rides from Johar Town to Liberty tomorrow',
                     'kal johar town se liberty koi ride hai',
                     'کل جوہر ٹاؤن سے لبرٹی کی رائیڈ ہے'):
            r = self.ask(text, self.o)
            self.assertEqual((r['topic'], [x['id'] for x in r['rides']]),
                             ('find_rides', [self.trip.id]), r['text'])
        r = self.ask('are there rides from Liberty to Johar Town tomorrow', self.o)
        self.assertEqual((r['rides'], r['screen']), ([], 'saved_routes'))
        # Another time has one.
        r = self.ask('any ride to Liberty tomorrow evening', self.o)
        self.assertIn('At other times there is 1 ride', r['text'])
        self.assertEqual(len(r['rides']), 1)
        # A place the user saved.
        SafePlace.objects.create(user=self.omer, name='Home', latitude=self.end.latitude,
                                 longitude=self.end.longitude)
        self.assertEqual(len(self.ask('rides to home tomorrow', self.o)['rides']), 1)
        # Never one's own ride, a blocked driver's, or one booked already.
        self.assertEqual(self.ask('rides to Liberty tomorrow', self.d)['rides'], [])
        self.assertEqual(self.ask('rides to Liberty tomorrow', self.s)['rides'], [])

    def test_about_me(self):
        self.assertIn('not paid for a ride', self.ask('how much did I spend')['text'])
        self.assertIn('Nobody rated you', self.ask('what is my rating')['text'])
        self.driver.driver_rating, self.driver.driver_rating_count = 4.5, 2
        self.driver.save()
        self.assertIn('4.5', self.ask('what is my rating', self.d)['text'])
        self.assertIn('checked, you can use it', self.ask('is my car approved', self.d)['text'])
        self.assertIn('no finished ride', self.ask('how many rides did I finish')['text'])
        Notification.objects.create(user=self.sara, title='Hello', message='New')
        r = self.ask('what is new')
        self.assertIn('Hello: New', r['text'])
        self.tap(r['actions'][0], self.s)
        self.assertFalse(self.sara.notifications.filter(is_read=False).exists())

    # ---- buttons ----
    def test_cancel(self):
        before = Booking.objects.get(pk=self.booking.pk).status
        r = self.ask('cancel my booking')
        self.assertEqual(Booking.objects.get(pk=self.booking.pk).status, before)  # only asked
        self.assertTrue(r['actions'][0]['sure'])
        self.tap(r['actions'][0], self.s)
        self.booking.refresh_from_db()
        self.assertEqual(self.booking.status, 'CANCELLED')
        self.assertEqual(self.ask('cancel my booking')['actions'], [])
        self.tap(self.ask('cancel my ride', self.d)['actions'][0], self.d)
        self.trip.refresh_from_db()
        self.assertEqual(self.trip.status, 'CANCELLED')
        self.assertEqual(self.ask('how do I cancel a booking', self.d)['actions'], [])

    def test_buttons_give_no_new_rights(self):
        path = self.ask('cancel my booking')['actions'][0]['path']
        self.assertEqual(self.o.post(f'/api/v1{path}').status_code, 404)

    def test_answer_a_request(self):
        Booking.objects.filter(pk=self.booking.pk).update(
            status='REQUESTED', updated_at=timezone.now())
        r = self.ask('accept the request', self.d)
        self.assertEqual([a['label'].split()[0] for a in r['actions']], ['Accept', 'Reject'])
        self.tap(r['actions'][0], self.d)
        self.booking.refresh_from_db()
        self.assertEqual(self.booking.status, 'ACCEPTED')
        r = self.ask('who are my passengers', self.d)
        self.assertIn(self.sara.full_name, r['text'])
        self.assertEqual(r['actions'], [])

    def test_bargain(self):
        self.trip.is_negotiable = True
        self.trip.save()
        Booking.objects.filter(pk=self.booking.pk).update(
            status='REQUESTED', offer_by='DRIVER', fare_per_seat=90, listed_fare_per_seat=100,
            updated_at=timezone.now())
        r = self.ask('offer 80 rupees to the driver')
        self.assertEqual([a['label'] for a in r['actions']], ['Accept Rs. 90', 'Offer Rs. 80'])
        self.tap(r['actions'][1], self.s)
        self.booking.refresh_from_db()
        self.assertEqual((self.booking.fare_per_seat, self.booking.offer_by), (80, 'PASSENGER'))

    def test_the_whole_ride(self):
        self.assertIn('opens', self.ask('show my pickup code')['text'])
        self.assertIn('30 minutes', self.ask('share my ride with my family')['text'])
        self.leave(timezone.now() + timedelta(minutes=5))
        link = self.ask('share my ride with my family')['actions'][0]
        self.assertIn('/ride/', self.tap(link, self.s)[link['show']])
        show = self.ask('show my pickup code')['actions'][0]
        code = self.tap(show, self.s)[show['show']]
        self.assertIn('pickup code', self.ask('start my ride', self.d)['text'])
        self.d.post(f'/api/v1/bookings/requests/{self.booking.id}/verify-pickup/', {'code': code})
        self.tap(self.ask('I have arrived')['actions'][0], self.s)
        self.tap(self.ask('finish my ride', self.d)['actions'][0], self.d)

        pay = self.ask('I paid the driver in cash')['actions']
        self.assertEqual([a['data']['method'] for a in pay], ['CASH'])
        self.tap(pay[0], self.s)
        self.tap(self.ask('the passenger paid me', self.d)['actions'][0], self.d)
        self.booking.refresh_from_db()
        self.assertEqual(self.booking.payment_status, 'COMPLETED')
        r = self.ask('give my driver 5 stars')
        self.assertEqual([a['data']['score'] for a in r['actions']], [5])
        self.tap(r['actions'][0], self.s)
        self.driver.refresh_from_db()
        self.assertEqual(self.driver.driver_rating, 5)
        amount = f'{Payment.objects.get().amount:,}'
        self.assertIn(f'You spent Rs. {amount} on 1 ride', self.ask('how much did I spend')['text'])
        self.assertIn('1 ride', self.ask('how many rides did I finish', self.d)['text'])

    def test_send_messages(self):
        r = self.ask('tell my driver I am 5 minutes late')
        self.assertIn('Message: "I am 5 minutes late"', r['text'])
        self.assertFalse(ChatMessage.objects.exists())
        self.tap(r['actions'][0], self.s)
        self.assertEqual(ChatMessage.objects.get().text, 'I am 5 minutes late')
        self.make_booking(self.omer, self.trip)
        r = self.ask('tell all my passengers I leave in 10 minutes', self.d)
        self.assertEqual(r['actions'][0]['label'], 'Send to 2 passengers')
        self.tap(r['actions'][0], self.d)
        self.assertEqual(ChatMessage.objects.filter(is_broadcast=True).count(), 2)
        self.assertEqual(self.ask('send a message to my driver')['actions'], [])

    def test_language(self):
        r = self.ask('change the app to urdu')
        self.assertEqual([a['data'] for a in r['actions']], [{'to': 'ur'}])

    def test_somebody_new(self):
        """Every topic works for a user without any data."""
        from . import answers
        new = make_user('new@example.com', verified=False)
        for topic in answers.TOPICS:
            self.assertTrue(answers.answer(new, topic, 'x')['text'], topic)
