"""
"Rides for you" (FR-11, UC-23): our own trained ranking model.

What a user booked and searched before is turned into a small `Taste`. Every open
ride becomes a row of numbers (FEATURES), and the trained weights turn that row
into a score. Besides the user's own history it looks at their saved routes, where
they are now, what people with the same drivers do, and how often a driver cancels.
Train with `manage.py train_recommender`; the weights and the test
results are kept in ml/ride_ranker.json.
"""
import json
import math
import random
from datetime import timedelta
from functools import lru_cache
from pathlib import Path

from django.conf import settings
from django.db.models import Count, Q
from django.utils import timezone

from accounts.models import User
from common.geo import haversine_km, project_on_path
from common.ml import dot

from . import saved, services
from .models import RideSearch, Trip

MODEL_FILE = Path(__file__).parent / 'ml' / 'ride_ranker.json'
CONF = settings.RIDESHARE

FEATURES = (
    'near_pickup',    # passes the usual pickup
    'near_dropoff',   # passes the usual drop-off
    'near_both',      # both at once
    'usual_hour',     # leaves at the usual time of day
    'same_days',      # weekday or weekend, like before
    'driver_rating',
    'known_driver',   # rode with this driver and liked it
    'cheap',          # price per km against what the user usually pays
    'comfort',        # AC, if the user usually takes AC
    'filling_up',     # others book this ride too
    'soon',
    'near_now',       # passes close to where the user is at this moment
    'similar_riders', # people who chose the same drivers also ride with this one
    'reliable',       # how rarely the driver cancels
)
MAX_CANDIDATES = 200
DAYS_AHEAD = 7
REACH_KM = 25  # rides farther from every known place are in another city

# Used if the file is missing: the same idea, with weights chosen by hand.
FALLBACK = dict(zip(FEATURES, (1, 1, 2, 1, .3, .8, 1, .8, .4, .3, .4, 1, .6, 1)))


@lru_cache(maxsize=1)
def model():
    try:
        saved = json.loads(MODEL_FILE.read_text())
        if tuple(saved['weights']) == FEATURES:
            return saved
    except (OSError, ValueError, KeyError):
        pass
    return {'weights': FALLBACK, 'trained_on': 'fallback'}


class Taste:
    """
    What we know about one user. `journeys`: dicts with weight, from, to (points or
    None), hour, weekend, per_km, ac (None when unknown). `here`: position now, never
    stored. `similar`: driver id -> 0..1, how popular with people like this user.
    """

    def __init__(self, journeys=(), liked_drivers=(), here=None, similar=None):
        self.here = here
        self.similar = similar or {}
        self.journeys = list(journeys)
        self.liked_drivers = set(liked_drivers)
        prices = [(j['per_km'], j['weight']) for j in self.journeys if j.get('per_km')]
        total = sum(w for _, w in prices)
        self.per_km = sum(p * w for p, w in prices) / total if total else None

    def average(self, value):
        """Mean of value(journey), newer journeys counting more; 0 if none says anything."""
        pairs = [(value(j), j['weight']) for j in self.journeys]
        pairs = [(v, w) for v, w in pairs if v is not None]
        return sum(v * w for v, w in pairs) / sum(w for _, w in pairs) if pairs else 0.0

    def best(self, value):
        """The journey that fits best: home to work is no worse for also going to a mall."""
        top = max((j['weight'] for j in self.journeys), default=1)
        return max(((value(j) or 0) * (0.5 + 0.5 * j['weight'] / top) for j in self.journeys),
                   default=0.0)


def ride_facts(*, path, km, departure, rating, driver, fare, has_ac, booked, seats, hours_left,
               reliable=1.0):
    return {'path': path, 'km': km, 'hour': departure.hour + departure.minute / 60,
            'weekend': departure.weekday() >= 5, 'rating': rating, 'driver': driver,
            'per_km': fare / max(km, 1), 'ac': has_ac, 'full': booked / max(seats, 1),
            'hours_left': hours_left, 'reliable': reliable}


def _closeness(km):
    """1 at the door, 0.6 at 1 km, almost nothing from 5 km."""
    return math.exp(-km / 2)


