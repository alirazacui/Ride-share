"""
Route distance, fare calculation and ride matching.

Fare (per seat, full route) — cost sharing, numbers editable in admin (FareSettings):
    trip fuel cost = distance / km_per_litre[vehicle type] * fuel price * fuel factor
    distance cost  = trip fuel cost * (1 + wear & tear %) / seats in the vehicle
    per seat       = base fare + distance cost
    rounded to Rs. 5, never below the minimum fare.

The base fare is added (not used as a floor), so every extra kilometre changes
the price — also on short city trips.

A passenger travelling only part of the route pays a share proportional to
the distance between their pickup and drop-off stops:
    A→C = Rs. 200 (10 km), A→B = 6 km  =>  A→B = 6/10 * 200 = Rs. 120
"""
import math
from datetime import timedelta
from decimal import Decimal

from django.conf import settings
from django.db import transaction
from django.db.models import Exists, ExpressionWrapper, FloatField, OuterRef, Q, Value
from django.db.models.functions import Cast
from django.utils import timezone
from rest_framework.exceptions import ValidationError

from accounts.models import User
from common.geo import haversine_km, path_length_km
from common.test_people import finish_rides
from notifications.models import Notification
from notifications.services import notify

from .models import FareSettings, Route, RouteStop, Trip

CONF = settings.RIDESHARE
# A ride can be started from this long before its departure time.
START_WINDOW = timedelta(minutes=CONF['START_WINDOW_MINUTES'])


def _round_fare(amount, fare_settings=None):
    s = fare_settings or FareSettings.load()
    step = s.rounding or 1
    # Halves go up, exactly like the app's preview (Python's round() would not).
    return int(max(s.min_fare, math.floor(amount / step + 0.5) * step))


def route_metrics(stops, geometry=None):
    """
    stops: list of dicts with latitude/longitude (in order).
    geometry: optional list of [lat, lng] road points from the map.

    Returns (total_km, [cumulative km for each stop]).
    Straight-line (haversine) distance between stops is scaled up to the road
    distance when a polyline is provided.
    """
    points = [(float(s['latitude']), float(s['longitude'])) for s in stops]
    cumulative = [0.0]
    for a, b in zip(points, points[1:]):
        cumulative.append(cumulative[-1] + haversine_km(*a, *b))
    straight_total = cumulative[-1]

    total = straight_total
    if geometry and len(geometry) >= 2:
        road_total = path_length_km(geometry)
        if road_total > straight_total > 0:
            factor = road_total / straight_total
            cumulative = [c * factor for c in cumulative]
            total = road_total
    return round(total, 2), [round(c, 2) for c in cumulative]


def fare_breakdown(distance_km, vehicle):
    """Every step of the automatic fare, so the app can explain it to the driver."""
    s = FareSettings.load()
    km = float(distance_km)
    mileage = s.km_per_litre(vehicle.vehicle_type)
    factor = s.fuel_factor(vehicle.fuel_type)
    litres = km / mileage
    fuel_cost = litres * s.fuel_price_per_litre * factor
    with_wear = fuel_cost * (1 + s.wear_and_tear_percent / 100)
    seats = max(vehicle.seats, 1)
    distance_cost = with_wear / seats
    per_seat = _round_fare(s.base_fare + distance_cost, s)
    return {
        'distance_km': round(km, 2),
        'fuel_price_per_litre': s.fuel_price_per_litre,
        'km_per_litre': mileage,
        'fuel_factor': factor,
        'litres': round(litres, 2),
        'trip_fuel_cost': round(fuel_cost),
        'wear_and_tear_percent': s.wear_and_tear_percent,
        'trip_cost': round(with_wear),
        'vehicle_seats': seats,
        'distance_cost_per_seat': round(distance_cost),
        'base_fare': s.base_fare,
        'per_seat': per_seat,
        'min_fare': s.min_fare,
        'rounding': s.rounding,
        'max_fare': per_seat * s.max_override_multiplier,
    }


def suggested_fare(distance_km, vehicle):
    return fare_breakdown(distance_km, vehicle)['per_seat']


def proportional_fare(full_fare, segment_km, total_km):
    """Fare for part of the route: same share of the fare as of the distance."""
    if total_km <= 0 or segment_km >= total_km:
        return full_fare
    return min(full_fare, _round_fare(full_fare * segment_km / total_km))


def estimated_duration(distance_km):
    return max(1, round(float(distance_km) / CONF['AVERAGE_SPEED_KMH'] * 60))


