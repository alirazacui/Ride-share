"""
Booking rules.

* Pickup / drop-off: a stop of the route, or any point on the route line
  (snapped to the line; must be within BOOKING_MAX_OFF_ROUTE_KM of it).
* Fare: share of the driver's fare equal to the share of the distance
  (rides.services.proportional_fare) — always computed here, never trusted
  from the app.
* Negotiation (only on rides marked negotiable): the passenger may offer a
  fare; the driver accepts, rejects or counters; the passenger accepts or
  counters back… up to Booking.MAX_OFFERS offers in total.
* Seat counts change with conditional UPDATE queries so two passengers can
  never take the same last seat, whatever the database.
"""
from datetime import timedelta
from decimal import Decimal

from django.conf import settings
from django.db import transaction
from django.db.models import F, Q
from django.utils import timezone
from rest_framework.exceptions import ValidationError

from common.geo import haversine_km, project_on_path
from notifications.models import Notification
from notifications.services import notify
from rides.models import FareSettings, Trip
from rides.services import proportional_fare

from .models import Booking, FareOffer

CONF = settings.RIDESHARE
Party = Booking.Party


def _error(detail, code):
    return ValidationError({'detail': detail, 'code': code})


def _release_seats(booking):
    Trip.objects.filter(pk=booking.trip_id).update(
        available_seats=F('available_seats') + booking.number_of_seats)


def _notify(user, title, message, booking, role):
    """role tells the app which screen to open: 'driver' or 'passenger'."""
    notify(user, title, message, Notification.Type.BOOKING,
           {'booking_id': booking.id, 'trip_id': booking.trip_id, 'role': role})


def _rs(amount):
    return f'Rs. {amount:,}'


# ---------------------------------------------------------------------------
# Pickup / drop-off points
# ---------------------------------------------------------------------------
def route_path(trip):
    """The line a passenger can pick points on: road geometry, else the stops."""
    geometry = trip.route.geometry or []
    if len(geometry) >= 2:
        return [(p[0], p[1]) for p in geometry]
    return [(s.latitude, s.longitude) for s in trip.route.stops.all()]


def resolve_point(trip, *, stop=None, latitude=None, longitude=None, name=''):
    """
    Turn a stop, or a tapped point, into {name, latitude, longitude, km, stop}.
    `km` is the distance along the route from its first stop.
    """
    if stop is not None:
        if stop.route_id != trip.route_id:
            raise _error("Pickup and drop-off must be on this ride's route.", 'invalid_point')
        return {'name': stop.name, 'latitude': stop.latitude, 'longitude': stop.longitude,
                'km': float(stop.distance_from_start_km), 'stop': stop}

    path = route_path(trip)
    off_km, along_km, (snap_lat, snap_lng) = project_on_path(latitude, longitude, path)
    max_off = CONF['BOOKING_MAX_OFF_ROUTE_KM']
    if off_km > max_off:
        raise _error(f"Please choose a point on the ride's route (within "
                     f'{int(max_off * 1000)} m of the line).', 'off_route')

    # The drawn line can differ slightly from the stored route length: scale.
    path_km = sum(haversine_km(a[0], a[1], b[0], b[1]) for a, b in zip(path, path[1:]))
    total = float(trip.route.total_distance_km)
    km = along_km * total / path_km if path_km > 0 else 0.0
    return {'name': (name or 'Point on route')[:200],
            'latitude': Decimal(f'{snap_lat:.6f}'), 'longitude': Decimal(f'{snap_lng:.6f}'),
            'km': round(km, 2), 'stop': None}


def quote(trip, pickup, dropoff):
    """Per-seat fare at the driver's price for pickup → drop-off."""
    if dropoff['km'] - pickup['km'] < 0.05:
        raise _error('Drop-off must come after pickup along the route.', 'invalid_points')
    return proportional_fare(trip.fare_per_seat, dropoff['km'] - pickup['km'],
                             float(trip.route.total_distance_km))


def _check_offer(fare, listed):
    low = FareSettings.load().min_fare
    if not low <= fare <= listed:
        raise _error(f'Offer must be between {_rs(low)} and {_rs(listed)} per seat.',
                     'invalid_offer')


def _check_can_negotiate(booking):
    if not booking.trip.is_negotiable:
        raise _error('The driver does not accept fare offers on this ride.', 'not_negotiable')
    if booking.offers.count() >= Booking.MAX_OFFERS:
        raise _error('No more counter-offers — please accept or decline.', 'offer_limit')


