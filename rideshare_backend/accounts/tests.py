import io
import os
from unittest.mock import patch

from django.core.files.uploadedfile import SimpleUploadedFile
from PIL import Image
from rest_framework.test import APITestCase

from common.testing import PASSWORD, client_for, image, make_user

from . import services
from .models import BlockedCNIC, User

REGISTER = {'first_name': 'Ali', 'email': 'ali@example.com',
            'password': PASSWORD, 'cnic': '35202-1234567-1'}


def capture_otp():
    """Patch send_otp's code generator so the test knows the code."""
    return patch.object(services, '_generate_code', return_value='123456')


class RegistrationTests(APITestCase):
    def test_full_signup_flow(self):
        with capture_otp():
            res = self.client.post('/api/v1/auth/register/', REGISTER)
        self.assertEqual(res.status_code, 201, res.data)

        # Cannot log in before verifying email
        res = self.client.post('/api/v1/auth/login/', {'email': 'ali@example.com',
                                                       'password': PASSWORD})
        self.assertEqual(res.data['code'], 'email_not_verified')

        # Wrong code
        res = self.client.post('/api/v1/auth/verify-email/', {'email': 'ali@example.com',
                                                              'otp': '000000'})
        self.assertEqual(res.data['code'], 'otp_invalid')

        # Right code -> tokens returned
        res = self.client.post('/api/v1/auth/verify-email/', {'email': 'ali@example.com',
                                                              'otp': '123456'})
        self.assertEqual(res.status_code, 200, res.data)
        self.assertIn('access', res.data)
        self.assertEqual(res.data['user']['status'], 'INCOMPLETE')
        self.assertFalse(res.data['user']['can_book'])

        # Login with email + password works now
        res = self.client.post('/api/v1/auth/login/', {'email': 'ALI@example.com',
                                                       'password': PASSWORD})
        self.assertEqual(res.status_code, 200, res.data)
        self.assertIn('refresh', res.data)

    def test_mail_server_down_then_signing_up_again(self):
        with patch('notifications.mail.send_now', side_effect=OSError('down')), \
                self.assertLogs('accounts.services', 'ERROR'):
            res = self.client.post('/api/v1/auth/register/', REGISTER)
        self.assertEqual((res.status_code, res.data['code']), (503, 'email_not_sent'))
        res = self.client.post('/api/v1/auth/register/', REGISTER)
        self.assertEqual(res.status_code, 201, res.data)

    def test_validation(self):
        bad = {**REGISTER, 'password': 'weakpass', 'cnic': '123'}
        res = self.client.post('/api/v1/auth/register/', bad)
        self.assertEqual(res.status_code, 400)
        self.assertIn('cnic', res.data)

        res = self.client.post('/api/v1/auth/register/', {**REGISTER, 'password': 'weakpassword'})
        self.assertIn('password', res.data)

    def test_banned_cnic_cannot_register(self):
        BlockedCNIC.objects.create(cnic=REGISTER['cnic'], reason='fraud')
        res = self.client.post('/api/v1/auth/register/', REGISTER)
        self.assertIn('cnic', res.data)

    def test_password_reset(self):
        make_user('sara@example.com')
        with capture_otp():
            self.client.post('/api/v1/auth/forgot-password/', {'email': 'sara@example.com'})
        res = self.client.post('/api/v1/auth/reset-password/', {
            'email': 'sara@example.com', 'otp': '123456', 'new_password': 'New#Pass123'})
        self.assertEqual(res.status_code, 200, res.data)
        res = self.client.post('/api/v1/auth/login/', {'email': 'sara@example.com',
                                                       'password': 'New#Pass123'})
        self.assertEqual(res.status_code, 200)


