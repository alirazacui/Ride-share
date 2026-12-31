"""
Live tracking.

Who may share and see positions, and when:
* from START_WINDOW before departure until the ride ends;
* the driver sees passengers who are still waiting to be picked up;
* a passenger sees the driver, never the other passengers;
* admins see every live ride (dashboard).

Only the newest position of each person is stored, and it is deleted when the
ride ends.
"""
from datetime import timedelta

from django.conf import settings
from django.db.models import Q
from django.utils import timezone

from bookings.models import Booking
from bookings.services import notify_driver_arrived, route_path
from common.geo import haversine_km, path_length_km, project_on_path

from .models import LiveLocation, Trip
from .saved import check_arrival
from .services import START_WINDOW

CONF = settings.RIDESHARE
TRAVELLING = (Booking.Status.ACCEPTED, Booking.Status.IN_PROGRESS)


def live_trips():
    """Rides running now, or close enough to departure that people are meeting."""
    return Trip.objects.filter(
        Q(status=Trip.Status.IN_PROGRESS)
        | Q(status=Trip.Status.SCHEDULED,
            departure_time__lte=timezone.now() + START_WINDOW,
            # A ride nobody started is not live for ever.
            departure_time__gte=timezone.now() - timedelta(hours=CONF['LIVE_MAX_DELAY_HOURS'])))


def live_trips_for(user):
    return (live_trips()
            .filter(Q(driver=user) | Q(bookings__passenger=user, bookings__status__in=TRAVELLING))
            .distinct().select_related('driver', 'vehicle', 'route'))


def save_location(trip, user, data):
    location, _ = LiveLocation.objects.update_or_create(trip=trip, user=user, defaults=data)
    if trip.driver_id == user.id:
        _tell_waiting_passengers(trip, location)
        if trip.status == Trip.Status.IN_PROGRESS:
            from safety.watch import check_route  # local: safety depends on this app
            check_route(trip, location)
    check_arrival(trip, user, location)
    return location


def _tell_waiting_passengers(trip, location):
    near = CONF['ARRIVED_RADIUS_KM']
    waiting = trip.bookings.filter(
        status=Booking.Status.ACCEPTED, driver_arrived_at=None,
        pickup_latitude__isnull=False).select_related('passenger')
    for booking in waiting:
        if haversine_km(location.latitude, location.longitude,
                        booking.pickup_latitude, booking.pickup_longitude) <= near:
            # Conditional update: two positions at the same moment notify once.
            if Booking.objects.filter(pk=booking.pk, driver_arrived_at=None).update(
                    driver_arrived_at=timezone.now()):
                notify_driver_arrived(booking)


# ---------------------------------------------------------------------------
# What one person sees
# ---------------------------------------------------------------------------
def _person(user, location, **extra):
    return {'id': user.id, 'name': user.full_name, 'phone': user.phone,
            'location': position(location), **extra}


def position(location):
    if location is None:
        return None
    age = max(0, int((timezone.now() - location.updated_at).total_seconds()))
    return {'latitude': float(location.latitude), 'longitude': float(location.longitude),
            'accuracy_m': location.accuracy_m, 'heading': location.heading,
            'speed_kmh': location.speed_kmh, 'seconds_ago': age}


def _point(booking, which):
    return {'booking': booking.id, 'kind': which,
            'name': getattr(booking, f'{which}_name') or getattr(
                booking.from_stop if which == 'pickup' else booking.to_stop, 'name', ''),
            'latitude': float(getattr(booking, f'{which}_latitude')),
            'longitude': float(getattr(booking, f'{which}_longitude')),
            'km': float(getattr(booking, f'{which}_km') or 0)}


class _Path:
    """The ride's road line, for distances along the road."""

    def __init__(self, trip):
        self.points = route_path(trip)
        self._length = path_length_km(self.points)
        # The drawn line can differ slightly from the stored route length.
        self._scale = (float(trip.route.total_distance_km) / self._length
                       if self._length else 1)

    def locate(self, latitude, longitude):
        """(km from the start of the route, is this place on the route?)"""
        off, along, _ = project_on_path(latitude, longitude, self.points)
        return along * self._scale, off <= CONF['BOOKING_MAX_OFF_ROUTE_KM']


def _driver_target(trip, bookings, driver_km):
    """The next place the driver has to go to."""
    points = [_point(b, 'pickup') for b in bookings if b.status == Booking.Status.ACCEPTED]
    points += [
        p for p in (_point(b, 'dropoff') for b in bookings
                    if b.status == Booking.Status.IN_PROGRESS)
        # Passengers stay "on board" until the ride ends: skip drop-offs already passed.
        if driver_km is None or p['km'] > driver_km - 0.1
    ]
    if points:
        return min(points, key=lambda p: p['km'])
    last = trip.route.stops.last()
    return {'booking': None, 'kind': 'end', 'name': last.name,
            'latitude': float(last.latitude), 'longitude': float(last.longitude),
            'km': float(last.distance_from_start_km)}


def _distance_and_eta(location, target, path):
    """From a live position to a target: along the route when on it, else estimated."""
    if location is None:
        return None, None
    km, on_route = path.locate(location.latitude, location.longitude)
    if on_route and target['km'] >= km:
        distance = target['km'] - km
    else:
        distance = haversine_km(location.latitude, location.longitude,
                                target['latitude'], target['longitude']) * 1.3
    minutes = round(distance / CONF['AVERAGE_SPEED_KMH'] * 60)
    return round(distance, 2), max(1, minutes) if distance > 0.05 else 0


def snapshot(trip, viewer):
    locations = {loc.user_id: loc for loc in trip.live_locations.all()}
    bookings = [b for b in trip.bookings.filter(status__in=TRAVELLING)
                .select_related('passenger', 'from_stop', 'to_stop')
                if b.pickup_latitude is not None and b.dropoff_latitude is not None]
    path = _Path(trip)
    driver_location = locations.get(trip.driver_id)
    is_driver = trip.driver_id == viewer.id

    if is_driver:
        driver_km = None
        if driver_location:
            km, on_route = path.locate(driver_location.latitude, driver_location.longitude)
            driver_km = km if on_route else None
        target = _driver_target(trip, bookings, driver_km)
    else:
        bookings = [b for b in bookings if b.passenger_id == viewer.id]
        mine = bookings[0]
        target = _point(mine, 'pickup' if mine.status == Booking.Status.ACCEPTED else 'dropoff')

    distance, minutes = _distance_and_eta(driver_location, target, path)
    return {
        'trip': trip.id,
        'status': trip.status,
        'role': 'driver' if is_driver else 'passenger',
        'driver': _person(trip.driver, driver_location),
        'passengers': [
            _person(b.passenger,
                    # Once on board they are where the driver is.
                    locations.get(b.passenger_id) if b.status == Booking.Status.ACCEPTED else None,
                    booking=b.id, status=b.status,
                    pickup=_point(b, 'pickup'), dropoff=_point(b, 'dropoff'))
            for b in bookings
        ],
        # Where this person goes next, and how far the car is from it.
        'target': target,
        'distance_km': distance,
        'eta_minutes': minutes,
    }
