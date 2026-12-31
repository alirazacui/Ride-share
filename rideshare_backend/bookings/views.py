from django.db.models import Count, OuterRef, Q, Subquery
from django.db.models.functions import Coalesce
from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import extend_schema
from rest_framework import mixins, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import ValidationError
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response

from accounts.permissions import IsProfileVerified

from . import services
from .filters import BookingFilter, ReviewFilter
from .models import Block, Booking, ChatMessage, Payment, Review
from .permissions import IsBookingDriver, IsBookingPassenger
from .serializers import (
    BlockSerializer,
    BookingCreateSerializer, BookingSerializer, BroadcastSerializer, ChatMessageSerializer,
    ChatQuerySerializer, DriverBookingSerializer, OfferSerializer, PaySerializer,
    PaymentAnswerSerializer, PaymentSerializer, PickupCodeSerializer, RatingSerializer,
    ReasonSerializer, ReviewSerializer, SureSerializer, VerifyPickupSerializer,
)

RELATED = ('trip__route', 'trip__driver', 'trip__vehicle', 'passenger', 'from_stop', 'to_stop',
           'payment')


def device_of(request):
    return request.META.get('HTTP_USER_AGENT', '')


class ExpireStaleMixin:
    """Expire unanswered requests before showing bookings (cheap, keeps data fresh)."""

    def initial(self, request, *args, **kwargs):
        super().initial(request, *args, **kwargs)
        services.expire_stale_bookings()


class RateMixin:
    """Adds `rate/` to both sides of a booking."""

    @extend_schema(request=RatingSerializer)
    @action(detail=True, methods=['post'])
    def rate(self, request, pk=None):
        """Give the other side 1 to 5 stars, once, after the ride is completed."""
        booking = self.get_object()
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        services.rate(booking, request.user, **serializer.validated_data)
        return self._respond(self.get_object())


def unread_for(user):
    """Adds `unread_messages`: what the other side wrote and `user` has not opened."""
    unread = (ChatMessage.objects.filter(booking=OuterRef('pk'), read_at=None)
              .exclude(sender=user).order_by().values('booking')
              .annotate(n=Count('id')).values('n'))
    return Coalesce(Subquery(unread), 0)


class ChatMixin:
    """Adds `messages/` to both sides of a booking."""

    CHAT_PAGE = 50

    @extend_schema(request=ChatMessageSerializer, responses=OpenApiTypes.OBJECT)
    @action(detail=True, methods=['get', 'post'])
    def messages(self, request, pk=None):
        """
        GET: the newest messages, oldest first, and marks them as read.
        `?after=<id>` only newer ones, `?before=<id>` earlier ones. POST: send `text`.
        """
        booking = self.get_object()
        context = self.get_serializer_context()
        if request.method == 'POST':
            serializer = ChatMessageSerializer(data=request.data, context=context)
            serializer.is_valid(raise_exception=True)
            message, = services.send_message(
                [booking], request.user, serializer.validated_data['text'])
            return Response(ChatMessageSerializer(message, context=context).data,
                            status=status.HTTP_201_CREATED)

        query = ChatQuerySerializer(data=request.query_params)
        query.is_valid(raise_exception=True)
        after, before = query.validated_data.get('after'), query.validated_data.get('before')
        found = booking.messages.all()
        if after is not None:
            found = found.filter(id__gt=after)
        if before is not None:
            found = found.filter(id__lt=before)
        rows = list(found.order_by('-id')[:self.CHAT_PAGE + 1])
        services.read_chat(booking, request.user)
        seen = (booking.messages.filter(sender=request.user).exclude(read_at=None)
                .order_by('-id').values_list('id', flat=True).first())
        driver = booking.trip.driver
        other = booking.passenger if driver.id == request.user.id else driver
        return Response({
            'other': other.full_name,
            'photo': (request.build_absolute_uri(other.profile_photo.url)
                      if other.profile_photo else None),
            'can_send': services.chat_open(booking),
            'seen_up_to': seen or 0,  # my newest message the other side has read
            'has_more': len(rows) > self.CHAT_PAGE,
            'results': ChatMessageSerializer(
                rows[:self.CHAT_PAGE][::-1], many=True, context=context).data,
        })


