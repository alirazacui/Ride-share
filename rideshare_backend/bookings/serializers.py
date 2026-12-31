from rest_framework import serializers

from accounts.models import User
from accounts.serializers import ContactUserSerializer, PublicUserSerializer
from rides.models import RouteStop, Trip
from vehicles.serializers import VehicleSummarySerializer

from . import pauses, services
from .models import Block, Booking, ChatMessage, FareOffer, Payment, PickupCode, Review

# Contact details (phone) are shared only once the booking is accepted.
CONTACT_VISIBLE = (Booking.Status.ACCEPTED, Booking.Status.IN_PROGRESS, Booking.Status.COMPLETED)

Latitude = lambda **kw: serializers.DecimalField(  # noqa: E731
    max_digits=9, decimal_places=6, min_value=-90, max_value=90, **kw)
Longitude = lambda **kw: serializers.DecimalField(  # noqa: E731
    max_digits=9, decimal_places=6, min_value=-180, max_value=180, **kw)


class BookingTripSerializer(serializers.ModelSerializer):
    """Trip info embedded in a booking."""

    route_name = serializers.CharField(source='route.name', read_only=True)
    vehicle = VehicleSummarySerializer(read_only=True)

    class Meta:
        model = Trip
        fields = ('id', 'route_name', 'departure_time', 'status', 'gender_preference',
                  'fare_per_seat', 'is_negotiable', 'vehicle')
        read_only_fields = fields


class BookingCreateSerializer(serializers.Serializer):
    """
    Pickup and drop-off are either stops of the route (`from_stop`, `to_stop`)
    or any point on the route (`pickup_latitude/longitude/name`, same for drop-off).
    `proposed_fare_per_seat` = counter-offer (only on negotiable rides).
    """

    trip = serializers.PrimaryKeyRelatedField(
        queryset=Trip.objects.select_related('route', 'driver'))
    from_stop = serializers.PrimaryKeyRelatedField(
        queryset=RouteStop.objects.all(), required=False, allow_null=True)
    to_stop = serializers.PrimaryKeyRelatedField(
        queryset=RouteStop.objects.all(), required=False, allow_null=True)
    pickup_latitude = Latitude(required=False)
    pickup_longitude = Longitude(required=False)
    pickup_name = serializers.CharField(max_length=200, required=False, allow_blank=True)
    dropoff_latitude = Latitude(required=False)
    dropoff_longitude = Longitude(required=False)
    dropoff_name = serializers.CharField(max_length=200, required=False, allow_blank=True)
    male_seats = serializers.IntegerField(min_value=0, max_value=59, default=0)
    female_seats = serializers.IntegerField(min_value=0, max_value=59, default=0)
    special_request = serializers.CharField(max_length=500, required=False, allow_blank=True,
                                            default='')
    proposed_fare_per_seat = serializers.IntegerField(min_value=1, required=False)

    def validate(self, attrs):
        for side, stop_field in (('pickup', 'from_stop'), ('dropoff', 'to_stop')):
            has_point = (attrs.get(f'{side}_latitude') is not None
                         and attrs.get(f'{side}_longitude') is not None)
            if attrs.get(stop_field) is None and not has_point:
                label = side.replace('dropoff', 'drop-off')
                raise serializers.ValidationError({side: f'Choose a {label} point on the route.'})
        return attrs

    def resolve(self):
        """Snap both points to the route (after is_valid). Business-rule errors
        are raised here, outside validation, so they keep the flat
        {"detail", "code"} shape."""
        attrs = self.validated_data

        def point(side, stop_field):
            return services.resolve_point(
                attrs['trip'], stop=attrs.get(stop_field),
                latitude=attrs.get(f'{side}_latitude'), longitude=attrs.get(f'{side}_longitude'),
                name=attrs.get(f'{side}_name', ''))

        return point('pickup', 'from_stop'), point('dropoff', 'to_stop')


class OfferSerializer(serializers.Serializer):
    fare_per_seat = serializers.IntegerField(min_value=1)


class FareOfferSerializer(serializers.ModelSerializer):
    class Meta:
        model = FareOffer
        fields = ('made_by', 'fare_per_seat', 'created_at')
        read_only_fields = fields


