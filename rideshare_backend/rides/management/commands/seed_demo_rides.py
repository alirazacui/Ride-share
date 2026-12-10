"""
Fill the database with demo drivers, vehicles and upcoming rides so the app
has something to show while testing.

    python manage.py seed_demo_rides          # create (replaces old demo data)
    python manage.py seed_demo_rides --clear  # remove all demo data

Demo accounts use @demo.rideshare.local emails and can log in with
password Demo#Pass1 (useful to test the driver side of bookings).
"""
import io
from datetime import timedelta

from django.core.files.base import ContentFile
from django.core.management.base import BaseCommand
from django.db import transaction
from django.utils import timezone
from PIL import Image, ImageDraw, ImageFont

from accounts.models import User
from rides import services
from rides.models import Route, Trip
from vehicles.models import Vehicle

DEMO_DOMAIN = 'demo.rideshare.local'
DEMO_PASSWORD = 'Demo#Pass1'

# name -> (lat, lng)
PLACES = {
    # Lahore
    'Johar Town': (31.4697, 74.2728), 'Emporium Mall': (31.4672, 74.2660),
    'Model Town': (31.4834, 74.3220), 'Kalma Chowk': (31.5040, 74.3310),
    'Liberty Market': (31.5100, 74.3440), 'Gulberg III (MM Alam Road)': (31.5135, 74.3490),
    'DHA Phase 5': (31.4620, 74.4080), 'Fortress Stadium': (31.5300, 74.3640),
    'Thokar Niaz Baig': (31.4697, 74.2405), 'Mall Road': (31.5560, 74.3400),
    'Bahria Town Lahore': (31.3700, 74.1850), 'Wapda Town': (31.4320, 74.2650),
    'Township': (31.4500, 74.3080), 'Packages Mall': (31.4710, 74.3560),
    # Islamabad / Rawalpindi
    'Bahria Town Phase 7': (33.5330, 73.1140), 'Faizabad': (33.6620, 73.0840),
    'Blue Area': (33.7100, 73.0600), 'Saddar Rawalpindi': (33.5950, 73.0500),
    'G-9 Markaz': (33.6880, 73.0310), 'F-10 Markaz': (33.6950, 73.0140),
    'NUST H-12': (33.6430, 72.9900),
}

DRIVERS = [
    # key, first, last, gender, rating, rating count, vehicle
    ('hamza', 'Hamza', 'Tariq', 'MALE', 4.9, 128,
     dict(company='Honda', model_name='City', model_year=2021, color='White', seats=5,
          vehicle_type='FW', fuel_type='PETROL', has_ac=True, plate_number='LEA-2101')),
    ('ayesha', 'Ayesha', 'Khan', 'FEMALE', 5.0, 64,
     dict(company='Suzuki', model_name='Cultus', model_year=2022, color='Silver', seats=5,
          vehicle_type='FW', fuel_type='PETROL', has_ac=True, plate_number='LEB-2202')),
    ('bilal', 'Bilal', 'Ahmed', 'MALE', 4.8, 91,
     dict(company='Toyota', model_name='Yaris', model_year=2023, color='Grey', seats=5,
          vehicle_type='FW', fuel_type='HYBRID', has_ac=True, plate_number='LEC-2303')),
    ('usman', 'Usman', 'Ali', 'MALE', 4.6, 37,
     dict(company='Honda', model_name='CD 70', model_year=2020, color='Red', seats=2,
          vehicle_type='TW', fuel_type='PETROL', has_ac=False, plate_number='LED-2004')),
    ('mahnoor', 'Mahnoor', 'Fatima', 'FEMALE', 4.9, 52,
     dict(company='Suzuki', model_name='Alto', model_year=2022, color='Blue', seats=4,
          vehicle_type='FW', fuel_type='PETROL', has_ac=True, plate_number='ICT-2205')),
    ('saad', 'Saad', 'Hussain', 'MALE', 4.7, 45,
     dict(company='Kia', model_name='Picanto', model_year=2021, color='Black', seats=4,
          vehicle_type='FW', fuel_type='PETROL', has_ac=True, plate_number='ICT-2106')),
]

# driver, stops, hours from now, seats, gender rule, negotiable, notes
TRIPS = [
    ('hamza', ['Johar Town', 'Kalma Chowk', 'Liberty Market', 'Gulberg III (MM Alam Road)'],
     2, 3, 'ANY', False, 'Daily office commute. Chilled AC, no smoking.'),
    ('ayesha', ['Wapda Town', 'Johar Town', 'Model Town', 'Gulberg III (MM Alam Road)'],
     4, 3, 'FEMALE_ONLY', False, 'Women-only ride to Gulberg offices.'),
    ('bilal', ['DHA Phase 5', 'Fortress Stadium', 'Mall Road'], 20, 3, 'ANY', True,
     'Quiet ride, fare negotiable for regular riders.'),
    ('usman', ['Township', 'Model Town', 'Kalma Chowk'], 1, 1, 'MALE_ONLY', False,
     'Bike ride, helmet provided.'),
    ('hamza', ['Gulberg III (MM Alam Road)', 'Liberty Market', 'Emporium Mall', 'Johar Town'],
     10, 3, 'ANY', False, 'Evening return trip.'),
    ('mahnoor', ['Bahria Town Phase 7', 'Faizabad', 'Blue Area'], 3, 2, 'FEMALE_ONLY', False,
     'Expressway route, women only.'),
    ('bilal', ['Thokar Niaz Baig', 'Johar Town', 'Model Town', 'Packages Mall', 'DHA Phase 5'],
     26, 4, 'ANY', True, ''),
    ('usman', ['Bahria Town Lahore', 'Thokar Niaz Baig', 'Johar Town'], 30, 1, 'ANY', False, ''),
    ('saad', ['Saddar Rawalpindi', 'Faizabad', 'G-9 Markaz', 'F-10 Markaz'], 5, 3, 'ANY', True,
     'University students welcome.'),
    ('saad', ['NUST H-12', 'G-9 Markaz', 'Blue Area'], 28, 3, 'ANY', False, ''),
]

