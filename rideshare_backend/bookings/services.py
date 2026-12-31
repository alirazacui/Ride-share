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
import logging
import secrets
import smtplib
from datetime import timedelta
from decimal import ROUND_HALF_UP, Decimal

from django.conf import settings
from django.core.cache import cache
from django.db import transaction
from django.db.models import Count, F, Q, Sum
from django.db.models.functions import Coalesce, TruncMonth
from django.utils import timezone
from rest_framework.exceptions import ValidationError

from accounts.models import User
from common.geo import haversine_km, project_on_path
from notifications import emails
from notifications.models import Notification
from notifications.services import notify
from rides.models import FareSettings, Trip
from rides.services import (
    START_WINDOW, ensure_can_start, estimated_duration, proportional_fare, start_trip,
)

from . import pauses
from .models import Block, Booking, ChatMessage, FareOffer, Payment, PaymentEvent, PickupCode, Review

logger = logging.getLogger(__name__)
CONF = settings.RIDESHARE
Party = Booking.Party


def _error(detail, code):
    return ValidationError({'detail': detail, 'code': code})


def _release_seats(booking):
    Trip.objects.filter(pk=booking.trip_id).update(
        available_seats=F('available_seats') + booking.number_of_seats)


def is_blocked(one_id, other_id):
    """Did either of the two block the other?"""
    return Block.objects.filter(Q(blocker=one_id, blocked=other_id)
                                | Q(blocker=other_id, blocked=one_id)).exists()


def _notify(user, title, message, booking, role):
    """role tells the app which screen to open: 'driver' or 'passenger'."""
    notify(user, title, message, Notification.Type.BOOKING,
           {'booking_id': booking.id, 'trip_id': booking.trip_id, 'role': role})


def _email_passenger(template, of, /, **values):
    """After saving. The app shows the same news, so a mail problem is only logged."""
    trip, user = of.trip, of.passenger
    car = trip.vehicle

    def send():
        try:
            emails.send(template, [user.email], {
                'first_name': user.first_name, 'name': user.full_name, 'email': user.email,
                'driver': trip.driver.full_name, 'route': trip.route.name,
                'when': f'{timezone.localtime(trip.departure_time):%d %b, %I:%M %p}',
                'vehicle': f'{car.color} {car.company} {car.model_name}, {car.plate_number}',
                'pickup': of.pickup_name or 'on the route', **values})
        except (smtplib.SMTPException, OSError):
            logger.exception('Booking email could not be sent')
    transaction.on_commit(send)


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


def lowest_offer(listed):
    """The minimum fare, or the ride's own price when that is already lower."""
    return min(FareSettings.load().min_fare, listed)


def _check_offer(fare, listed):
    low = lowest_offer(listed)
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
    pauses.ensure_not_paused(passenger, 'booking_paused_until')
    # Someone who was blocked is not told so.
    if (trip.status != Trip.Status.SCHEDULED or trip.departure_time <= timezone.now()
            or is_blocked(passenger.pk, trip.driver_id)):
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
    pause_hours = pauses.passenger_hours(booking)
    booking.status = Booking.Status.CANCELLED
    booking.cancelled_by = Booking.CancelledBy.PASSENGER
    booking.cancellation_reason = reason
    booking.offer_by = ''
    booking.save(update_fields=['status', 'cancelled_by', 'cancellation_reason', 'offer_by',
                                'updated_at'])
    _release_seats(booking)
    _notify(booking.trip.driver, 'Booking cancelled',
            f'{booking.passenger.full_name} cancelled their booking.', booking, 'driver')
    pauses.pause(booking.passenger, 'booking_paused_until', pause_hours)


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
    _email_passenger('booking_confirmed', booking, seats=booking.number_of_seats,
                     fare=_rs(booking.total_fare))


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
def cancel_all_for_trip(trip, reason='', by_system=False):
    """The ride will not happen: cancel every active booking and tell passengers."""
    for booking in trip.bookings.filter(status__in=Booking.ACTIVE_STATUSES):
        booking.status = Booking.Status.CANCELLED
        booking.cancelled_by = (Booking.CancelledBy.SYSTEM if by_system
                                else Booking.CancelledBy.DRIVER)
        booking.cancellation_reason = reason
        booking.offer_by = ''
        booking.save(update_fields=['status', 'cancelled_by', 'cancellation_reason', 'offer_by',
                                    'updated_at'])
        _release_seats(booking)
        text = reason if by_system else (
            'The driver cancelled the ride.' + (f' Reason: {reason}' if reason else ''))
        _notify(booking.passenger, 'Ride cancelled', text, booking, 'passenger')
        _email_passenger('ride_cancelled', booking, reason=text)


