"""
Fills a separate database with made-up people who drive, book, rate and cancel, to
test the app with very many users and to train "Rides for you".

People choose a ride by things the recommender never sees directly: minutes of
walking and waiting, rupees, the style of the driver and mood. So the model really has
to find out what matters. Everything here is SIMULATED and says so.

Use scripts/simulate.sh. Nothing is emailed or notified: rows go straight into the tables.
"""
import math
import random
import time
from collections import defaultdict
from datetime import timedelta

from django.core.management.base import BaseCommand, CommandError
from django.db import connection
from django.utils import timezone

from accounts.models import User
from bookings.models import Booking, Review
from common.geo import haversine_km, project_on_path
from rides.models import Route, RouteStop, Trip
from vehicles.models import Vehicle

# name, centre, share of the people, size (degrees)
CITIES = (
    ('Lahore', 31.49, 74.32, 26, .055), ('Karachi', 24.90, 67.07, 28, .065),
    ('Islamabad', 33.66, 73.05, 14, .05), ('Faisalabad', 31.43, 73.09, 8, .035),
    ('Multan', 30.19, 71.47, 8, .035), ('Peshawar', 34.00, 71.54, 7, .035),
    ('Gujranwala', 32.17, 74.19, 5, .03), ('Hyderabad', 25.38, 68.37, 4, .03),
)
MEN = ('Ali', 'Ahmed', 'Hamza', 'Usman', 'Bilal', 'Hassan', 'Umar', 'Zain', 'Fahad', 'Saad')
WOMEN = ('Ayesha', 'Fatima', 'Zainab', 'Maryam', 'Hira', 'Sana', 'Iqra', 'Noor', 'Amna', 'Rabia')
FAMILY = ('Khan', 'Malik', 'Butt', 'Sheikh', 'Raza', 'Iqbal', 'Hussain', 'Qureshi', 'Mirza')
CARS = (('Suzuki', 'Alto', 4), ('Suzuki', 'Cultus', 5), ('Toyota', 'Corolla', 5),
        ('Honda', 'City', 5), ('Honda', 'Civic', 5), ('KIA', 'Sportage', 5))
CELL = 0.02  # degrees, about 2 km
DAYS_BACK, DAYS_AHEAD = 60, 6


def cell(point):
    return int(point[0] / CELL), int(point[1] / CELL)


class Person:
    __slots__ = ('id', 'city', 'home', 'work', 'hour', 'woman', 'style', 'cancels', 'quality',
                 'minute_price', 'walk', 'ac_love', 'star_care', 'km')


class Ride:
    __slots__ = ('id', 'driver', 'stops', 'route', 'km', 'at', 'fare', 'ac', 'seats', 'free',
                 'cancelled', 'women_only', 'vehicle', 'evening')


