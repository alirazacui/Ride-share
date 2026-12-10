from django.db.models import Q

from accounts.models import User
from vehicles.models import Vehicle


def panel(request):
    """Sidebar badge counts — only computed for admin-panel pages."""
    if not request.path.startswith('/panel/') or not getattr(request.user, 'is_staff', False):
        return {}
    pending = User.objects.filter(is_staff=False).filter(
        Q(status=User.Status.PENDING) | Q(driver_status=User.DriverStatus.PENDING))
    return {'nav_counts': {
        'verifications': pending.count(),
        'vehicles': Vehicle.objects.filter(status=Vehicle.Status.PENDING, is_active=True).count(),
    }}
