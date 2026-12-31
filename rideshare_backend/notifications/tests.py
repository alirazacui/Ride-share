from unittest.mock import patch

from django.core import mail
from django.test import Client, SimpleTestCase, TestCase, override_settings
from kombu.exceptions import OperationalError

from common.cache import ForgivingRedisCache
from common.testing import make_user

from . import emails, tasks
from .mail import deliver
from .models import EmailBrand, EmailTemplate


class MailTests(TestCase):
    def test_without_a_worker_it_is_sent_at_once(self):
        deliver('Hi', 'Text', ['a@example.com'])
        self.assertEqual(mail.outbox[0].to, ['a@example.com'])

    @override_settings(REDIS_URL='redis://x')
    def test_with_a_worker_it_is_queued(self):
        with patch('notifications.mail.cache.get', return_value=1), \
                patch.object(tasks.send_email, 'apply_async') as queued:
            deliver('Hi', 'Text', ['a@example.com'], expires=300)
        self.assertEqual(queued.call_args.kwargs, {'expires': 300})
        self.assertEqual(mail.outbox, [])

    @override_settings(REDIS_URL='redis://x')
    def test_queue_breaks_down_sends_directly(self):
        with patch('notifications.mail.cache.get', return_value=1), \
                patch.object(tasks.send_email, 'apply_async', side_effect=OperationalError), \
                self.assertLogs('notifications.mail', 'ERROR'):
            deliver('Hi', 'Text', ['a@example.com'])
        self.assertEqual(len(mail.outbox), 1)


class CacheTests(SimpleTestCase):
    def test_redis_that_is_down_only_makes_it_slower(self):
        cache = ForgivingRedisCache('redis://127.0.0.1:1/9', {})
        with self.assertLogs('common.cache', 'WARNING'):
            self.assertEqual(cache.get('x', 'nothing'), 'nothing')
            self.assertTrue(cache.add('x', 1))
            cache.set('x', 1, 15)
            cache.delete('x')


class TemplateTests(TestCase):
    def setUp(self):
        self.admin = make_user('admin@example.com')
        self.admin.is_staff = True
        self.admin.save()
        self.panel = Client()
        self.panel.force_login(self.admin)

    def test_every_default_is_complete(self):
        for key, default in emails.DEFAULTS.items():
            with self.subTest(key):
                self.assertEqual(emails.unknown_values(
                    key, default.subject, default.heading, default.body), [])
                self.assertLessEqual(set(default.needs), emails.values_in(
                    default.subject, default.body))
                subject, text, html = emails.render(key, default.sample)
                for part in (subject, text, html):
                    self.assertNotRegex(part, r'\{\{|%%|\[/?(code|box|button|note)')

    def test_email_has_a_text_a_design_and_the_logo(self):
        emails.send('verify_email', ['a@example.com'],
                    {'first_name': 'Ali', 'code': '123456', 'minutes': 5})
        message = mail.outbox[0]
        self.assertIn('code is: 123456', message.body)
        self.assertIn('123456', message.alternatives[0].content)
        self.assertIn('Content-ID: <logo>', message.message().as_string())

    def test_what_users_type_cannot_become_html(self):
        html = emails.render('profile_rejected', {
            'first_name': '<img src=x onerror=1>', 'reason': 'see [button http://bad]x[/button]'})[2]
        self.assertNotIn('<img src=x', html)
        self.assertNotIn('href="http://bad"', html)

    def test_admin_changes_the_text_and_goes_back(self):
        url = '/panel/emails/verify_email/'
        self.panel.post(url, {'subject': 'Hello {{ first_name }}', 'heading': 'Hi',
                              'body': '<p>{{ code }}</p>'})
        self.assertEqual(emails.render('verify_email', {'first_name': 'Ali'})[0], 'Hello Ali')
        self.assertEqual(EmailTemplate.objects.get().updated_by, self.admin)
        self.panel.post(f'{url}reset/')
        self.assertFalse(EmailTemplate.objects.exists())

    def test_a_code_email_keeps_its_code_and_knows_its_values(self):
        url = '/panel/emails/verify_email/'
        data = {'subject': 'Hi', 'heading': 'Hi', 'body': '<p>No code</p>'}
        self.assertContains(self.panel.post(url, data), 'Please keep')
        data['body'] = '{{ code }} {{ password }}'
        self.assertContains(self.panel.post(url, data), 'no value called')
        self.assertFalse(EmailTemplate.objects.exists())

    def test_switching_an_email_off(self):
        self.panel.post('/panel/emails/ride_cancelled/', {'subject': 'x', 'heading': 'x',
                                                          'body': 'x'})
        self.assertFalse(emails.send('ride_cancelled', ['a@example.com'], {}))
        self.assertEqual(mail.outbox, [])

    def test_a_whole_page_of_your_own(self):
        template = EmailTemplate(key='profile_verified', subject='x', heading='x',
                                 body='<html><style>b{}</style><b>{{ first_name }}</b></html>')
        _, text, html = emails.render('profile_verified', {'first_name': 'Ali'}, template)
        self.assertEqual(html, '<html><style>b{}</style><b>Ali</b></html>')
        self.assertNotIn('b{}', text)

    def test_preview_uses_the_unsaved_design(self):
        res = self.panel.post('/panel/emails/preview/verify_email/', {
            'design': 'CLEAN', 'primary': '#123456', 'accent': '#abcdef', 'name': 'Our App',
            'tagline': '', 'footer': ''})
        self.assertContains(res, 'Our App')
        self.assertContains(res, '#123456')
        self.assertFalse(EmailBrand.objects.exists())

    def test_pages_and_test_email_are_for_staff(self):
        self.assertContains(self.panel.get('/panel/emails/'), 'Sign-up code')
        self.panel.post('/panel/emails/verify_email/test/')
        self.assertEqual(mail.outbox[0].to, [self.admin.email])
        self.assertEqual(self.panel.get('/panel/emails/nothing/').status_code, 404)
        self.assertEqual(Client().get('/panel/emails/').status_code, 302)