class Command(BaseCommand):
    help = 'Fills an EMPTY database whose name contains "simulation" with made-up people.'

    def add_arguments(self, parser):
        parser.add_argument('--users', type=int, default=100_000)
        parser.add_argument('--drivers', type=int, default=30, help='Percent who drive')
        parser.add_argument('--seed', type=int, default=7)

    def handle(self, *args, **options):
        if 'simulation' not in str(connection.settings_dict['NAME']):
            raise CommandError('Only for a database with "simulation" in its name. '
                               'Use scripts/simulate.sh.')
        if User.objects.exists():
            raise CommandError('This database already has people in it.')
        self.rng = random.Random(options['seed'])
        self.now = timezone.localtime().replace(minute=0, second=0, microsecond=0)
        self.clock = time.monotonic()
        # The past needs its own dates.
        dates = [field for model in (User, Route, Trip, Booking, Review, Vehicle)
                 for field in model._meta.local_fields if getattr(field, 'auto_now_add', False)]
        for field in dates:
            field.auto_now_add = False
        try:
            self.build_city(options['users'], options['drivers'])
        finally:
            for field in dates:
                field.auto_now_add = True

    def build_city(self, count, driver_percent):
        drivers = count * driver_percent // 100
        people = self.make_people(count, drivers)
        rides = self.make_rides(people[:drivers])
        self.make_bookings(people[drivers:], rides, {p.id: p for p in people[:drivers]})
        with connection.cursor() as cursor:
            cursor.execute('ANALYZE')

    def say(self, text):
        self.stdout.write(f'{time.monotonic() - self.clock:6.0f} s  {text}')

    # ------------------------------------------------------------------ people
    def make_people(self, count, drivers):
        rng, people, rows = self.rng, [], []
        weights = [c[3] for c in CITIES]
        joined = self.now - timedelta(days=DAYS_BACK + 30)
        for i in range(count):
            p, drives = Person(), i < drivers
            p.city = rng.choices(range(len(CITIES)), weights)[0]
            _, lat, lng, _, size = CITIES[p.city]
            while True:
                p.home = (rng.gauss(lat, size), rng.gauss(lng, size))
                # Work is more often near the centre.
                p.work = (rng.gauss(lat, size * .6), rng.gauss(lng, size * .6))
                p.km = haversine_km(*p.home, *p.work) * 1.25
                if p.km >= 4:
                    break
            p.hour = min(max(rng.gauss(8.3, .9), 6), 11)
            p.woman = rng.random() < (.12 if drives else .4)
            p.style, p.cancels = rng.randrange(4), rng.betavariate(1, 8)
            p.quality = rng.gauss(4.2, .5)
            p.minute_price, p.walk = rng.uniform(1, 5), rng.uniform(1, 3)
            p.ac_love, p.star_care = rng.uniform(0, 40), rng.uniform(5, 50)
            people.append(p)
            rows.append(User(
                email=f'person{i + 1}@simulation.invalid', password='!simulated',
                first_name=rng.choice(WOMEN if p.woman else MEN), last_name=rng.choice(FAMILY),
                gender='FEMALE' if p.woman else 'MALE', is_email_verified=True,
                status='VERIFIED', driver_status='VERIFIED' if drives else 'NONE',
                phone='03000000000', date_joined=joined))
        for p, row in zip(people, self.save(User, rows)):
            p.id = row.pk
        self.say(f'{count} people, {drivers} of them drive')
        return people

    def save(self, model, rows):
        return model.objects.bulk_create(rows, batch_size=2000)

    # ------------------------------------------------------------------- rides
    def make_rides(self, drivers):
        rng = self.rng
        vehicles, routes = [], []
        for i, d in enumerate(drivers):
            company, name, seats = rng.choice(CARS)
            vehicles.append(Vehicle(
                owner_id=d.id, company=company, model_name=name, color='White', seats=seats,
                plate_number=f'SIM-{i + 1}', vehicle_type='FW', fuel_type='PETROL',
                has_ac=rng.random() < .55, status='VERIFIED', created_at=self.now))
            for a, b in ((d.home, d.work), (d.work, d.home)):
                routes.append(Route(
                    name=f'{CITIES[d.city][0]} {cell(a)} to {cell(b)}', created_by_id=d.id,
                    total_distance_km=round(d.km, 2), created_at=self.now,
                    estimated_duration_minutes=max(int(d.km * 2.2), 5)))
        self.save(Vehicle, vehicles)
        self.save(Route, routes)
        stops, paths = [], []
        for i, route in enumerate(routes):
            d = drivers[i // 2]
            a, b = (d.home, d.work) if i % 2 == 0 else (d.work, d.home)
            bend = tuple((x + y) / 2 + rng.gauss(0, .006) for x, y in zip(a, b))
            paths.append((a, bend, b))
            for order, point in enumerate(paths[-1]):
                stops.append(RouteStop(
                    route_id=route.pk, order=order, name=f'Stop {cell(point)}',
                    latitude=round(point[0], 6), longitude=round(point[1], 6),
                    distance_from_start_km=round(d.km * order / 2, 2)))
        stops = self.save(RouteStop, stops)
        self.say(f'{len(routes)} routes with {len(stops)} stops')

        rides, rows = [], []
        for i, d in enumerate(drivers):
            days = rng.sample(range(-DAYS_BACK, 0), rng.randint(3, 9))
            days += rng.sample(range(1, DAYS_AHEAD + 1), rng.randint(1, 2))
            fare = 30 + d.km * rng.uniform(3.5, 9)
            women_only = d.woman and rng.random() < .6
            for day in days:
                r = Ride()
                r.evening = rng.random() < .4
                hour = d.hour + (9 if r.evening else 0) + rng.gauss(0, .3)
                r.at = self.now.replace(hour=0) + timedelta(days=day, hours=hour)
                k = 2 * i + r.evening
                r.driver, r.stops, r.km = d, paths[k], d.km
                r.route, r.vehicle, r.ac = k, vehicles[i].pk, vehicles[i].has_ac
                r.fare, r.women_only = int(round(fare / 5) * 5), women_only
                r.seats = r.free = rng.randint(1, vehicles[i].seats - 1)
                r.cancelled = day < 0 and rng.random() < d.cancels
                rides.append(r)
        for r in rides:  # saved after the bookings are known
            r.route = routes[r.route].pk
        self.say(f'{len(rides)} rides planned')
        return rides

    # ---------------------------------------------------------------- bookings
    def make_bookings(self, passengers, rides, drivers):
        rng, today = self.rng, self.now.date()
        by_day = defaultdict(lambda: defaultdict(list))
        for r in rides:
            day = by_day[r.driver.city, r.evening, (r.at.date() - today).days]
            for area in {cell(r.stops[0]), cell(r.stops[1])}:  # people also get on halfway
                day[area].append(r)

        chosen = []  # (passenger, ride, booked at, pickup, drop-off)
        for p in passengers:
            liked = set()
            wanted = sorted(rng.choice(range(-DAYS_BACK, 0)) if rng.random() < .9
                            else rng.randint(1, DAYS_AHEAD)
                            for _ in range(rng.choice((0, 1, 2, 3, 4, 6, 8))))
            for day in dict.fromkeys(wanted):
                evening = rng.random() < .4
                a, b = (p.work, p.home) if evening else (p.home, p.work)
                if rng.random() < .15:  # somewhere else today
                    b = (rng.gauss(b[0], .03), rng.gauss(b[1], .03))
                cells = by_day[p.city, evening, day]
                y, x = cell(a)
                near = list(dict.fromkeys(
                    r for dy in (-1, 0, 1) for dx in (-1, 0, 1)
                    for r in cells.get((y + dy, x + dx), ())
                    if r.free and (p.woman or not r.women_only)))
                if len(near) > 25:
                    near = rng.sample(near, 25)
                if not near:
                    continue
                hour = p.hour + (9 if evening else 0)
                options = []
                for r in near:
                    start, end = project_on_path(*a, r.stops), project_on_path(*b, r.stops)
                    if end[1] - start[1] >= 1.5:  # the right way
                        options.append((self.wish(p, r, start, end, hour, liked), r, start, end))
                if not options:
                    continue
                worth, r, start, end = max(options, key=lambda o: o[0])
                if worth < -700:
                    continue  # nothing suitable: takes the bus
                r.free -= 1
                booked = min(r.at - timedelta(hours=rng.uniform(1, 30)),
                             self.now - timedelta(minutes=5))
                chosen.append((p, r, booked, start, end))
                if r.driver.style == p.style and rng.random() < .8:
                    liked.add(r.driver.id)
        self.say(f'{len(chosen)} seats chosen')

        rows = []
        for r in rides:
            past = r.at < self.now
            rows.append(Trip(
                driver_id=r.driver.id, vehicle_id=r.vehicle, route_id=r.route,
                departure_time=r.at, total_seats=r.seats, available_seats=r.free,
                status='CANCELLED' if r.cancelled else 'COMPLETED' if past else 'SCHEDULED',
                gender_preference='FEMALE_ONLY' if r.women_only else 'ANY',
                suggested_fare_per_seat=r.fare, fare_per_seat=r.fare,
                is_negotiable=rng.random() < .4,
                completed_at=r.at + timedelta(hours=1) if past and not r.cancelled else None,
                created_at=min(r.at, self.now) - timedelta(days=rng.uniform(1.5, 5))))
        for r, row in zip(rides, self.save(Trip, rows)):
            r.id = row.pk
        del rows
        self.say(f'{len(rides)} rides saved')

        bookings = []
        for p, r, booked, (_, from_km, a), (_, to_km, b) in chosen:
            past, fare = r.at < self.now, self.fare(r, from_km, to_km)
            bookings.append(Booking(
                trip_id=r.id, passenger_id=p.id, number_of_seats=1,
                male_seats=int(not p.woman), female_seats=int(p.woman),
                pickup_name='On the way', dropoff_name='On the way',
                pickup_latitude=round(a[0], 6), pickup_longitude=round(a[1], 6),
                pickup_km=round(from_km * 1.25, 2),
                dropoff_latitude=round(b[0], 6), dropoff_longitude=round(b[1], 6),
                dropoff_km=round(to_km * 1.25, 2),
                listed_fare_per_seat=fare, fare_per_seat=fare, total_fare=fare,
                status='CANCELLED' if r.cancelled else 'COMPLETED' if past else 'ACCEPTED',
                cancelled_by='DRIVER' if r.cancelled else '',
                payment_status='COMPLETED' if past and not r.cancelled else 'PENDING',
                created_at=booked, responded_at=booked))
        self.save(Booking, bookings)
        self.say(f'{len(bookings)} bookings saved')

        reviews, stars = [], defaultdict(list)
        for (p, r, *_), booking in zip(chosen, bookings):
            if booking.status != 'COMPLETED' or rng.random() > .7:
                continue
            score = r.driver.quality + .5 * (r.driver.style == p.style) + rng.gauss(0, .6)
            score = min(max(round(score), 1), 5)
            stars[r.driver.id].append(score)
            reviews.append(Review(
                booking_id=booking.pk, reviewer_id=p.id, reviewee_id=r.driver.id,
                reviewee_role='DRIVER', score=score, created_at=r.at + timedelta(hours=2)))
        self.save(Review, reviews)
        rated = [User(pk=d, driver_rating=round(sum(s) / len(s), 2), driver_rating_count=len(s))
                 for d, s in stars.items()]
        User.objects.bulk_update(rated, ('driver_rating', 'driver_rating_count'), batch_size=2000)
        self.say(f'{len(reviews)} ratings saved')

    @staticmethod
    def fare(ride, from_km, to_km):
        """People pay for their part of the way."""
        part = min((to_km - from_km) * 1.25 / ride.km, 1)
        return int(round((30 + (ride.fare - 30) * part) / 5) * 5)

    def wish(self, p, r, start, end, hour, liked):
        """What this ride is worth to this person, in rupees, plus mood."""
        walk = 13 * (start[0] + end[0])
        late = abs(r.at.hour + r.at.minute / 60 - hour) * 60
        driver = r.driver
        return (-min(walk * p.walk, 400) * p.minute_price / 2
                - min(late, 240) * p.minute_price * .35
                - self.fare(r, start[1], end[1])
                + p.ac_love * r.ac + p.star_care * (driver.quality - 4)
                + 45 * (driver.id in liked) + 25 * (driver.style == p.style)
                - 120 * driver.cancels
                - 40 * math.log(-math.log(self.rng.random() or .5)))
