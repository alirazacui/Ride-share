from datetime import timedelta

from django.test import Client
from django.utils import timezone

from accounts.models import User
from bookings.models import Payment
from notifications.models import Notification
from safety.tests import RideCase

from . import answers, brain
from .models import Question, Ticket


class AssistantTests(RideCase):
    def ask(self, text, client=None):
        res = (client or self.s).post('/api/v1/assistant/ask/', {'text': text})
        self.assertEqual(res.status_code, 200, res.data)
        return res.data

    def test_every_topic_has_an_answer(self):
        topics = {topic for _, topic in brain.examples()}
        self.assertEqual(topics, answers.TOPICS)
        self.assertEqual(topics, set(brain.classifier().labels))
        for topic in topics:
            self.assertTrue(answers.answer(self.sara, topic)['text'])
        # Tapping a suggested question must lead to its answer.
        for topic, text in answers.CHIPS.items():
            self.assertEqual(brain.understand(text)[0], topic, text)

    def test_answers_come_from_the_database(self):
        self.assertIn('Your seat is confirmed: A to B', self.ask('meri next ride kab hai')['text'])
        self.assertIn('You drive A to B', self.ask('when is my next ride', self.d)['text'])
        self.booking.status = 'COMPLETED'
        self.booking.save()
        Payment.objects.create(booking=self.booking, amount=100, waiting_since=timezone.now())
        self.assertIn('Rs. 100 to driver', self.ask('Do I have to pay anything?')['text'])
        self.assertIn('no earnings', self.ask('how much did I earn', self.d)['text'])
        self.booking.payment_status = 'COMPLETED'
        self.booking.save()
        self.assertIn('nothing to pay', self.ask('Do I have to pay anything?')['text'])
        self.assertIn('Rs. 100', self.ask('how much did I earn', self.d)['text'])
        self.assertIn('is verified', self.ask('is my account verified')['text'])

    def test_danger_always_leads_to_sos(self):
        for text in ('driver mujhe dhamki de raha hai', 'please HELP ME', 'he has a gun zzz'):
            res = self.ask(text)
            self.assertEqual((res['topic'], res['screen']), ('sos', 'sos'))
            self.assertIn('15', res['text'])

    def test_unsure_offers_choices_and_the_team(self):
        self.assertEqual(self.ask('blorp zzz')['topic'], '')  # looks like something, is not
        res = self.ask('xqzj wvkk')
        self.assertEqual((res['topic'], res['screen']), ('', 'team'))
        self.assertTrue(res['suggestions'])
        self.assertEqual(self.s.post('/api/v1/assistant/ask/', {'text': ' '}).status_code, 400)
        url = f"/api/v1/assistant/{res['id']}/feedback/"
        self.assertEqual(self.d.post(url, {'helped': False}).status_code, 404)
        self.assertEqual(self.s.post(url, {'helped': False}).status_code, 204)
        self.assertFalse(Question.objects.get(pk=res['id']).helped)

    def test_every_spelling_gets_the_same_answer(self):
        for text in ('Ride kesy creat krein', 'How to make a ride', 'ride create कैसे करें',
                     'राइड कैसे बनाएं', 'ride bnane ka tariqa kia ha'):
            self.assertEqual(self.ask(text)['topic'], 'offer_ride', text)
        self.assertEqual(self.ask('lahor ki koi ride ha kl')['topic'], 'find_rides')
        self.assertEqual(self.ask('how many rides from Multan to Lahore')['topic'], 'find_rides')
        # The question is kept as it was written.
        self.assertTrue(Question.objects.filter(text='Ride kesy creat krein').exists())

    def test_admin_teaches_a_question(self):
        asked = Question.objects.create(user=self.sara, text='zzqx wala masla')
        url = f'/panel/assistant/{asked.id}/teach/'
        self.assertContains(self.panel.get('/panel/support/'), 'zzqx wala masla')
        self.assertEqual(Client().post(url, {'topic': 'fare'}).status_code, 302)
        self.panel.post(url, {'topic': 'nonsense'})
        asked.refresh_from_db()
        self.assertEqual(asked.right_topic, '')
        self.panel.post(url, {'topic': 'fare'})
        asked.refresh_from_db()
        self.assertEqual(asked.right_topic, 'fare')
        self.assertNotContains(self.panel.get('/panel/support/'), 'zzqx wala masla')

    def test_support_conversation(self):
        first = self.s.post('/api/v1/support/', {'text': 'Please change my name'})
        self.s.post('/api/v1/support/', {'text': 'It is Sarah'})
        ticket = Ticket.objects.get()  # one running conversation
        self.assertEqual(first.data['id'], ticket.id)
        self.assertEqual(self.d.get(f'/api/v1/support/{ticket.id}/').status_code, 404)
        self.assertContains(self.panel.get('/panel/support/'), 'It is Sarah')
        self.assertEqual(Client().post(f'/panel/support/{ticket.id}/reply/').status_code, 302)
        self.panel.post(f'/panel/support/{ticket.id}/reply/', {'text': 'Done', 'close': '1'})
        self.assertEqual(self.s.get(f'/api/v1/support/{ticket.id}/').data['messages'][-1]['text'],
                         'Done')
        note = Notification.objects.get(user=self.sara)
        self.assertEqual((note.notification_type, note.data), ('SUPPORT', {'ticket_id': ticket.id}))
        self.s.post('/api/v1/support/', {'text': 'One more thing'})
        self.assertEqual(Ticket.objects.count(), 2)


