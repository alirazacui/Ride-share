from datetime import datetime

from django.test import SimpleTestCase
from django.utils import timezone

from safety.tests import RideCase

from .ride_request import read

NOW = timezone.make_aware(datetime(2026, 12, 31, 14, 0))  # a Thursday


class ReadTests(SimpleTestCase):
    def check(self, text, start, end, when, seats):
        r = read(text, NOW)
        got = r['departure'] and datetime.fromisoformat(r['departure']).strftime('%d %H:%M')
        self.assertEqual((r['from'], r['to'], got, r['seats']), (start, end, when, seats), text)

    def test_sentences(self):
        for row in [
            ('create a ride from Johar Town to Liberty Market tomorrow at 8 am with 3 seats',
             'Johar Town', 'Liberty Market', '01 08:00', 3),
            ('kal subah 8 baje Johar Town se Liberty ki ride bana do 3 seats',
             'Johar Town', 'Liberty', '01 08:00', 3),
            ('Multan se Lahore ride bana do', 'Multan', 'Lahore', None, None),
            ('post a ride for me today at 6 pm', None, None, '31 18:00', None),
            ('make a ride to Gulberg from DHA Phase 5 on saturday 7:30 pm, two seats',
             'DHA Phase 5', 'Gulberg', '02 19:30', 2),
            ('shaam sarhe 5 baje', None, None, '31 17:30', None),
            ('raat 10 baje', None, None, '31 22:00', None),
            ('raat 12 baje', None, None, '01 00:00', None),
            ('dopahar 1 baje parson', None, None, '02 13:00', None),
            ('at 9', None, None, '31 21:00', None),
            ('9 baje', None, None, '31 21:00', None),
            ('15:45', None, None, '31 15:45', None),
            ('8 am', None, None, '01 08:00', None),          # today it has passed
            ('today 8 am', None, None, None, None),            # ask again, never guess
            ('کل صبح آٹھ بجے جوہر ٹاؤن سے لبرٹی کی رائڈ بنا دو تین سیٹیں',
             'جوہر ٹاؤن', 'لبرٹی', '01 08:00', 3),
            ('شام ۵ بجے', None, None, '31 17:00', None),
            ('create a ride for me', None, None, None, None),
            ('99 seats at 45:99', None, None, None, None),
        ]:
            with self.subTest(row[0]):
                self.check(*row)


class CreateRideTests(RideCase):
    def test_the_assistant_starts_a_ride_only_for_drivers(self):
        url = '/api/v1/assistant/ask/'
        text = {'text': 'create a ride from Johar Town to Liberty tomorrow at 8 am'}
        r = self.d.post(url, text).data
        self.assertEqual((r['topic'], r['screen']), ('create_ride', 'create'), r)
        self.assertEqual(r['ride']['from'], 'Johar Town')
        r = self.s.post(url, text).data
        self.assertEqual(r['screen'], 'offer')
        self.assertNotIn('ride', r)
        r = self.d.post('/api/v1/assistant/ride-details/', {'text': 'kal 7 baje subah'}).data
        self.assertIn('T07:00', r['departure'])

    def test_urdu(self):
        for text, topic in (('میری اگلی رائڈ کب ہے؟', 'next_ride'), ('پاس ورڈ بھول گیا ہوں', 'password'),
                            ('ڈرائیور مجھے دھمکی دے رہا ہے', 'sos')):
            self.assertEqual(self.s.post('/api/v1/assistant/ask/', {'text': text}).data['topic'],
                             topic)
