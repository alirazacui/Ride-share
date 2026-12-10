from drf_spectacular.utils import extend_schema
from rest_framework import mixins, status, viewsets
from rest_framework.decorators import action
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response

from accounts.permissions import IsProfileVerified

from . import services
from .models import Booking
from .permissions import IsBookingDriver, IsBookingPassenger
from .serializers import (
    BookingCreateSerializer, BookingSerializer, DriverBookingSerializer, OfferSerializer,
    ReasonSerializer,
)

RELATED = ('trip__route', 'trip__driver', 'trip__vehicle', 'passenger', 'from_stop', 'to_stop')


class ExpireStaleMixin:
    """Expire unanswered requests before showing bookings (cheap, keeps data fresh)."""

    def initial(self, request, *args, **kwargs):
        super().initial(request, *args, **kwargs)
        services.expire_stale_bookings()


class BookingViewSet(ExpireStaleMixin,
                     mixins.ListModelMixin,
                     mixins.RetrieveModelMixin,
                     mixins.CreateModelMixin,
                     viewsets.GenericViewSet):
    """
    The logged-in passenger's bookings (also their ride history).

    Creating a booking requires a verified profile.
    Filter: `?status=REQUESTED|ACCEPTED|...` or `?trip=<id>`
    """

    queryset = Booking.objects.none()  # real queryset comes from get_queryset()
    permission_classes = (IsAuthenticated, IsBookingPassenger)
    filterset_fields = ('status', 'trip')
    ordering_fields = ('created_at', 'trip__departure_time')

    def get_queryset(self):
        return (Booking.objects.filter(passenger=self.request.user)
                .select_related(*RELATED).prefetch_related('offers'))

    def get_serializer_class(self):
        return {
            'create': BookingCreateSerializer,
            'cancel': ReasonSerializer,
            'counter': OfferSerializer,
        }.get(self.action, BookingSerializer)

    def get_permissions(self):
        permissions = super().get_permissions()
        if self.action == 'create':
            permissions.append(IsProfileVerified())
        return permissions

    def _respond(self, booking, code=status.HTTP_200_OK):
        booking.refresh_from_db()
        return Response(BookingSerializer(booking, context=self.get_serializer_context()).data,
                        status=code)

    @extend_schema(responses={201: BookingSerializer})
    def create(self, request, *args, **kwargs):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data
        pickup, dropoff = serializer.resolve()
        booking = services.create_booking(
            passenger=request.user, trip=data['trip'], pickup=pickup, dropoff=dropoff,
            male_seats=data['male_seats'], female_seats=data['female_seats'],
            special_request=data['special_request'],
            proposed_fare=data.get('proposed_fare_per_seat'),
        )
        return self._respond(booking, status.HTTP_201_CREATED)

    @extend_schema(responses={200: BookingSerializer})
    @action(detail=True, methods=['post'])
    def cancel(self, request, pk=None):
        booking = self.get_object()
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        services.cancel_by_passenger(booking, serializer.validated_data['reason'])
        return self._respond(booking)

    @extend_schema(request=None, responses={200: BookingSerializer})
    @action(detail=True, methods=['post'], url_path='accept-offer')
    def accept_offer(self, request, pk=None):
        """Accept the driver's counter-offer (booking becomes confirmed)."""
        booking = self.get_object()
        services.accept_driver_offer(booking)
        return self._respond(booking)

    @extend_schema(responses={200: BookingSerializer})
    @action(detail=True, methods=['post'])
    def counter(self, request, pk=None):
        """Reply to the driver's counter-offer with a new fare."""
        booking = self.get_object()
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        services.counter_by_passenger(booking, serializer.validated_data['fare_per_seat'])
        return self._respond(booking)


class BookingRequestViewSet(ExpireStaleMixin,
                            mixins.ListModelMixin,
                            mixins.RetrieveModelMixin,
                            viewsets.GenericViewSet):
    """
    Booking requests on the logged-in driver's rides.

    Filter: `?status=REQUESTED` (pending requests) or `?trip=<id>`
    """

    queryset = Booking.objects.none()  # real queryset comes from get_queryset()
    permission_classes = (IsAuthenticated, IsBookingDriver)
    filterset_fields = ('status', 'trip')
    ordering_fields = ('created_at', 'trip__departure_time')

    def get_queryset(self):
        return (Booking.objects.filter(trip__driver=self.request.user)
                .select_related(*RELATED).prefetch_related('offers'))

    def get_serializer_class(self):
        return {'reject': ReasonSerializer, 'counter': OfferSerializer}.get(
            self.action, DriverBookingSerializer)

    def _respond(self, booking):
        booking.refresh_from_db()
        return Response(DriverBookingSerializer(booking, context=self.get_serializer_context()).data)

    @extend_schema(request=None, responses={200: DriverBookingSerializer})
    @action(detail=True, methods=['post'])
    def accept(self, request, pk=None):
        booking = self.get_object()
        services.accept_booking(booking)
        return self._respond(booking)

    @extend_schema(responses={200: DriverBookingSerializer})
    @action(detail=True, methods=['post'])
    def reject(self, request, pk=None):
        booking = self.get_object()
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        services.reject_booking(booking, serializer.validated_data['reason'])
        return self._respond(booking)

    @extend_schema(responses={200: DriverBookingSerializer})
    @action(detail=True, methods=['post'])
    def counter(self, request, pk=None):
        """Counter the passenger's fare offer (negotiable rides only)."""
        booking = self.get_object()
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        services.counter_by_driver(booking, serializer.validated_data['fare_per_seat'])
        return self._respond(booking)
