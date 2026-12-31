from django.db.models import Count, Q
from django.http import Http404, JsonResponse
from django.shortcuts import render
from django.utils import timezone
from django.views.decorators.cache import never_cache
from drf_spectacular.utils import extend_schema
from rest_framework import mixins, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import ValidationError
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response

from accounts.permissions import IsVerifiedDriver
from accounts.models import User
from bookings import services as booking_services

from . import recommendations, saved, services, sharing, tracking
from .filters import MyRideFilter
from .models import SafePlace, SavedRoute, Trip, TripShare
from .permissions import IsTravelling, IsTripDriver
from .serializers import (
    RecommendedTripSerializer,
    CancelTripSerializer, FareEstimateSerializer, LiveLocationSerializer, MyTripSerializer,
    RideSearchSerializer, RouteDetailSerializer, SafePlaceSerializer, SavedRouteSerializer,
    TripDetailSerializer, TripSerializer, TripWriteSerializer,
)


class MyRideViewSet(mixins.ListModelMixin,
                    mixins.RetrieveModelMixin,
                    mixins.CreateModelMixin,
                    mixins.UpdateModelMixin,
                    mixins.DestroyModelMixin,
                    viewsets.GenericViewSet):
    """
    Rides offered by the logged-in driver (also the driver's ride history).

    Filter: `?status=SCHEDULED|IN_PROGRESS|COMPLETED|CANCELLED` or `?section=upcoming|past`
    """

    queryset = Trip.objects.none()  # real queryset comes from get_queryset()
    permission_classes = (IsAuthenticated, IsTripDriver)
    filterset_class = MyRideFilter
    ordering_fields = ('departure_time', 'created_at')

    def get_queryset(self):
        return (Trip.objects.filter(driver=self.request.user)
                .select_related('driver', 'vehicle', 'route')
                .prefetch_related('route__stops')
                .annotate(pending_count=Count(
                    'bookings', filter=Q(bookings__status='REQUESTED')))
                .order_by('-departure_time'))

    def get_serializer_class(self):
        if self.action in ('create', 'update', 'partial_update'):
            return TripWriteSerializer
        if self.action == 'fare_estimate':
            return FareEstimateSerializer
        if self.action == 'cancel':
            return CancelTripSerializer
        if self.action == 'list':
            return MyTripSerializer
        return TripDetailSerializer

    def get_permissions(self):
        permissions = super().get_permissions()
        if self.action in ('create', 'update', 'partial_update', 'fare_estimate'):
            permissions.append(IsVerifiedDriver())
        return permissions

    # ---- edit/delete rules: only while nobody has booked ----
    def _ensure_editable(self, trip):
        if trip.status != Trip.Status.SCHEDULED:
            raise ValidationError({'detail': 'Only scheduled rides can be changed.',
                                   'code': 'invalid_status'})
        if services.has_active_bookings(trip):
            raise ValidationError(
                {'detail': 'This ride already has bookings. Cancel the ride instead.',
                 'code': 'ride_has_bookings'})

    def perform_update(self, serializer):
        self._ensure_editable(serializer.instance)
        serializer.save()

    def perform_destroy(self, instance):
        self._ensure_editable(instance)
        if instance.bookings.exists():
            # Keep booking history: mark as cancelled rather than deleting.
            services.cancel_trip(instance, 'Deleted by driver')
        else:
            route = instance.route
            instance.delete()
            route.delete()

    # ---- extra actions ----
    @extend_schema(responses={200: dict})
    @action(detail=False, methods=['post'], url_path='fare-estimate')
    def fare_estimate(self, request):
        """Distance, duration and suggested fare for a route before posting it."""
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        return Response(serializer.to_representation(serializer.validated_data))

    @extend_schema(responses={200: dict})
    @action(detail=False, methods=['get'])
    def analytics(self, request):
        """Rides, passengers, distance, weekdays and the routes this driver drove."""
        return Response(saved.driver_analytics(request.user))

    @extend_schema(responses={200: TripDetailSerializer})
    @action(detail=True, methods=['post'])
    def cancel(self, request, pk=None):
        """Cancel a ride. All booked passengers are notified and their seats released."""
        trip = self.get_object()
        if trip.status != Trip.Status.SCHEDULED:
            raise ValidationError({'detail': 'Only scheduled rides can be cancelled.',
                                   'code': 'invalid_status'})
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        services.cancel_by_driver(trip, **serializer.validated_data)
        trip.refresh_from_db()
        return Response(TripDetailSerializer(trip, context={'request': request}).data)

    @extend_schema(request=None, responses={200: TripDetailSerializer})
    @action(detail=True, methods=['post'])
    def start(self, request, pk=None):
        """
        Start a ride that has no confirmed passengers. With passengers, the first
        matching pickup code starts it (/bookings/requests/{id}/verify-pickup/).
        """
        trip = self.get_object()
        services.ensure_can_start(trip)
        if trip.bookings.filter(status='ACCEPTED').exists():
            raise ValidationError(
                {'detail': "Enter your passenger's pickup code to start the ride.",
                 'code': 'pickup_code_required'})
        services.start_trip(trip)
        return Response(TripDetailSerializer(trip, context={'request': request}).data)

    @extend_schema(request=None, responses={200: TripDetailSerializer})
    @action(detail=True, methods=['post'])
    def complete(self, request, pk=None):
        trip = self.get_object()
        if trip.status != Trip.Status.IN_PROGRESS:
            raise ValidationError({'detail': 'Only a ride in progress can be completed.',
                                   'code': 'invalid_status'})
        services.complete_trip(trip)
        return Response(TripDetailSerializer(trip, context={'request': request}).data)


