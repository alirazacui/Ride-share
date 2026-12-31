"""
Saved routes and safe places.

A new ride is compared with everyone's saved routes: both ends must be close to the
road, in the right order, at about the right time. Each person hears about a ride once,
also when it repeats for two weeks or fits several of their routes.
"""
from django.conf import settings
from django.db import transaction
from django.db.models import Q
from django.utils import timezone

from accounts.models import User
from common.geo import haversine_km, project_on_path
from notifications.models import Notification
from notifications.services import notify

from .models import SafeArrival, SafePlace, SavedRoute, Trip

CONF = settings.RIDESHARE


# ---------------------------------------------------------------------------
# "Someone is going your way"
# ---------------------------------------------------------------------------
def road_of(trip):
    points = trip.route.geometry or [
        (s.latitude, s.longitude) for s in trip.route.stops.all()]
    return [(float(p[0]), float(p[1])) for p in points]


def time_fits(route, departure):
    local = timezone.localtime(departure)
    if route.days and local.weekday() not in route.days:
        return False
    if route.leave_at is None:
        return True
    gap = abs(local.hour * 60 + local.minute - route.leave_at.hour * 60 - route.leave_at.minute)
    return min(gap, 24 * 60 - gap) <= CONF['SAVED_ROUTE_MINUTES']


def goes_along(route, road):
    near = CONF['SAVED_ROUTE_KM']
    start = project_on_path(route.from_latitude, route.from_longitude, road)
    if start[0] > near:
        return False
    end = project_on_path(route.to_latitude, route.to_longitude, road)
    return end[0] <= near and start[1] < end[1]


def saved_routes_for(trip, road):
    """Saved routes of people who may join this ride and start inside its area."""
    pad = CONF['SAVED_ROUTE_KM'] / 90  # degrees, a little generous
    lats, lngs = [p[0] for p in road], [p[1] for p in road]
    routes = (SavedRoute.objects
              .filter(alerts=True, user__is_active=True,
                      from_latitude__range=(min(lats) - pad, max(lats) + pad),
                      from_longitude__range=(min(lngs) - pad, max(lngs) + pad),
                      to_latitude__range=(min(lats) - pad, max(lats) + pad),
                      to_longitude__range=(min(lngs) - pad, max(lngs) + pad))
              .exclude(user=trip.driver_id)
              .exclude(user__blocks_made__blocked=trip.driver_id)
              .exclude(user__blocks_received__blocker=trip.driver_id))
    if trip.gender_preference == Trip.GenderPreference.FEMALE_ONLY:
        routes = routes.filter(user__gender=User.Gender.FEMALE)
    elif trip.gender_preference == Trip.GenderPreference.MALE_ONLY:
        routes = routes.filter(user__gender=User.Gender.MALE)
    return routes.select_related('user')


def tell_people_on_the_way(trip_id):
    """Returns how many people were told."""
    trip = (Trip.objects.select_related('route', 'driver').filter(
        pk=trip_id, status=Trip.Status.SCHEDULED).first())
    if trip is None:
        return 0
    days = [trip]
    if trip.series:
        days = list(Trip.objects.filter(series=trip.series, status=Trip.Status.SCHEDULED)
                    .order_by('departure_time'))
    road = road_of(trip)
    told = set()
    for route in saved_routes_for(trip, road):
        if route.user_id in told:
            continue
        ride = next((d for d in days if time_fits(route, d.departure_time)), None)
        if ride is None or not goes_along(route, road):
            continue
        told.add(route.user_id)
        when = timezone.localtime(ride.departure_time)
        notify(route.user, f'A ride for "{route.name}"',
               f'{trip.driver.first_name} is going your way on {when:%A, %d %B at %I:%M %p}, for '
               f'Rs. {ride.fare_per_seat} a seat.' + (
                   ' The ride repeats on other days.' if len(days) > 1 else ''),
               Notification.Type.RIDE, {'trip_id': ride.id, 'role': 'passenger'})
    return len(told)


def announce(trip):
    """After the ride is saved; in the background when a worker is running."""
    from notifications.mail import in_background
    from notifications.tasks import tell_people_on_the_way as task
    transaction.on_commit(lambda: in_background(task, trip.id))


# ---------------------------------------------------------------------------
# "Arrived safely"
# ---------------------------------------------------------------------------
def boarding_point(trip, user):
    """Where this person got into the car."""
    if trip.driver_id == user.id:
        first = trip.route.stops.first()
        return (first.latitude, first.longitude) if first else None
    booking = trip.bookings.filter(passenger=user, status='IN_PROGRESS').first()
    return ((booking.pickup_latitude, booking.pickup_longitude)
            if booking and booking.pickup_latitude is not None else None)