def segment_fare(trip, from_stop, to_stop):
    """Per-seat fare between two stops of the trip's route."""
    return proportional_fare(
        trip.fare_per_seat,
        float(to_stop.distance_from_start_km - from_stop.distance_from_start_km),
        float(trip.route.total_distance_km),
    )


@transaction.atomic
def save_route(user, stops, geometry=None, name='', duration_minutes=None, route=None):
    """Create a route (or replace the stops of an existing one)."""
    total_km, cumulative = route_metrics(stops, geometry)
    if not name:
        name = f'{stops[0]["name"]} → {stops[-1]["name"]}'
    fields = dict(
        name=name[:200],
        total_distance_km=Decimal(str(total_km)),
        estimated_duration_minutes=duration_minutes or estimated_duration(total_km),
        geometry=geometry or [],
    )
    if route is None:
        route = Route.objects.create(created_by=user, **fields)
    else:
        for key, value in fields.items():
            setattr(route, key, value)
        route.save()
        route.stops.all().delete()

    RouteStop.objects.bulk_create([
        RouteStop(
            route=route, order=index, name=stop['name'], address=stop.get('address', ''),
            latitude=stop['latitude'], longitude=stop['longitude'],
            distance_from_start_km=Decimal(str(cumulative[index])),
        )
        for index, stop in enumerate(stops)
    ])
    return route


def match_trip(trip, from_point=None, to_point=None, radius_km=None,
               from_text=None, to_text=None):
    """
    Find the best pickup/drop-off stops of `trip` for a passenger.

    Pickup/drop-off can be given as GPS points (closest stop within the radius)
    or as text (stops whose name/address contains it, e.g. "Johar Town").
    Returns (from_stop, to_stop) or None if the trip does not fit.
    The pickup stop must come before the drop-off stop on the route.
    """
    radius_km = radius_km or CONF['SEARCH_RADIUS_KM']
    stops = list(trip.route.stops.all())
    if len(stops) < 2:
        return None

    def candidates(point, default_stop, text=None):
        if text:
            text = text.lower()
            return [(0.0, s) for s in stops
                    if text in s.name.lower() or text in s.address.lower()]
        # No point given -> use the route's own start/end stop.
        if point is None:
            return [(0.0, default_stop)]
        result = []
        for stop in stops:
            distance = haversine_km(point[0], point[1], stop.latitude, stop.longitude)
            if distance <= radius_km:
                result.append((distance, stop))
        return result

    best = None
    for d_from, start in candidates(from_point, stops[0], from_text):
        for d_to, end in candidates(to_point, stops[-1], to_text):
            if start.order < end.order:
                score = d_from + d_to
                if best is None or score < best[0]:
                    best = (score, start, end)
    return (best[1], best[2]) if best else None


def with_stop_near(trips, latitude, longitude, km, boarding=True):
    """
    Rides with a stop within `km`, decided by the database so the rest is never loaded.
    `boarding`: the last stop does not count, nobody can get on there.
    """
    per_degree = 111.2
    across = max(per_degree * math.cos(math.radians(latitude)), 1)
    north = (Cast('latitude', FloatField()) - Value(latitude)) * Value(per_degree)
    east = (Cast('longitude', FloatField()) - Value(longitude)) * Value(across)
    stops = (RouteStop.objects.filter(
        route=OuterRef('route'),
        latitude__range=_range(latitude, km / per_degree),
        longitude__range=_range(longitude, km / across))
        .annotate(square=ExpressionWrapper(north * north + east * east,
                                           output_field=FloatField()))
        .filter(square__lte=km * km))
    if boarding:
        stops = stops.filter(distance_from_start_km__lt=OuterRef('route__total_distance_km'))
    return trips.filter(Exists(stops))


def with_stop_named(trips, text):
    """Rides with this text in the name or address of a stop, decided by the database."""
    return trips.filter(Exists(RouteStop.objects.filter(route=OuterRef('route')).filter(
        Q(name__icontains=text) | Q(address__icontains=text))))


def _range(middle, half):
    return tuple(Decimal(str(round(v, 6))) for v in (middle - half, middle + half))


