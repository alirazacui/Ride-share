import secrets
from decimal import Decimal

from django.conf import settings
from django.core.cache import cache
from django.db import models


class FareSettings(models.Model):
    """
    Numbers used for the automatic fare (one row, edited in the admin panel —
    e.g. update the fuel price when the government changes it).

    per-seat fare = base_fare + distance / km_per_litre * fuel_price * fuel_factor
                                * (1 + wear_and_tear%) / seats in the vehicle
    """

    CACHE_KEY = 'fare-settings'

    fuel_price_per_litre = models.PositiveIntegerField(
        default=300, help_text='Petrol price in PKR per litre')
    wear_and_tear_percent = models.PositiveSmallIntegerField(
        default=20, help_text='Added on top of fuel cost for maintenance')
    base_fare = models.PositiveIntegerField(
        default=30, help_text='Starting charge per seat (PKR); the distance cost is added to it')
    min_fare = models.PositiveIntegerField(default=30, help_text='Lowest fare per seat (PKR)')
    rounding = models.PositiveSmallIntegerField(default=5, help_text='Round fares to this (PKR)')
    max_override_multiplier = models.PositiveSmallIntegerField(
        default=5, help_text='Driver may set at most this many times the suggested fare')

    # Average mileage (km per litre)
    bike_km_per_litre = models.DecimalField(max_digits=5, decimal_places=1, default=Decimal('40'))
    car_km_per_litre = models.DecimalField(max_digits=5, decimal_places=1, default=Decimal('13'))
    van_km_per_litre = models.DecimalField(max_digits=5, decimal_places=1, default=Decimal('9'))
    bus_km_per_litre = models.DecimalField(max_digits=5, decimal_places=1, default=Decimal('5'))

    # Running cost compared with petrol (1.0 = same as petrol)
    diesel_factor = models.DecimalField(max_digits=4, decimal_places=2, default=Decimal('1.00'))
    cng_factor = models.DecimalField(max_digits=4, decimal_places=2, default=Decimal('0.60'))
    hybrid_factor = models.DecimalField(max_digits=4, decimal_places=2, default=Decimal('0.70'))
    electric_factor = models.DecimalField(max_digits=4, decimal_places=2, default=Decimal('0.35'))

    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        verbose_name = 'fare settings'
        verbose_name_plural = 'fare settings'

    def __str__(self):
        return f'Fare settings (fuel Rs. {self.fuel_price_per_litre}/litre)'

    def save(self, *args, **kwargs):
        self.pk = 1  # always a single row
        super().save(*args, **kwargs)
        cache.delete(self.CACHE_KEY)

    @classmethod
    def load(cls):
        obj = cache.get(cls.CACHE_KEY)
        if obj is None:
            obj, _ = cls.objects.get_or_create(pk=1)
            cache.set(cls.CACHE_KEY, obj, 300)
        return obj

    def km_per_litre(self, vehicle_type):
        return float({
            'TW': self.bike_km_per_litre, 'FW': self.car_km_per_litre,
            'VAN': self.van_km_per_litre, 'BUS': self.bus_km_per_litre,
        }.get(vehicle_type, self.car_km_per_litre))

    def fuel_factor(self, fuel_type):
        return float({
            'DIESEL': self.diesel_factor, 'CNG': self.cng_factor,
            'HYBRID': self.hybrid_factor, 'ELECTRIC': self.electric_factor,
        }.get(fuel_type, Decimal('1')))


class Route(models.Model):
    """The path a driver will drive: ordered stops + optional map polyline."""

    name = models.CharField(max_length=200, blank=True)
    total_distance_km = models.DecimalField(max_digits=8, decimal_places=2)
    estimated_duration_minutes = models.PositiveIntegerField()
    # List of [lat, lng] points from the map (for drawing the polyline).
    geometry = models.JSONField(default=list, blank=True)
    created_by = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='routes')
    created_at = models.DateTimeField(auto_now_add=True)

    def __str__(self):
        return self.name or f'Route #{self.pk}'


class RouteStop(models.Model):
    """A stop on a route. order=0 is the start (green), last is the end (red)."""

    route = models.ForeignKey(Route, on_delete=models.CASCADE, related_name='stops')
    order = models.PositiveSmallIntegerField()
    name = models.CharField(max_length=200)
    address = models.TextField(blank=True)
    latitude = models.DecimalField(max_digits=9, decimal_places=6)
    longitude = models.DecimalField(max_digits=9, decimal_places=6)
    # Distance along the route from the first stop; used for partial-route fares.
    distance_from_start_km = models.DecimalField(max_digits=8, decimal_places=2, default=0)

    class Meta:
        indexes = [models.Index(fields=('latitude', 'longitude'))]  # rides near a place
        ordering = ('route', 'order')
        constraints = [
            models.UniqueConstraint(fields=('route', 'order'), name='unique_stop_order_per_route'),
        ]

    def __str__(self):
        return f'{self.order}. {self.name}'