def on_trip_started(trip):
    # Requests nobody answered can no longer be accepted.
    for booking in trip.bookings.filter(status=Booking.Status.REQUESTED):
        _expire(booking)
    # Everyone still waiting at their pickup point.
    for booking in trip.bookings.filter(status=Booking.Status.ACCEPTED):
        _notify(booking.passenger, 'Your driver has set off',
                f'{trip.driver.full_name} has started the ride and is on the way to '
                f'{booking.pickup_name or "your pickup"}. Have your pickup code ready.',
                booking, 'passenger')


def notify_driver_arrived(booking):
    _notify(booking.passenger, 'Your driver is here',
            f'{booking.trip.driver.full_name} has reached {booking.pickup_name or "your pickup"}. '
            f'Look for {booking.trip.vehicle.color} {booking.trip.vehicle.company} '
            f'{booking.trip.vehicle.model_name}, {booking.trip.vehicle.plate_number}, and have '
            'your pickup code ready.', booking, 'passenger')


def _km_to_drop_off(booking):
    """How far the car is from the drop-off now; None without a fresh, exact position."""
    if booking.dropoff_latitude is None:
        return None
    car = booking.trip.live_locations.filter(
        user=booking.trip.driver_id, updated_at__gte=timezone.now() - timedelta(minutes=2)).first()
    if car is None or (car.accuracy_m or 0) > 200:
        return None
    return haversine_km(car.latitude, car.longitude,
                        booking.dropoff_latitude, booking.dropoff_longitude)


