from datetime import timedelta

from django.conf import settings
from django.db import transaction
from django.utils import timezone
from rest_framework import serializers

from accounts.serializers import PublicUserSerializer
from vehicles.models import Vehicle
from vehicles.serializers import VehicleSummarySerializer

from . import services
from .models import FareSettings, Route, RouteStop, Trip

MAX_STOPS = 15


# ---------------------------------------------------------------------------
# Read serializers
# ---------------------------------------------------------------------------
class RouteStopSerializer(serializers.ModelSerializer):
    class Meta:
        model = RouteStop
        fields = ('id', 'order', 'name', 'address', 'latitude', 'longitude',
                  'distance_from_start_km')
        read_only_fields = fields


class RouteSummarySerializer(serializers.ModelSerializer):
    stops = RouteStopSerializer(many=True, read_only=True)

    class Meta:
        model = Route
        fields = ('id', 'name', 'total_distance_km', 'estimated_duration_minutes', 'stops')
        read_only_fields = fields


class RouteDetailSerializer(RouteSummarySerializer):
    class Meta(RouteSummarySerializer.Meta):
        fields = RouteSummarySerializer.Meta.fields + ('geometry',)
        read_only_fields = fields


class TripSerializer(serializers.ModelSerializer):
    """Ride card (list)."""

    driver = PublicUserSerializer(read_only=True)
    vehicle = VehicleSummarySerializer(read_only=True)
    route = RouteSummarySerializer(read_only=True)
    booked_seats = serializers.IntegerField(read_only=True)
    # Filled in by search: the best pickup/drop-off stops for the passenger and the fare.
    pickup_stop = serializers.SerializerMethodField()
    dropoff_stop = serializers.SerializerMethodField()
    fare_for_segment = serializers.SerializerMethodField()

    class Meta:
        model = Trip
        fields = (
            'id', 'driver', 'vehicle', 'route', 'departure_time', 'status',
            'total_seats', 'available_seats', 'booked_seats', 'gender_preference',
            'fare_per_seat', 'suggested_fare_per_seat', 'is_negotiable', 'notes',
            'pickup_stop', 'dropoff_stop', 'fare_for_segment',
            'cancellation_reason', 'started_at', 'completed_at', 'created_at',
        )
        read_only_fields = fields

    def _match(self, obj):
        return self.context.get('matches', {}).get(obj.id)

    def get_pickup_stop(self, obj) -> dict | None:
        match = self._match(obj)
        return RouteStopSerializer(match[0]).data if match else None

    def get_dropoff_stop(self, obj) -> dict | None:
        match = self._match(obj)
        return RouteStopSerializer(match[1]).data if match else None

    def get_fare_for_segment(self, obj) -> int | None:
        match = self._match(obj)
        return services.segment_fare(obj, *match) if match else None


class RecommendedTripSerializer(TripSerializer):
    """Ride card with short reasons, like "On your usual way"."""

    reasons = serializers.SerializerMethodField()

    class Meta(TripSerializer.Meta):
        fields = TripSerializer.Meta.fields + ('reasons',)
        read_only_fields = fields

    def get_reasons(self, obj) -> list[str]:
        return self.context.get('reasons', {}).get(obj.id, [])


class MyTripSerializer(TripSerializer):
    """Driver's own ride in a list: also counts the requests waiting for a reply."""

    pending_requests = serializers.IntegerField(source='pending_count', read_only=True)

    class Meta(TripSerializer.Meta):
        fields = TripSerializer.Meta.fields + ('pending_requests',)
        read_only_fields = fields


class TripDetailSerializer(TripSerializer):
    """Ride details (single ride) — includes the map polyline."""

    route = RouteDetailSerializer(read_only=True)
    pending_requests = serializers.SerializerMethodField()
    fare_rules = serializers.SerializerMethodField()
    my_booking = serializers.SerializerMethodField()

    class Meta(TripSerializer.Meta):
        fields = TripSerializer.Meta.fields + ('pending_requests', 'fare_rules', 'my_booking')
        read_only_fields = fields

    def get_fare_rules(self, obj) -> dict:
        """So the app can preview partial fares exactly like the backend."""
        fare_settings = FareSettings.load()
        return {'min_fare': fare_settings.min_fare, 'rounding': fare_settings.rounding,
                'max_off_route_km': settings.RIDESHARE['BOOKING_MAX_OFF_ROUTE_KM']}

    def get_my_booking(self, obj) -> dict | None:
        """The viewer's active booking on this ride, if any."""
        request = self.context.get('request')
        if not request or not request.user.is_authenticated:
            return None
        booking = obj.bookings.filter(
            passenger=request.user, status__in=('REQUESTED', 'ACCEPTED')).first()
        return {'id': booking.id, 'status': booking.status} if booking else None

    def get_pending_requests(self, obj) -> int | None:
        """Only the driver sees how many booking requests are waiting."""
        request = self.context.get('request')
        if request and obj.driver_id == request.user.id:
            return obj.bookings.filter(status='REQUESTED').count()
        return None