class BookingSerializer(serializers.ModelSerializer):
    """Passenger's view of their booking."""

    rates = Booking.Party.DRIVER  # who the reader of this booking gives stars to

    trip = BookingTripSerializer(read_only=True)
    driver = serializers.SerializerMethodField()
    pickup = serializers.SerializerMethodField()
    dropoff = serializers.SerializerMethodField()
    waiting_for = serializers.SerializerMethodField()
    offers = FareOfferSerializer(many=True, read_only=True)
    offers_left = serializers.SerializerMethodField()
    min_fare = serializers.SerializerMethodField()
    can_rate = serializers.SerializerMethodField()
    my_rating = serializers.SerializerMethodField()
    payment = serializers.SerializerMethodField()
    can_chat = serializers.SerializerMethodField()
    can_report = serializers.SerializerMethodField()
    unread_messages = serializers.SerializerMethodField()
    cancel_pause_hours = serializers.SerializerMethodField()
    can_undo_drop = serializers.SerializerMethodField()

    class Meta:
        model = Booking
        fields = ('id', 'trip', 'driver', 'pickup', 'dropoff',
                  'male_seats', 'female_seats', 'number_of_seats',
                  'listed_fare_per_seat', 'fare_per_seat', 'total_fare',
                  'offer_by', 'waiting_for', 'offers', 'offers_left', 'min_fare',
                  'special_request',
                  'status', 'payment_status', 'rejection_reason',
                  'cancellation_reason', 'cancelled_by',
                  'payment', 'can_rate', 'my_rating',
                  'can_chat', 'unread_messages', 'can_report', 'cancel_pause_hours',
                  'can_undo_drop', 'picked_up_at', 'responded_at', 'created_at', 'updated_at')
        read_only_fields = fields

    def get_cancel_pause_hours(self, obj) -> int:
        """The passenger's pause if they cancel now, so the app can warn first."""
        return pauses.passenger_hours(obj)

    def get_can_undo_drop(self, obj) -> bool:
        return services.can_undo_drop(obj, by_driver=self.rates == Booking.Party.PASSENGER)

    @staticmethod
    def _place(name, lat, lng, km, stop):
        if lat is None and stop is not None:  # bookings made before points existed
            name, lat, lng, km = stop.name, stop.latitude, stop.longitude, \
                stop.distance_from_start_km
        return {'name': name, 'latitude': lat, 'longitude': lng, 'km_from_start': km,
                'stop_id': getattr(stop, 'id', None)}

    def get_pickup(self, obj) -> dict:
        return self._place(obj.pickup_name, obj.pickup_latitude, obj.pickup_longitude,
                           obj.pickup_km, obj.from_stop)

    def get_dropoff(self, obj) -> dict:
        return self._place(obj.dropoff_name, obj.dropoff_latitude, obj.dropoff_longitude,
                           obj.dropoff_km, obj.to_stop)

    def get_waiting_for(self, obj) -> str | None:
        return services.waiting_for(obj)

    def get_offers_left(self, obj) -> int:
        return max(Booking.MAX_OFFERS - obj.offers.count(), 0) if obj.trip.is_negotiable else 0

    def get_min_fare(self, obj) -> int:
        """Lowest counter-offer the backend accepts."""
        return services.lowest_offer(obj.listed_fare_per_seat)

    def _my_review(self, obj):
        # Only the reader's own rating. Whether the other side has rated them, and
        # how, is never sent: it could start an argument.
        return next((r for r in obj.reviews.all() if r.reviewee_role == self.rates), None)

    def get_can_rate(self, obj) -> bool:
        giver = Booking.Party.PASSENGER if self.rates == Booking.Party.DRIVER \
            else Booking.Party.DRIVER
        return services.can_rate(obj, giver) and self._my_review(obj) is None

    def get_can_chat(self, obj) -> bool:
        return services.can_chat(obj)

    def get_can_report(self, obj) -> bool:
        return services.can_report(obj)

    def get_unread_messages(self, obj) -> int:
        return getattr(obj, 'unread_messages', 0)  # counted in the view's queryset

    def get_payment(self, obj) -> dict | None:
        """Null until the ride is completed. Its state is `payment_status`."""
        payment = getattr(obj, 'payment', None)
        if payment is None:
            return None
        data = PaymentDetailSerializer(payment, context=self.context).data
        # Bank details only for the passenger who still has to pay (UC-25, BR-1).
        if self.rates == Booking.Party.DRIVER \
                and obj.payment_status in services.WAITING_FOR_PASSENGER:
            driver = obj.trip.driver
            data['pay_to'] = PayToSerializer(driver, context=self.context).data \
                if driver.has_bank_details else None
        return data

    def get_my_rating(self, obj) -> dict | None:
        review = self._my_review(obj)
        return RatingSerializer(review).data if review else None

    def get_driver(self, obj) -> dict:
        serializer = ContactUserSerializer if obj.status in CONTACT_VISIBLE else PublicUserSerializer
        return serializer(obj.trip.driver, context=self.context).data