class ProfileTests(APITestCase):
    def setUp(self):
        self.user = User.objects.create_user(
            email='new@example.com', password=PASSWORD, first_name='New',
            cnic='35202-7654321-1', is_email_verified=True)
        self.client = client_for(self.user)

    def test_complete_and_submit_profile(self):
        res = self.client.post('/api/v1/profile/submit/')
        self.assertEqual(res.data['code'], 'profile_incomplete')
        self.assertIn('cnic_front', res.data['missing_fields'])

        # Only gender, phone and the two CNIC pictures are needed.
        res = self.client.patch('/api/v1/profile/', {
            'phone': '03001112233', 'gender': 'FEMALE',
            'cnic_front': image(), 'cnic_back': image(),
        }, format='multipart')
        self.assertEqual(res.status_code, 200, res.data)
        self.assertEqual(res.data['missing_profile_fields'], [])

        res = self.client.post('/api/v1/profile/submit/')
        self.assertEqual(res.data['status'], 'PENDING')

        # Identity documents are locked while under review
        res = self.client.patch('/api/v1/profile/', {'gender': 'MALE'})
        self.assertEqual(res.status_code, 400)
        # Contact info can still be changed
        res = self.client.patch('/api/v1/profile/', {'address': 'Model Town, Lahore'})
        self.assertEqual(res.status_code, 200)

        # Driver license pictures can be submitted while the profile is under review.
        res = self.client.patch('/api/v1/profile/', {
            'license_front': image(), 'license_back': image()}, format='multipart')
        self.assertEqual(res.data['missing_driver_fields'], [])
        res = self.client.post('/api/v1/profile/submit-driver/')
        self.assertEqual(res.data['driver_status'], 'PENDING')

        # Booking unlocks only after the admin approves the CNIC pictures.
        self.assertFalse(self.client.get('/api/v1/profile/').data['can_book'])
        admin = User.objects.create_superuser('admin@example.com', PASSWORD, first_name='Admin')
        services.verify_profile(self.user, admin)
        res = self.client.get('/api/v1/profile/')
        self.assertTrue(res.data['can_book'])
        self.assertFalse(res.data['can_offer_rides'])
        self.assertTrue(res.data['cnic_front'].startswith('http'))

    def test_bank_fields_together(self):
        res = self.client.patch('/api/v1/profile/', {'bank_name': 'HBL'})
        self.assertIn('bank_name', res.data)

    def test_large_image_rejected(self):
        # Random noise does not compress, so this PNG is well over 1 MB.
        noise = Image.frombytes('RGB', (800, 800), os.urandom(800 * 800 * 3))
        buffer = io.BytesIO()
        noise.save(buffer, 'PNG')
        big = SimpleUploadedFile('big.png', buffer.getvalue(), content_type='image/png')
        res = self.client.patch('/api/v1/profile/', {'cnic_front': big}, format='multipart')
        self.assertEqual(res.status_code, 400)
        self.assertIn('cnic_front', res.data)

    def test_ban_blocks_login(self):
        admin = User.objects.create_superuser('admin@example.com', PASSWORD, first_name='Admin')
        services.ban_user(self.user, admin, 'fake documents')
        res = self.client_class().post('/api/v1/auth/login/', {'email': 'new@example.com',
                                                               'password': PASSWORD})
        self.assertEqual(res.data['code'], 'account_banned')
        self.assertTrue(BlockedCNIC.objects.filter(cnic='35202-7654321-1').exists())

    def test_forgot_password_never_reveals_who_is_registered(self):
        first, again, unknown = (self.client_class().post(
            '/api/v1/auth/forgot-password/', {'email': email})
            for email in ('new@example.com', 'new@example.com', 'nobody@example.com'))
        self.assertEqual([first.status_code, again.status_code, unknown.status_code], [200] * 3)
        self.assertEqual(again.data, unknown.data)


class ProfilePhotoTests(APITestCase):
    def test_a_verified_person_can_change_the_photo_and_the_admin_is_told(self):
        from common.testing import client_for, image, make_user
        from safety.models import SafetyAlert
        user = make_user('photo@example.com')
        client = client_for(user)

        def send():
            return client.patch('/api/v1/profile/', {'profile_photo': image()},
                                format='multipart')
        first = send()
        self.assertEqual(first.status_code, 200, first.data)
        self.assertTrue(first.data['profile_photo'])
        alerts = SafetyAlert.objects.filter(kind='NEW_PHOTO', user=user)
        self.assertEqual(alerts.count(), 0)  # nothing was replaced
        self.assertNotEqual(send().data['profile_photo'], first.data['profile_photo'])
        send()
        self.assertEqual(alerts.count(), 1)  # one note until an admin looked
        self.assertEqual(client.patch('/api/v1/profile/', {'cnic_front': image()},
                                      format='multipart').status_code, 400)