class BrowseRideViewSet(mixins.ListModelMixin,
                        mixins.RetrieveModelMixin,
                        viewsets.GenericViewSet):
    """
    Find a ride. Open to every logged-in user (booking needs a verified profile).

    Query params (all optional): from_lat, from_lng, to_lat, to_lng, from_q, to_q,
    date, seats, gender_preference, ac, negotiable, radius_km, q.
    Each result includes the best pickup/drop-off stops and the fare for that part.
    """

    queryset = Trip.objects.none()  # real queryset comes from get_queryset()
    permission_classes = (IsAuthenticated,)
    filter_backends = ()  # filtering is done by RideSearchSerializer below

    def get_serializer_class(self):
        return TripDetailSerializer if self.action == 'retrieve' else TripSerializer

    def get_queryset(self):
        user = self.request.user
        qs = (Trip.objects
              .filter(status=Trip.Status.SCHEDULED, departure_time__gt=timezone.now(),
                      driver__is_active=True)
              .exclude(driver=user)
              # Blocked either way (bookings.Block).
              .exclude(driver__blocks_made__blocked=user)
              .exclude(driver__blocks_received__blocker=user)
              .select_related('driver', 'vehicle', 'route')
              .prefetch_related('route__stops'))
        # Respect driver-imposed gender rules: hide rides the user can never join.
        if user.gender == User.Gender.MALE:
            qs = qs.exclude(gender_preference=Trip.GenderPreference.FEMALE_ONLY)
        elif user.gender == User.Gender.FEMALE:
            qs = qs.exclude(gender_preference=Trip.GenderPreference.MALE_ONLY)
        return qs

    @extend_schema(parameters=[RideSearchSerializer])
    def list(self, request, *args, **kwargs):
        # Unanswered requests must not keep seats hidden from other passengers.
        booking_services.expire_stale_bookings()
        params = RideSearchSerializer(data=request.query_params)
        params.is_valid(raise_exception=True)
        p = params.validated_data

        qs = self.get_queryset().filter(available_seats__gte=p['seats'])
        if 'date' in p:
            qs = qs.filter(departure_time__date=p['date'])
        if 'gender_preference' in p:
            qs = qs.filter(gender_preference=p['gender_preference'])
        if 'near_lat' in p:
            qs = services.with_stop_near(qs, p['near_lat'], p['near_lng'], p['near_km'])
        if 'q' in p:
            qs = qs.filter(Q(route__name__icontains=p['q'])
                           | Q(route__stops__name__icontains=p['q'])).distinct()
        if p.get('ac'):
            qs = qs.filter(vehicle__has_ac=True)
        if p.get('negotiable'):
            qs = qs.filter(is_negotiable=True)

        from_point = (p['from_lat'], p['from_lng']) if 'from_lat' in p else None
        to_point = (p['to_lat'], p['to_lng']) if 'to_lat' in p else None

        by_route = from_point or to_point or 'from_q' in p or 'to_q' in p
        qs = qs.order_by('departure_time', 'id')
        if by_route:
            radius = p.get('radius_km') or services.CONF['SEARCH_RADIUS_KM']
            if from_point:
                qs = services.with_stop_near(qs, *from_point, radius)
            if to_point:
                qs = services.with_stop_near(qs, *to_point, radius, boarding=False)
            trips = qs  # the order of the stops still has to be checked below
        else:
            trips = self.paginate_queryset(qs)  # only this page is loaded

        found, matches = [], {}
        for trip in trips:
            match = services.match_trip(trip, from_point, to_point, p.get('radius_km'),
                                        from_text=p.get('from_q'), to_text=p.get('to_q'))
            if match:
                found.append(trip)
                matches[trip.id] = match

        recommendations.remember_search(request.user, from_point, to_point)
        page = self.paginate_queryset(found) if by_route else found
        context = {**self.get_serializer_context(), 'matches': matches}
        serializer = TripSerializer(page, many=True, context=context)
        return self.get_paginated_response(serializer.data)

    @extend_schema(responses=RecommendedTripSerializer(many=True))
    @action(detail=False, methods=['get'])
    def recommended(self, request):
        """Up to 5 rides our trained model expects this user to like, with reasons."""
        params = RideSearchSerializer(data=request.query_params)
        params.is_valid(raise_exception=True)
        p = params.validated_data
        here = (p['near_lat'], p['near_lng']) if 'near_lat' in p else None
        personal, picked = recommendations.recommend(
            request.user, self.get_queryset(), here=here, near_km=p['near_km'])
        context = {**self.get_serializer_context(),
                   'matches': {trip.id: match for trip, match, _ in picked},
                   'reasons': {trip.id: why for trip, _, why in picked}}
        serializer = RecommendedTripSerializer([p[0] for p in picked], many=True, context=context)
        return Response({'personal': personal, 'results': serializer.data})