class RecommendationTests(RideCase):
    URL = '/api/v1/rides/browse/recommended/'

    def setUp(self):
        super().setUp()
        from rides.models import Route, RouteStop
        self.other = Route.objects.create(created_by=self.driver, name='Far away',
                                          total_distance_km=20, estimated_duration_minutes=40)
        for order, lng in enumerate(('74.200000', '74.410000')):
            RouteStop.objects.create(route=self.other, order=order, name=f'F{order}',
                                     latitude='31.650000', longitude=lng,
                                     distance_from_start_km=20 * order)
        leaves = (timezone.localtime() + timedelta(days=1)).replace(hour=8, minute=0)
        self.far = self.make_trip(route=self.other, departure_time=leaves)
        self.usual = self.make_trip(departure_time=leaves + timedelta(minutes=5))
        # Sara takes the A to B road every morning.
        for days in (3, 5, 8):
            past = self.make_trip(status='COMPLETED',
                                  departure_time=leaves - timedelta(days=days + 1))
            self.make_booking(self.sara, past, status='COMPLETED',
                              pickup_latitude='31.5', pickup_longitude='74.21',
                              dropoff_latitude='31.5', dropoff_longitude='74.4')

    def test_usual_ride_first_with_a_reason(self):
        res = self.s.get(self.URL).data
        self.assertTrue(res['personal'])
        self.assertEqual([r['id'] for r in res['results']], [self.usual.id, self.far.id])
        self.assertIn('On your usual way', res['results'][0]['reasons'])
        self.assertNotIn('On your usual way', res['results'][1]['reasons'])

    def test_rides_in_another_city_are_left_out(self):
        self.other.stops.update(latitude='33.600000')  # Rawalpindi, she travels in Lahore
        self.assertEqual([r['id'] for r in self.s.get(self.URL).data['results']],
                         [self.usual.id])
        self.assertEqual(len(client_get(self.omer, self.URL)['results']), 2)

    def test_new_user_and_switched_off(self):
        res = client_get(self.omer, self.URL)
        self.assertFalse(res['personal'])
        self.assertEqual(len(res['results']), 2)
        search = '/api/v1/rides/browse/?from_lat=31.50012&from_lng=74.2&to_lat=31.5&to_lng=74.41'
        self.s.get(search)
        self.s.get(search)
        self.assertEqual(str(self.sara.ride_searches.get().from_latitude), '31.500000')
        self.assertFalse(self.s.patch('/api/v1/profile/', {'personal_recommendations': False})
                         .data['personal_recommendations'])
        self.assertFalse(self.sara.ride_searches.exists())
        self.s.get(search)
        self.assertFalse(self.sara.ride_searches.exists())
        self.assertFalse(self.s.get(self.URL).data['personal'])

    def test_only_rides_the_user_may_join(self):
        self.d.post('/api/v1/blocks/', {'booking': self.booking.id})
        self.assertEqual(self.s.get(self.URL).data['results'], [])
        male = make_man()
        self.usual.gender_preference = 'FEMALE_ONLY'
        self.usual.save()
        self.assertEqual([r['id'] for r in client_get(male, self.URL)['results']], [self.far.id])


def client_get(user, url):
    from common.testing import client_for
    return client_for(user).get(url).data


def make_man():
    from common.testing import make_user
    return make_user('man@example.com', gender=User.Gender.MALE)
