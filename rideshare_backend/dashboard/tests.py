from django.core.cache import cache
from django.test import TestCase
from django.urls import reverse

from accounts.models import BlockedCNIC, User, VerificationLog
from common.testing import PASSWORD, STOPS, client_for, future, image, make_user, make_vehicle
from rides.models import FareSettings, Trip
from vehicles.models import Vehicle


class PanelTests(TestCase):
    def tearDown(self):
        cache.clear()  # fare settings are cached; don't leak changes into other tests

    def setUp(self):
        self.admin = User.objects.create_superuser('admin@example.com', PASSWORD, first_name='Tariq')
        self.client.force_login(self.admin)
        self.pending = make_user('ayesha@example.com', gender='FEMALE', verified=False)
        self.pending.status = User.Status.PENDING
        self.pending.cnic_front = image()
        self.pending.cnic_back = image()
        self.pending.save()

    def test_login_required_and_staff_only(self):
        self.client.logout()
        res = self.client.get(reverse('dashboard:overview'))
        self.assertRedirects(res, f"{reverse('dashboard:login')}?next=/panel/")

        # A normal user cannot sign in to the panel.
        res = self.client.post(reverse('dashboard:login'),
                               {'username': 'ayesha@example.com', 'password': PASSWORD})
        self.assertContains(res, 'not an admin')

        res = self.client.post(reverse('dashboard:login'),
                               {'username': 'admin@example.com', 'password': PASSWORD})
        self.assertRedirects(res, reverse('dashboard:overview'))

    def test_every_page_renders(self):
        driver = make_user('driver@example.com', driver=True)
        vehicle = make_vehicle(driver)
        trip_id = client_for(driver).post('/api/v1/rides/mine/', {
            'vehicle': vehicle.id, 'departure_time': future(), 'total_seats': 3,
            'stops': STOPS}, format='json').data['id']
        BlockedCNIC.objects.create(cnic='42101-1234567-1', reason='Forged', blocked_by=self.admin)
        pages = [
            ('dashboard:overview', []), ('dashboard:users', []), ('dashboard:vehicles', []),
            ('dashboard:rides', []), ('dashboard:bookings', []), ('dashboard:blacklist', []),
            ('dashboard:settings', []), ('dashboard:reports', []),
            ('dashboard:user', [self.pending.pk]), ('dashboard:ride', [trip_id]),
        ]
        for name, args in pages:
            res = self.client.get(reverse(name, args=args))
            self.assertEqual(res.status_code, 200, name)
        res = self.client.get(reverse('dashboard:overview'))
        self.assertContains(res, 'Mobility &amp; Verification')
        self.assertContains(res, self.pending.full_name)
        self.assertContains(res, '42101-1234567-1')
        # Global search: a ride number opens the ride.
        self.assertRedirects(self.client.get('/panel/search/?q=%23' + str(trip_id)),
                             reverse('dashboard:ride', args=[trip_id]))

    def test_verify_reject_ban(self):
        url = lambda action: reverse('dashboard:user-action', args=[self.pending.pk, action])  # noqa: E731
        # Reject needs a reason.
        self.client.post(url('reject'), {'reason': ''})
        self.pending.refresh_from_db()
        self.assertEqual(self.pending.status, User.Status.PENDING)

        self.client.post(url('verify'))
        self.pending.refresh_from_db()
        self.assertEqual(self.pending.status, User.Status.VERIFIED)
        self.assertTrue(VerificationLog.objects.filter(user=self.pending, admin=self.admin,
                                                       action='VERIFY').exists())

        self.client.post(url('ban'), {'reason': 'Forged CNIC'})
        self.pending.refresh_from_db()
        self.assertEqual(self.pending.status, User.Status.BANNED)
        self.assertTrue(BlockedCNIC.objects.filter(cnic=self.pending.cnic).exists())

        # GET must not change anything.
        self.assertEqual(self.client.get(url('unban')).status_code, 405)

    def test_blacklist_add_and_remove(self):
        # Blacklisting an existing user's CNIC bans the account.
        self.client.post(reverse('dashboard:blacklist'),
                         {'cnic': self.pending.cnic, 'reason': 'Harassment'})
        self.pending.refresh_from_db()
        self.assertEqual(self.pending.status, User.Status.BANNED)

        self.client.post(reverse('dashboard:blacklist'), {'cnic': '61101-7782190-5', 'reason': 'Fraud'})
        entry = BlockedCNIC.objects.get(cnic='61101-7782190-5')
        res = self.client.post(reverse('dashboard:blacklist'), {'cnic': 'bad', 'reason': 'x'})
        self.assertContains(res, 'XXXXX-XXXXXXX-X')

        self.client.post(reverse('dashboard:blacklist-remove', args=[entry.pk]))
        self.assertFalse(BlockedCNIC.objects.filter(cnic='61101-7782190-5').exists())

    def test_vehicle_approval(self):
        driver = make_user('d2@example.com', driver=True)
        vehicle = make_vehicle(driver, verified=False)
        self.client.post(reverse('dashboard:vehicle-action', args=[vehicle.pk, 'reject']), {'reason': ''})
        vehicle.refresh_from_db()
        self.assertEqual(vehicle.status, Vehicle.Status.PENDING)
        self.client.post(reverse('dashboard:vehicle-action', args=[vehicle.pk, 'verify']))
        vehicle.refresh_from_db()
        self.assertEqual(vehicle.status, Vehicle.Status.VERIFIED)

    def test_fare_settings_update(self):
        data = {f.name: getattr(FareSettings.load(), f.name) for f in FareSettings._meta.fields
                if f.name not in ('id', 'updated_at')}
        data['fuel_price_per_litre'] = 280
        res = self.client.post(reverse('dashboard:settings'), data)
        self.assertRedirects(res, reverse('dashboard:settings'))
        self.assertEqual(FareSettings.load().fuel_price_per_litre, 280)
