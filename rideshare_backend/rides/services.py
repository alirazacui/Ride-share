"""
Route distance, fare calculation and ride matching.

Fare (per seat, full route) — cost sharing, numbers editable in admin (FareSettings):
    trip fuel cost = distance / km_per_litre[vehicle type] * fuel price * fuel factor
    per seat       = trip fuel cost * (1 + wear & tear %) / seats in the vehicle
    rounded to Rs. 10, never below the minimum fare.

A passenger travelling only part of the route pays a share proportional to
the distance between their pickup and drop-off stops:
    A→C = Rs. 200 (10 km), A→B = 6 km  =>  A→B = 6/10 * 200 = Rs. 120
"""
from decimal import Decimal

from django.conf import settings
from django.db import transaction
from django.utils import timezone

from common.geo import haversine_km, path_length_km

from .models import FareSettings, Route, RouteStop, Trip

CONF = settings.RIDESHARE


def _round_fare(amount, fare_settings=None):
    s = fare_settings or FareSettings.load()
    step = s.rounding or 1
    return int(max(s.min_fare, round(amount / step) * step))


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
        'per_seat': _round_fare(with_wear / seats, s),
        'min_fare': s.min_fare,
        'max_fare': _round_fare(with_wear / seats, s) * s.max_override_multiplier,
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


def active_booking_statuses():
    from bookings.models import Booking  # local import: bookings depends on rides
    return (Booking.Status.REQUESTED, Booking.Status.ACCEPTED)


def has_active_bookings(trip):
    return trip.bookings.filter(status__in=active_booking_statuses()).exists()


@transaction.atomic
def cancel_trip(trip, reason=''):
    from bookings import services as booking_services
    trip.status = Trip.Status.CANCELLED
    trip.cancellation_reason = reason
    trip.save(update_fields=['status', 'cancellation_reason', 'updated_at'])
    booking_services.cancel_all_for_trip(trip, reason)


@transaction.atomic
def start_trip(trip):
    from bookings import services as booking_services
    trip.status = Trip.Status.IN_PROGRESS
    trip.started_at = timezone.now()
    trip.save(update_fields=['status', 'started_at', 'updated_at'])
    booking_services.on_trip_started(trip)


@transaction.atomic
def complete_trip(trip):
    from bookings import services as booking_services
    trip.status = Trip.Status.COMPLETED
    trip.completed_at = timezone.now()
    trip.save(update_fields=['status', 'completed_at', 'updated_at'])
    booking_services.on_trip_completed(trip)
