"""
RideShare admin panel (/panel/). Staff-only, server-rendered pages that use
the same business rules (services) as the API and the Django admin.
"""
from datetime import timedelta
from functools import wraps

from django.conf import settings
from django.contrib import messages
from django.contrib.auth import login, logout
from django.contrib.auth.forms import AuthenticationForm
from django.core.paginator import Paginator
from django.db.models import Count, Q, Sum
from django.db.models.functions import TruncDate
from django.shortcuts import get_object_or_404, redirect, render
from django.urls import reverse
from django.utils import timezone
from django.views.decorators.http import require_POST

from accounts import services as account_services
from accounts.models import BlockedCNIC, User, VerificationLog
from bookings.models import Booking
from rides.models import FareSettings, Trip
from vehicles import services as vehicle_services
from vehicles.models import Vehicle

from .forms import BlacklistForm, FareSettingsForm

PAGE_SIZE = 15


def staff_required(view):
    """Only logged-in staff (admins) may use the panel."""

    @wraps(view)
    def wrapper(request, *args, **kwargs):
        if not request.user.is_authenticated:
            return redirect(f"{reverse('dashboard:login')}?next={request.get_full_path()}")
        if not request.user.is_staff:
            logout(request)
            messages.error(request, 'This account is not an admin.')
            return redirect('dashboard:login')
        return view(request, *args, **kwargs)

    return wrapper


def _sla_cutoff():
    return timezone.now() - timedelta(hours=settings.RIDESHARE['VERIFICATION_SLA_HOURS'])


def _pending_q():
    return Q(status=User.Status.PENDING) | Q(driver_status=User.DriverStatus.PENDING)


def _overdue_q():
    cutoff = _sla_cutoff()
    return (Q(status=User.Status.PENDING, submitted_at__lt=cutoff)
            | Q(driver_status=User.DriverStatus.PENDING, driver_submitted_at__lt=cutoff))


def _page(request, queryset):
    return Paginator(queryset, PAGE_SIZE).get_page(request.GET.get('page'))


def _back(request, fallback):
    """Return to the page the action came from (only our own URLs)."""
    target = request.POST.get('next') or ''
    return redirect(target if target.startswith('/panel/') else fallback)


# ---------------------------------------------------------------------------
# Auth
# ---------------------------------------------------------------------------
def login_view(request):
    if request.user.is_authenticated and request.user.is_staff:
        return redirect('dashboard:overview')
    form = AuthenticationForm(request, data=request.POST or None)
    form.fields['username'].label = 'Email'
    if request.method == 'POST' and form.is_valid():
        user = form.get_user()
        if not user.is_staff:
            form.add_error(None, 'This account is not an admin.')
        else:
            login(request, user)
            target = request.GET.get('next', '')
            return redirect(target if target.startswith('/panel/') else 'dashboard:overview')
    return render(request, 'dashboard/login.html', {'form': form})


@require_POST
def logout_view(request):
    logout(request)
    return redirect('dashboard:login')


@staff_required
def search(request):
    q = request.GET.get('q', '').strip()
    if q.lstrip('#').isdigit() and Trip.objects.filter(pk=int(q.lstrip('#'))).exists():
        return redirect('dashboard:ride', pk=int(q.lstrip('#')))
    return redirect(f"{reverse('dashboard:users')}?tab=all&q={q}")


# ---------------------------------------------------------------------------
# Overview
# ---------------------------------------------------------------------------
@staff_required
def overview(request):
    now = timezone.now()
    users = User.objects.filter(is_staff=False)
    pending = users.filter(_pending_q())
    week_ago = now - timedelta(days=7)

    context = {
        'kpi': {
            'pending': pending.count(),
            'overdue': users.filter(_overdue_q()).count(),
            'users': users.count(),
            'users_week': users.filter(date_joined__gte=week_ago).count(),
            'verified': users.filter(status=User.Status.VERIFIED).count(),
            'drivers': users.filter(driver_status=User.DriverStatus.VERIFIED).count(),
            'upcoming': Trip.objects.filter(status=Trip.Status.SCHEDULED,
                                            departure_time__gt=now).count(),
            'live': Trip.objects.filter(status=Trip.Status.IN_PROGRESS).count(),
            'requests': Booking.objects.filter(status=Booking.Status.REQUESTED).count(),
            'confirmed_week': Booking.objects.filter(status=Booking.Status.ACCEPTED,
                                                     responded_at__gte=week_ago).count(),
            'blocked': BlockedCNIC.objects.count(),
            'blocked_week': BlockedCNIC.objects.filter(created_at__gte=week_ago).count(),
            'vehicles_pending': Vehicle.objects.filter(status=Vehicle.Status.PENDING,
                                                       is_active=True).count(),
        },
        'queue': pending.order_by('submitted_at', 'driver_submitted_at')[:6],
        'rides': (Trip.objects.filter(Q(status=Trip.Status.IN_PROGRESS)
                                      | Q(status=Trip.Status.SCHEDULED, departure_time__gt=now))
                  .select_related('driver', 'vehicle', 'route')
                  .order_by('-status', 'departure_time')[:4]),
        'recent_bans': BlockedCNIC.objects.select_related('blocked_by').order_by('-created_at')[:4],
        'activity': VerificationLog.objects.select_related('user', 'admin')[:6],
        'blacklist_form': BlacklistForm(),
        'fare': FareSettings.load(),
    }
    return render(request, 'dashboard/overview.html', context)


