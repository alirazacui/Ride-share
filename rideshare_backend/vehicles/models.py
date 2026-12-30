import uuid

from django.conf import settings
from django.db import models

from common.validators import validate_image_file


def vehicle_upload_path(instance, filename):
    ext = filename.rsplit('.', 1)[-1].lower()
    return f'vehicles/{instance.owner_id}/{uuid.uuid4().hex}.{ext}'


class Vehicle(models.Model):
    class Type(models.TextChoices):
        TWO_WHEELER = 'TW', 'Bike'
        FOUR_WHEELER = 'FW', 'Car'
        VAN = 'VAN', 'Van'
        BUS = 'BUS', 'Bus / coaster'

    class FuelType(models.TextChoices):
        PETROL = 'PETROL', 'Petrol'
        DIESEL = 'DIESEL', 'Diesel'
        CNG = 'CNG', 'CNG'
        HYBRID = 'HYBRID', 'Hybrid'
        ELECTRIC = 'ELECTRIC', 'Electric'

    class Status(models.TextChoices):
        PENDING = 'PENDING', 'Pending admin verification'
        VERIFIED = 'VERIFIED', 'Verified'
        REJECTED = 'REJECTED', 'Rejected'

    TWO_WHEELER_SEATS = 2
    # Allowed total seats (including the driver) per type.
    SEAT_LIMITS = {
        'TW': (2, 2),    # bike: driver + 1 passenger
        'FW': (2, 7),    # car: up to a 7-seater (6 passengers)
        'VAN': (6, 15),
        'BUS': (15, 60),
    }

    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='vehicles')
    company = models.CharField(max_length=50, help_text='e.g. Toyota, Honda, Suzuki')
    model_name = models.CharField(max_length=50, help_text='e.g. Corolla, City, CD 70')
    variant = models.CharField(max_length=50, blank=True, help_text='e.g. GLi, Aspire')
    model_year = models.PositiveSmallIntegerField(null=True, blank=True)
    plate_number = models.CharField(max_length=20)  # unique among active vehicles (see Meta)
    vehicle_type = models.CharField(max_length=3, choices=Type.choices)
    color = models.CharField(max_length=30)
    # Total seats INCLUDING the driver's seat (one seat is always reserved for the driver).
    seats = models.PositiveSmallIntegerField()
    fuel_type = models.CharField(max_length=10, choices=FuelType.choices)
    has_ac = models.BooleanField(default=False)

    # Optional registration details
    engine_number = models.CharField(max_length=50, blank=True)
    chassis_number = models.CharField(max_length=50, blank=True)
    registration_number = models.CharField(max_length=50, blank=True)
    insurance_expiry = models.DateField(null=True, blank=True)

    # Images
    front_image = models.ImageField(upload_to=vehicle_upload_path, validators=[validate_image_file])
    back_image = models.ImageField(
        upload_to=vehicle_upload_path, blank=True, validators=[validate_image_file])
    interior_image = models.ImageField(
        upload_to=vehicle_upload_path, blank=True, validators=[validate_image_file])
    # Vehicle papers — required so the admin can check ownership.
    registration_image = models.ImageField(
        upload_to=vehicle_upload_path, validators=[validate_image_file],
        help_text='Photo of the registration book/card')

    status = models.CharField(max_length=10, choices=Status.choices, default=Status.PENDING)
    rejection_reason = models.TextField(blank=True)
    # Soft delete: vehicles used in rides are deactivated instead of deleted.
    is_active = models.BooleanField(default=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ('-created_at',)
        constraints = [
            # A deleted vehicle kept for history must not block adding it again.
            models.UniqueConstraint(
                fields=['plate_number'], condition=models.Q(is_active=True),
                name='unique_active_plate',
                violation_error_message='A vehicle with this plate number already exists.'),
        ]

    def __str__(self):
        return f'{self.company} {self.model_name} ({self.plate_number})'

    @property
    def passenger_seats(self):
        """Seats that can be offered to passengers (driver's seat excluded)."""
        return max(self.seats - 1, 0)