class ReachedMixin:
    @extend_schema(request=SureSerializer)
    @action(detail=True, methods=['post'])
    def reached(self, request, pk=None):
        """
        The passenger got off. Either side can say it; payment opens. With `{"sure": false}`
        it answers `not_there_yet` when that looks too early.
        """
        booking = self.get_object()
        services.reached(booking, by_driver=booking.trip.driver_id == request.user.id,
                         sure=SureSerializer.read(request))
        return self._respond(self.get_object())

    @extend_schema(request=None)
    @action(detail=True, methods=['post'], url_path='undo-reached')
    def undo_reached(self, request, pk=None):
        """Tapped by mistake, or the passenger is still in the car."""
        booking = self.get_object()
        services.undo_drop(booking, by_driver=booking.trip.driver_id == request.user.id)
        return self._respond(self.get_object())


class BookingViewSet(RateMixin,
                     ChatMixin,
                     ReachedMixin,
                     ExpireStaleMixin,
                     mixins.ListModelMixin,
                     mixins.RetrieveModelMixin,
                     mixins.CreateModelMixin,
                     viewsets.GenericViewSet):
    """
    The logged-in passenger's bookings (also their ride history).

    Creating a booking requires a verified profile.
    Filter: `?section=upcoming|past`, `?status=REQUESTED|ACCEPTED|...` or `?trip=<id>`
    """

    queryset = Booking.objects.none()  # real queryset comes from get_queryset()
    permission_classes = (IsAuthenticated, IsBookingPassenger)
    filterset_class = BookingFilter
    ordering_fields = ('created_at', 'trip__departure_time')

    def get_queryset(self):
        return (Booking.objects.filter(passenger=self.request.user)
                .annotate(unread_messages=unread_for(self.request.user))
                .select_related(*RELATED).prefetch_related('offers', 'reviews'))

    def get_serializer_class(self):
        return {
            'create': BookingCreateSerializer,
            'cancel': ReasonSerializer,
            'counter': OfferSerializer,
            'rate': RatingSerializer,
            'pay': PaySerializer,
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

    @extend_schema(responses={200: BookingSerializer})
    @action(detail=True, methods=['post'])
    def pay(self, request, pk=None):
        """I have paid the driver (cash, or bank with an optional receipt picture)."""
        booking = self.get_object()
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        services.pay(booking, device=device_of(request), **serializer.validated_data)
        return self._respond(self.get_object())

    @extend_schema(request=None, responses={200: PickupCodeSerializer})
    @action(detail=True, methods=['post'], url_path='pickup-code')
    def pickup_code(self, request, pk=None):
        """The code to read out to the driver when they meet."""
        code = services.create_pickup_code(self.get_object())
        return Response(PickupCodeSerializer(code).data)


class BookingRequestViewSet(RateMixin,
                            ChatMixin,
                            ReachedMixin,
                            ExpireStaleMixin,
                            mixins.ListModelMixin,
                            mixins.RetrieveModelMixin,
                            viewsets.GenericViewSet):
    """
    Booking requests on the logged-in driver's rides.

    Filter: `?status=REQUESTED` (pending requests) or `?trip=<id>`
    """

    queryset = Booking.objects.none()  # real queryset comes from get_queryset()
    permission_classes = (IsAuthenticated, IsBookingDriver)
    filterset_class = BookingFilter
    ordering_fields = ('created_at', 'trip__departure_time')

    def get_queryset(self):
        return (Booking.objects.filter(trip__driver=self.request.user)
                .annotate(unread_messages=unread_for(self.request.user))
                .select_related(*RELATED).prefetch_related('offers', 'reviews'))

    def get_serializer_class(self):
        return {'reject': ReasonSerializer, 'counter': OfferSerializer,
                'rate': RatingSerializer, 'confirm_payment': PaymentAnswerSerializer,
                'broadcast': BroadcastSerializer, 'verify_pickup': VerifyPickupSerializer}.get(
            self.action, DriverBookingSerializer)

    def _respond(self, booking):
        booking.refresh_from_db()
        return Response(DriverBookingSerializer(booking, context=self.get_serializer_context()).data)

    @extend_schema(responses=OpenApiTypes.OBJECT)
    @action(detail=False, methods=['post'])
    def broadcast(self, request):
        """One message to the chosen passengers of a ride, each in their own chat."""
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data
        chosen = set(data['bookings'])
        bookings = list(self.get_queryset().filter(trip=data['trip'], id__in=chosen))
        if len(bookings) != len(chosen):
            raise ValidationError({'detail': 'Some passengers are not on this ride.',
                                   'code': 'wrong_passengers'})
        services.send_message(bookings, request.user, data['text'], broadcast=True)
        return Response({'sent': len(bookings)}, status=status.HTTP_201_CREATED)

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

    @extend_schema(responses={200: DriverBookingSerializer})
    @action(detail=True, methods=['post'], url_path='confirm-payment')
    def confirm_payment(self, request, pk=None):
        """Did the money arrive? `{"received": true|false}`"""
        booking = self.get_object()
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        services.answer_payment(booking, serializer.validated_data['received'],
                                device=device_of(request))
        return self._respond(self.get_object())

    @extend_schema(responses={200: DriverBookingSerializer})
    @action(detail=True, methods=['post'], url_path='verify-pickup')
    def verify_pickup(self, request, pk=None):
        """Enter the passenger's pickup code. The first match starts the ride."""
        booking = self.get_object()
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        services.verify_pickup_code(booking, serializer.validated_data['code'])
        return self._respond(booking)


class ReviewViewSet(mixins.ListModelMixin, viewsets.GenericViewSet):
    """
    What people wrote about a user. `?user=<id>&role=driver|passenger`
    Without `user`: about the logged-in user.
    """

    queryset = Review.objects.all()
    serializer_class = ReviewSerializer
    permission_classes = (IsAuthenticated,)
    filterset_class = ReviewFilter

    def get_queryset(self):
        queryset = super().get_queryset()
        if 'user' not in self.request.query_params:
            queryset = queryset.filter(reviewee=self.request.user)
        return queryset


class PaymentViewSet(mixins.ListModelMixin, viewsets.GenericViewSet):
    """
    The money of the logged-in user, who can be both a driver and a passenger.
    `?role=driver` = My Earnings, otherwise My Spending.
    """

    queryset = Payment.objects.none()  # real queryset comes from get_queryset()
    serializer_class = PaymentSerializer
    permission_classes = (IsAuthenticated,)

    @property
    def as_driver(self):
        return self.request.query_params.get('role') == 'driver'

    def get_queryset(self):
        side = 'booking__trip__driver' if self.as_driver else 'booking__passenger'
        return Payment.objects.filter(**{side: self.request.user}).select_related(
            'booking__trip__route', 'booking__trip__driver', 'booking__passenger')

    def get_serializer_context(self):
        return {**super().get_serializer_context(), 'as_driver': self.as_driver}

    @extend_schema(responses=OpenApiTypes.OBJECT)
    @action(detail=False)
    def summary(self, request):
        """Totals: all time, today, this month, cash, bank, waiting, last 6 months."""
        return Response(services.money_summary(request.user, self.as_driver))


class BlockViewSet(mixins.ListModelMixin,
                   mixins.CreateModelMixin,
                   mixins.DestroyModelMixin,
                   viewsets.GenericViewSet):
    """People the logged-in user has blocked. DELETE unblocks."""

    queryset = Block.objects.none()  # real queryset comes from get_queryset()
    serializer_class = BlockSerializer
    permission_classes = (IsAuthenticated,)

    def get_queryset(self):
        return Block.objects.filter(blocker=self.request.user).select_related('blocked')

    def perform_create(self, serializer):
        user, data = self.request.user, serializer.validated_data
        # Only people you have dealt with, so nobody can be blocked by guessing ids.
        booking = (Booking.objects.select_related('trip')
                   .filter(Q(passenger=user) | Q(trip__driver=user), pk=data['booking']).first())
        if booking is None:
            raise ValidationError({'detail': 'You have no booking with this person.',
                                   'code': 'wrong_booking'})
        serializer.instance = services.block_user(user, booking, data.get('reason', ''))