def features(taste, ride):
    where = {}

    def places(j):
        """(pickup, drop-off) closeness; the drop-off must come after the pickup."""
        key = id(j)
        if key not in where:
            start = project_on_path(*j['from'], ride['path']) if j.get('from') else None
            end = project_on_path(*j['to'], ride['path']) if j.get('to') else None
            if start and end and start[1] >= end[1]:
                where[key] = (0.0, 0.0)  # the wrong way
            else:
                where[key] = (_closeness(start[0]) if start else 0.0,
                              _closeness(end[0]) if end else 0.0)
        return where[key]

    def hour(j):
        if j['hour'] is None:
            return None
        gap = abs(j['hour'] - ride['hour'])
        return math.exp(-(min(gap, 24 - gap) / 1.5) ** 2)

    cheap = 0.0
    if taste.per_km:
        cheap = max(-1.0, min(1.0, 1 - ride['per_km'] / taste.per_km))
    return [
        taste.best(lambda j: places(j)[0]),
        taste.best(lambda j: places(j)[1]),
        taste.best(lambda j: math.sqrt(places(j)[0] * places(j)[1])),
        taste.best(hour),
        taste.average(lambda j: None if j['weekend'] is None
                      else float(j['weekend'] == ride['weekend'])),
        (ride['rating'] - 3) / 2 if ride['rating'] else 0.0,
        float(ride['driver'] in taste.liked_drivers),
        cheap,
        taste.average(lambda j: None if j.get('ac') is None else float(j['ac'] and ride['ac'])),
        ride['full'],
        math.exp(-ride['hours_left'] / 24),
        math.exp(-project_on_path(*taste.here, ride['path'])[0] / 5) if taste.here else 0.0,
        taste.similar.get(ride['driver'], 0.0),
        ride['reliable'],
    ]


# ---------------------------------------------------------------------------
# From the database
# ---------------------------------------------------------------------------
def _age_weight(when, now):
    """A journey counts half after 30 days."""
    return 0.5 ** (max((now - when).days, 0) / 30)


def taste_of(user, before=None, here=None):
    now = before or timezone.now()
    journeys, liked = [], set()
    bookings = (user.bookings.filter(created_at__lt=now)
                .exclude(status__in=('REJECTED', 'CANCELLED'))
                .select_related('trip__vehicle', 'trip__driver')
                .prefetch_related('reviews')[:40])
    for b in bookings:
        at = timezone.localtime(b.trip.departure_time)
        km = float((b.dropoff_km or 0) - (b.pickup_km or 0))
        journeys.append({
            'weight': _age_weight(b.created_at, now),
            'from': _point(b.pickup_latitude, b.pickup_longitude),
            'to': _point(b.dropoff_latitude, b.dropoff_longitude),
            'hour': at.hour + at.minute / 60, 'weekend': at.weekday() >= 5,
            'per_km': b.fare_per_seat / km if km >= 1 else None, 'ac': b.trip.vehicle.has_ac})
        if any(r.reviewer_id == user.id and r.score >= 4 and r.created_at < now
               for r in b.reviews.all()):
            liked.add(b.trip.driver_id)
    for s in user.ride_searches.filter(created_at__lt=now)[:20]:
        at = timezone.localtime(s.created_at)
        journeys.append({
            'weight': 0.5 * _age_weight(s.created_at, now),  # looking is not booking
            'from': _point(s.from_latitude, s.from_longitude),
            'to': _point(s.to_latitude, s.to_longitude),
            'hour': at.hour + at.minute / 60, 'weekend': at.weekday() >= 5,
            'per_km': None, 'ac': None})
    if before is None:  # in training only what was known back then may count
        journeys += saved.journeys(user)
    return Taste(journeys, liked, here, similar_drivers(user, now))


def similar_drivers(user, now):
    """
    Collaborative filtering: riders who finished a ride with one of my drivers, and
    which other drivers they finished rides with. 3 such riders or more count as 1.
    """
    from bookings.models import Booking  # local: bookings depends on rides

    done = Booking.objects.filter(status='COMPLETED', created_at__lt=now)
    mine = set(done.filter(passenger=user).values_list('trip__driver', flat=True))
    if not mine:
        return {}
    alike = done.filter(trip__driver__in=mine).exclude(passenger=user).values('passenger')
    others = (done.filter(passenger__in=alike).exclude(trip__driver__in=mine | {user.id})
              .values('trip__driver').annotate(people=Count('passenger', distinct=True)))
    return {row['trip__driver']: min(row['people'] / 3, 1.0) for row in others}