def check_arrival(trip, user, location):
    """
    Tell the emergency contact when a running ride reaches one of the user's safe
    places. Not the place they started from: leaving home is no arrival.
    """
    if trip.status != Trip.Status.IN_PROGRESS:
        return None
    here = (location.latitude, location.longitude)
    place = next((p for p in SafePlace.objects.filter(user=user) if haversine_km(
        *here, p.latitude, p.longitude) <= CONF['SAFE_PLACE_KM']), None)
    if place is None:
        return None
    start = boarding_point(trip, user)
    if start is None or haversine_km(
            *start, place.latitude, place.longitude) <= 2 * CONF['SAFE_PLACE_KM']:
        return None
    arrival, new = SafeArrival.objects.get_or_create(
        trip=trip, user=user, defaults={'place': place.name})
    if not new:
        return None
    from safety.models import EmergencyContact  # local: safety depends on this app
    contact = EmergencyContact.objects.filter(user=user).first()
    if contact:
        from notifications.emails import send
        send('safe_arrival', [contact.email], {
            'contact': contact.name, 'name': user.full_name, 'place': place.name,
            'time': f'{timezone.localtime():%I:%M %p}'.lstrip('0')})
    notify(user, f'You arrived at {place.name}',
           f'We told {contact.name} that you are there.' if contact
           else 'Add an emergency contact and we will tell them next time.',
           Notification.Type.SAFETY, {})
    return arrival


# ---------------------------------------------------------------------------
# Driver analytics
# ---------------------------------------------------------------------------
def driver_analytics(user):
    """What a driver did so far: rides, people, distance, and the routes they drive."""
    from bookings.models import Booking, Payment  # local: bookings depends on rides

    finished = Trip.objects.filter(driver=user, status=Trip.Status.COMPLETED)
    trips = list(finished.select_related('route').prefetch_related('route__stops')
                 .defer('route__geometry').order_by('-departure_time'))
    carried = Booking.objects.filter(trip__driver=user, status='COMPLETED')
    seats = dict.fromkeys((t.id for t in trips), 0)
    for trip_id, count in carried.values_list('trip', 'number_of_seats'):
        if trip_id in seats:
            seats[trip_id] += count
    earned = {}
    for trip_id, amount in (Payment.objects.filter(
            booking__trip__driver=user, booking__payment_status='COMPLETED')
            .values_list('booking__trip', 'amount')):
        earned[trip_id] = earned.get(trip_id, 0) + amount

    routes, weekdays, km = {}, [0] * 7, 0.0
    for trip in trips:
        stops = list(trip.route.stops.all())
        length = float(trip.route.total_distance_km)
        km += length
        weekdays[timezone.localtime(trip.departure_time).weekday()] += 1
        key = (stops[0].name, stops[-1].name) if len(stops) > 1 else (trip.route.name, '')
        row = routes.setdefault(key, {
            'from': key[0], 'to': key[1], 'rides': 0, 'passengers': 0, 'earned': 0,
            'km': round(length, 1), 'last': trip.departure_time,
            'line': [[float(s.latitude), float(s.longitude)] for s in stops]})
        row['rides'] += 1
        row['passengers'] += seats[trip.id]
        row['earned'] += earned.get(trip.id, 0)
    offered = sum(t.total_seats for t in trips)
    filled = sum(seats.values())
    cancelled = Trip.objects.filter(driver=user, status=Trip.Status.CANCELLED).count()
    total = sum(earned.values())
    return {
        'rides': len(trips), 'cancelled': cancelled, 'passengers': filled, 'km': round(km),
        'earned': total, 'per_ride': round(total / len(trips)) if trips else 0,
        'seats_filled_percent': round(100 * filled / offered) if offered else 0,
        # One shared car instead of one car per passenger (about 120 g CO2 a km).
        'co2_saved_kg': round(sum(
            seats[t.id] * float(t.route.total_distance_km) for t in trips) * .12),
        'weekdays': weekdays,
        'routes': sorted(routes.values(), key=lambda r: -r['rides'])[:20],
    }


# ---------------------------------------------------------------------------
# For "Rides for you"
# ---------------------------------------------------------------------------
def journeys(user):
    """Saved routes say more than any search, so they always count fully."""
    result = []
    for route in user.saved_routes.all():
        days = set(route.days)
        weekend = days and days <= {5, 6}
        result.append({
            'weight': 1.0, 'from': (float(route.from_latitude), float(route.from_longitude)),
            'to': (float(route.to_latitude), float(route.to_longitude)),
            'hour': route.leave_at.hour + route.leave_at.minute / 60 if route.leave_at else None,
            'weekend': None if not days or days & {5, 6} and not weekend else bool(weekend),
            'per_km': None, 'ac': None})
    return result