def open_trips(user):
    """Rides this user can still join: coming up, not their own, nobody blocked."""
    trips = (Trip.objects
             .filter(status=Trip.Status.SCHEDULED, departure_time__gt=timezone.now(),
                     driver__is_active=True)
             .exclude(driver=user)
             # Blocked either way (bookings.Block).
             .exclude(driver__blocks_made__blocked=user)
             .exclude(driver__blocks_received__blocker=user)
             .select_related('driver', 'vehicle', 'route')
             # Lists never draw the road line; the page of one ride still loads it.
             .defer('route__geometry')
             .prefetch_related('route__stops'))
    # Respect driver-imposed gender rules: hide rides the user can never join.
    if user.gender == User.Gender.MALE:
        trips = trips.exclude(gender_preference=Trip.GenderPreference.FEMALE_ONLY)
    elif user.gender == User.Gender.FEMALE:
        trips = trips.exclude(gender_preference=Trip.GenderPreference.MALE_ONLY)
    return trips


def active_booking_statuses():
    from bookings.models import Booking  # local import: bookings depends on rides
    return (Booking.Status.REQUESTED, Booking.Status.ACCEPTED)


def has_active_bookings(trip):
    return trip.bookings.filter(status__in=active_booking_statuses()).exists()


@transaction.atomic
def cancel_trip(trip, reason='', by_system=False):
    from bookings import services as booking_services
    trip.status = Trip.Status.CANCELLED
    trip.cancellation_reason = reason
    trip.save(update_fields=['status', 'cancellation_reason', 'updated_at'])
    trip.live_locations.all().delete()
    booking_services.cancel_all_for_trip(trip, reason, by_system)


def cancel_by_driver(trip, reason, later_too=False):
    """Cancel a ride and, if asked, the later days of the same repeated ride."""
    from bookings import pauses
    trips = [trip]
    if later_too and trip.series:
        trips += Trip.objects.filter(series=trip.series, status=Trip.Status.SCHEDULED,
                                     departure_time__gt=trip.departure_time)
    hours = max(pauses.driver_hours(t) for t in trips)
    with transaction.atomic():
        for each in trips:
            cancel_trip(each, reason)
        pauses.pause(trip.driver, 'offering_paused_until', hours)


def ensure_can_start(trip):
    """Same rules whether a pickup code or the driver's button starts the ride."""
    if trip.status != Trip.Status.SCHEDULED:
        raise ValidationError({'detail': 'This ride cannot be started.', 'code': 'invalid_status'})
    if timezone.now() < trip.departure_time - START_WINDOW:
        raise ValidationError({
            'detail': f'You can start the ride {CONF["START_WINDOW_MINUTES"]} minutes '
                      'before departure.', 'code': 'too_early'})
    if Trip.objects.filter(driver=trip.driver_id, status=Trip.Status.IN_PROGRESS).exists():
        raise ValidationError({'detail': 'Finish your current ride first.',
                               'code': 'ride_in_progress'})


@transaction.atomic
def start_trip(trip):
    from bookings import services as booking_services
    trip.status = Trip.Status.IN_PROGRESS
    trip.started_at = timezone.now()
    trip.save(update_fields=['status', 'started_at', 'updated_at'])
    booking_services.on_trip_started(trip)


@transaction.atomic
def complete_trip(trip, sure=True):
    from bookings import services as booking_services
    if not sure:
        booking_services.check_complete(trip)
    for booking in trip.bookings.filter(status='IN_PROGRESS').select_related('passenger'):
        booking_services.tell_admin_if_far(booking)  # before the positions are deleted
    trip.status = Trip.Status.COMPLETED
    trip.completed_at = timezone.now()
    trip.save(update_fields=['status', 'completed_at', 'updated_at'])
    trip.live_locations.all().delete()  # nobody is tracked after the ride
    booking_services.on_trip_completed(trip)


def close_missed_trips():
    """A ride nobody started would stay "upcoming" for ever and keep people waiting."""
    late = timezone.now() - timedelta(hours=CONF['LIVE_MAX_DELAY_HOURS'])
    finish_rides(before=late)
    for trip in Trip.objects.filter(status=Trip.Status.SCHEDULED, departure_time__lt=late):
        from bookings import pauses
        hours = pauses.driver_hours(trip)  # people were waiting for this driver
        cancel_trip(trip, 'The driver never started this ride, so it was closed.', by_system=True)
        pauses.pause(trip.driver, 'offering_paused_until', hours)
        notify(trip.driver, 'Your ride was closed',
               f'{trip.route.name} was never started, so it is closed. Please cancel rides you '
               'cannot drive.', Notification.Type.RIDE, {'trip_id': trip.id, 'role': 'driver'})