# ---------------------------------------------------------------------------
# Users / verification
# ---------------------------------------------------------------------------
USER_TABS = [
    ('pending', 'Pending review'),
    ('overdue', 'Over 24h'),
    ('drivers', 'Driver requests'),
    ('rejected', 'Rejected'),
    ('verified', 'Verified'),
    ('incomplete', 'Incomplete'),
    ('banned', 'Banned'),
    ('all', 'All users'),
]


@staff_required
def users(request):
    tab = request.GET.get('tab', 'pending')
    q = request.GET.get('q', '').strip()
    base = User.objects.filter(is_staff=False)
    filters = {
        'pending': _pending_q(),
        'overdue': _overdue_q(),
        'drivers': Q(driver_status=User.DriverStatus.PENDING),
        'rejected': Q(status=User.Status.REJECTED) | Q(driver_status=User.DriverStatus.REJECTED),
        'verified': Q(status=User.Status.VERIFIED),
        'incomplete': Q(status=User.Status.INCOMPLETE),
        'banned': Q(status=User.Status.BANNED),
        'all': Q(),
    }
    qs = base.filter(filters.get(tab, Q()))
    if q:
        qs = qs.filter(Q(first_name__icontains=q) | Q(last_name__icontains=q)
                       | Q(email__icontains=q) | Q(cnic__icontains=q) | Q(phone__icontains=q))
    order = 'submitted_at' if tab in ('pending', 'overdue', 'drivers') else '-date_joined'
    counts = {key: base.filter(f).count() for key, f in filters.items()}
    return render(request, 'dashboard/users.html', {
        'page': _page(request, qs.order_by(order).annotate(vehicle_count=Count('vehicles'))),
        'tab': tab, 'tabs': [(k, label, counts[k]) for k, label in USER_TABS], 'q': q,
    })


@staff_required
def user_detail(request, pk):
    user = get_object_or_404(User, pk=pk, is_staff=False)
    documents = [
        ('CNIC front', user.cnic_front, True),
        ('CNIC back', user.cnic_back, True),
        ('Profile photo', user.profile_photo, False),
        ('Live photo', user.live_photo, False),
        ('License front', user.license_front, user.driver_status != User.DriverStatus.NONE),
        ('License back', user.license_back, user.driver_status != User.DriverStatus.NONE),
        ('Account QR', user.account_qr, False),
    ]
    return render(request, 'dashboard/user_detail.html', {
        'u': user,
        'documents': [d for d in documents if d[1] or d[2]],
        'vehicles': user.vehicles.all(),
        'logs': user.verification_logs.select_related('admin')[:20],
        'trips_count': user.trips.count(),
        'bookings_count': user.bookings.count(),
        'cnic_blocked': bool(user.cnic) and BlockedCNIC.objects.filter(cnic=user.cnic).exists(),
    })


@staff_required
@require_POST
def user_action(request, pk, action):
    user = get_object_or_404(User, pk=pk, is_staff=False)
    reason = request.POST.get('reason', '').strip()
    admin = request.user
    S, D = User.Status, User.DriverStatus

    def needs_reason():
        if not reason:
            messages.error(request, 'Please give a reason.')
            return True
        return False

    if action == 'verify' and user.status == S.PENDING:
        account_services.verify_profile(user, admin)
        messages.success(request, f'{user.full_name}\'s profile is verified. They can book rides now.')
    elif action == 'reject' and user.status == S.PENDING:
        if needs_reason():
            return _back(request, reverse('dashboard:user', args=[pk]))
        account_services.reject_profile(user, admin, reason)
        messages.success(request, f'Profile rejected. {user.first_name} was told why.')
    elif action == 'verify-driver' and user.driver_status == D.PENDING:
        account_services.verify_driver(user, admin)
        messages.success(request, f'{user.full_name} is now a verified driver.')
    elif action == 'reject-driver' and user.driver_status == D.PENDING:
        if needs_reason():
            return _back(request, reverse('dashboard:user', args=[pk]))
        account_services.reject_driver(user, admin, reason)
        messages.success(request, 'Driver details rejected.')
    elif action == 'ban' and user.status != S.BANNED:
        if needs_reason():
            return _back(request, reverse('dashboard:user', args=[pk]))
        account_services.ban_user(user, admin, reason)
        messages.success(request, f'{user.full_name} is banned and their CNIC is blacklisted.')
    elif action == 'unban' and user.status == S.BANNED:
        account_services.unban_user(user, admin, reason)
        messages.success(request, f'{user.full_name} is unbanned.')
    else:
        messages.error(request, 'That action is not possible for this user right now.')
    return _back(request, reverse('dashboard:user', args=[pk]))


