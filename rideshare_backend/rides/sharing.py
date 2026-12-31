"""
Family link: anyone with the link can follow one person's ride in a browser, without
the app. It ends when that person arrives, cancels, or switches it off.
"""
from django.utils import timezone

from bookings.models import Booking

from .models import TripShare
from .tracking import TRAVELLING, position, snapshot

ENDED = {'COMPLETED': 'ARRIVED', 'CANCELLED': 'CANCELLED'}


def shared_ride(token):
    share = (TripShare.objects.filter(token=token)
             .select_related('user', 'trip__driver', 'trip__vehicle', 'trip__route').first())
    if share is None:
        return None
    trip, user = share.trip, share.user
    data = {'name': user.first_name, 'active': False, 'position': None}
    booking = None
    if trip.driver_id != user.id:
        booking = trip.bookings.filter(passenger=user).order_by('-id').first()
        if booking is None:
            return None
    state = ENDED.get(booking.status if booking else trip.status) or ENDED.get(trip.status)
    if booking and booking.status in (Booking.Status.REJECTED, Booking.Status.EXPIRED):
        state = 'CANCELLED'
    if state:
        return {**data, 'state': state}
    travelling = trip.status == 'IN_PROGRESS' and (
        booking is None or booking.status == Booking.Status.IN_PROGRESS)
    car, stops = trip.vehicle, list(trip.route.stops.all())
    # Only a confirmed booking has a way to go (an old one may have been asked again).
    confirmed = booking and booking.status in TRAVELLING and booking.pickup_latitude is not None
    eta = snapshot(trip, user)['eta_minutes'] if confirmed else None
    location = trip.live_locations.filter(user=trip.driver_id).first()
    return {
        **data, 'active': True, 'state': 'TRAVELLING' if travelling else 'WAITING',
        'driver': trip.driver.full_name, 'plate': car.plate_number,
        'car': f'{car.color} {car.company} {car.model_name}',
        'from': (booking and booking.pickup_name) or stops[0].name,
        'to': (booking and booking.dropoff_name) or stops[-1].name,
        'departure': f'{timezone.localtime(trip.departure_time):%d %b, %I:%M %p}',
        'eta_minutes': eta,
        'position': position(location),  # the car
    }
