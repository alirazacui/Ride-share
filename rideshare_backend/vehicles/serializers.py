from rest_framework import serializers

from .models import Vehicle

# Changing these on a verified vehicle sends it back for admin verification.
REVERIFY_FIELDS = ('plate_number', 'vehicle_type', 'company', 'model_name',
                   'front_image', 'registration_image')


class VehicleSerializer(serializers.ModelSerializer):
    passenger_seats = serializers.IntegerField(read_only=True)

    class Meta:
        model = Vehicle
        fields = (
            'id', 'company', 'model_name', 'variant', 'model_year', 'plate_number',
            'vehicle_type', 'color', 'seats', 'passenger_seats', 'fuel_type', 'has_ac',
            'engine_number', 'chassis_number', 'registration_number', 'insurance_expiry',
            'front_image', 'back_image', 'interior_image', 'registration_image',
            'status', 'rejection_reason', 'is_active', 'created_at', 'updated_at',
        )
        read_only_fields = ('status', 'rejection_reason', 'is_active', 'created_at', 'updated_at')

    def validate_plate_number(self, value):
        value = value.strip().upper()
        qs = Vehicle.objects.filter(plate_number=value, is_active=True)
        if self.instance:
            qs = qs.exclude(pk=self.instance.pk)
        if qs.exists():
            raise serializers.ValidationError('A vehicle with this plate number already exists.')
        return value

    def validate(self, attrs):
        vehicle_type = attrs.get('vehicle_type', getattr(self.instance, 'vehicle_type', None))
        seats = attrs.get('seats', getattr(self.instance, 'seats', None))
        if vehicle_type == Vehicle.Type.TWO_WHEELER:
            attrs['seats'] = Vehicle.TWO_WHEELER_SEATS  # bikes are always 2 (driver + 1)
            return attrs
        low, high = Vehicle.SEAT_LIMITS[vehicle_type]
        if seats is None or not low <= seats <= high:
            label = Vehicle.Type(vehicle_type).label.lower()
            raise serializers.ValidationError(
                {'seats': f'A {label} must have {low} to {high} seats (including the driver).'})
        return attrs

    def update(self, instance, validated_data):
        if any(f in validated_data for f in REVERIFY_FIELDS):
            validated_data['status'] = Vehicle.Status.PENDING
            validated_data['rejection_reason'] = ''
        return super().update(instance, validated_data)


class VehicleSummarySerializer(serializers.ModelSerializer):
    """Compact vehicle info shown on ride cards."""

    class Meta:
        model = Vehicle
        fields = ('id', 'company', 'model_name', 'variant', 'model_year', 'color',
                  'vehicle_type', 'fuel_type', 'has_ac', 'seats', 'front_image', 'plate_number')
        read_only_fields = fields
