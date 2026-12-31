"""
RideShare admin panel (/panel/). Staff-only, server-rendered pages that use
the same business rules (services) as the API and the Django admin.
"""
import base64
import smtplib
from datetime import timedelta
from functools import wraps

from django.conf import settings
from django.contrib import messages
from django.contrib.auth import login, logout
from django.contrib.auth.forms import AuthenticationForm
from django.core.paginator import Paginator
from django.db.models import Count, Exists, OuterRef, Q, Sum
from django.db.models.functions import TruncDate
from django.http import Http404, HttpResponse, JsonResponse
from django.shortcuts import get_object_or_404, redirect, render
from django.urls import reverse
from django.utils import timezone
from django.views.decorators.http import require_POST

from rest_framework.exceptions import ValidationError

from accounts import services as account_services
from accounts.models import BlockedCNIC, User, VerificationLog
from bookings import pauses, services as booking_services
from bookings.models import Booking, Payment, Review
from notifications import emails as email_templates
from notifications.mail import LOGO, send_now
from notifications.models import EmailBrand, EmailTemplate
from rides.models import FareSettings, Trip
from rides import tracking
from assistant import services as support_services
from assistant.answers import CHIPS
from assistant.models import Question, Ticket
from safety import disputes as dispute_services
from safety import services as safety_services
from safety.models import Dispute, SafetyAlert, SOSIncident
from vehicles import services as vehicle_services
from vehicles.models import Vehicle

from .forms import (
    AccountForm, BlacklistForm, EmailBrandForm, EmailTemplateForm, FareSettingsForm,
)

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
def user_create(request):
    """For people who cannot sign up themselves. They choose their own password."""
    form = AccountForm(request.POST or None, request.FILES or None)
    if request.method == 'POST' and form.is_valid():
        user = account_services.create_account(form.save(commit=False), request.user)
        messages.success(request, f'Account created. We emailed {user.email} how to choose a '
                                  'password.')
        return redirect('dashboard:user', pk=user.pk)
    return render(request, 'dashboard/user_create.html', {'form': form})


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
        'pauses': [(label, until) for label, until in (
            ('Booking', user.booking_paused_until), ('Offering', user.offering_paused_until))
            if until and until > timezone.now()],
        'documents': [d for d in documents if d[1] or d[2]],
        'vehicles': user.vehicles.all(),
        'logs': user.verification_logs.select_related('admin')[:20],
        'trips_count': user.trips.count(),
        'bookings_count': user.bookings.count(),
        'disputes': user.disputes_received.select_related('reporter')[:10],
        'alerts': user.safety_alerts.filter(for_admin=True)[:10],
        'blocked_by': user.blocks_received.count(),
        'reviews': user.reviews_received.select_related('reviewer', 'booking')[:10],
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
    elif action == 'lift-pause':
        pauses.lift(user)
        messages.success(request, f'{user.full_name} can book and offer rides again.')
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
def chat(request, pk):
    """What the driver and one passenger wrote, kept for disputes (FR-16.1)."""
    booking = get_object_or_404(
        Booking.objects.select_related('passenger', 'trip__driver', 'trip__route'), pk=pk)
    return render(request, 'dashboard/chat.html', {
        'b': booking, 'page': _page(request, booking.messages.select_related('sender')),
    })


