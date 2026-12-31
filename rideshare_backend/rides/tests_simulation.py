from io import StringIO
from unittest.mock import patch

from django.core.management import CommandError, call_command
from django.db import connection
from django.test import TestCase

from accounts.models import User
from bookings.models import Booking
from common.testing import make_user

from .models import Trip


class SimulationTests(TestCase):
    """The made-up city may never touch real data."""

    def simulate(self, name):
        with patch.dict(connection.settings_dict, NAME=name):
            call_command('simulate_city', users=60, stdout=StringIO())

    def test_refuses_a_normal_database(self):
        with self.assertRaisesMessage(CommandError, 'simulation'):
            self.simulate('rideshare')
        self.assertFalse(User.objects.exists())

    def test_refuses_a_database_with_people(self):
        make_user('real@x.pk')
        with self.assertRaisesMessage(CommandError, 'already has people'):
            self.simulate('my_simulation')

    def test_makes_people_rides_and_choices(self):
        self.simulate('my_simulation')
        self.assertEqual(User.objects.count(), 60)
        # .invalid can never receive an email.
        self.assertFalse(User.objects.exclude(email__endswith='.invalid').exists())
        self.assertGreater(Trip.objects.count(), 20)
        for trip in Trip.objects.all():
            self.assertGreaterEqual(trip.available_seats, 0)
        self.assertTrue(all(b.number_of_seats >= 1 for b in Booking.objects.all()))

