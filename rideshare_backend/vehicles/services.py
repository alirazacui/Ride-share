"""Admin decisions on vehicles (used by the Django admin and the admin panel)."""
from notifications.models import Notification
from notifications.services import notify

from .models import Vehicle


def verify_vehicle(vehicle, admin=None):
    vehicle.status = Vehicle.Status.VERIFIED
    vehicle.rejection_reason = ''
    vehicle.save(update_fields=['status', 'rejection_reason', 'updated_at'])
    notify(vehicle.owner, 'Vehicle verified', f'{vehicle} is verified and ready for rides.',
           Notification.Type.VEHICLE, {'vehicle_id': vehicle.id})


def reject_vehicle(vehicle, admin, reason):
    vehicle.status = Vehicle.Status.REJECTED
    vehicle.rejection_reason = reason
    vehicle.save(update_fields=['status', 'rejection_reason', 'updated_at'])
    notify(vehicle.owner, 'Vehicle rejected', f'{vehicle} was rejected: {reason}',
           Notification.Type.VEHICLE, {'vehicle_id': vehicle.id})