class DriverBookingSerializer(BookingSerializer):
    """Driver's view of a booking request on one of their rides."""

    rates = Booking.Party.PASSENGER

    passenger = serializers.SerializerMethodField()

    class Meta(BookingSerializer.Meta):
        fields = tuple(f for f in BookingSerializer.Meta.fields if f != 'driver') + ('passenger',)
        read_only_fields = fields

    def get_passenger(self, obj) -> dict:
        serializer = ContactUserSerializer if obj.status in CONTACT_VISIBLE else PublicUserSerializer
        return serializer(obj.passenger, context=self.context).data


class PickupCodeSerializer(serializers.ModelSerializer):
    """Only ever returned to the passenger, never to the driver."""

    class Meta:
        model = PickupCode
        fields = ('code', 'expires_at')
        read_only_fields = fields


class VerifyPickupSerializer(serializers.Serializer):
    code = serializers.RegexField(r'^\d+$', max_length=8,
                                  error_messages={'invalid': 'Enter the digits of the code.'})


class SureSerializer(serializers.Serializer):
    """False: warn me first when this looks like a mistake."""

    sure = serializers.BooleanField(default=True)

    @classmethod
    def read(cls, request):
        serializer = cls(data=request.data)
        serializer.is_valid(raise_exception=True)
        return serializer.validated_data['sure']


class PaymentDetailSerializer(serializers.ModelSerializer):
    class Meta:
        model = Payment
        fields = ('id', 'amount', 'method', 'receipt', 'settled_at')
        read_only_fields = fields


class PayToSerializer(serializers.ModelSerializer):
    """Where the passenger sends the money."""

    class Meta:
        model = User
        fields = ('bank_name', 'account_title', 'account_number', 'account_qr')
        read_only_fields = fields


class PaySerializer(serializers.ModelSerializer):
    """The passenger's "I have paid"."""

    method = serializers.ChoiceField(choices=Payment.Method.choices)

    class Meta:
        model = Payment
        fields = ('method', 'receipt')


class PaymentAnswerSerializer(serializers.Serializer):
    received = serializers.BooleanField()


class PaymentSerializer(serializers.ModelSerializer):
    """One line of My Earnings / My Spending."""

    booking = serializers.IntegerField(source='booking_id', read_only=True)
    status = serializers.CharField(source='booking.payment_status', read_only=True)
    route_name = serializers.CharField(source='booking.trip.route.name', read_only=True)
    ride_time = serializers.DateTimeField(source='booking.trip.departure_time', read_only=True)
    other = serializers.SerializerMethodField()

    class Meta:
        model = Payment
        fields = ('id', 'booking', 'amount', 'method', 'status', 'route_name', 'ride_time',
                  'other', 'settled_at', 'created_at')
        read_only_fields = fields

    def get_other(self, obj) -> str:
        driver = obj.booking.trip.driver
        return (obj.booking.passenger if self.context['as_driver'] else driver).full_name


class ChatMessageSerializer(serializers.ModelSerializer):
    is_mine = serializers.SerializerMethodField()

    class Meta:
        model = ChatMessage
        fields = ('id', 'text', 'is_mine', 'is_broadcast', 'read_at', 'created_at')
        read_only_fields = ('id', 'is_broadcast', 'read_at', 'created_at')

    def get_is_mine(self, obj) -> bool:
        return obj.sender_id == self.context['request'].user.id


class ChatQuerySerializer(serializers.Serializer):
    after = serializers.IntegerField(required=False, min_value=0)
    before = serializers.IntegerField(required=False, min_value=0)


class BroadcastSerializer(serializers.Serializer):
    """Driver: one message to several passengers of the same ride."""

    trip = serializers.IntegerField()
    bookings = serializers.ListField(
        child=serializers.IntegerField(), allow_empty=False, max_length=50)
    text = serializers.CharField(max_length=1000)


class RatingSerializer(serializers.ModelSerializer):
    """Stars given on a booking."""

    score = serializers.IntegerField(min_value=1, max_value=5)

    class Meta:
        model = Review
        fields = ('score', 'comment')


class ReviewSerializer(serializers.ModelSerializer):
    """
    A review as other users see it. Deliberately without the reviewer or the
    ride, so nobody is afraid to be honest. The admin panel shows both.
    """

    class Meta:
        model = Review
        fields = ('id', 'score', 'comment', 'created_at')
        read_only_fields = fields


class ReasonSerializer(serializers.Serializer):
    reason = serializers.CharField(max_length=500, required=False, allow_blank=True, default='')


class BlockSerializer(serializers.ModelSerializer):
    """Create with the `booking` that you shared with the person."""

    booking = serializers.IntegerField(write_only=True)
    user = PublicUserSerializer(source='blocked', read_only=True)

    class Meta:
        model = Block
        fields = ('id', 'booking', 'user', 'reason', 'created_at')
        read_only_fields = ('id', 'created_at')
