from datetime import timedelta

from django.db.models import Q
from django.utils import timezone
from drf_spectacular.utils import extend_schema
from rest_framework import mixins, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import ValidationError
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response

from accounts.permissions import IsVerifiedDriver
from accounts.models import User

from . import services
from .models import Trip
from .permissions import IsTripDriver
from .serializers import (
    CancelTripSerializer, FareEstimateSerializer, RideSearchSerializer, TripDetailSerializer,
    TripSerializer, TripWriteSerializer,
)

# A ride can be started from 30 minutes before its departure time.
START_WINDOW = timedelta(minutes=30)


class MyRideViewSet(mixins.ListModelMixin,
                    mixins.RetrieveModelMixin,
                    mixins.CreateModelMixin,
                    mixins.UpdateModelMixin,
                    mixins.DestroyModelMixin,
                    viewsets.GenericViewSet):
    """
    Rides offered by the logged-in driver (also the driver's ride history).

    Filter: `?status=SCHEDULED|IN_PROGRESS|COMPLETED|CANCELLED`
    """

    queryset = Trip.objects.none()  # real queryset comes from get_queryset()
    permission_classes = (IsAuthenticated, IsTripDriver)
    filterset_fields = ('status',)
    ordering_fields = ('departure_time', 'created_at')

    def get_queryset(self):
        return (Trip.objects.filter(driver=self.request.user)
                .select_related('driver', 'vehicle', 'route')
                .prefetch_related('route__stops')
                .order_by('-departure_time'))

    def get_serializer_class(self):
        if self.action in ('create', 'update', 'partial_update'):
            return TripWriteSerializer
        if self.action == 'fare_estimate':
            return FareEstimateSerializer
        if self.action == 'cancel':
            return CancelTripSerializer
        if self.action == 'list':
            return TripSerializer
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
        services.cancel_trip(trip, serializer.validated_data['reason'])
        return Response(TripDetailSerializer(trip, context={'request': request}).data)

    @extend_schema(request=None, responses={200: TripDetailSerializer})
    @action(detail=True, methods=['post'])
    def start(self, request, pk=None):
        """Start the ride (pickup-code verification will be added in the next phase)."""
        trip = self.get_object()
        if trip.status != Trip.Status.SCHEDULED:
            raise ValidationError({'detail': 'This ride cannot be started.',
                                   'code': 'invalid_status'})
        if timezone.now() < trip.departure_time - START_WINDOW:
            raise ValidationError({'detail': 'You can start the ride 30 minutes before departure.',
                                   'code': 'too_early'})
        if Trip.objects.filter(driver=request.user, status=Trip.Status.IN_PROGRESS).exists():
            raise ValidationError({'detail': 'Finish your current ride first.',
                                   'code': 'ride_in_progress'})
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
        params = RideSearchSerializer(data=request.query_params)
        params.is_valid(raise_exception=True)
        p = params.validated_data

        qs = self.get_queryset().filter(available_seats__gte=p['seats'])
        if 'date' in p:
            qs = qs.filter(departure_time__date=p['date'])
        if 'gender_preference' in p:
            qs = qs.filter(gender_preference=p['gender_preference'])
        if 'q' in p:
            qs = qs.filter(Q(route__name__icontains=p['q'])
                           | Q(route__stops__name__icontains=p['q'])).distinct()
        if p.get('ac'):
            qs = qs.filter(vehicle__has_ac=True)
        if p.get('negotiable'):
            qs = qs.filter(is_negotiable=True)

        from_point = (p['from_lat'], p['from_lng']) if 'from_lat' in p else None
        to_point = (p['to_lat'], p['to_lng']) if 'to_lat' in p else None

        trips, matches = [], {}
        for trip in qs.order_by('departure_time'):
            match = services.match_trip(trip, from_point, to_point, p.get('radius_km'),
                                        from_text=p.get('from_q'), to_text=p.get('to_q'))
            if match:
                trips.append(trip)
                matches[trip.id] = match

        page = self.paginate_queryset(trips)
        context = {**self.get_serializer_context(), 'matches': matches}
        serializer = TripSerializer(page, many=True, context=context)
        return self.get_paginated_response(serializer.data)