def reliability(driver_ids, now):
    """Share of rides not cancelled; three imaginary good rides keep one bad day small."""
    rows = (Trip.objects.filter(driver__in=driver_ids, departure_time__lt=now)
            .values('driver').annotate(
                good=Count('id', filter=Q(status='COMPLETED'), distinct=True),
                bad=Count('id', filter=Q(status='CANCELLED', bookings__cancelled_by__in=(
                    'DRIVER', 'SYSTEM')), distinct=True)))
    return {r['driver']: (r['good'] + 3) / (r['good'] + r['bad'] + 3) for r in rows}


def _point(latitude, longitude):
    return None if latitude is None or longitude is None else (float(latitude), float(longitude))


def trip_facts(trip, now=None, reliable=1.0):
    # The stops are enough here, and much quicker than thousands of road points.
    path = [(float(s.latitude), float(s.longitude)) for s in trip.route.stops.all()]
    return ride_facts(
        path=path, km=float(trip.route.total_distance_km),
        departure=timezone.localtime(trip.departure_time),
        rating=float(trip.driver.driver_rating) if trip.driver.driver_rating_count else None,
        driver=trip.driver_id, fare=trip.fare_per_seat, has_ac=trip.vehicle.has_ac,
        booked=trip.total_seats - trip.available_seats, seats=trip.total_seats,
        hours_left=max((trip.departure_time - (now or timezone.now())).total_seconds(), 0) / 3600,
        reliable=reliable)


REASONS = {
    'near_both': 'On your usual way',
    'near_pickup': 'Passes your usual pickup',
    'near_dropoff': 'Goes where you usually go',
    'usual_hour': 'At your usual time',
    'known_driver': 'A driver you liked',
    'near_now': 'Passes close to you',
    'similar_riders': 'Popular with riders like you',
    'cheap': 'Cheaper than you usually pay',
    'driver_rating': 'Well-rated driver',
    'filling_up': 'Popular ride',
    'soon': 'Leaves soon',
}
# Never claim something that is only a little true.
CLEAR = {'near_both': .55, 'near_pickup': .55, 'near_dropoff': .55, 'usual_hour': .6,
         'known_driver': 1, 'near_now': .65, 'similar_riders': .6, 'cheap': .1, 'driver_rating': .7, 'filling_up': .5, 'soon': .85}


def reasons(x):
    values = dict(zip(FEATURES, x))
    # Only what really helped this ride up counts as a reason.
    names = [n for n in REASONS if values[n] >= CLEAR[n] and model()['weights'][n] > .1]
    if 'near_both' in names:
        names = [n for n in names if n not in ('near_pickup', 'near_dropoff')]
    return [REASONS[n] for n in names[:2]]


def in_reach(taste, path):
    places = [p for j in taste.journeys for p in (j.get('from'), j.get('to')) if p]
    return not places or any(project_on_path(*p, path)[0] <= REACH_KM for p in places)


