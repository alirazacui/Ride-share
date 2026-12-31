"""
SOS: save the incident first, then alert people. An email that fails must never
lose the alert, so sending happens after the incident is stored.
"""
import logging
from datetime import timedelta

from django.conf import settings
from django.db import IntegrityError, transaction
from django.utils import timezone
from rest_framework.exceptions import ValidationError

from accounts.models import User
from bookings.models import Booking
from notifications import emails
from notifications.mail import worker_alive
from notifications.models import Notification
from notifications.services import notify
from rides.models import Trip

from .models import EmergencyContact, SOSIncident

logger = logging.getLogger(__name__)
Status = SOSIncident.Status


def active_incident(user):
    return user.sos_incidents.filter(status__in=SOSIncident.ACTIVE).first()


def current_trip(user):
    """The ride this person is on, or about to meet for: (trip, role)."""
    now = timezone.now()
    near = {'departure_time__range': (now - timedelta(hours=3), now + timedelta(hours=1))}

    booked = Booking.objects.filter(passenger=user).select_related('trip')
    booking = (booked.filter(status='IN_PROGRESS').first()
               or booked.filter(status='ACCEPTED', trip__status='IN_PROGRESS').first())
    if booking:
        return booking.trip, SOSIncident.Role.PASSENGER
    trip = Trip.objects.filter(driver=user, status='IN_PROGRESS').first()
    if trip:
        return trip, SOSIncident.Role.DRIVER
    booking = booked.filter(status='ACCEPTED', trip__status='SCHEDULED',
                            **{f'trip__{k}': v for k, v in near.items()}).first()
    if booking:
        return booking.trip, SOSIncident.Role.PASSENGER
    trip = Trip.objects.filter(driver=user, status='SCHEDULED', **near).first()
    return (trip, SOSIncident.Role.DRIVER) if trip else (None, '')


def _apply_location(incident, location):
    if location.get('latitude') is None:
        return
    incident.latitude = location['latitude']
    incident.longitude = location['longitude']
    incident.accuracy_m = location.get('accuracy_m')
    incident.located_at = timezone.now()


def trigger_sos(user, location, device=''):
    """Returns (incident, created). A second press only refreshes the location."""
    existing = active_incident(user)
    if existing:
        return update_location(existing, location), False

    trip, role = current_trip(user)
    contact = EmergencyContact.objects.filter(user=user).first()
    incident = SOSIncident(user=user, trip=trip, role=role, device=device[:200])
    if contact:
        incident.contact_name = contact.name
        incident.contact_relation = contact.relation
        incident.contact_phone = contact.phone
        incident.contact_email = contact.email
    _apply_location(incident, location)
    try:
        with transaction.atomic():
            incident.save()
    except IntegrityError:  # two presses at the same moment
        return update_location(active_incident(user), location), False

    if contact:
        incident.contact_emailed = _send(
            'sos_contact', contact.email, _contact_values(incident))
        incident.save(update_fields=['contact_emailed'])
    staff = list(User.objects.filter(is_staff=True, is_active=True).values_list('email', flat=True))
    if staff:
        try:
            emails.send('sos_team', staff, {
                'number': incident.pk, 'name': user.full_name, 'phone': user.phone or 'not given',
                'link': f'{settings.SITE_URL}/panel/sos/'})
        except Exception:  # noqa: BLE001 - the SOS itself must succeed
            logger.exception('SOS email to the team could not be sent')
    return incident, True


def _send(template, address, values):
    """Sent directly, not queued: the app tells the user whether it really went out."""
    if not address:
        return False
    try:
        return emails.send(template, [address], values, direct=True)
    except Exception:  # noqa: BLE001 - whatever goes wrong, the SOS itself must succeed
        logger.exception('SOS email could not be sent')
        if worker_alive():  # keeps trying
            emails.send(template, [address], values)
        return False


