from django.contrib import admin

from .models import FareSettings, Route, RouteStop, SafePlace, SavedRoute, Trip


@admin.register(FareSettings)
class FareSettingsAdmin(admin.ModelAdmin):
    """Single settings page: change the fuel price here when it changes."""

    fieldsets = (
        ('Fuel', {'fields': ('fuel_price_per_litre', 'wear_and_tear_percent')}),
        ('Average mileage (km per litre)', {'fields': (
            'bike_km_per_litre', 'car_km_per_litre', 'van_km_per_litre', 'bus_km_per_litre')}),
        ('Other fuels (cost compared with petrol)', {'fields': (
            'diesel_factor', 'cng_factor', 'hybrid_factor', 'electric_factor')}),
        ('Base fare and limits', {'fields': ('base_fare', 'min_fare', 'rounding', 'max_override_multiplier')}),
    )

    def has_add_permission(self, request):
        return not FareSettings.objects.exists()

    def has_delete_permission(self, request, obj=None):
        return False


class RouteStopInline(admin.TabularInline):
    model = RouteStop
    extra = 0


@admin.register(Route)
class RouteAdmin(admin.ModelAdmin):
    list_display = ('id', 'name', 'total_distance_km', 'estimated_duration_minutes',
                    'created_by', 'created_at')
    search_fields = ('name', 'stops__name', 'created_by__email')
    inlines = (RouteStopInline,)
    raw_id_fields = ('created_by',)


@admin.register(Trip)
class TripAdmin(admin.ModelAdmin):
    list_display = ('id', 'route', 'driver', 'vehicle', 'departure_time', 'status',
                    'available_seats', 'total_seats', 'fare_per_seat', 'gender_preference')
    list_filter = ('status', 'gender_preference', 'is_negotiable')
    search_fields = ('route__name', 'driver__email', 'vehicle__plate_number')
    raw_id_fields = ('driver', 'vehicle', 'route')
    date_hierarchy = 'departure_time'


@admin.register(SavedRoute)
class SavedRouteAdmin(admin.ModelAdmin):
    list_display = ('name', 'user', 'from_name', 'to_name', 'leave_at', 'alerts')
    list_filter = ('alerts',)
    search_fields = ('name', 'user__email', 'from_name', 'to_name')
    raw_id_fields = ('user',)


@admin.register(SafePlace)
class SafePlaceAdmin(admin.ModelAdmin):
    list_display = ('name', 'user', 'address')
    search_fields = ('name', 'user__email')
    raw_id_fields = ('user',)