def candidates(open_trips, taste, here=None, near_km=0):
    """
    The rides worth scoring. With thousands of open rides the soonest ones are mostly
    somewhere else, so rides that start near the places of this user come first.
    With `here`, only rides within `near_km` of it.
    """
    around = services.with_stop_near(open_trips, *here, near_km) if here else open_trips
    found = {}
    starts = sorted((j for j in taste.journeys if j.get('from')), key=lambda j: -j['weight'])
    tried = []
    for journey in starts:
        point = journey['from']
        if len(tried) == 3 or any(haversine_km(*point, *t) < 2 for t in tried):
            continue
        away = haversine_km(*point, *here) if here else 0
        if here and away > near_km + 4:
            continue  # nothing there is near the phone
        tried.append(point)
        # Well inside the circle, its slow check is not needed a second time.
        nearby = open_trips if away <= near_km - 4 else around
        for trip in services.with_stop_near(nearby, *point, 4)[:MAX_CANDIDATES // 4]:
            found[trip.pk] = trip
    for trip in around[:MAX_CANDIDATES - len(found)]:
        found.setdefault(trip.pk, trip)
    return list(found.values())


def recommend(user, trips, limit=5, here=None, near_km=CONF['NEARBY_KM']):
    """
    (personal, [(trip, match, reasons)]) from the rides this user may join.
    `here`: where the phone is now; only rides around it are looked at.
    Without history, or when the user switched it off, only the ride and `here` count.
    """
    taste = taste_of(user, here=here) if user.personal_recommendations else Taste(here=here)
    weights = [model()['weights'][name] for name in FEATURES]
    now = timezone.now()
    open_trips = (trips.filter(available_seats__gte=1,
                               departure_time__lt=now + timedelta(days=DAYS_AHEAD))
                  .exclude(bookings__in=user.bookings.filter(
                      status__in=services.active_booking_statuses()))
                  .order_by('departure_time'))
    open_trips = candidates(open_trips, taste, here, near_km)
    reliable = reliability({trip.driver_id for trip in open_trips}, now)
    scored = []
    for trip in open_trips:
        match = services.match_trip(trip)
        if match:
            facts = trip_facts(trip, now, reliable.get(trip.driver_id, 1.0))
            if not here and not in_reach(taste, facts['path']):
                continue
            x = features(taste, facts)
            scored.append([dot(weights, x), trip, match, reasons(x)])
    # Not five times the same: each repeat of a driver or route costs a little.
    picked, used = [], []
    while scored and len(picked) < limit:
        best = max(scored, key=lambda row: row[0] - .7 * (used.count(row[1].driver_id)
                                                          + used.count(row[1].route.name)))
        scored.remove(best)
        if best[1].series:  # a repeated ride: its best day is enough
            scored = [row for row in scored if row[1].series != best[1].series]
        used += [best[1].driver_id, best[1].route.name]
        picked.append(tuple(best[1:]))
    return bool(taste.journeys), picked


# ---------------------------------------------------------------------------
# Remembering searches
# ---------------------------------------------------------------------------
def remember_search(user, from_point, to_point):
    """The newest 20 searches with a place, unless the user switched this off."""
    if not user.personal_recommendations or not (from_point or to_point):
        return
    values = {}
    for name, point in (('from', from_point), ('to', to_point)):
        # About 100 m exact: enough to recommend, and no home address.
        values[f'{name}_latitude'] = round(point[0], 3) if point else None
        values[f'{name}_longitude'] = round(point[1], 3) if point else None
    recent = timezone.now() - timedelta(hours=1)
    if user.ride_searches.filter(created_at__gt=recent, **values).exists():
        return
    RideSearch.objects.create(user=user, **values)
    old = user.ride_searches.values_list('pk', flat=True)[20:]
    RideSearch.objects.filter(pk__in=list(old)).delete()


# ---------------------------------------------------------------------------
# Real training data
# ---------------------------------------------------------------------------
# Bookings do not tell how full a car was at that time or where the phone was, and
# rides of one day all leave about equally soon.
UNKNOWN_LATER = ('filling_up', 'near_now', 'soon')


def real_choices(limit=3000, part=0, parts=1):
    """
    Each booking of someone with a history: rides that were open near the pickup at
    that moment, and which one was chosen. Grouped by user, for a fair test.
    Several processes can each prepare one `part`.
    """
    from bookings.models import Booking  # local: bookings depends on rides

    groups = []
    bookings = (Booking.objects.filter(passenger__personal_recommendations=True)
                .select_related('passenger', 'trip__route', 'trip__driver', 'trip__vehicle')
                .prefetch_related('trip__route__stops').order_by('-created_at', 'pk')[part:limit:parts])
    for b in bookings:
        at = b.created_at
        allowed = Q(gender_preference=Trip.GenderPreference.ANY) | Q(
            gender_preference='FEMALE_ONLY' if b.passenger.gender == User.Gender.FEMALE
            else 'MALE_ONLY')
        # What else could they have taken that day?
        half_day, leaves = timedelta(hours=12), b.trip.departure_time
        others = (Trip.objects.filter(allowed, created_at__lt=at,
                                      departure_time__gt=max(at, leaves - half_day),
                                      departure_time__lt=leaves + half_day)
                  .exclude(pk=b.trip_id).exclude(driver=b.passenger))
        if b.pickup_latitude is not None:  # a ride in another city would be too easy
            others = services.with_stop_near(
                others, float(b.pickup_latitude), float(b.pickup_longitude), 10)
        nearby = list(others.order_by('departure_time').values_list('pk', flat=True)[:400])
        nearby = random.Random(b.pk).sample(nearby, min(len(nearby), 15))
        others = (Trip.objects.filter(pk__in=nearby)
                  .select_related('route', 'driver', 'vehicle').prefetch_related('route__stops'))
        rides = [b.trip, *others]
        if len(rides) >= 3:
            taste = taste_of(b.passenger, before=at)
            reliable = reliability({trip.driver_id for trip in rides}, at)
            rows = []
            for trip in rides:
                facts = trip_facts(trip, at, reliable.get(trip.driver_id, 1.0))
                x = features(taste, facts)
                for name in UNKNOWN_LATER:
                    x[FEATURES.index(name)] = 0.0
                rows.append(x)
            groups.append((b.passenger_id, rows, 0))
    return groups
