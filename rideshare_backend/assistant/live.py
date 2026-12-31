"""
Questions about what is happening in the app right now: which rides go somewhere, how
many go along my route, how many people travel. Everything is counted from the database
when it is asked, with the same rules as the search page (rides.services.open_trips).
"""
from datetime import timedelta

from django.db.models import Q
from django.utils import timezone

from bookings.models import Booking
from bookings.services import expire_stale_bookings, money_summary
from rides import recommendations, saved
from rides.models import Trip
from rides.serializers import TripSerializer
from rides.services import active_booking_statuses, match_trip, open_trips

MOST = 300      # rides looked at for one question, the soonest first
SHOWN = 3       # rides shown as cards
WEEK = timedelta(days=7)


def rs(amount):
    return f'Rs. {amount:,}'


def count(number, one, many=None):
    return f'{number} {one if number == 1 else many or one + "s"}'


def first(text):
    """Like a sentence starts; the rest keeps its capitals."""
    return text[:1].upper() + text[1:]


def day_time(moment):
    local, today = timezone.localtime(moment), timezone.localdate()
    days = (local.date() - today).days
    day = {0: 'today', 1: 'tomorrow', -1: 'yesterday'}.get(days, f'on {local:%A, %d %B}')
    return f'{day} at {local:%I:%M %p}'.replace(' 0', ' ')


def window_of(slots):
    now = timezone.localtime()
    return slots['window'] or (now, now + WEEK, 'in the next 7 days')


def cards(found, user):
    """`found`: [(trip, match)] for the ride cards of the app."""
    found = found[:SHOWN]
    return TripSerializer([trip for trip, _ in found], many=True, context={
        'matches': {trip.id: match for trip, match in found}}).data


# ---------------------------------------------------------------------------
# "Rides from Multan to Lahore tomorrow", "sasti AC ride"
# ---------------------------------------------------------------------------
def _place(user, name):
    """(point, text): "home" is a place the user saved, anything else a name to look for."""
    if not name:
        return None, None
    place = user.safe_places.filter(name__icontains=name).first()
    if place:
        return (place.latitude, place.longitude), None
    for route in user.saved_routes.all():
        if name.lower() in route.from_name.lower():
            return (route.from_latitude, route.from_longitude), None
        if name.lower() in route.to_name.lower() or name.lower() in route.name.lower():
            return (route.to_latitude, route.to_longitude), None
    return None, name


def _joinable(user, slots):
    expire_stale_bookings()  # unanswered requests must not hide seats
    trips = open_trips(user).filter(available_seats__gte=slots['seats'] or 1).exclude(
        bookings__in=user.bookings.filter(status__in=active_booking_statuses()))
    if slots['ac']:
        trips = trips.filter(vehicle__has_ac=True)
    if slots['women']:
        trips = trips.filter(gender_preference=Trip.GenderPreference.FEMALE_ONLY)
    return trips


def _matching(user, slots, trips):
    (from_point, from_text), (to_point, to_text) = (
        _place(user, slots['from']), _place(user, slots['to']))
    for text in (from_text, to_text):
        if text:
            trips = trips.filter(Q(route__stops__name__icontains=text)
                                 | Q(route__stops__address__icontains=text)).distinct()
    found = []
    for trip in trips.order_by('departure_time')[:MOST]:
        match = match_trip(trip, from_point, to_point, None, from_text, to_text)
        if match:
            found.append((trip, match))
    if slots['cheap']:
        prices = {row['id']: row['fare_for_segment'] or row['fare_per_seat'] for row in
                  TripSerializer([t for t, _ in found], many=True, context={
                      'matches': {t.id: m for t, m in found}}).data}
        found.sort(key=lambda pair: prices[pair[0].id])
    return found


def _journey(slots):
    start, end = slots['from'], slots['to']
    return (f' from {start} to {end}' if start and end else f' from {start}' if start
            else f' to {end}' if end else '')