def drop_warning(booking):
    """Why this looks too early to get off, or ''. The place counts more than the clock."""
    km = _km_to_drop_off(booking)
    if km is not None:
        return (f'The car is still {km:.1f} km from {booking.dropoff_name or "the drop-off"}.'
                if km > CONF['DROP_NEAR_KM'] else '')
    if booking.picked_up_at is None:
        return ''
    planned = estimated_duration(max(
        float((booking.dropoff_km or 0) - (booking.pickup_km or 0)), 0))
    passed = int((timezone.now() - booking.picked_up_at).total_seconds() // 60)
    if planned < 5 or passed >= planned / 2:
        return ''
    return (f'This ride takes about {planned} minutes, and only '
            f'{passed} {"minute has" if passed == 1 else "minutes have"} passed.')


def _on_board(trip):
    return (trip.bookings.filter(status=Booking.Status.IN_PROGRESS)
            .select_related('trip__driver', 'passenger'))


def check_complete(trip):
    """Completing ends the ride of everyone still in the car, so it is checked the same way."""
    early = [(b.passenger.first_name, text) for b in _on_board(trip) if (text := drop_warning(b))]
    if early:
        names = ', '.join(name for name, _ in early)
        raise _error(f'Still in the car: {names}. {early[0][1]}', 'not_there_yet')


def tell_admin_if_far(booking):
    km = _km_to_drop_off(booking)
    if km is not None and km >= CONF['DROP_FAR_KM']:
        from safety.watch import Kind, flag  # local: safety depends on this app
        flag(Kind.EARLY_DROP, booking.trip.driver, booking.trip,
             f'{booking.passenger.full_name} was dropped off {km:.1f} km before '
             f'{booking.dropoff_name or "the drop-off"}')


def _finish_booking(booking, title='Ride completed', by=Booking.Party.DRIVER):
    """The passenger is out of the car: payment opens, nobody sees them on the map."""
    booking.status = Booking.Status.COMPLETED
    booking.dropped_off_at = timezone.now()
    booking.dropped_off_by = by
    booking.save(update_fields=['status', 'dropped_off_at', 'dropped_off_by', 'updated_at'])
    Payment.objects.create(booking=booking, amount=booking.total_fare,
                           waiting_since=timezone.now())
    booking.trip.live_locations.filter(user=booking.passenger).delete()
    _notify(booking.passenger, title,
            f'Tap to pay {booking.trip.driver.first_name} {_rs(booking.total_fare)} and rate '
            'the ride.' + (' Still in the car? Open the booking and tell us.'
                           if by == Booking.Party.DRIVER
                           and booking.trip.status == Trip.Status.IN_PROGRESS else ''),
            booking, 'passenger')


@transaction.atomic
def reached(booking, by_driver, sure=True):
    """
    One passenger gets off; the ride goes on for the others (UC-17, FR-16.5).
    Not `sure`: refused with a reason when it looks too early, so the app can ask again.
    """
    booking = (Booking.objects.select_for_update(of=('self',))
               .select_related('trip__driver', 'passenger').get(pk=booking.pk))
    if booking.status != Booking.Status.IN_PROGRESS:
        raise _error('This passenger is not on board.', 'not_on_board')
    if not sure and (warning := drop_warning(booking)):
        raise _error(warning, 'not_there_yet')
    if by_driver:
        tell_admin_if_far(booking)
    _finish_booking(booking, 'You have been dropped off' if by_driver else 'You have arrived',
                    Booking.Party.DRIVER if by_driver else Booking.Party.PASSENGER)
    if not by_driver:
        _notify(booking.trip.driver, f'{booking.passenger.first_name} got off',
                f'Collect {_rs(booking.total_fare)} in cash or show your QR.', booking, 'driver')


def can_undo_drop(booking, by_driver):
    """
    A wrong tap can be taken back for some minutes, while the ride goes on and nobody has paid
    or rated. The passenger also when the driver tapped: only they know they are still inside.
    """
    return (booking.status == Booking.Status.COMPLETED
            and booking.trip.status == Trip.Status.IN_PROGRESS
            and booking.payment_status == Booking.PaymentStatus.PENDING
            and booking.dropped_off_at is not None
            and timezone.now() - booking.dropped_off_at
            < timedelta(minutes=CONF['DROP_UNDO_MINUTES'])
            and (not by_driver or booking.dropped_off_by == Booking.Party.DRIVER)
            and not booking.reviews.all())


@transaction.atomic
def undo_drop(booking, by_driver):
    booking = (Booking.objects.select_for_update(of=('self', 'trip'))
               .select_related('trip__driver', 'passenger').get(pk=booking.pk))
    if not can_undo_drop(booking, by_driver):
        raise _error('This can no longer be undone.', 'too_late')
    Payment.objects.filter(booking=booking).delete()
    booking.status = Booking.Status.IN_PROGRESS
    booking.dropped_off_at, booking.dropped_off_by = None, ''
    booking.save(update_fields=['status', 'dropped_off_at', 'dropped_off_by', 'updated_at'])
    name = booking.passenger.first_name
    if by_driver:
        _notify(booking.passenger, 'You are still on board',
                f'{booking.trip.driver.first_name} tapped "Dropped off" by mistake. Your ride '
                'goes on, and there is nothing to pay yet.', booking, 'passenger')
    else:
        _notify(booking.trip.driver, f'{name} is still in the car',
                f'{name} says the ride is not over yet. Please drive on to '
                f'{booking.dropoff_name or "the drop-off"}.', booking, 'driver')


def on_trip_completed(trip):
    for booking in _on_board(trip):
        _finish_booking(booking)
    earned = trip.bookings.filter(status=Booking.Status.COMPLETED).aggregate(
        n=Coalesce(Sum('total_fare'), 0))['n']
    for booking in trip.bookings.filter(status=Booking.Status.ACCEPTED):
        booking.status = Booking.Status.CANCELLED
        booking.cancelled_by = Booking.CancelledBy.SYSTEM
        booking.cancellation_reason = 'Not picked up'
        booking.save(update_fields=['status', 'cancelled_by', 'cancellation_reason',
                                    'updated_at'])
        _notify(booking.passenger, 'Ride finished without you',
                'The driver finished this ride and your pickup code was never entered, '
                'so your booking was closed.', booking, 'passenger')
    after = ' Collect it in cash or show your QR.' if earned else ''
    notify(trip.driver, 'Ride completed', f'Total fares for this ride: {_rs(earned)}.{after}',
           Notification.Type.RIDE, {'trip_id': trip.id, 'role': 'driver'})


# ---------------------------------------------------------------------------
# Pickup code: the passenger creates it, the driver enters it when they meet
# ---------------------------------------------------------------------------
def _ensure_pickup_open(booking):
    trip = booking.trip
    if booking.status == Booking.Status.IN_PROGRESS:
        raise _error('This passenger is already on board.', 'already_picked_up')
    if booking.status != Booking.Status.ACCEPTED:
        raise _error('This booking is not confirmed.', 'invalid_status')
    if trip.status == Trip.Status.SCHEDULED:
        if timezone.now() < trip.departure_time - START_WINDOW:
            raise _error(f'Pickup codes open {CONF["START_WINDOW_MINUTES"]} minutes before '
                         'departure.', 'too_early')
    elif trip.status != Trip.Status.IN_PROGRESS:
        raise _error('This ride is over.', 'ride_unavailable')


def _live_code(booking):
    return booking.pickup_codes.filter(used_at=None, expires_at__gt=timezone.now()).first()


@transaction.atomic
def create_pickup_code(booking):
    """The passenger's code. Asking again shows the same one until it runs out."""
    _ensure_pickup_open(booking)
    code = _live_code(booking)
    if code and code.attempts < CONF['PICKUP_CODE_MAX_ATTEMPTS']:
        return code
    booking.pickup_codes.filter(used_at=None).update(expires_at=timezone.now())
    code = PickupCode.objects.create(
        booking=booking,
        code=''.join(secrets.choice('0123456789') for _ in range(CONF['PICKUP_CODE_LENGTH'])),
        expires_at=timezone.now() + timedelta(minutes=CONF['PICKUP_CODE_EXPIRY_MINUTES']))
    _notify(booking.trip.driver, f'{booking.passenger.first_name} is ready to board',
            f'Ask {booking.passenger.full_name} for the pickup code and enter it in the app.',
            booking, 'driver')
    return code


def verify_pickup_code(booking, entered):
    """
    Driver enters the passenger's code. A match puts the passenger on board, and
    the first match starts the ride. Not atomic as a whole: failed tries must be
    counted even though the request ends in an error.
    """
    _ensure_pickup_open(booking)
    trip, name = booking.trip, booking.passenger.first_name
    starts_ride = trip.status == Trip.Status.SCHEDULED
    if starts_ride:
        ensure_can_start(trip)

    limit = CONF['PICKUP_CODE_MAX_ATTEMPTS']
    code = _live_code(booking)
    if code is None:
        raise _error(f'Ask {name} to tap "Get pickup code" in their app first.',
                     'pickup_code_missing')
    if not PickupCode.objects.filter(pk=code.pk, used_at=None, attempts__lt=limit).update(
            attempts=F('attempts') + 1):
        raise _error(f'Too many wrong tries. Ask {name} for a new code.', 'pickup_code_locked')
    code.refresh_from_db()

    if not secrets.compare_digest(code.code, entered):
        left = limit - code.attempts
        if left <= 0:
            _notify(booking.passenger, 'Pickup code locked',
                    'A wrong pickup code was entered too many times. Check that you are with '
                    'the right driver, then create a new code.', booking, 'passenger')
            raise _error(f'Wrong code. Ask {name} for a new one.', 'pickup_code_locked')
        raise _error(f'Wrong code. {left} {"try" if left == 1 else "tries"} left.',
                     'pickup_code_invalid')

    with transaction.atomic():
        now = timezone.now()
        PickupCode.objects.filter(pk=code.pk).update(used_at=now)
        booking.status = Booking.Status.IN_PROGRESS
        booking.picked_up_at = now
        booking.save(update_fields=['status', 'picked_up_at', 'updated_at'])
        if starts_ride:
            start_trip(trip)
        _notify(booking.passenger, 'Ride started',
                f'Your code matched. You are on board with {trip.driver.full_name}. '
                'Have a safe trip!', booking, 'passenger')
        _notify(trip.driver, f'{name} is on board',
                f'The pickup code matched. Drop-off: {booking.dropoff_name}.', booking, 'driver')


# ---------------------------------------------------------------------------
# Reminders
# ---------------------------------------------------------------------------
def send_due_reminders():
    """Remind the driver and confirmed passengers shortly before departure."""
    now = timezone.now()
    due = Trip.objects.filter(
        status=Trip.Status.SCHEDULED, reminder_sent_at=None, departure_time__gt=now,
        departure_time__lte=now + timedelta(minutes=CONF['REMINDER_MINUTES']))
    for trip in due.select_related('driver', 'route'):
        # Whoever sets the time first sends the reminder, so nobody gets it twice.
        if not Trip.objects.filter(pk=trip.pk, reminder_sent_at=None).update(
                reminder_sent_at=now):
            continue
        at = f'{timezone.localtime(trip.departure_time):%I:%M %p}'.lstrip('0')
        confirmed = list(trip.bookings.filter(status=Booking.Status.ACCEPTED)
                         .select_related('passenger'))
        notify(trip.driver, 'Your ride leaves soon',
               f'{trip.route.name} leaves at {at} with {len(confirmed)} confirmed '
               f'booking{"" if len(confirmed) == 1 else "s"}.',
               Notification.Type.RIDE, {'trip_id': trip.id, 'role': 'driver'})
        for booking in confirmed:
            _notify(booking.passenger, 'Your ride leaves soon',
                    f'Be at {booking.pickup_name or "your pickup"} on time. The ride leaves its '
                    f'first stop at {at}.', booking, 'passenger')


def run_due_jobs():
    """Time-based work. Runs whenever an app checks for notifications, and from
    `manage.py run_due_jobs` (for a scheduler)."""
    expire_stale_bookings()
    send_due_reminders()
    follow_up_payments()
    # Slower checks: once a minute is enough, however many apps are asking.
    if cache.add('safety-watch', 1, 60):
        from safety import disputes, watch  # local: safety depends on this app
        watch.scan()
        disputes.stop_waiting()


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
    _notify(booking.trip.driver, 'Booking request expired',
            f'The request from {booking.passenger.full_name} ran out of time and the seat is '
            'free again.', booking, 'driver')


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


# ---------------------------------------------------------------------------
# Payment: outside the app, confirmed by both (document: UC-17, UC-25, FR-13)
# ---------------------------------------------------------------------------
PaymentStatus = Booking.PaymentStatus
Action = PaymentEvent.Action
# Who has to answer next.
WAITING_FOR_PASSENGER = (PaymentStatus.PENDING, PaymentStatus.NOT_RECEIVED)
WAITING_FOR_DRIVER = (PaymentStatus.PASSENGER_CONFIRMED,)
MAX_DENIALS = 2  # then the admin decides


def _lock_payment(booking):
    booking = (Booking.objects.select_for_update(of=('self',))
               .select_related('trip__driver', 'passenger', 'payment').get(pk=booking.pk))
    if booking.status != Booking.Status.COMPLETED or getattr(booking, 'payment', None) is None:
        raise _error('Payment opens when the ride is completed.', 'payment_not_open')
    return booking, booking.payment


def _move(booking, payment, status, action, actor=None, note='', device=''):
    now = timezone.now()
    booking.payment_status = status
    booking.save(update_fields=['payment_status', 'updated_at'])
    payment.waiting_since, payment.reminded_at = now, None
    payment.settled_at = now if status == PaymentStatus.COMPLETED else None
    payment.save()
    PaymentEvent.objects.create(payment=payment, action=action, actor=actor, note=note,
                                method=payment.method, device=device[:200])


@transaction.atomic
def pay(booking, method, receipt=None, device=''):
    """The passenger says they paid. Again after "not received", e.g. with a receipt."""
    booking, payment = _lock_payment(booking)
    if booking.payment_status not in WAITING_FOR_PASSENGER:
        raise _error('You already confirmed this payment.', 'already_paid')
    driver = booking.trip.driver
    if method == Payment.Method.BANK and not driver.has_bank_details:
        raise _error(f'{driver.first_name} has not added bank details. Please pay in cash.',
                     'no_bank_details')
    payment.method = method
    if receipt:
        payment.receipt = receipt
    _move(booking, payment, PaymentStatus.PASSENGER_CONFIRMED, Action.PAID, booking.passenger,
          device=device)
    how = 'in cash' if method == Payment.Method.CASH else 'to your bank or wallet'
    _notify(driver, f'Did you receive {_rs(payment.amount)}?',
            f'{booking.passenger.first_name} says they paid {how}. Please check and confirm.',
            booking, 'driver')


@transaction.atomic
def answer_payment(booking, received, device=''):
    """The driver confirms the money arrived, or says it did not."""
    booking, payment = _lock_payment(booking)
    status, driver = booking.payment_status, booking.trip.driver
    if status == PaymentStatus.COMPLETED:
        raise _error('This payment is already confirmed.', 'already_confirmed')
    if status == PaymentStatus.PENDING:  # BR-2: passenger first
        raise _error(f'{booking.passenger.first_name} has not confirmed the payment yet.',
                     'passenger_first')
    if received:  # also later: money can arrive after "not received"
        _move(booking, payment, PaymentStatus.COMPLETED, Action.RECEIVED, driver, device=device)
        _notify(booking.passenger, 'Payment confirmed',
                f'{driver.first_name} received your {_rs(payment.amount)}. Thank you!',
                booking, 'passenger')
        _email_passenger('payment_receipt', booking, amount=_rs(payment.amount),
                         booking=booking.id, method=payment.get_method_display().lower())
        return
    if status != PaymentStatus.PASSENGER_CONFIRMED:
        raise _error('You already answered. Wait for the passenger or the admin.',
                     'already_answered')
    payment.times_denied += 1
    _move(booking, payment, PaymentStatus.NOT_RECEIVED, Action.NOT_RECEIVED, driver, device=device)
    if payment.times_denied >= MAX_DENIALS:
        _send_to_admin(booking, payment, 'The passenger says paid, the driver says not received.')
    else:
        _notify(booking.passenger, 'Payment not received',
                f'{driver.first_name} did not receive {_rs(payment.amount)}. Please check it, '
                'then confirm again. You can add a picture of the receipt.', booking, 'passenger')


def _send_to_admin(booking, payment, note):
    _move(booking, payment, PaymentStatus.IN_REVIEW, Action.SENT_TO_ADMIN, note=note)
    for user, role in ((booking.passenger, 'passenger'), (booking.trip.driver, 'driver')):
        _notify(user, 'Our team is checking a payment',
                f'The payment of {_rs(payment.amount)} is not settled, so an admin will look at '
                'it and may call you.', booking, role)


@transaction.atomic
def decide_payment(booking, admin, paid, note):
    """The admin ends a disagreement."""
    booking, payment = _lock_payment(booking)
    if booking.payment_status != PaymentStatus.IN_REVIEW:
        raise _error('This payment is not waiting for a decision.', 'not_in_review')
    _move(booking, payment, PaymentStatus.COMPLETED if paid else PaymentStatus.UNPAID,
          Action.ADMIN_PAID if paid else Action.ADMIN_UNPAID, admin, note)
    result = 'was paid' if paid else 'was not paid'
    for user, role in ((booking.passenger, 'passenger'), (booking.trip.driver, 'driver')):
        _notify(user, 'Payment decision',
                f'Our team checked it: {_rs(payment.amount)} {result}.', booking, role)


def follow_up_payments():
    """Remind whoever has not answered; after a day the admin takes over."""
    now = timezone.now()
    open_payments = Payment.objects.filter(
        booking__payment_status__in=WAITING_FOR_PASSENGER + WAITING_FOR_DRIVER)
    late = open_payments.filter(
        waiting_since__lte=now - timedelta(hours=CONF['PAYMENT_REVIEW_HOURS']))
    for payment in late.select_related('booking'):
        with transaction.atomic():
            booking, payment = _lock_payment(payment.booking)
            status = booking.payment_status
            if status not in WAITING_FOR_PASSENGER + WAITING_FOR_DRIVER:
                continue  # answered in this moment
            who = 'passenger' if status in WAITING_FOR_PASSENGER else 'driver'
            _send_to_admin(booking, payment,
                           f'No answer from the {who} for {CONF["PAYMENT_REVIEW_HOURS"]} hours.')

    cutoff = now - timedelta(hours=CONF['PAYMENT_REMINDER_HOURS'])
    quiet = Q(waiting_since__lte=cutoff) & (Q(reminded_at=None) | Q(reminded_at__lte=cutoff))
    for payment in open_payments.filter(quiet).select_related(
            'booking__passenger', 'booking__trip__driver'):
        # Whoever sets the time first sends the reminder, so nobody gets it twice.
        if not Payment.objects.filter(quiet, pk=payment.pk).update(reminded_at=now):
            continue
        booking, driver = payment.booking, payment.booking.trip.driver
        if booking.payment_status in WAITING_FOR_PASSENGER:
            _notify(booking.passenger, 'Did you pay for your ride?',
                    f'Please pay {driver.first_name} {_rs(payment.amount)} and confirm it here.',
                    booking, 'passenger')
        else:
            _notify(driver, f'Did you receive {_rs(payment.amount)}?',
                    f'{booking.passenger.first_name} is waiting for your answer.',
                    booking, 'driver')


def money_summary(user, as_driver):
    """Totals for My Earnings / My Spending. Only money both sides confirmed counts."""
    side = Q(booking__trip__driver=user) if as_driver else Q(booking__passenger=user)
    payments = Payment.objects.filter(side)
    settled = payments.filter(booking__payment_status=PaymentStatus.COMPLETED)
    today = timezone.localtime().replace(hour=0, minute=0, second=0, microsecond=0)
    month = today.replace(day=1)
    first = month
    for _ in range(5):
        first = (first - timedelta(days=1)).replace(day=1)

    def total(**kwargs):
        return Coalesce(Sum('amount', filter=Q(**kwargs) if kwargs else None), 0)

    totals = settled.aggregate(
        total=total(), rides=Count('id'), today=total(settled_at__gte=today),
        this_month=total(settled_at__gte=month), cash=total(method=Payment.Method.CASH),
        bank=total(method=Payment.Method.BANK))
    by_month = {(m.year, m.month): amount for m, amount in (
        settled.filter(settled_at__gte=first).annotate(m=TruncMonth('settled_at'))
        .values_list('m').annotate(Sum('amount')).order_by('m'))}
    months, at = [], first
    while at <= month:
        months.append({'month': at.date(), 'amount': by_month.get((at.year, at.month), 0)})
        at = (at + timedelta(days=32)).replace(day=1)
    waiting = payments.exclude(
        booking__payment_status__in=(PaymentStatus.COMPLETED, PaymentStatus.UNPAID))
    return {**totals, 'waiting': waiting.aggregate(n=total())['n'], 'months': months}


# ---------------------------------------------------------------------------
# Ratings (document: Algorithm 6, Post-Trip Rating Aggregation)
# ---------------------------------------------------------------------------
def can_rate(booking, role):
    """
    `role` = the side giving the stars. Payment comes first (UC-17, BR-2), but only
    their own step of it: nobody is blocked because the other side does not answer.
    """
    if booking.status != Booking.Status.COMPLETED:
        return False
    if getattr(booking, 'payment', None) is None:  # finished before payments existed
        return True
    waiting = WAITING_FOR_DRIVER if role == Party.DRIVER else (PaymentStatus.PENDING,)
    return booking.payment_status not in waiting


def _update_rating(user_id, role, score, step):
    """Add (step=1) or take away (step=-1) one score from the stored average."""
    user = User.objects.select_for_update().get(pk=user_id)
    prefix = role.lower()
    average, count = getattr(user, f'{prefix}_rating'), getattr(user, f'{prefix}_rating_count')
    new_count = max(count + step, 0)
    new = (average * count + score * step) / new_count if new_count else Decimal(0)
    new = min(max(new, Decimal(0)), Decimal(5)).quantize(Decimal('0.01'), ROUND_HALF_UP)
    User.objects.filter(pk=user_id).update(
        **{f'{prefix}_rating': new, f'{prefix}_rating_count': new_count})


@transaction.atomic
def rate(booking, reviewer, score, comment=''):
    """The driver of the ride rates the passenger; the passenger rates the driver."""
    booking = (Booking.objects.select_for_update(of=('self',))
               .select_related('trip', 'payment').get(pk=booking.pk))
    by_driver = reviewer.pk == booking.trip.driver_id
    if booking.status != Booking.Status.COMPLETED:
        raise _error('You can rate each other after the ride is completed.', 'ride_not_completed')
    if not can_rate(booking, Party.DRIVER if by_driver else Party.PASSENGER):
        raise _error('Please confirm the payment first, then rate.', 'confirm_payment_first')
    role = Party.PASSENGER if by_driver else Party.DRIVER
    if booking.reviews.filter(reviewee_role=role).exists():
        raise _error('You already rated this ride.', 'already_rated')
    reviewee_id = booking.passenger_id if by_driver else booking.trip.driver_id
    review = Review.objects.create(
        booking=booking, reviewer=reviewer, reviewee_id=reviewee_id, reviewee_role=role,
        score=score, comment=comment.strip())
    _update_rating(reviewee_id, role, score, 1)
    return review


@transaction.atomic
def remove_review(review):
    """Admin: take back an abusive or fake review, also from the average."""
    _update_rating(review.reviewee_id, review.reviewee_role, review.score, -1)
    review.delete()


# ---------------------------------------------------------------------------
# Chat (document: FR-16.1, 1:1 and broadcast)
# ---------------------------------------------------------------------------
def can_chat(booking):
    """From the accepted booking until a day after the ride."""
    if booking.status in (Booking.Status.ACCEPTED, Booking.Status.IN_PROGRESS):
        return True
    payment = getattr(booking, 'payment', None)  # created when the passenger got off
    return (booking.status == Booking.Status.COMPLETED and payment is not None
            and timezone.now() - payment.created_at
            < timedelta(hours=CONF['CHAT_HOURS_AFTER_RIDE']))


def chat_open(booking):
    """Like can_chat, but after the ride a block also closes the chat."""
    return can_chat(booking) and not (
        booking.status == Booking.Status.COMPLETED
        and is_blocked(booking.passenger_id, booking.trip.driver_id))


def _chat_notices(user, booking):
    return Notification.objects.filter(user=user, notification_type=Notification.Type.CHAT,
                                       is_read=False, data__booking_id=booking.id)


@transaction.atomic
def send_message(bookings, sender, text, broadcast=False):
    """Write to one chat, or as the driver to several at once."""
    if not all(chat_open(b) for b in bookings):
        raise _error('This chat is closed.', 'chat_closed')
    recent = ChatMessage.objects.filter(
        sender=sender, created_at__gt=timezone.now() - timedelta(minutes=1)).count()
    if recent + len(bookings) > CONF['CHAT_MESSAGES_PER_MINUTE']:
        raise _error('You are sending messages too fast. Please wait a minute.', 'too_fast')
    messages = []
    for booking in bookings:
        messages.append(ChatMessage.objects.create(
            booking=booking, sender=sender, text=text, is_broadcast=broadcast))
        to_driver = sender.pk == booking.passenger_id
        receiver = booking.trip.driver if to_driver else booking.passenger
        # One notice per chat, about the newest message.
        _chat_notices(receiver, booking).delete()
        notify(receiver, sender.first_name, text if len(text) <= 120 else f'{text[:117]}...',
               Notification.Type.CHAT, {'booking_id': booking.id, 'trip_id': booking.trip_id,
                                        'role': 'driver' if to_driver else 'passenger'})
    return messages


def read_chat(booking, reader):
    """The reader has the chat open."""
    booking.messages.filter(read_at=None).exclude(sender=reader).update(read_at=timezone.now())
    _chat_notices(reader, booking).update(is_read=True)


# ---------------------------------------------------------------------------
# Blocking and reporting
# ---------------------------------------------------------------------------
def can_report(booking):
    """A problem can be reported once the seat was confirmed, until two weeks after."""
    agreed = booking.status in (Booking.Status.ACCEPTED, Booking.Status.IN_PROGRESS,
                                Booking.Status.COMPLETED)
    agreed = agreed or (booking.status == Booking.Status.CANCELLED
                        and booking.responded_at is not None)
    return agreed and (timezone.now() - booking.trip.departure_time
                       < timedelta(days=CONF['DISPUTE_DAYS']))


@transaction.atomic
def block_user(blocker, booking, reason=''):
    """Block the other person of a booking. Open requests end; confirmed seats stay."""
    driver_id, passenger_id = booking.trip.driver_id, booking.passenger_id
    other_id = driver_id if blocker.pk == passenger_id else passenger_id
    block, _ = Block.objects.update_or_create(
        blocker=blocker, blocked_id=other_id, defaults={'reason': reason})
    pair = (Q(trip__driver=driver_id, passenger=passenger_id)
            | Q(trip__driver=passenger_id, passenger=driver_id))
    for request in Booking.objects.filter(pair, status=Booking.Status.REQUESTED).select_related(
            'trip__driver', 'passenger'):
        if request.passenger_id == blocker.pk:
            cancel_by_passenger(request)
        else:
            request.offer_by = ''  # whoever's turn it was, the driver ends it
            reject_booking(request)
    return block