# ---------------------------------------------------------------------------
# Write serializers
# ---------------------------------------------------------------------------
class StopInputSerializer(serializers.Serializer):
    name = serializers.CharField(max_length=200)
    address = serializers.CharField(required=False, allow_blank=True, default='')
    latitude = serializers.DecimalField(max_digits=9, decimal_places=6,
                                        min_value=-90, max_value=90)
    longitude = serializers.DecimalField(max_digits=9, decimal_places=6,
                                         min_value=-180, max_value=180)


class GeometryField(serializers.ListField):
    """List of [lat, lng] pairs from the map's route polyline."""

    child = serializers.ListField(child=serializers.FloatField(), min_length=2, max_length=2)


class _RouteInputMixin(serializers.Serializer):
    stops = StopInputSerializer(many=True, write_only=True)
    geometry = GeometryField(required=False, write_only=True)

    def validate_stops(self, value):
        if len(value) < 2:
            raise serializers.ValidationError('At least 2 stops (start and end) are required.')
        if len(value) > MAX_STOPS:
            raise serializers.ValidationError(f'A route can have at most {MAX_STOPS} stops.')
        return value


def _own_vehicle_field():
    return serializers.PrimaryKeyRelatedField(queryset=Vehicle.objects.all(), write_only=True)


def _validate_vehicle(vehicle, user):
    if vehicle.owner_id != user.id or not vehicle.is_active:
        raise serializers.ValidationError({'vehicle': 'Vehicle not found.'})
    if vehicle.status != Vehicle.Status.VERIFIED:
        raise serializers.ValidationError({'vehicle': 'This vehicle is not verified by admin yet.'})


class FareEstimateSerializer(_RouteInputMixin):
    """Calculate distance & suggested fare before posting a ride."""

    vehicle = _own_vehicle_field()

    def validate(self, attrs):
        _validate_vehicle(attrs['vehicle'], self.context['request'].user)
        return attrs

    def to_representation(self, attrs):
        vehicle = attrs['vehicle']
        stops = attrs['stops']
        total_km, cumulative = services.route_metrics(stops, attrs.get('geometry'))
        breakdown = services.fare_breakdown(total_km, vehicle)
        fare = breakdown['per_seat']
        return {
            'total_distance_km': total_km,
            'estimated_duration_minutes': services.estimated_duration(total_km),
            'suggested_fare_per_seat': fare,
            'stop_distances_km': cumulative,
            'max_passenger_seats': vehicle.passenger_seats,
            'breakdown': breakdown,
            # What a passenger pays from the first stop to each later stop.
            'fares_from_start': [
                {'to': stop['name'], 'distance_km': cumulative[i],
                 'fare': services.proportional_fare(fare, cumulative[i], total_km)}
                for i, stop in enumerate(stops) if i > 0
            ],
        }