def find_rides(user, slots):
    start, end, when = window_of(slots)
    trips = _joinable(user, slots)
    inside = trips.filter(departure_time__gte=start, departure_time__lt=end)
    kind = ''.join((' with AC' if slots['ac'] else '', ' for women' if slots['women'] else '',
                    _journey(slots)))
    if not (slots['from'] or slots['to']):
        number = inside.count()
        if number and not slots['cheap']:
            _, picked = recommendations.recommend(user, inside, limit=SHOWN)
            found = [(trip, match) for trip, match, _ in picked]
            if not found:  # all of them are far from where this user travels
                return {'text': f'There are {number} rides in Pakistan {when}, but none near your '
                                'usual places. Tell me where you want to go.', 'screen': 'find'}
        else:
            found = _matching(user, slots, inside)
    else:
        found = _matching(user, slots, inside)
        number = len(found)
    if found:
        text = f'{first(when)}: {count(number, "ride")}{kind}.'
        if slots['cheap']:
            text += ' The cheapest one is first.'
        elif number > SHOWN:
            text += ' These fit best.' if not _journey(slots) else ' The next ones are:'
        return {'text': text, 'screen': 'find', 'rides': cards(found, user)}

    later = _matching(user, slots, trips) if slots['window'] else []
    if later:
        return {'text': f'{first(when)}: no ride{kind}. At other times there '
                        f'{"is" if len(later) == 1 else "are"} {count(len(later), "ride")}:',
                'screen': 'find', 'rides': cards(later, user)}
    return {'text': f'{first(when)}: no ride{kind}. Save the route, and I tell you as soon as '
                    'someone offers one.', 'screen': 'saved_routes'}


# ---------------------------------------------------------------------------
# "How many rides / people are on my route?"
# ---------------------------------------------------------------------------
def _along(route, trips):
    """Rides that pass both ends of a saved route, in the right order."""
    found = []
    ends = ((float(route.from_latitude), float(route.from_longitude)),
            (float(route.to_latitude), float(route.to_longitude)))
    pad = saved.CONF['SAVED_ROUTE_KM'] / 90
    for trip, road in trips:
        lats, lngs = [p[0] for p in road], [p[1] for p in road]
        if all(min(lats) - pad <= lat <= max(lats) + pad and min(lngs) - pad <= lng
               <= max(lngs) + pad for lat, lng in ends) and saved.goes_along(route, road):
            found.append(trip)
    return found


def _usual_time(route):
    return f' (around {route.leave_at:%I:%M %p})'.replace('(around 0', '(around ') if (
        route.leave_at) else ''


NO_ROUTE = {'text': 'You have no saved route yet, so I do not know your way. Save it once, like '
                    'home to university, and then ask me again. You can also ask: rides from '
                    'Multan to Lahore tomorrow.', 'screen': 'saved_routes'}


def route_rides(user, slots):
    if slots['from'] or slots['to']:
        return find_rides(user, slots)
    routes = list(user.saved_routes.all()[:5])
    if not routes:
        return NO_ROUTE
    start, end, when = window_of(slots)
    trips = _joinable(user, slots).filter(
        departure_time__gte=start, departure_time__lt=end).order_by('departure_time')[:MOST]
    trips = [(trip, saved.road_of(trip)) for trip in trips]
    lines, shown = [], []
    for route in routes:
        fits = _along(route, trips)
        if not fits:
            lines.append(f'"{route.name}": no ride {when}.')
            continue
        line = f'"{route.name}": {count(len(fits), "ride")} {when}.'
        on_time = [t for t in fits if saved.time_fits(route, t.departure_time)]
        if route.leave_at:
            line += (f' {len(on_time)} at your usual time{_usual_time(route)}.' if on_time
                     else f' None at your usual time{_usual_time(route)}.')
        lines.append(line)
        shown += on_time + fits
    shown = list(dict.fromkeys(shown))  # one ride can fit several routes
    if not shown:
        lines.append('I tell you as soon as someone offers a ride on your way.')
    pairs = [(trip, match_trip(trip)) for trip in shown[:SHOWN]]
    return {'text': '\n'.join(lines), 'screen': None if shown else 'saved_routes',
            'rides': cards(pairs, user)}


