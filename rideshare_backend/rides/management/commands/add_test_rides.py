"""
Adds test rides between two moments, driven and booked by verified test people.

    scripts/add_rides.sh             asks for the dates, times and number of rides
    scripts/add_rides.sh --clear     removes all test people and their rides

Run it as often as you like: the test people are made once and used again, and nobody
gets two rides at the same time. Real accounts are never changed and nobody is notified.
Every test person can both drive and book. Log in as
person1@test.rideshare.invalid with DEMO_PASSWORD from seed_demo_rides.py.
"""
import random
import time
from bisect import bisect_left
from collections import Counter, defaultdict
from datetime import datetime, timedelta
from decimal import Decimal

from django.contrib.auth.hashers import make_password
from django.core.files.storage import default_storage
from django.core.management.base import BaseCommand, CommandError
from django.db import connection, transaction
from django.utils import timezone

from accounts.models import User
from bookings.models import Booking
from common.geo import haversine_km
from common.test_people import DOMAIN
from rides import services
from rides.models import Route, RouteStop, Trip
from rides.test_roads import Roads
from vehicles.models import Vehicle

from .seed_demo_rides import COLORS, DEMO_PASSWORD, avatar, placeholder

FOLDER = 'test_people'
MEN = ('Ali', 'Ahmed', 'Hamza', 'Usman', 'Bilal', 'Hassan', 'Umar', 'Zain', 'Fahad', 'Saad')
WOMEN = ('Ayesha', 'Fatima', 'Zainab', 'Maryam', 'Hira', 'Sana', 'Iqra', 'Noor', 'Amna', 'Rabia')
FAMILY = ('Khan', 'Malik', 'Butt', 'Sheikh', 'Raza', 'Iqbal', 'Hussain', 'Qureshi', 'Mirza')
PAINT = ('White', 'Silver', 'Black', 'Grey', 'Blue', 'Red')
CARS = (  # company, model, type, seats, fuel, how common
    ('Suzuki', 'Alto', 'FW', 4, 'PETROL', 20), ('Suzuki', 'Cultus', 'FW', 5, 'PETROL', 15),
    ('Toyota', 'Corolla', 'FW', 5, 'PETROL', 20), ('Honda', 'City', 'FW', 5, 'PETROL', 15),
    ('Honda', 'Civic', 'FW', 5, 'PETROL', 8), ('Toyota', 'Aqua', 'FW', 5, 'HYBRID', 6),
    ('Honda', 'CD 70', 'TW', 2, 'PETROL', 10), ('Toyota', 'Hiace', 'VAN', 14, 'DIESEL', 6),
)
# city: (share of the people, places). Positions from OpenStreetMap, except V Chowk, which is
# not on the map: it stands where Multan Road meets Club Road.
CITIES = {
    'Multan': (24, {
        'Multan Cantt': (30.1870, 71.4430), 'BZU Multan': (30.2716, 71.5073),
        'Chowk Kumharanwala': (30.2099, 71.5142), 'Ghanta Ghar Multan': (30.1980, 71.4690),
        'Gulgasht Colony': (30.2423, 71.4845), 'Vehari Chowk': (30.1720, 71.5010),
        'Shah Rukn-e-Alam Colony': (30.1990, 71.5110), 'Multan Airport': (30.2030, 71.4190),
        'DHA Multan': (30.2800, 71.5250), 'Nishtar Hospital': (30.2040, 71.4460),
        'Chungi No 9': (30.2180, 71.4660), 'Qasim Bela': (30.1919, 71.3991)}),
    'Lahore': (22, {
        'Johar Town': (31.4697, 74.2728), 'Model Town': (31.4834, 74.3220),
        'Kalma Chowk': (31.5040, 74.3310), 'Liberty Market': (31.5100, 74.3440),
        'DHA Phase 5': (31.4620, 74.4080), 'Fortress Stadium': (31.5300, 74.3640),
        'Thokar Niaz Baig': (31.4697, 74.2405), 'Mall Road': (31.5560, 74.3400),
        'Bahria Town Lahore': (31.3760, 74.1653), 'Wapda Town': (31.4320, 74.2650),
        'Township': (31.4565, 74.3200), 'Lahore Airport': (31.5153, 74.4236)}),
    'Islamabad': (14, {
        'Bahria Town Phase 7': (33.5330, 73.1140), 'Faizabad': (33.6620, 73.0840),
        'Blue Area': (33.7100, 73.0600), 'Saddar Rawalpindi': (33.5950, 73.0500),
        'G-9 Markaz': (33.6880, 73.0310), 'F-10 Markaz': (33.6950, 73.0140),
        'NUST H-12': (33.6430, 72.9900), 'Bhara Kahu': (33.7400, 73.1800),
        'DHA Phase 2 Islamabad': (33.5270, 73.1600)}),
    'Karachi': (16, {
        'Saddar Karachi': (24.8600, 67.0200), 'Clifton': (24.8130, 67.0300),
        'Gulshan-e-Iqbal': (24.9067, 67.0986), 'North Nazimabad': (24.9420, 67.0440),
        'Karachi Airport': (24.9010, 67.1680), 'Malir Cantt': (24.9430, 67.2060),
        'Korangi Crossing': (24.8150, 67.1130), 'Tariq Road': (24.8720, 67.0600),
        'University of Karachi': (24.9400, 67.1200), 'DHA Phase 6 Karachi': (24.7950, 67.0640)}),
    'Vehari': (10, {
        'V Chowk Vehari': (30.0440, 72.3439), 'Peer Murad Vehari': (30.0352, 72.3129),
        'COMSATS Vehari': (30.0320, 72.3163), 'Vehari Bus Stand': (30.0479, 72.3609),
        'Gol Chowk Vehari': (30.0418, 72.3529), 'Peoples Colony Vehari': (30.0377, 72.3319),
        'Vehari Railway Station': (30.0449, 72.3501), 'Faisal Town Vehari': (30.0390, 72.3416),
        'Hasilpur Road Vehari': (30.0458, 72.3657), 'Burewala Road Vehari': (30.0540, 72.3751)}),
    'Faisalabad': (6, {
        'Allied Hospital Faisalabad': (31.4492, 73.0815), 'Madina Town': (31.4162, 73.1203),
        'GC University Faisalabad': (31.4172, 73.0701), 'Samanabad': (31.3873, 73.0676),
        'Allama Iqbal Colony': (31.3855, 73.0799), 'Kohinoor Chowk': (31.4129, 73.1138),
        'Chiniot Bazar': (31.4208, 73.0789), 'Daewoo Faisalabad': (31.4478, 73.0793)}),
    'Bahawalpur': (4, {
        'Islamia University Bahawalpur': (29.3981, 71.6910), 'Fawara Chowk': (29.3909, 71.6716),
        'Bahawal Victoria Hospital': (29.3901, 71.6820), 'Green Town Chowk': (29.3792, 71.7025),
        'Lari Adda Bahawalpur': (29.4076, 71.6772), 'Model Town B': (29.3986, 71.6639),
        'Bahawalpur Railway Station': (29.4030, 71.6523)}),
    'Sahiwal': (4, {
        'Farid Town Sahiwal': (30.6766, 73.0823), 'Sadar Chowk Sahiwal': (30.6635, 73.1077),
        'Pakpattan Chowk Sahiwal': (30.6538, 73.1188), 'Kaleem Town': (30.6975, 73.1098),
        'Daewoo Sahiwal': (30.6293, 73.0942), 'College Chowk Sahiwal': (30.6731, 73.0925)}),
    'Khanewal': (4, {
        'Khanewal Junction': (30.3097, 71.9298), 'DHQ Khanewal': (30.2819, 71.9145),
        'Awan Chowk Khanewal': (30.2863, 71.9321), 'Azizabad Khanewal': (30.2855, 71.9021),
        'Jamia Masjid Chowk': (30.2981, 71.9210), 'Chak 91/10-R': (30.2620, 71.9387)}),
}
TOWNS = {
    'Qadirpur Ran': (30.2923, 71.6722), 'Kacha Khuh': (30.3753, 72.1421),
    'Mian Channu': (30.4389, 72.3551), 'Iqbal Nagar': (30.4672, 72.4570),
    'Chichawatni': (30.5317, 72.6914), 'Okara': (30.8091, 73.4493),
    'Renala Khurd': (30.8783, 73.5999), 'Pattoki': (31.0212, 73.8530),
    'Phool Nagar': (31.2045, 73.9404), 'Tiba Sultanpur': (29.9748, 71.8782),
    'Burewala': (30.1588, 72.6797), 'Arifwala': (30.2945, 73.0589),
    'Pakpattan': (30.3423, 73.3892), 'Mailsi': (29.7989, 72.1782),
    'Kahror Pacca': (29.6242, 71.9168), 'Lodhran': (29.5390, 71.6344), 'Lar': (30.0126, 71.4841),
    'Gojra': (31.1482, 72.6859), 'Toba Tek Singh': (30.9777, 72.4861),
    'Pir Mahal': (30.7655, 72.4344), 'Kabirwala': (30.4034, 71.8693),
    'Shahkot': (31.5781, 73.4766), 'Sharaqpur': (31.4616, 74.0966),
    'Gujranwala': (32.1525, 74.1934), 'Gujrat': (32.5687, 74.0715), 'Jhelum': (32.9292, 73.7259),
    'Nooriabad': (25.1632, 67.8081), 'Hyderabad': (25.4075, 68.3613),
}
# Roads between cities, with the towns on the way. Rides go in both directions and may
# start and end anywhere on the road.
ROADS = (
    ('Multan', 'Tiba Sultanpur', 'Vehari', 'Burewala', 'Arifwala', 'Pakpattan'),
    ('Multan', 'Qadirpur Ran', 'Khanewal', 'Kacha Khuh', 'Mian Channu', 'Iqbal Nagar',
     'Chichawatni', 'Sahiwal', 'Okara', 'Renala Khurd', 'Pattoki', 'Phool Nagar', 'Lahore'),
    ('Vehari', 'Burewala', 'Chichawatni', 'Sahiwal', 'Okara', 'Pattoki', 'Lahore'),
    ('Vehari', 'Kacha Khuh', 'Khanewal'),
    ('Vehari', 'Mailsi', 'Kahror Pacca', 'Lodhran', 'Bahawalpur'),
    ('Multan', 'Lar', 'Lodhran', 'Bahawalpur'),
    ('Faisalabad', 'Gojra', 'Toba Tek Singh', 'Pir Mahal', 'Kabirwala', 'Multan'),
    ('Faisalabad', 'Shahkot', 'Sharaqpur', 'Lahore'),
    ('Lahore', 'Gujranwala', 'Gujrat', 'Jhelum', 'Islamabad'),
    ('Karachi', 'Nooriabad', 'Hyderabad'),
)
# Left out of long journeys.
SMALL_TOWNS = {'Qadirpur Ran', 'Kacha Khuh', 'Iqbal Nagar', 'Renala Khurd', 'Phool Nagar'}
BETWEEN_CITIES = .35  # share of the rides, when both kinds are wanted
ROAD_KMH = 65
# How many rides leave in each hour of the day, compared with each other.
BUSY = (1, 1, 1, 1, 2, 5, 12, 30, 34, 20, 12, 10, 12, 14, 14, 16, 24, 32, 26, 16, 10, 7, 4, 2)
STEP = 5  # minutes between possible departure times
FORMATS = ('%d-%m-%Y', '%Y-%m-%d', '%d/%m/%Y')
MOST = 50_000
KINDS = {'1': 0, '2': 1, '3': BETWEEN_CITIES}  # share of the rides between cities


