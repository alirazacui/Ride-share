from rest_framework import serializers

from accounts.serializers import ContactUserSerializer, PublicUserSerializer
from rides.models import RouteStop, Trip
from vehicles.serializers import VehicleSummarySerializer

from . import services
from .models import Booking, FareOffer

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

    trip = BookingTripSerializer(read_only=True)
    driver = serializers.SerializerMethodField()
    pickup = serializers.SerializerMethodField()
    dropoff = serializers.SerializerMethodField()
    waiting_for = serializers.SerializerMethodField()
    offers = FareOfferSerializer(many=True, read_only=True)
    offers_left = serializers.SerializerMethodField()

    class Meta:
        model = Booking
        fields = ('id', 'trip', 'driver', 'pickup', 'dropoff',
                  'male_seats', 'female_seats', 'number_of_seats',
                  'listed_fare_per_seat', 'fare_per_seat', 'total_fare',
                  'offer_by', 'waiting_for', 'offers', 'offers_left', 'special_request',
                  'status', 'payment_status', 'rejection_reason',
                  'cancellation_reason', 'cancelled_by',
                  'responded_at', 'created_at', 'updated_at')
        read_only_fields = fields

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

    def get_driver(self, obj) -> dict:
        serializer = ContactUserSerializer if obj.status in CONTACT_VISIBLE else PublicUserSerializer
        return serializer(obj.trip.driver, context=self.context).data


class DriverBookingSerializer(BookingSerializer):
    """Driver's view of a booking request on one of their rides."""

    passenger = serializers.SerializerMethodField()

    class Meta(BookingSerializer.Meta):
        fields = tuple(f for f in BookingSerializer.Meta.fields if f != 'driver') + ('passenger',)
        read_only_fields = fields

    def get_passenger(self, obj) -> dict:
        serializer = ContactUserSerializer if obj.status in CONTACT_VISIBLE else PublicUserSerializer
        return serializer(obj.passenger, context=self.context).data


class ReasonSerializer(serializers.Serializer):
    reason = serializers.CharField(max_length=500, required=False, allow_blank=True, default='')