class _OwnViewSet(mixins.ListModelMixin,
                  mixins.CreateModelMixin,
                  mixins.UpdateModelMixin,
                  mixins.DestroyModelMixin,
                  viewsets.GenericViewSet):
    """A short list that belongs to the logged-in user."""

    permission_classes = (IsAuthenticated,)
    filter_backends = ()
    pagination_class = None  # at most MAX_SAVED

    def get_queryset(self):
        return self.queryset.model.objects.filter(user=self.request.user)

    def perform_create(self, serializer):
        most = services.CONF['MAX_SAVED']
        if self.get_queryset().count() >= most:
            raise ValidationError({'detail': f'You can save up to {most}. Delete one first.',
                                   'code': 'too_many'})
        serializer.save(user=self.request.user)

    def list(self, request, *args, **kwargs):
        serializer = self.get_serializer(self.get_queryset(), many=True)
        return Response({'results': serializer.data})  # the same shape as the long lists


class SavedRouteViewSet(_OwnViewSet):
    """Journeys the user makes often. A new ride along one of them is notified."""

    queryset = SavedRoute.objects.none()
    serializer_class = SavedRouteSerializer


class SafePlaceViewSet(_OwnViewSet):
    """Places where the emergency contact is told "arrived safely"."""

    queryset = SafePlace.objects.none()
    serializer_class = SafePlaceSerializer


class LiveRideViewSet(mixins.RetrieveModelMixin, viewsets.GenericViewSet):
    """
    Live tracking for the people on a ride, from 30 minutes before departure
    until it ends. The app opens the ride once (with the road line), then posts
    its position every few seconds and gets the others' positions back.
    """

    queryset = Trip.objects.none()  # real queryset comes from get_queryset()
    permission_classes = (IsAuthenticated, IsTravelling)
    serializer_class = LiveLocationSerializer

    def get_queryset(self):
        return tracking.live_trips_for(self.request.user)

    @extend_schema(responses={200: dict})
    def retrieve(self, request, *args, **kwargs):
        trip = self.get_object()
        data = tracking.snapshot(trip, request.user)
        if request.query_params.get('route') != '0':  # ?route=0: positions only
            data['route'] = RouteDetailSerializer(trip.route).data
        return Response(data)

    @extend_schema(responses={200: dict})
    @action(detail=True, methods=['post'])
    def location(self, request, pk=None):
        trip = self.get_object()
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        tracking.save_location(trip, request.user, serializer.validated_data)
        return Response(tracking.snapshot(trip, request.user))

    @extend_schema(request=None, responses={200: dict})
    @action(detail=True, methods=['get', 'post', 'delete'], url_path='family-link')
    def family_link(self, request, pk=None):
        """A link to follow this ride in any browser. DELETE makes it stop working."""
        shares = TripShare.objects.filter(trip=self.get_object(), user=request.user)
        if request.method == 'DELETE':
            shares.delete()
        elif request.method == 'POST':
            TripShare.objects.get_or_create(trip_id=int(pk), user=request.user)
        share = shares.first()
        return Response({'url': share.url if share else None})

    @extend_schema(request=None, responses={204: None})
    @action(detail=True, methods=['post'], url_path='stop-sharing')
    def stop_sharing(self, request, pk=None):
        """Forget this person's position (they can share again at any time)."""
        self.get_object().live_locations.filter(user=request.user).delete()
        return Response(status=status.HTTP_204_NO_CONTENT)


# ---------------------------------------------------------------------------
# Family link: no login, so it shows as little as possible
# ---------------------------------------------------------------------------
def _shared(token):
    data = sharing.shared_ride(token)
    if data is None:
        raise Http404
    return data


def _private(response):
    response['Referrer-Policy'] = 'no-referrer'  # the address is the key
    response['X-Robots-Tag'] = 'noindex'
    return response


@never_cache
def family(request, token):
    return _private(render(request, 'rides/family.html', {'data': _shared(token)}))


@never_cache
def family_data(request, token):
    return _private(JsonResponse(_shared(token)))