@staff_required
def ride_detail(request, pk):
    trip = get_object_or_404(Trip.objects.select_related('driver', 'vehicle', 'route'), pk=pk)
    stops = list(trip.route.stops.all())
    path = trip.route.geometry or [[float(s.latitude), float(s.longitude)] for s in stops]
    return render(request, 'dashboard/ride_detail.html', {
        'trip': trip,
        'stops': stops,
        'bookings': (trip.bookings.select_related('passenger').prefetch_related('offers')
                     .annotate(message_count=Count('messages'))),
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


def _live_queryset():
    return tracking.live_trips().select_related('driver', 'vehicle', 'route')


@staff_required
def live(request):
    """Map of every ride running now (?ride=12 opens one of them)."""
    focus = request.GET.get('ride', '')
    return render(request, 'dashboard/live.html', {'focus': focus if focus.isdigit() else ''})


@staff_required
def live_data(request):
    """Asked every few seconds by the live map."""
    trips = (_live_queryset()
             .annotate(sos=Exists(SOSIncident.objects.filter(
                 trip=OuterRef('pk'), status__in=SOSIncident.ACTIVE)))
             .prefetch_related('live_locations__user', 'bookings', 'route__stops')
             .order_by('-sos', 'status', 'departure_time'))
    rides = []
    for trip in trips:
        waiting = {b.passenger_id for b in trip.bookings.all() if b.status == 'ACCEPTED'}
        on_board = sum(b.number_of_seats for b in trip.bookings.all()
                       if b.status == 'IN_PROGRESS')
        spots = {loc.user_id: {
            'lat': float(loc.latitude), 'lng': float(loc.longitude), 'live': True,
            'seconds_ago': int((timezone.now() - loc.updated_at).total_seconds()),
        } for loc in trip.live_locations.all()}
        if trip.status == Trip.Status.SCHEDULED and not spots and not waiting:
            continue  # nobody is travelling yet
        start = trip.route.stops.all()[0]
        # Without a shared position the ride is drawn at its first stop, as "missing".
        unknown = {'lat': float(start.latitude), 'lng': float(start.longitude),
                   'live': False, 'seconds_ago': None}
        rides.append({
            'id': trip.id, 'status': trip.status, 'sos': trip.sos, 'route': trip.route.name,
            'plate': trip.vehicle.plate_number, 'on_board': on_board, 'waiting': len(waiting),
            'driver': {'name': trip.driver.full_name, 'phone': trip.driver.phone,
                       **spots.get(trip.driver_id, unknown)},
            'passengers': [{'id': loc.user_id, 'name': loc.user.full_name, **spots[loc.user_id]}
                           for loc in trip.live_locations.all() if loc.user_id in waiting],
        })
    return JsonResponse({'rides': rides})


@staff_required
def live_route(request, pk):
    trip = get_object_or_404(_live_queryset(), pk=pk)
    stops = [{'name': s.name, 'lat': float(s.latitude), 'lng': float(s.longitude)}
             for s in trip.route.stops.all()]
    return JsonResponse({'path': trip.route.geometry or [[s['lat'], s['lng']] for s in stops],
                         'stops': stops, 'url': reverse('dashboard:ride', args=[pk])})


@staff_required
def bookings(request):
    tab = request.GET.get('tab', 'REQUESTED')
    statuses = ['REQUESTED', 'ACCEPTED', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED', 'REJECTED', 'EXPIRED']
    qs = Booking.objects.select_related('trip__route', 'trip__driver', 'passenger')
    if tab in statuses:
        qs = qs.filter(status=tab)
    counts = dict(Booking.objects.values_list('status').annotate(n=Count('id')))
    tabs = [(s, s.replace('_', ' ').capitalize(), counts.get(s, 0)) for s in statuses] + \
        [('ALL', 'All', Booking.objects.count())]
    return render(request, 'dashboard/bookings.html', {
        'page': _page(request, qs.order_by('-created_at')), 'tab': tab, 'tabs': tabs,
    })


# ---------------------------------------------------------------------------
# Payments
# ---------------------------------------------------------------------------
@staff_required
def payments(request):
    S = Booking.PaymentStatus
    tab = request.GET.get('tab', S.IN_REVIEW)
    options = {
        S.IN_REVIEW: ('Needs a decision', Q(booking__payment_status=S.IN_REVIEW)),
        'OPEN': ('Waiting for an answer', Q(booking__payment_status__in=(
            S.PENDING, S.PASSENGER_CONFIRMED, S.NOT_RECEIVED))),
        S.COMPLETED: ('Paid', Q(booking__payment_status=S.COMPLETED)),
        S.UNPAID: ('Not paid', Q(booking__payment_status=S.UNPAID)),
        'ALL': ('All', Q()),
    }
    tab = tab if tab in options else 'ALL'
    qs = (Payment.objects.filter(options[tab][1])
          .select_related('booking__passenger', 'booking__trip__driver', 'booking__trip__route')
          .prefetch_related('events__actor'))
    return render(request, 'dashboard/payments.html', {
        'page': _page(request, qs), 'tab': tab,
        'tabs': [(key, label, Payment.objects.filter(q).count())
                 for key, (label, q) in options.items()],
    })


@staff_required
@require_POST
def payment_action(request, pk, action):
    payment = get_object_or_404(Payment.objects.select_related('booking'), pk=pk)
    note = request.POST.get('reason', '').strip()[:500]
    if action not in ('paid', 'unpaid') or not note:
        messages.error(request, 'Write how you decided before closing a payment.')
        return _back(request, reverse('dashboard:payments'))
    try:
        booking_services.decide_payment(payment.booking, request.user, action == 'paid', note)
        messages.success(request, f'Payment #{pk} is closed. Both people were notified.')
    except ValidationError as error:
        messages.error(request, error.detail['detail'])
    return _back(request, reverse('dashboard:payments'))


# ---------------------------------------------------------------------------
# Ratings
# ---------------------------------------------------------------------------
@staff_required
def ratings(request):
    tab = request.GET.get('tab', 'all')
    options = {
        'all': ('All', Q()),
        'low': ('1 and 2 stars', Q(score__lte=2)),
        'drivers': ('About drivers', Q(reviewee_role=Booking.Party.DRIVER)),
        'passengers': ('About passengers', Q(reviewee_role=Booking.Party.PASSENGER)),
    }
    tab = tab if tab in options else 'all'
    qs = Review.objects.select_related('reviewer', 'reviewee', 'booking')
    return render(request, 'dashboard/ratings.html', {
        'page': _page(request, qs.filter(options[tab][1])), 'tab': tab,
        'tabs': [(key, label, Review.objects.filter(q).count())
                 for key, (label, q) in options.items()],
    })


@staff_required
@require_POST
def rating_remove(request, pk):
    review = get_object_or_404(Review.objects.select_related('reviewee'), pk=pk)
    booking_services.remove_review(review)
    messages.success(request, f'Rating removed. The average of {review.reviewee.full_name} is updated.')
    return _back(request, reverse('dashboard:ratings'))


# ---------------------------------------------------------------------------
# Disputes (UC-21)
# ---------------------------------------------------------------------------
@staff_required
def disputes(request):
    S = Dispute.Status
    options = {
        S.OPEN: ('Needs a decision', Q(status=S.OPEN)),
        S.WAITING: ('Waiting for an answer', Q(status=S.WAITING)),
        S.RESOLVED: ('Decided', Q(status=S.RESOLVED)),
        'ALL': ('All', Q()),
    }
    tab = request.GET.get('tab', S.OPEN)
    tab = tab if tab in options else 'ALL'
    qs = (Dispute.objects.filter(options[tab][1])
          .select_related('booking__trip__route', 'booking__trip__vehicle', 'reporter',
                          'respondent', 'booking__payment')
          .prefetch_related('events__actor', 'booking__pickup_codes', 'booking__reviews')
          .annotate(message_count=Count('booking__messages', distinct=True),
                    sos_count=Count('booking__trip__sos_incidents', distinct=True),
                    alert_count=Count('booking__trip__safety_alerts', distinct=True))
          # The longest waiting report first.
          .order_by('created_at' if tab == S.OPEN else '-created_at'))
    return render(request, 'dashboard/disputes.html', {
        'page': _page(request, qs), 'tab': tab,
        'tabs': [(key, label, Dispute.objects.filter(q).count())
                 for key, (label, q) in options.items()],
    })


@staff_required
@require_POST
def dispute_action(request, pk, action):
    dispute = get_object_or_404(Dispute, pk=pk)
    text = request.POST.get('reason', '').strip()[:500]
    P = Dispute.Party
    try:
        if not text:
            messages.error(request, 'Please write something first.')
        elif action in ('ask-reporter', 'ask-respondent'):
            party = P.REPORTER if action == 'ask-reporter' else P.RESPONDENT
            dispute_services.ask(dispute, request.user, party, text)
            messages.success(request, f'Question sent. Dispute #{pk} waits for the answer.')
        elif action in ('accept', 'dismiss'):
            dispute_services.decide(dispute, request.user, action == 'accept', text)
            messages.success(request, f'Dispute #{pk} is decided and the people were told.')
        else:
            messages.error(request, 'That action is not possible.')
    except ValidationError as error:
        messages.error(request, error.detail['detail'])
    return _back(request, reverse('dashboard:disputes'))


# ---------------------------------------------------------------------------
# Support: what the assistant could not answer
# ---------------------------------------------------------------------------
@staff_required
def support(request):
    S = Ticket.Status
    options = {S.OPEN: 'Needs a reply', S.ANSWERED: 'Answered', S.CLOSED: 'Closed'}
    tab = request.GET.get('tab', S.OPEN)
    tab = tab if tab in options else S.OPEN
    tickets = Ticket.objects.filter(status=tab).select_related('user').prefetch_related(
        'messages__admin').order_by('updated_at' if tab == S.OPEN else '-updated_at')
    return render(request, 'dashboard/support.html', {
        'page': _page(request, tickets), 'tab': tab,
        'tabs': [(key, label, Ticket.objects.filter(status=key).count())
                 for key, label in options.items()],
        # Good examples to add to assistant/data/questions.txt.
        'unknown': Question.objects.filter(Q(topic='') | Q(helped=False), right_topic='')
                                   .order_by('-id')[:15],
        'taught': Question.objects.exclude(right_topic__in=('', Question.IGNORE)).count(),
        'groups': sorted(CHIPS.items(), key=lambda c: c[1]),
    })


@staff_required
@require_POST
def teach(request, pk):
    """Puts a question that was not understood in the right group, for the next training."""
    question = get_object_or_404(Question, pk=pk)
    topic = request.POST.get('topic')
    if topic in CHIPS or topic in ('off_topic', Question.IGNORE):
        question.right_topic = topic
        question.save(update_fields=['right_topic'])
        messages.success(request, 'Saved. The assistant learns it at the next training.')
    else:
        messages.error(request, 'Choose a group first.')
    return _back(request, reverse('dashboard:support'))


@staff_required
@require_POST
def support_reply(request, pk):
    ticket = get_object_or_404(Ticket.objects.exclude(status=Ticket.Status.CLOSED), pk=pk)
    text = request.POST.get('text', '').strip()[:2000]
    if text:
        support_services.reply(ticket, request.user, text, close='close' in request.POST)
        messages.success(request, f'Answer sent to {ticket.user.full_name}.')
    else:
        messages.error(request, 'Write an answer first.')
    return _back(request, reverse('dashboard:support'))


# ---------------------------------------------------------------------------
# Safety checks (FR-16.8, FR-16.9)
# ---------------------------------------------------------------------------
@staff_required
def safety(request):
    options = {
        'open': ('To check', Q(closed_at=None)),
        'late': ('Late arrivals', Q(kind__in=SafetyAlert.LATE)),
        'all': ('All', Q()),
    }
    tab = request.GET.get('tab', 'open')
    tab = tab if tab in options else 'all'
    base = SafetyAlert.objects.filter(for_admin=True)
    return render(request, 'dashboard/safety.html', {
        'page': _page(request, base.filter(options[tab][1]).select_related(
            'user', 'trip__route', 'handled_by')), 'tab': tab,
        'tabs': [(key, label, base.filter(q).count()) for key, (label, q) in options.items()],
    })


@staff_required
@require_POST
def safety_close(request, pk):
    note = request.POST.get('reason', '').strip()[:500]
    if note and SafetyAlert.objects.filter(pk=pk, closed_at=None).update(
            closed_at=timezone.now(), handled_by=request.user, note=note):
        messages.success(request, 'Marked as checked.')
    else:
        messages.error(request, 'Write what you found first.')
    return _back(request, reverse('dashboard:safety'))


# ---------------------------------------------------------------------------
# SOS emergencies
# ---------------------------------------------------------------------------
@staff_required
def sos(request):
    tab = request.GET.get('tab', 'ACTIVE')
    S = SOSIncident.Status
    filters = {
        'ACTIVE': Q(status__in=SOSIncident.ACTIVE), S.RESOLVED: Q(status=S.RESOLVED),
        S.CANCELLED: Q(status=S.CANCELLED), 'ALL': Q(),
    }
    labels = {'ACTIVE': 'Active', S.RESOLVED: 'Resolved', S.CANCELLED: 'Marked safe', 'ALL': 'All'}
    qs = SOSIncident.objects.select_related(
        'user', 'handled_by', 'trip__route', 'trip__driver', 'trip__vehicle')
    tabs = [(key, labels[key], SOSIncident.objects.filter(f).count())
            for key, f in filters.items()]
    page = _page(request, qs.filter(filters.get(tab, Q())))
    # Several people of one ride can press: show each the others, to compare answers.
    same_ride = {}
    for other in qs.filter(trip__in={i.trip_id for i in page if i.trip_id}):
        same_ride.setdefault(other.trip_id, []).append(other)
    for incident in page:
        incident.others = [o for o in same_ride.get(incident.trip_id, []) if o.pk != incident.pk]
    return render(request, 'dashboard/sos.html', {'page': page, 'tab': tab, 'tabs': tabs})


@staff_required
def sos_open(request):
    """Asked every few seconds by every panel page, to raise the alarm."""
    waiting = SOSIncident.objects.filter(status=SOSIncident.Status.OPEN)
    return JsonResponse({'open': waiting.count(),
                         'latest': waiting.values_list('pk', flat=True).first() or 0})


@staff_required
@require_POST
def sos_action(request, pk, action):
    incident = get_object_or_404(SOSIncident, pk=pk)
    note = request.POST.get('reason', '').strip()
    try:
        if action == 'acknowledge':
            safety_services.acknowledge(incident, request.user)
            messages.success(request, f'You are handling SOS #{pk}. Call {incident.user.full_name} now.')
        elif action == 'resolve' and note:
            safety_services.resolve(incident, request.user, note)
            messages.success(request, f'SOS #{pk} is closed.')
        else:
            messages.error(request, 'Write what happened before closing an emergency.')
    except ValidationError as error:
        messages.error(request, error.detail['detail'])
    return _back(request, reverse('dashboard:sos'))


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
def emails(request):
    """The look of all emails, and a list of the templates."""
    form = EmailBrandForm(request.POST or None, instance=EmailBrand.load())
    if request.method == 'POST' and form.is_valid():
        form.save()
        messages.success(request, 'Email design saved. Every new email uses it.')
        return redirect('dashboard:emails')
    saved = {t.key: t for t in EmailTemplate.objects.all()}
    return render(request, 'dashboard/emails.html', {'form': form, 'rows': [
        {'key': key, 'default': default, 'saved': saved.get(key),
         'subject': saved[key].subject if key in saved else default.subject}
        for key, default in email_templates.DEFAULTS.items()]})


def _email_default(key):
    if key not in email_templates.DEFAULTS:
        raise Http404
    return email_templates.DEFAULTS[key]


@staff_required
def email_edit(request, key):
    default = _email_default(key)
    form = EmailTemplateForm(request.POST or None, instance=email_templates.current(key))
    if request.method == 'POST' and form.is_valid():
        form.instance.updated_by = request.user
        form.save()
        messages.success(request, f'"{default.name}" saved.')
        return redirect('dashboard:email', key)
    return render(request, 'dashboard/email_edit.html', {
        'form': form, 'key': key, 'default': default, 'changed': form.instance.pk is not None})


@staff_required
@require_POST
def email_preview(request, key):
    """The email with example values, as it is being typed. Nothing is saved."""
    default = _email_default(key)
    template = email_templates.current(key)
    for name in ('subject', 'heading', 'body'):
        if name in request.POST:
            setattr(template, name, request.POST[name])
    brand = EmailBrand.load()
    form = EmailBrandForm(request.POST, instance=EmailBrand.load())
    if 'design' in request.POST and form.is_valid():
        brand = form.save(commit=False)
    html = email_templates.render(key, default.sample, template, brand)[2]
    logo = base64.b64encode(LOGO.read_bytes()).decode()  # the preview frame loads no files
    return HttpResponse(html.replace('cid:logo', f'data:image/png;base64,{logo}'))


@staff_required
@require_POST
def email_reset(request, key):
    default = _email_default(key)
    EmailTemplate.objects.filter(key=key).delete()
    messages.success(request, f'"{default.name}" is back to our default text.')
    return redirect('dashboard:email', key)


@staff_required
@require_POST
def email_test(request, key):
    """Sends the saved email with example values to the admin who asks."""
    default = _email_default(key)
    subject, text, html = email_templates.render(key, default.sample)
    try:
        send_now(f'[Test] {subject}', text, [request.user.email], html)
        messages.success(request, f'Test email sent to {request.user.email}.')
    except (smtplib.SMTPException, OSError):
        messages.error(request, 'The mail server did not accept the email. Please try again.')
    return redirect('dashboard:email', key)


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