class Trip(models.Model):
    """A ride offered by a driver on a route at a given time."""

    class Status(models.TextChoices):
        SCHEDULED = 'SCHEDULED', 'Scheduled'
        IN_PROGRESS = 'IN_PROGRESS', 'In progress'
        COMPLETED = 'COMPLETED', 'Completed'
        CANCELLED = 'CANCELLED', 'Cancelled'

    class GenderPreference(models.TextChoices):
        ANY = 'ANY', 'Anyone'
        MALE_ONLY = 'MALE_ONLY', 'Male only'
        FEMALE_ONLY = 'FEMALE_ONLY', 'Female only'

    driver = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='trips')
    vehicle = models.ForeignKey('vehicles.Vehicle', on_delete=models.PROTECT, related_name='trips')
    route = models.ForeignKey(Route, on_delete=models.PROTECT, related_name='trips')

    departure_time = models.DateTimeField()
    status = models.CharField(max_length=12, choices=Status.choices, default=Status.SCHEDULED)

    total_seats = models.PositiveSmallIntegerField(help_text='Seats offered to passengers')
    available_seats = models.PositiveSmallIntegerField()
    gender_preference = models.CharField(
        max_length=12, choices=GenderPreference.choices, default=GenderPreference.ANY)

    suggested_fare_per_seat = models.PositiveIntegerField(help_text='System-calculated (PKR)')
    fare_per_seat = models.PositiveIntegerField(help_text='Final fare for the full route (PKR)')
    is_negotiable = models.BooleanField(default=False)
    notes = models.TextField(blank=True)

    # The same for all days of a repeated ride.
    series = models.UUIDField(null=True, blank=True, editable=False, db_index=True)

    cancellation_reason = models.TextField(blank=True)
    reminder_sent_at = models.DateTimeField(null=True, blank=True)
    started_at = models.DateTimeField(null=True, blank=True)
    completed_at = models.DateTimeField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ('departure_time',)
        indexes = [
            models.Index(fields=('status', 'departure_time')),
            models.Index(fields=('driver', 'status')),
            models.Index(fields=('departure_time',)),
        ]

    def __str__(self):
        return f'Trip #{self.pk} by {self.driver} on {self.departure_time:%Y-%m-%d %H:%M}'

    @property
    def booked_seats(self):
        return self.total_seats - self.available_seats


class LiveLocation(models.Model):
    """
    The newest position of one person on a live ride. Never a history, and
    deleted when the ride ends (rides.services).
    """

    trip = models.ForeignKey(Trip, on_delete=models.CASCADE, related_name='live_locations')
    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='live_locations')
    latitude = models.DecimalField(max_digits=9, decimal_places=6)
    longitude = models.DecimalField(max_digits=9, decimal_places=6)
    accuracy_m = models.PositiveIntegerField(null=True, blank=True)
    heading = models.PositiveSmallIntegerField(null=True, blank=True, help_text='Degrees, 0 = north')
    speed_kmh = models.PositiveSmallIntegerField(null=True, blank=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=('trip', 'user'), name='one_live_location_per_person'),
        ]

    def __str__(self):
        return f'{self.user} on trip #{self.trip_id}'


def new_share_token():
    return secrets.token_urlsafe(24)


class TripShare(models.Model):
    """A link for the family of one person on a ride (rides.sharing)."""

    trip = models.ForeignKey(Trip, on_delete=models.CASCADE, related_name='shares')
    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='trip_shares')
    token = models.CharField(max_length=43, unique=True, default=new_share_token, editable=False)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=('trip', 'user'), name='one_share_per_person'),
        ]

    def __str__(self):
        return f'{self.user} on trip #{self.trip_id}'

    @property
    def url(self):
        return f'{settings.SITE_URL}/ride/{self.token}/'


class RideSearch(models.Model):
    """
    Where a user looked for rides, for "Rides for you". Only the newest 20 per user,
    rounded to about 100 m, and deleted when the user switches recommendations off.
    """

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='ride_searches')
    from_latitude = models.DecimalField(max_digits=9, decimal_places=6, null=True)
    from_longitude = models.DecimalField(max_digits=9, decimal_places=6, null=True)
    to_latitude = models.DecimalField(max_digits=9, decimal_places=6, null=True)
    to_longitude = models.DecimalField(max_digits=9, decimal_places=6, null=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('-created_at', '-id')

    def __str__(self):
        return f'Search of {self.user}'


class SavedRoute(models.Model):
    """A journey the user makes often. We tell them when someone offers a ride along it."""

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='saved_routes')
    name = models.CharField(max_length=60)
    from_name = models.CharField(max_length=200)
    from_latitude = models.DecimalField(max_digits=9, decimal_places=6)
    from_longitude = models.DecimalField(max_digits=9, decimal_places=6)
    to_name = models.CharField(max_length=200)
    to_latitude = models.DecimalField(max_digits=9, decimal_places=6)
    to_longitude = models.DecimalField(max_digits=9, decimal_places=6)
    leave_at = models.TimeField(null=True, blank=True, help_text='Empty: any time of the day')
    days = models.JSONField(default=list, blank=True,
                            help_text='Weekdays, 0 = Monday. Empty: every day')
    alerts = models.BooleanField(default=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('-id',)
        indexes = [models.Index(fields=('alerts', 'from_latitude'))]

    def __str__(self):
        return f'{self.name} ({self.user})'


class SafePlace(models.Model):
    """Home, university: we tell the emergency contact when a ride brings the user here."""

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='safe_places')
    name = models.CharField(max_length=60)
    address = models.CharField(max_length=300, blank=True)
    latitude = models.DecimalField(max_digits=9, decimal_places=6)
    longitude = models.DecimalField(max_digits=9, decimal_places=6)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('id',)

    def __str__(self):
        return f'{self.name} ({self.user})'


class SafeArrival(models.Model):
    """The family was told once that this person arrived with this ride."""

    trip = models.ForeignKey(Trip, on_delete=models.CASCADE, related_name='safe_arrivals')
    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='safe_arrivals')
    place = models.CharField(max_length=60)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=('trip', 'user'), name='one_safe_arrival_per_ride'),
        ]