class TripWriteSerializer(_RouteInputMixin, serializers.ModelSerializer):
    """
    Create / edit a ride. `fare_per_seat` is optional — when omitted the
    system-suggested fare is used (driver override allowed).
    """

    vehicle = _own_vehicle_field()
    route_name = serializers.CharField(required=False, allow_blank=True, write_only=True)
    estimated_duration_minutes = serializers.IntegerField(
        required=False, min_value=1, write_only=True)
    fare_per_seat = serializers.IntegerField(required=False, min_value=0)

    class Meta:
        model = Trip
        fields = ('id', 'vehicle', 'departure_time', 'total_seats', 'gender_preference',
                  'fare_per_seat', 'is_negotiable', 'notes',
                  'route_name', 'estimated_duration_minutes', 'stops', 'geometry')

    def validate_departure_time(self, value):
        conf = settings.RIDESHARE
        lead = conf['MIN_DEPARTURE_LEAD_MINUTES']
        if value < timezone.now() + timedelta(minutes=lead):
            raise serializers.ValidationError(
                f'Departure must be at least {lead} minutes from now, so passengers '
                'have time to find and book your ride.')
        if value > timezone.now() + timedelta(days=conf['MAX_DEPARTURE_DAYS']):
            raise serializers.ValidationError(
                f'You can post rides up to {conf["MAX_DEPARTURE_DAYS"]} days ahead.')
        return value

    def validate(self, attrs):
        user = self.context['request'].user
        vehicle = attrs.get('vehicle') or self.instance.vehicle
        if 'vehicle' in attrs:
            _validate_vehicle(vehicle, user)

        seats = attrs.get('total_seats', getattr(self.instance, 'total_seats', None))
        if seats is None or seats < 1:
            raise serializers.ValidationError({'total_seats': 'Offer at least 1 seat.'})
        if seats > vehicle.passenger_seats:
            raise serializers.ValidationError(
                {'total_seats': f'This vehicle can take at most {vehicle.passenger_seats} '
                                f'passenger(s) (one seat is reserved for the driver).'})

        if self.instance is None and 'stops' not in attrs:
            raise serializers.ValidationError({'stops': 'This field is required.'})

        # Women-only rides are offered by women, men-only rides by men.
        preference = attrs.get('gender_preference')
        if preference == Trip.GenderPreference.FEMALE_ONLY and user.gender != 'FEMALE':
            raise serializers.ValidationError(
                {'gender_preference': 'Only female drivers can offer women-only rides.'})
        if preference == Trip.GenderPreference.MALE_ONLY and user.gender != 'MALE':
            raise serializers.ValidationError(
                {'gender_preference': 'Only male drivers can offer men-only rides.'})
        return attrs

    def _apply_route_and_fare(self, validated_data, trip=None):
        user = self.context['request'].user
        stops = validated_data.pop('stops', None)
        geometry = validated_data.pop('geometry', None)
        name = validated_data.pop('route_name', '')
        duration = validated_data.pop('estimated_duration_minutes', None)

        route = trip.route if trip else None
        if stops is not None:
            route = services.save_route(user, stops, geometry, name, duration, route=route)
            validated_data['route'] = route

        vehicle = validated_data.get('vehicle') or trip.vehicle
        suggested = services.suggested_fare(route.total_distance_km, vehicle)
        validated_data['suggested_fare_per_seat'] = suggested
        if validated_data.get('fare_per_seat') is None and (trip is None or stops is not None):
            validated_data['fare_per_seat'] = suggested
        fare = validated_data.get('fare_per_seat')
        if fare is not None:
            fare_settings = FareSettings.load()
            highest = suggested * fare_settings.max_override_multiplier
            if not fare_settings.min_fare <= fare <= highest:
                raise serializers.ValidationError({
                    'fare_per_seat': f'Fare must be between Rs. {fare_settings.min_fare} and '
                                     f'Rs. {highest} for this route.'})
        if 'total_seats' in validated_data:
            validated_data['available_seats'] = validated_data['total_seats']
        return validated_data

    @transaction.atomic
    def create(self, validated_data):
        validated_data = self._apply_route_and_fare(validated_data)
        return Trip.objects.create(driver=self.context['request'].user, **validated_data)

    @transaction.atomic
    def update(self, instance, validated_data):
        validated_data = self._apply_route_and_fare(validated_data, trip=instance)
        return super().update(instance, validated_data)

    def to_representation(self, instance):
        return TripDetailSerializer(instance, context=self.context).data


class CancelTripSerializer(serializers.Serializer):
    reason = serializers.CharField(max_length=500)


class RideSearchSerializer(serializers.Serializer):
    """Query parameters for /rides/browse/."""

    from_lat = serializers.FloatField(required=False, min_value=-90, max_value=90)
    from_lng = serializers.FloatField(required=False, min_value=-180, max_value=180)
    to_lat = serializers.FloatField(required=False, min_value=-90, max_value=90)
    to_lng = serializers.FloatField(required=False, min_value=-180, max_value=180)
    date = serializers.DateField(required=False, help_text='YYYY-MM-DD')
    seats = serializers.IntegerField(required=False, min_value=1, default=1)
    gender_preference = serializers.ChoiceField(
        choices=Trip.GenderPreference.choices, required=False)
    radius_km = serializers.FloatField(required=False, min_value=0.1, max_value=50)
    q = serializers.CharField(required=False, help_text='Text search on stop/route names')
    from_q = serializers.CharField(required=False, help_text='Pickup area text, e.g. "Johar Town"')
    to_q = serializers.CharField(required=False, help_text='Drop-off area text, e.g. "Gulberg"')
    ac = serializers.BooleanField(required=False, help_text='Only air-conditioned vehicles')
    negotiable = serializers.BooleanField(required=False, help_text='Only negotiable fares')

    def validate(self, attrs):
        for prefix in ('from', 'to'):
            if (f'{prefix}_lat' in attrs) != (f'{prefix}_lng' in attrs):
                raise serializers.ValidationError(
                    f'Send both {prefix}_lat and {prefix}_lng together.')
        return attrs


class LiveLocationSerializer(serializers.Serializer):
    """A position sent by the phone."""

    latitude = serializers.DecimalField(max_digits=9, decimal_places=6,
                                        min_value=-90, max_value=90)
    longitude = serializers.DecimalField(max_digits=9, decimal_places=6,
                                         min_value=-180, max_value=180)
    accuracy_m = serializers.IntegerField(min_value=0, max_value=1_000_000,
                                          required=False, allow_null=True)
    heading = serializers.IntegerField(min_value=0, max_value=360, required=False, allow_null=True)
    speed_kmh = serializers.IntegerField(min_value=0, max_value=400, required=False,
                                         allow_null=True)

    def validate(self, attrs):
        # Always overwrite the old values: a missing heading is unknown, not unchanged.
        return {'accuracy_m': None, 'heading': None, 'speed_kmh': None, **attrs}