# ---------------------------------------------------------------------------
# Vehicles
# ---------------------------------------------------------------------------
@staff_required
def vehicles(request):
    tab = request.GET.get('tab', 'PENDING')
    base = Vehicle.objects.filter(is_active=True)
    qs = base if tab == 'ALL' else base.filter(status=tab)
    counts = dict(base.values_list('status').annotate(n=Count('id')))
    tabs = [('PENDING', 'Pending', counts.get('PENDING', 0)),
            ('VERIFIED', 'Verified', counts.get('VERIFIED', 0)),
            ('REJECTED', 'Rejected', counts.get('REJECTED', 0)),
            ('ALL', 'All', base.count())]
    return render(request, 'dashboard/vehicles.html', {
        'page': _page(request, qs.select_related('owner').order_by('created_at')),
        'tab': tab, 'tabs': tabs,
    })


@staff_required
@require_POST
def vehicle_action(request, pk, action):
    vehicle = get_object_or_404(Vehicle, pk=pk)
    if vehicle.status != Vehicle.Status.PENDING:
        messages.error(request, 'Only pending vehicles can be verified or rejected.')
    elif action == 'verify':
        vehicle_services.verify_vehicle(vehicle, request.user)
        messages.success(request, f'{vehicle} is verified.')
    elif action == 'reject':
        reason = request.POST.get('reason', '').strip()
        if not reason:
            messages.error(request, 'Please give a reason.')
        else:
            vehicle_services.reject_vehicle(vehicle, request.user, reason)
            messages.success(request, f'{vehicle} was rejected.')
    return _back(request, reverse('dashboard:vehicles'))


# ---------------------------------------------------------------------------
# Rides & bookings
# ---------------------------------------------------------------------------
@staff_required
def rides(request):
    tab = request.GET.get('tab', 'upcoming')
    now = timezone.now()
    filters = {
        'upcoming': Q(status=Trip.Status.SCHEDULED, departure_time__gt=now),
        'live': Q(status=Trip.Status.IN_PROGRESS),
        'completed': Q(status=Trip.Status.COMPLETED),
        'cancelled': Q(status=Trip.Status.CANCELLED),
        'all': Q(),
    }
    qs = Trip.objects.filter(filters.get(tab, Q())).select_related('driver', 'vehicle', 'route')
    qs = qs.order_by('departure_time' if tab in ('upcoming', 'live') else '-departure_time')
    tabs = [(k, k.title(), Trip.objects.filter(f).count()) for k, f in filters.items()]
    return render(request, 'dashboard/rides.html', {
        'page': _page(request, qs.annotate(requests=Count(
            'bookings', filter=Q(bookings__status=Booking.Status.REQUESTED)))),
        'tab': tab, 'tabs': tabs,
    })


@staff_required
def ride_detail(request, pk):
    trip = get_object_or_404(Trip.objects.select_related('driver', 'vehicle', 'route'), pk=pk)
    stops = list(trip.route.stops.all())
    path = trip.route.geometry or [[float(s.latitude), float(s.longitude)] for s in stops]
    return render(request, 'dashboard/ride_detail.html', {
        'trip': trip,
        'stops': stops,
        'bookings': trip.bookings.select_related('passenger').prefetch_related('offers'),
        'map_data': {
            'path': path,
            'stops': [{'name': s.name, 'lat': float(s.latitude), 'lng': float(s.longitude)}
                      for s in stops],
            'pickups': [{'name': b.pickup_name or getattr(b.from_stop, 'name', ''),
                         'lat': float(b.pickup_latitude), 'lng': float(b.pickup_longitude),
                         'who': b.passenger.full_name}
                        for b in trip.bookings.select_related('passenger', 'from_stop')
                        if b.pickup_latitude is not None],
        },
    })