# ---------------------------------------------------------------------------
# Passenger
# ---------------------------------------------------------------------------
@transaction.atomic
def create_booking(passenger, trip, pickup, dropoff, male_seats, female_seats,
                   special_request='', proposed_fare=None):
    """pickup / dropoff: dicts from resolve_point()."""
    seats = male_seats + female_seats

    if trip.driver_id == passenger.id:
        raise _error('You cannot book your own ride.', 'own_ride')
    if trip.status != Trip.Status.SCHEDULED or trip.departure_time <= timezone.now():
        raise _error('This ride is no longer available for booking.', 'ride_unavailable')
    if seats < 1:
        raise _error('Book at least one seat.', 'invalid_seats')
    if trip.gender_preference == Trip.GenderPreference.FEMALE_ONLY and male_seats:
        raise _error('This ride is for female passengers only.', 'gender_restricted')
    if trip.gender_preference == Trip.GenderPreference.MALE_ONLY and female_seats:
        raise _error('This ride is for male passengers only.', 'gender_restricted')
    if Booking.objects.filter(trip=trip, passenger=passenger,
                              status__in=Booking.ACTIVE_STATUSES).exists():
        raise _error('You already have an active booking on this ride.', 'duplicate_booking')

    listed = quote(trip, pickup, dropoff)
    if proposed_fare is not None:
        if not trip.is_negotiable:
            raise _error('The driver does not accept fare offers on this ride.',
                         'not_negotiable')
        _check_offer(proposed_fare, listed)

    # Lock the seats atomically (fails if someone else took them first).
    locked = Trip.objects.filter(pk=trip.pk, available_seats__gte=seats).update(
        available_seats=F('available_seats') - seats)
    if not locked:
        raise _error('Not enough seats left on this ride.', 'not_enough_seats')

    fare = proposed_fare if proposed_fare is not None else listed
    booking = Booking.objects.create(
        trip=trip, passenger=passenger,
        from_stop=pickup['stop'], to_stop=dropoff['stop'],
        pickup_name=pickup['name'], pickup_latitude=pickup['latitude'],
        pickup_longitude=pickup['longitude'], pickup_km=pickup['km'],
        dropoff_name=dropoff['name'], dropoff_latitude=dropoff['latitude'],
        dropoff_longitude=dropoff['longitude'], dropoff_km=dropoff['km'],
        male_seats=male_seats, female_seats=female_seats, number_of_seats=seats,
        listed_fare_per_seat=listed, fare_per_seat=fare, total_fare=fare * seats,
        offer_by=Party.PASSENGER if proposed_fare is not None else '',
        special_request=special_request,
    )
    route = f'{pickup["name"]} → {dropoff["name"]}'
    if proposed_fare is not None:
        FareOffer.objects.create(booking=booking, made_by=Party.PASSENGER,
                                 fare_per_seat=proposed_fare)
        _notify(trip.driver, 'New booking request with a fare offer',
                f'{passenger.full_name} offers {_rs(proposed_fare)} per seat '
                f'(your price {_rs(listed)}) for {seats} seat(s), {route}.', booking, 'driver')
    else:
        _notify(trip.driver, 'New booking request',
                f'{passenger.full_name} requested {seats} seat(s), {route}, '
                f'{_rs(listed)} per seat.', booking, 'driver')
    return booking


@transaction.atomic
def cancel_by_passenger(booking, reason=''):
    if booking.status not in Booking.ACTIVE_STATUSES:
        raise _error('This booking cannot be cancelled.', 'invalid_status')
    booking.status = Booking.Status.CANCELLED
    booking.cancelled_by = Booking.CancelledBy.PASSENGER
    booking.cancellation_reason = reason
    booking.offer_by = ''
    booking.save(update_fields=['status', 'cancelled_by', 'cancellation_reason', 'offer_by',
                                'updated_at'])
    _release_seats(booking)
    _notify(booking.trip.driver, 'Booking cancelled',
            f'{booking.passenger.full_name} cancelled their booking.', booking, 'driver')


def waiting_for(booking):
    """Who must answer next on a pending request: DRIVER, PASSENGER or None."""
    if booking.status != Booking.Status.REQUESTED:
        return None
    return Party.PASSENGER if booking.offer_by == Party.DRIVER else Party.DRIVER


def _ensure_waiting_for(booking, party):
    if booking.status != Booking.Status.REQUESTED:
        raise _error(f'This booking is already {booking.get_status_display().lower()}.',
                     'invalid_status')
    if booking.trip.status != Trip.Status.SCHEDULED:
        raise _error('This ride is no longer scheduled.', 'ride_unavailable')
    if waiting_for(booking) != party:
        other = 'the passenger' if party == Party.DRIVER else 'the driver'
        raise _error(f'Waiting for {other} to reply.', 'not_your_turn')


@transaction.atomic
def accept_driver_offer(booking):
    """Passenger accepts the driver's counter-offer → booking confirmed."""
    _ensure_waiting_for(booking, Party.PASSENGER)
    _confirm(booking)
    _notify(booking.trip.driver, 'Fare agreed — booking confirmed',
            f'{booking.passenger.full_name} accepted {_rs(booking.fare_per_seat)} per seat.',
            booking, 'driver')


@transaction.atomic
def counter_by_passenger(booking, fare):
    _ensure_waiting_for(booking, Party.PASSENGER)
    _check_can_negotiate(booking)
    _check_offer(fare, booking.listed_fare_per_seat)
    _set_offer(booking, Party.PASSENGER, fare)
    _notify(booking.trip.driver, 'New fare offer',
            f'{booking.passenger.full_name} offers {_rs(fare)} per seat.', booking, 'driver')