def ride_lines(trip):
    car = trip.vehicle
    return [f'Ride: {trip.route.name}', f'Driver: {trip.driver.full_name}',
            f'Vehicle: {car.color} {car.company} {car.model_name}, {car.plate_number}']


def _contact_values(incident):
    user, trip = incident.user, incident.trip
    lines = [f'Phone: {user.phone or "not given"}',
             f'Location: {incident.map_url or "the phone could not share its location"}']
    return {'contact': incident.contact_name, 'name': user.full_name, 'link': incident.share_url,
            'when': f'{timezone.localtime(incident.created_at):%d %b %Y, %I:%M %p}',
            'details': '\n'.join(lines + (ride_lines(trip) if trip else []))}


def update_location(incident, location):
    _apply_location(incident, location)
    incident.save(update_fields=['latitude', 'longitude', 'accuracy_m', 'located_at'])
    return incident


def ensure_active(incident):
    if not incident.is_active:
        raise ValidationError({'detail': 'This emergency is already closed.',
                               'code': 'invalid_status'})


def mark_safe(incident):
    """The user says they are fine. The record stays."""
    ensure_active(incident)
    incident.status = Status.CANCELLED
    incident.closed_at = timezone.now()
    incident.save(update_fields=['status', 'closed_at'])
    if incident.contact_emailed:
        _send('sos_safe', incident.contact_email, {'name': incident.user.full_name})
    return incident


# ---- admin decisions ----
def acknowledge(incident, admin):
    if incident.status != Status.OPEN:
        raise ValidationError({'detail': 'Someone is already handling this.',
                               'code': 'invalid_status'})
    incident.status = Status.ACKNOWLEDGED
    incident.handled_by = admin
    incident.acknowledged_at = timezone.now()
    incident.save(update_fields=['status', 'handled_by', 'acknowledged_at'])
    notify(incident.user, 'We received your SOS',
           'A RideShare admin is handling your emergency and will call you. '
           'In danger, call 15 (Police) or 1122 (Rescue).',
           Notification.Type.SAFETY, {'sos_id': incident.id})


def resolve(incident, admin, note):
    ensure_active(incident)
    incident.status = Status.RESOLVED
    incident.handled_by = admin
    incident.admin_note = note
    incident.closed_at = timezone.now()
    incident.save(update_fields=['status', 'handled_by', 'admin_note', 'closed_at'])
    notify(incident.user, 'Your SOS is closed',
           'Our team has closed your emergency. Press SOS again any time you need help.',
           Notification.Type.SAFETY, {'sos_id': incident.id})


# ---- public tracking page ----
def shared_position(token):
    """What someone with the link may see: only while the emergency is open."""
    incident = (SOSIncident.objects.filter(share_token=token)
                .select_related('user', 'trip__driver', 'trip__vehicle').first())
    if incident is None:
        return None
    data = {'name': incident.user.full_name, 'active': incident.is_active,
            'status': incident.status, 'position': None}
    if not incident.is_active:
        return data
    spots = []
    if incident.latitude is not None:
        spots.append((incident.located_at, incident.latitude, incident.longitude))
    trip = incident.trip
    if trip:
        # The live map may know more recently: their own phone, or the car they are in.
        who = [incident.user_id]
        if trip.bookings.filter(passenger=incident.user, status='IN_PROGRESS').exists():
            who.append(trip.driver_id)
        spots += [(loc.updated_at, loc.latitude, loc.longitude)
                  for loc in trip.live_locations.filter(user__in=who)]
        car = trip.vehicle
        data.update(driver=trip.driver.full_name, plate=car.plate_number,
                    car=f'{car.color} {car.company} {car.model_name}')
    if spots:
        at, latitude, longitude = max(spots, key=lambda s: s[0])
        data['position'] = {'latitude': float(latitude), 'longitude': float(longitude),
                            'seconds_ago': int((timezone.now() - at).total_seconds())}
    return data