def moment(text, end=False):
    """'05-01-2027 08:30', or only the date: from its first or until its last minute."""
    text = ' '.join(text.split())
    for day in FORMATS:
        for clock in ('', ' %H:%M', ' %I:%M %p'):
            try:
                found = datetime.strptime(text, day + clock)
            except ValueError:
                continue
            if not clock and end:
                found = found.replace(hour=23, minute=59)
            return timezone.make_aware(found)
    raise ValueError('Write it like 05-01-2027 08:30 (day-month-year hour:minute).')


def number(low, high):
    def read(text):
        if not text.isdigit() or not low <= int(text) <= high:
            raise ValueError(f'Write a number from {low} to {high}.')
        return int(text)
    return read


def kind(text):
    if text not in KINDS:
        raise ValueError('Write 1, 2 or 3.')
    return KINDS[text]


def cities(text):
    """'vehari, multan' -> ['Vehari', 'Multan']; 'all' -> every city."""
    if text.strip().lower() == 'all':
        return list(CITIES)
    names = [' '.join(n.split()).title() for n in text.split(',') if n.strip()]
    if not names or set(names) - set(CITIES):
        raise ValueError(f'Choose from: {", ".join(CITIES)}.')
    return list(dict.fromkeys(names))


class Calendar:
    """When each person is on the road."""

    def __init__(self):
        self.times = defaultdict(list)  # person -> sorted (start, end)

    def add(self, person, start, minutes):
        """False when the person is busy then."""
        end, day = start + timedelta(minutes=minutes + 10), self.times[person]
        i = bisect_left(day, (start, end))
        if (i and day[i - 1][1] > start) or (i < len(day) and day[i][0] < end):
            return False
        day.insert(i, (start, end))
        return True