def route_people(user, slots):
    """Only numbers: nobody learns who the others are."""
    now = timezone.localtime()
    start, end, when = slots['window'] or (now, now + timedelta(hours=1), 'in the next hour')
    moving = Q(status=Trip.Status.SCHEDULED, departure_time__gte=start, departure_time__lt=end)
    if start <= now + timedelta(minutes=1):
        moving |= Q(status=Trip.Status.IN_PROGRESS)
    trips = list(Trip.objects.filter(moving).select_related('route').prefetch_related(
        'route__stops').order_by('departure_time')[:MOST])
    routes = list(user.saved_routes.all()[:5])

    def line(found):
        people = len(found) + sum(t.booked_seats for t in found)
        running = sum(t.status == Trip.Status.IN_PROGRESS for t in found)
        text = f'{count(people, "person", "people")} in {count(len(found), "car")}'
        return text + (f', {running} of them on the road now.' if running else '.')

    lines = [f'Travelling with RideShare {when}: {line(trips)}' if trips
             else f'Nobody travels with RideShare {when}.']
    if trips:
        roads = [(trip, saved.road_of(trip)) for trip in trips]
        for route in routes:
            fits = _along(route, roads)
            lines.append(f'On "{route.name}": {line(fits)}' if fits
                         else f'On "{route.name}": nobody {when}.')
    if not routes:
        lines.append('Save your route, and I can also count the people on your way.')
    return {'text': '\n'.join(lines), 'screen': None if routes else 'saved_routes'}


# ---------------------------------------------------------------------------
# About the user
# ---------------------------------------------------------------------------
def spending(user, slots):
    money = money_summary(user, as_driver=False)
    if not money['rides'] and not money['waiting']:
        return {'text': 'You have not paid for a ride yet.', 'screen': 'spent'}
    text = (f'You spent {rs(money["total"])} on {count(money["rides"], "ride")}, '
            f'{rs(money["this_month"])} of it this month.')
    if money['waiting']:
        text += f' {rs(money["waiting"])} is not settled yet.'
    return {'text': text, 'screen': 'spent'}


def my_rating(user, slots):
    lines = [f'As a {role}, you have {rating} of 5 stars from {count(number, "rating")}.'
             for role, rating, number in (
                 ('driver', user.driver_rating, user.driver_rating_count),
                 ('passenger', user.passenger_rating, user.passenger_rating_count)) if number]
    if not lines:
        return {'text': 'Nobody rated you yet. You get your first stars after a finished ride.',
                'screen': 'reviews'}
    return {'text': '\n'.join(lines), 'screen': 'reviews'}


def my_vehicles(user, slots):
    vehicles = list(user.vehicles.filter(is_active=True))
    if not vehicles:
        return {'text': 'You have no vehicle yet. Add one with its pictures, and our team checks '
                        'it.', 'screen': 'vehicles'}
    state = {'VERIFIED': 'checked, you can use it', 'PENDING': 'our team is checking it',
             'REJECTED': 'not accepted, please correct it'}
    return {'text': '\n'.join(f'{v.company} {v.model_name}, {v.plate_number}: {state[v.status]}.'
                              for v in vehicles[:5]), 'screen': 'vehicles'}


def my_stats(user, slots):
    lines = []
    if Trip.objects.filter(driver=user, status=Trip.Status.COMPLETED).exists():
        s = saved.driver_analytics(user)
        lines.append(f'As a driver: {count(s["rides"], "ride")}, '
                     f'{count(s["passengers"], "passenger")}, {s["km"]:,} km, '
                     f'{rs(s["earned"])} earned.')
        if s['routes']:
            top = s['routes'][0]
            lines.append(f'Most often you drove {top["from"]} → {top["to"]}.')
    taken = user.bookings.filter(status=Booking.Status.COMPLETED).count()
    if taken:
        lines.append(f'As a passenger: {count(taken, "ride")}.')
    if not lines:
        return {'text': 'You have no finished ride yet.', 'screen': 'find'}
    return {'text': '\n'.join(lines), 'screen': 'analytics' if len(lines) > 1 else 'rides'}


def news(user, slots):
    unread = user.notifications.filter(is_read=False)
    number = unread.count()
    if not number:
        return {'text': 'Nothing new. You have read everything.', 'screen': 'notifications'}
    lines = [f'You have {count(number, "unread notification")}.']
    lines += [f'{n.title}: {n.message}' for n in unread[:3]]
    return {'text': '\n'.join(lines), 'screen': 'notifications', 'actions': [{
        'label': 'Mark all as read', 'method': 'POST', 'path': '/notifications/read-all/',
        'data': {},
        'done': 'Done. Everything is marked as read.'}]}
