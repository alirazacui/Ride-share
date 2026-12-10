"""Helpers shared by the test suites."""
import io
from datetime import timedelta

from django.core.files.uploadedfile import SimpleUploadedFile
from django.utils import timezone
from PIL import Image
from rest_framework.test import APIClient

from accounts.models import User
from vehicles.models import Vehicle

PASSWORD = 'Strong#Pass1'

# Lahore: Thokar Niaz Baig -> Model Town -> Kalma Chowk -> Liberty
STOPS = [
    {'name': 'Thokar Niaz Baig', 'latitude': '31.4697', 'longitude': '74.2405'},
    {'name': 'Model Town', 'latitude': '31.4834', 'longitude': '74.3220'},
    {'name': 'Kalma Chowk', 'latitude': '31.5040', 'longitude': '74.3310'},
    {'name': 'Liberty Market', 'latitude': '31.5100', 'longitude': '74.3440'},
]


def image(name='photo.jpg', size=(10, 10)):
    buffer = io.BytesIO()
    Image.new('RGB', size, 'teal').save(buffer, 'JPEG')
    return SimpleUploadedFile(name, buffer.getvalue(), content_type='image/jpeg')


_cnic_counter = [1000000]


def make_user(email, gender=User.Gender.MALE, verified=True, driver=False):
    _cnic_counter[0] += 1
    user = User.objects.create_user(
        email=email, password=PASSWORD, first_name=email.split('@')[0],
        cnic=f'35202-{_cnic_counter[0]:07d}-1', is_email_verified=True,
        phone='03001234567', gender=gender, address='Lahore',
    )
    if verified:
        user.status = User.Status.VERIFIED
    if driver:
        user.license_front = image()
        user.license_back = image()
        user.driver_status = User.DriverStatus.VERIFIED
    user.save()
    return user


def make_vehicle(owner, seats=5, verified=True):
    return Vehicle.objects.create(
        owner=owner, company='Toyota', model_name='Corolla', plate_number=f'LEA-{owner.pk:04d}',
        vehicle_type=Vehicle.Type.FOUR_WHEELER, color='White', seats=seats,
        fuel_type=Vehicle.FuelType.PETROL, front_image=image(), registration_image=image(),
        status=Vehicle.Status.VERIFIED if verified else Vehicle.Status.PENDING,
    )


def client_for(user):
    client = APIClient()
    client.force_authenticate(user)
    return client


def future(hours=24):
    return (timezone.now() + timedelta(hours=hours)).isoformat()