def _stop(name, point):
    return {'name': name, 'latitude': point[0], 'longitude': point[1]}


def _points(stops):
    return [(s['latitude'], s['longitude']) for s in stops]


class Command(BaseCommand):
    help = 'Adds test rides between two dates, by verified test drivers and passengers.'

    def add_arguments(self, parser):
        parser.add_argument('--from', dest='start', help='e.g. "05-01-2027 08:00"')
        parser.add_argument('--to', dest='end', help='e.g. "11-01-2027 22:00"')
        parser.add_argument('--rides', help='How many rides to add')
        parser.add_argument('--drivers', help='How many test drivers there should be')
        parser.add_argument('--kind', help='1 inside cities, 2 between cities, 3 both')
        parser.add_argument('--cities', help='e.g. "Vehari, Multan", or "all"')
        parser.add_argument('--yes', action='store_true', help='Ask nothing: use the usual answers')
        parser.add_argument('--clear', action='store_true',
                            help='Remove all test people and their rides')

    def handle(self, *args, **options):
        self.sure, self.clock = options['yes'], time.monotonic()
        self.people = User.objects.filter(email__endswith=f'@{DOMAIN}')
        self.stdout.write(f'Database: {connection.settings_dict["NAME"]}')
        if options['clear']:
            return self.clear()

        now = timezone.now()
        start = self.ask(options['start'], 'Rides from (day-month-year hour:minute)', moment,
                         default=f'{timezone.localtime(now):%d-%m-%Y %H:%M}')
        end = self.ask(options['end'], 'Rides until (day-month-year hour:minute)',
                       lambda text: moment(text, end=True))
        # The app itself needs this much time before a ride leaves.
        start = max(start, now + timedelta(minutes=services.CONF['MIN_DEPARTURE_LEAD_MINUTES']))
        if end <= start:
            raise CommandError('The end must be later than the start, and in the future.')
        rides = self.ask(options['rides'], 'How many rides', number(1, MOST), '10000')
        there = self.people.count()
        drivers = self.ask(options['drivers'], f'How many test drivers (there are {there} now)',
                           number(2, 20_000), str(there or 1000))
        between = self.ask(options['kind'], 'Which rides: 1 = inside cities, 2 = from city to '
                           'city, 3 = both', kind, '3')
        where = self.ask(options['cities'],
                         f'Which cities ({", ".join(CITIES)})', cities, 'all')
        self.stdout.write(
            f'\n{rides} rides from {timezone.localtime(start):%a %d %b %Y, %I:%M %p} until '
            f'{timezone.localtime(end):%a %d %b %Y, %I:%M %p}, '
            f'{max(drivers - there, 0)} new test drivers.')
        self.go_ahead()

        self.rng, self.roads = random.Random(), Roads(say=self.stdout.write)
        with transaction.atomic():
            self.add_people(there, drivers)
            made, booked = self.add_rides(start, end, rides, between, where)
        with connection.cursor() as cursor:
            cursor.execute('ANALYZE')  # the database plans well with the new sizes
        self.stdout.write(self.style.SUCCESS(
            f'Done in {time.monotonic() - self.clock:.0f} s: {made} rides and {booked} bookings '
            f'added. Now {self.people.count()} test people and {Trip.objects.count()} rides.'))
        if made < rides:
            self.stdout.write(f'{rides - made} rides did not fit: all test drivers were busy. '
                              'Choose a longer time or more drivers.')

    # --------------------------------------------------------------- questions
    def ask(self, given, question, read, default=''):
        if given is None and self.sure and default:
            given = default
        if given is not None:
            try:
                return read(given)
            except ValueError as error:
                raise CommandError(str(error)) from None
        while True:
            hint = f' [Enter = {default}]' if default else ''
            try:
                return read(input(f'{question}{hint}: ').strip() or default)
            except ValueError as error:
                self.stdout.write(self.style.WARNING(str(error)))
            except EOFError:
                raise CommandError('No answer.') from None

    def go_ahead(self):
        if not self.sure and input('Go ahead? (y/n): ').strip().lower() not in ('y', 'yes'):
            raise CommandError('Nothing was changed.')

    def clear(self):
        rides = Trip.objects.filter(driver__in=self.people)
        real = (Booking.objects.filter(trip__in=rides)
                .exclude(passenger__in=self.people).count())
        self.stdout.write(f'This removes {self.people.count()} test people and {rides.count()} '
                          f'rides, with {real} bookings that real accounts made on them.')
        self.go_ahead()
        with transaction.atomic():
            rides.delete()
            Route.objects.filter(created_by__in=self.people).delete()
            Vehicle.objects.filter(owner__in=self.people).delete()
            self.people.delete()
        if default_storage.exists(FOLDER):
            for name in default_storage.listdir(FOLDER)[1]:
                default_storage.delete(f'{FOLDER}/{name}')
        self.stdout.write(self.style.SUCCESS('All test people and rides are removed.'))

    # ------------------------------------------------------------------ people
    def picture(self, name, make):
        """One small file shared by many test people."""
        path = f'{FOLDER}/{name}.jpg'
        if not default_storage.exists(path):
            default_storage.save(path, make())
        return path

    def add_people(self, there, wanted):
        rng, now = self.rng, timezone.now()
        password = make_password(DEMO_PASSWORD)
        last = max((int(e.split('@')[0].removeprefix('person'))
                    for e in self.people.values_list('email', flat=True)), default=0)
        papers = {field: self.picture(field, lambda f=field: placeholder(f'TEST {f}'))
                  for field in ('cnic_front', 'cnic_back', 'license_front', 'license_back')}
        users = []
        lives = Counter(self.people.values_list('address', flat=True))
        for i in range(last + 1, last + 1 + max(wanted - there, 0)):
            woman = rng.random() < .25
            first, family = rng.choice(WOMEN if woman else MEN), rng.choice(FAMILY)
            initials, color = first[0] + family[0], rng.randrange(len(COLORS))
            # The city that is furthest below its share.
            city = min(CITIES, key=lambda c: (lives[c] + 1) / CITIES[c][0])
            lives[city] += 1
            users.append(User(
                email=f'person{i}@{DOMAIN}', password=password, first_name=first,
                last_name=family, gender='FEMALE' if woman else 'MALE',
                # No real CNIC starts with 9, and the phone number is nobody's.
                cnic=f'99999-{i:07d}-{i % 10}', phone='03000000000',
                address=city,
                is_email_verified=True, status='VERIFIED', submitted_at=now, verified_at=now,
                driver_status='VERIFIED', driver_submitted_at=now, driver_verified_at=now,
                driver_rating=round(rng.uniform(3.6, 5), 2),
                driver_rating_count=rng.randint(3, 150),
                profile_photo=self.picture(f'{initials}{color}',
                                           lambda: avatar(initials, COLORS[color])),
                **papers))
        User.objects.bulk_create(users, batch_size=1000)
        cars = []
        for user in users:
            company, model, kind, seats, fuel, _ = rng.choices(CARS, [c[-1] for c in CARS])[0]
            cars.append(Vehicle(
                owner=user, company=company, model_name=model, vehicle_type=kind, seats=seats,
                fuel_type=fuel, color=rng.choice(PAINT), model_year=rng.randint(2012, 2026),
                plate_number=f'TEST-{user.pk}', status='VERIFIED',
                has_ac=kind != 'TW' and rng.random() < .7,
                front_image=self.picture(model, lambda: placeholder(f'{company} {model}')),
                registration_image=self.picture('papers', lambda: placeholder('TEST papers'))))
        Vehicle.objects.bulk_create(cars, batch_size=1000)
        self.stdout.write(f'{len(users)} test drivers added')

    # ------------------------------------------------------------------- rides
    def stops(self, city, far):
        """The places of one ride by a driver from `city`, in the order of the road."""
        if far:
            return self.road(city)
        rng, places = self.rng, CITIES[city][1]
        while True:
            names = rng.sample(list(places), 3)
            a, b, c = (places[n] for n in names)
            if haversine_km(*a, *c) > .8:
                break
        # A stop on the way only when it really lies between the two others.
        if sum((x - y) * (z - y) for x, y, z in zip(a, b, c)) >= 0:
            names.pop(1)
        return [_stop(n, places[n]) for n in names]

    def road(self, city):
        """Part of a road between cities. It passes the driver's city and every town between."""
        rng = self.rng
        road = rng.choice([r for r in ROADS if city in r])
        home = road.index(city)
        other = rng.choice([i for i in range(len(road)) if i != home])
        part = list(road[min(home, other):max(home, other) + 1])
        if rng.random() < .5:
            part.reverse()
        if len(part) > 7:
            part = [n for i, n in enumerate(part)
                    if i in (0, len(part) - 1) or n not in SMALL_TOWNS]
        stops = []
        for name in part:
            if name in CITIES:
                stops.append(_stop(*rng.choice(list(CITIES[name][1].items()))))
            else:
                stops.append(_stop(name, TOWNS[name]))
        return stops

    def add_rides(self, start, end, wanted, between, where):
        rng = self.rng
        people = list(self.people.filter(status='VERIFIED', is_active=True)
                      .only('id', 'gender', 'address'))
        cars = {v.owner_id: v for v in Vehicle.objects.filter(
            owner__in=people, status='VERIFIED', is_active=True)}
        drivers = [p for p in people if p.pk in cars and p.address in where]
        empty = set(where) - {p.address for p in drivers}
        if empty:
            raise CommandError(f'No test driver lives in {", ".join(sorted(empty))} yet. '
                               'Ask for more drivers, for example 100 more.')
        same_city = defaultdict(list)
        for p in people:
            same_city[p.address].append(p)

        calendar = Calendar()
        already = Trip.objects.filter(driver__in=people, status='SCHEDULED',
                                      departure_time__gt=start - timedelta(days=1))
        for who, at, minutes in already.values_list(
                'driver', 'departure_time', 'route__estimated_duration_minutes'):
            calendar.add(who, at, minutes)
        for who, at, minutes in Booking.objects.filter(
                trip__in=already, status='ACCEPTED').values_list(
                'passenger', 'trip__departure_time', 'trip__route__estimated_duration_minutes'):
            calendar.add(who, at, minutes)

        first = start.replace(second=0, microsecond=0)
        first += timedelta(minutes=-first.minute % STEP)
        if first < start:
            first += timedelta(minutes=STEP)
        slots = [first + timedelta(minutes=STEP * i)
                 for i in range(int((end - first).total_seconds() // 60) // STEP + 1)]
        if not slots:
            raise CommandError('The time is too short for a ride.')
        weights = [BUSY[timezone.localtime(s).hour] for s in slots]

        plans, tries = [], 0  # (driver, time, stops, km, distances, minutes, line)
        while len(plans) < wanted and tries < wanted * 5:
            drafts = []
            for at in rng.choices(slots, weights, k=wanted - len(plans)):
                driver, far = rng.choice(drivers), rng.random() < between
                drafts.append((at, driver, far, self.stops(driver.address, far)))
            self.roads.learn([_points(stops) for *_, stops in drafts])
            for at, driver, far, stops in drafts:
                tries += 1
                line = self.roads.line(_points(stops))
                km, distances = services.route_metrics(stops, line)
                minutes = (max(1, round(km / ROAD_KMH * 60)) if far
                           else services.estimated_duration(km))
                if calendar.add(driver.pk, at, minutes):
                    plans.append((driver, at, stops, km, distances, minutes, line))

        routes = Route.objects.bulk_create([Route(
            name=f'{stops[0]["name"]} → {stops[-1]["name"]}', created_by=driver,
            total_distance_km=Decimal(str(km)), estimated_duration_minutes=minutes, geometry=line)
            for driver, _, stops, km, _, minutes, line in plans], batch_size=1000)
        rows = RouteStop.objects.bulk_create([RouteStop(
            route=route, order=i, name=stop['name'], latitude=stop['latitude'],
            longitude=stop['longitude'], distance_from_start_km=Decimal(str(distances[i])))
            for route, (_, _, stops, _, distances, *_) in zip(routes, plans)
            for i, stop in enumerate(stops)], batch_size=1000)
        ends = defaultdict(list)
        for row in rows:
            ends[row.route_id].append(row)
        self.stdout.write(f'{len(plans)} routes added')

        trips, riders = [], []
        for route, (driver, at, _, km, _, minutes, _) in zip(routes, plans):
            car = cars[driver.pk]
            fare = services.suggested_fare(km, car)
            rule = 'ANY'
            if rng.random() < .15:
                rule = 'FEMALE_ONLY' if driver.gender == 'FEMALE' else 'MALE_ONLY'
            seats = rng.randint(1, car.passenger_seats)
            on_board = []
            for _ in range(rng.randint(0, seats) if rng.random() < .6 else 0):
                who = rng.choice(same_city[driver.address])
                if (who.pk != driver.pk and rule in ('ANY', f'{who.gender}_ONLY')
                        and calendar.add(who.pk, at, minutes)):
                    on_board.append(who)
            riders.append(on_board)
            trips.append(Trip(
                driver=driver, vehicle=car, route=route, departure_time=at, total_seats=seats,
                available_seats=seats - len(on_board), gender_preference=rule,
                suggested_fare_per_seat=fare, fare_per_seat=fare,
                is_negotiable=rng.random() < .4))
        Trip.objects.bulk_create(trips, batch_size=1000)

        now, bookings = timezone.now(), []
        for trip, on_board in zip(trips, riders):
            stops = ends[trip.route_id]
            for who in on_board:
                # Many people only travel a part of the way.
                a, b = sorted(rng.sample(range(len(stops)), 2)) if rng.random() < .5 else (0, -1)
                a, b = stops[a], stops[b]
                fare = services.proportional_fare(
                    trip.fare_per_seat, float(b.distance_from_start_km - a.distance_from_start_km),
                    float(trip.route.total_distance_km))
                woman = who.gender == 'FEMALE'
                bookings.append(Booking(
                    trip=trip, passenger=who, from_stop=a, to_stop=b, number_of_seats=1,
                    male_seats=int(not woman), female_seats=int(woman),
                    pickup_name=a.name, pickup_latitude=a.latitude,
                    pickup_longitude=a.longitude, pickup_km=a.distance_from_start_km,
                    dropoff_name=b.name, dropoff_latitude=b.latitude,
                    dropoff_longitude=b.longitude, dropoff_km=b.distance_from_start_km,
                    listed_fare_per_seat=fare, fare_per_seat=fare, total_fare=fare,
                    status='ACCEPTED', responded_at=now))
        Booking.objects.bulk_create(bookings, batch_size=1000)
        return len(trips), len(bookings)