@staff_required
def bookings(request):
    tab = request.GET.get('tab', 'REQUESTED')
    statuses = ['REQUESTED', 'ACCEPTED', 'COMPLETED', 'CANCELLED', 'REJECTED', 'EXPIRED']
    qs = Booking.objects.select_related('trip__route', 'trip__driver', 'passenger')
    if tab in statuses:
        qs = qs.filter(status=tab)
    counts = dict(Booking.objects.values_list('status').annotate(n=Count('id')))
    tabs = [(s, s.title(), counts.get(s, 0)) for s in statuses] + \
        [('ALL', 'All', Booking.objects.count())]
    return render(request, 'dashboard/bookings.html', {
        'page': _page(request, qs.order_by('-created_at')), 'tab': tab, 'tabs': tabs,
    })


# ---------------------------------------------------------------------------
# CNIC blacklist
# ---------------------------------------------------------------------------
@staff_required
def blacklist(request):
    form = BlacklistForm(request.POST or None)
    if request.method == 'POST' and form.is_valid():
        cnic, reason = form.cleaned_data['cnic'], form.cleaned_data['reason']
        owner = User.objects.filter(cnic=cnic).exclude(status=User.Status.BANNED).first()
        if owner and not owner.is_staff:
            # Ban the account too (this also blacklists the CNIC and logs it).
            account_services.ban_user(owner, request.user, reason)
            messages.success(request, f'{cnic} blacklisted and {owner.full_name}\'s account banned.')
        else:
            BlockedCNIC.objects.update_or_create(
                cnic=cnic, defaults={'reason': reason, 'blocked_by': request.user})
            messages.success(request, f'{cnic} blacklisted. It can no longer be used to register.')
        return _back(request, reverse('dashboard:blacklist'))
    q = request.GET.get('q', '').strip()
    qs = BlockedCNIC.objects.select_related('blocked_by').order_by('-created_at')
    if q:
        qs = qs.filter(Q(cnic__icontains=q) | Q(reason__icontains=q))
    return render(request, 'dashboard/blacklist.html', {
        'form': form, 'page': _page(request, qs), 'q': q,
    })


@staff_required
@require_POST
def blacklist_remove(request, pk):
    entry = get_object_or_404(BlockedCNIC, pk=pk)
    owner = User.objects.filter(cnic=entry.cnic, status=User.Status.BANNED).first()
    if owner:
        account_services.unban_user(owner, request.user, 'Removed from blacklist')
    entry.delete()
    messages.success(request, f'{entry.cnic} removed from the blacklist.')
    return redirect('dashboard:blacklist')


# ---------------------------------------------------------------------------
# Settings & reports
# ---------------------------------------------------------------------------
@staff_required
def fare_settings(request):
    # Always edit the real row (the cached copy may be older or not saved yet).
    instance, _ = FareSettings.objects.get_or_create(pk=1)
    form = FareSettingsForm(request.POST or None, instance=instance)
    if request.method == 'POST' and form.is_valid():
        form.save()
        messages.success(request, 'Fare settings saved. New fare estimates use them right away.')
        return redirect('dashboard:settings')
    return render(request, 'dashboard/settings.html', {'form': form, 'fare': instance})


@staff_required
def reports(request):
    now = timezone.now()
    since = now - timedelta(days=13)
    done = Booking.objects.filter(status__in=(Booking.Status.ACCEPTED, Booking.Status.IN_PROGRESS,
                                              Booking.Status.COMPLETED))
    daily = dict(
        done.filter(created_at__gte=since)
        .annotate(day=TruncDate('created_at')).values_list('day').annotate(n=Count('id')))
    days = [(since + timedelta(days=i)).date() for i in range(14)]
    peak = max([daily.get(d, 0) for d in days] + [1])
    totals = done.aggregate(fares=Sum('total_fare'), seats=Sum('number_of_seats'))
    top_routes = (Trip.objects.values('route__name')
                  .annotate(n=Count('bookings', filter=Q(bookings__in=done)))
                  .filter(n__gt=0).order_by('-n')[:6])
    return render(request, 'dashboard/reports.html', {
        'chart': [(d, daily.get(d, 0), round(100 * daily.get(d, 0) / peak)) for d in days],
        'totals': totals,
        'bookings_total': done.count(),
        'rides_total': Trip.objects.exclude(status=Trip.Status.CANCELLED).count(),
        'avg_fare': round((totals['fares'] or 0) / (totals['seats'] or 1)),
        'top_routes': top_routes,
        'women_rides': Trip.objects.filter(gender_preference='FEMALE_ONLY').count(),
        'negotiated': done.exclude(offers=None).distinct().count(),
    })
