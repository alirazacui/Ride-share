from pathlib import Path

from django.db.models import Q

from accounts.models import User
from bookings.models import Booking
from assistant.models import Ticket
from safety.models import Dispute, SafetyAlert, SOSIncident
from vehicles.models import Vehicle

# Changes when a style or script changes, so browsers never keep an old copy.
_FILES = (Path(__file__).parent / 'static' / 'dashboard').glob('*/panel.*')
_LIVE = Path(__file__).parent / 'static' / 'dashboard' / 'js' / 'live.js'
PANEL_VERSION = int(max(f.stat().st_mtime for f in (*_FILES, _LIVE)))


def panel(request):
    """Sidebar badge counts — only computed for admin-panel pages."""
    if not request.path.startswith('/panel/'):
        return {}
    if not getattr(request.user, 'is_staff', False):
        return {'panel_version': PANEL_VERSION}
    pending = User.objects.filter(is_staff=False).filter(
        Q(status=User.Status.PENDING) | Q(driver_status=User.DriverStatus.PENDING))
    return {'panel_version': PANEL_VERSION, 'nav_counts': {
        'sos': SOSIncident.objects.filter(status=SOSIncident.Status.OPEN).count(),
        'payments': Booking.objects.filter(
            payment_status=Booking.PaymentStatus.IN_REVIEW).count(),
        'disputes': Dispute.objects.filter(status=Dispute.Status.OPEN).count(),
        'support': Ticket.objects.filter(status=Ticket.Status.OPEN).count(),
        'safety': SafetyAlert.objects.filter(for_admin=True, closed_at=None).count(),
        'verifications': pending.count(),
        'vehicles': Vehicle.objects.filter(status=Vehicle.Status.PENDING, is_active=True).count(),
    }}