# ---------------------------------------------------------------------------
# Driver
# ---------------------------------------------------------------------------
@transaction.atomic
def accept_booking(booking):
    """Driver accepts the request (at the passenger's offered fare, if any)."""
    _ensure_waiting_for(booking, Party.DRIVER)
    _confirm(booking)
    departure = timezone.localtime(booking.trip.departure_time)
    _notify(booking.passenger, 'Booking confirmed',
            f'{booking.trip.driver.full_name} accepted your booking for '
            f'{departure:%d %b, %I:%M %p} at {_rs(booking.fare_per_seat)} per seat.',
            booking, 'passenger')


@transaction.atomic
def reject_booking(booking, reason=''):
    _ensure_waiting_for(booking, Party.DRIVER)
    booking.status = Booking.Status.REJECTED
    booking.rejection_reason = reason
    booking.offer_by = ''
    booking.responded_at = timezone.now()
    booking.save(update_fields=['status', 'rejection_reason', 'offer_by', 'responded_at',
                                'updated_at'])
    _release_seats(booking)
    _notify(booking.passenger, 'Booking rejected',
            'The driver could not accept your booking.' + (f' Reason: {reason}' if reason else ''),
            booking, 'passenger')


@transaction.atomic
def counter_by_driver(booking, fare):
    _ensure_waiting_for(booking, Party.DRIVER)
    _check_can_negotiate(booking)
    _check_offer(fare, booking.listed_fare_per_seat)
    _set_offer(booking, Party.DRIVER, fare)
    _notify(booking.passenger, 'The driver sent a counter-offer',
            f'{booking.trip.driver.full_name} can do {_rs(fare)} per seat. '
            'Accept it, or make another offer.', booking, 'passenger')


def _confirm(booking):
    booking.status = Booking.Status.ACCEPTED
    booking.offer_by = ''
    booking.responded_at = timezone.now()
    booking.save(update_fields=['status', 'offer_by', 'responded_at', 'updated_at'])


def _set_offer(booking, party, fare):
    FareOffer.objects.create(booking=booking, made_by=party, fare_per_seat=fare)
    booking.fare_per_seat = fare
    booking.total_fare = fare * booking.number_of_seats
    booking.offer_by = party
    booking.save(update_fields=['fare_per_seat', 'total_fare', 'offer_by', 'updated_at'])


# ---------------------------------------------------------------------------
# Called from the rides app
# ---------------------------------------------------------------------------
def cancel_all_for_trip(trip, reason=''):
    """Driver cancelled the ride: cancel every active booking and tell passengers."""
    for booking in trip.bookings.filter(status__in=Booking.ACTIVE_STATUSES):
        booking.status = Booking.Status.CANCELLED
        booking.cancelled_by = Booking.CancelledBy.DRIVER
        booking.cancellation_reason = reason
        booking.offer_by = ''
        booking.save(update_fields=['status', 'cancelled_by', 'cancellation_reason', 'offer_by',
                                    'updated_at'])
        _release_seats(booking)
        _notify(booking.passenger, 'Ride cancelled',
                'The driver cancelled the ride.' + (f' Reason: {reason}' if reason else ''),
                booking, 'passenger')


def on_trip_started(trip):
    # Requests nobody answered can no longer be accepted.
    for booking in trip.bookings.filter(status=Booking.Status.REQUESTED):
        _expire(booking)
    for booking in trip.bookings.filter(status=Booking.Status.ACCEPTED):
        booking.status = Booking.Status.IN_PROGRESS
        booking.save(update_fields=['status', 'updated_at'])
        _notify(booking.passenger, 'Ride started', 'Your ride has started.', booking,
                'passenger')


def on_trip_completed(trip):
    for booking in trip.bookings.filter(status=Booking.Status.IN_PROGRESS):
        booking.status = Booking.Status.COMPLETED
        booking.save(update_fields=['status', 'updated_at'])
        _notify(booking.passenger, 'Ride completed', 'Your ride is complete.', booking,
                'passenger')


# ---------------------------------------------------------------------------
# Expiry: nobody answered within the timeout, or the ride already left
# ---------------------------------------------------------------------------
def _expire(booking):
    booking.status = Booking.Status.EXPIRED
    booking.cancelled_by = Booking.CancelledBy.SYSTEM
    booking.offer_by = ''
    booking.save(update_fields=['status', 'cancelled_by', 'offer_by', 'updated_at'])
    _release_seats(booking)
    _notify(booking.passenger, 'Booking expired',
            'There was no reply in time, so the request expired. Please book another ride.',
            booking, 'passenger')


def expire_stale_bookings():
    now = timezone.now()
    # The clock restarts with every offer / counter-offer (updated_at).
    cutoff = now - timedelta(minutes=CONF['BOOKING_REQUEST_TIMEOUT_MINUTES'])
    stale = Booking.objects.filter(status=Booking.Status.REQUESTED).filter(
        Q(updated_at__lt=cutoff) | Q(trip__departure_time__lte=now))
    count = 0
    for booking in stale.select_related('trip'):
        with transaction.atomic():
            _expire(booking)
            count += 1
    return count