COLORS = ['#055842', '#12826C', '#8E244D', '#5E2D00', '#004337', '#713700']


def _png(draw_fn, size):
    image = Image.new('RGB', size, '#E6F4F1')
    draw_fn(ImageDraw.Draw(image), image)
    buffer = io.BytesIO()
    image.save(buffer, 'JPEG', quality=80)
    return ContentFile(buffer.getvalue(), name='demo.jpg')


def _font(size):
    try:
        return ImageFont.truetype('DejaVuSans-Bold.ttf', size)
    except OSError:
        return ImageFont.load_default()


def avatar(initials, color):
    def draw(d, img):
        d.ellipse((0, 0, *img.size), fill=color)
        d.text((img.size[0] / 2, img.size[1] / 2), initials, fill='white',
               font=_font(90), anchor='mm')
    return _png(draw, (240, 240))


def placeholder(text):
    def draw(d, img):
        d.rectangle((12, 12, img.size[0] - 12, img.size[1] - 12), outline='#055842', width=6)
        d.text((img.size[0] / 2, img.size[1] / 2), text, fill='#055842', font=_font(44),
               anchor='mm')
    return _png(draw, (640, 400))


class Command(BaseCommand):
    help = 'Create demo drivers, vehicles and upcoming rides (for testing the app).'

    def add_arguments(self, parser):
        parser.add_argument('--clear', action='store_true', help='Only remove demo data.')

    def handle(self, *args, **options):
        self._clear()
        if options['clear']:
            self.stdout.write(self.style.SUCCESS('Demo data removed.'))
            return
        with transaction.atomic():
            drivers = {key: self._driver(i, key, *rest) for i, (key, *rest) in enumerate(DRIVERS)}
            for driver_key, stops, hours, seats, gender, negotiable, notes in TRIPS:
                self._trip(drivers[driver_key], stops, hours, seats, gender, negotiable, notes)
        self.stdout.write(self.style.SUCCESS(
            f'Created {len(DRIVERS)} demo drivers and {len(TRIPS)} upcoming rides.\n'
            f'Driver logins: <name>@{DEMO_DOMAIN} / {DEMO_PASSWORD}  (e.g. hamza@{DEMO_DOMAIN})'))

    def _clear(self):
        demo_users = User.objects.filter(email__endswith=f'@{DEMO_DOMAIN}')
        Trip.objects.filter(driver__in=demo_users).delete()
        Route.objects.filter(created_by__in=demo_users).delete()
        Vehicle.objects.filter(owner__in=demo_users).delete()
        demo_users.delete()

    def _driver(self, index, key, first, last, gender, rating, count, vehicle):
        now = timezone.now()
        user = User.objects.create_user(
            email=f'{key}@{DEMO_DOMAIN}', password=DEMO_PASSWORD,
            first_name=first, last_name=last, cnic=f'35202-99000{index:02d}-{index % 10}',
            is_email_verified=True, phone=f'0300{index:07d}', gender=gender,
            status=User.Status.VERIFIED, verified_at=now, submitted_at=now,
            driver_status=User.DriverStatus.VERIFIED, driver_verified_at=now,
            driver_rating=rating, driver_rating_count=count,
        )
        initials = f'{first[0]}{last[0]}'
        user.profile_photo.save('avatar.jpg', avatar(initials, COLORS[index % len(COLORS)]),
                                save=False)
        for field in ('cnic_front', 'cnic_back', 'license_front', 'license_back'):
            getattr(user, field).save(f'{field}.jpg', placeholder(f'DEMO {field}'), save=False)
        user.save()

        car = Vehicle(owner=user, status=Vehicle.Status.VERIFIED, **vehicle)
        car.front_image.save('front.jpg', placeholder(f'{vehicle["company"]} {vehicle["model_name"]}'),
                             save=False)
        car.registration_image.save('papers.jpg', placeholder('DEMO PAPERS'), save=False)
        car.save()
        user.demo_vehicle = car
        return user

    def _trip(self, driver, stop_names, hours, seats, gender, negotiable, notes):
        vehicle = driver.demo_vehicle
        stops = [{'name': name, 'latitude': PLACES[name][0], 'longitude': PLACES[name][1]}
                 for name in stop_names]
        route = services.save_route(driver, stops)
        fare = services.suggested_fare(route.total_distance_km, vehicle)
        departure = (timezone.now() + timedelta(hours=hours)).replace(second=0, microsecond=0)
        departure = departure.replace(minute=(departure.minute // 15) * 15)
        Trip.objects.create(
            driver=driver, vehicle=vehicle, route=route, departure_time=departure,
            total_seats=min(seats, vehicle.passenger_seats),
            available_seats=min(seats, vehicle.passenger_seats),
            gender_preference=gender, suggested_fare_per_seat=fare, fare_per_seat=fare,
            is_negotiable=negotiable, notes=notes,
        )
