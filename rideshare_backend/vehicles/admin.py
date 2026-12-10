from django.contrib import admin, messages
from django.utils.html import format_html

from accounts.admin import _ask_reason
from . import services
from .models import Vehicle


@admin.register(Vehicle)
class VehicleAdmin(admin.ModelAdmin):
    list_display = ('plate_number', 'company', 'model_name', 'vehicle_type', 'seats',
                    'owner', 'status', 'is_active', 'created_at')
    list_filter = ('status', 'vehicle_type', 'fuel_type', 'is_active')
    search_fields = ('plate_number', 'company', 'model_name', 'owner__email')
    raw_id_fields = ('owner',)
    readonly_fields = ('front_preview', 'back_preview', 'interior_preview', 'registration_preview',
                       'created_at', 'updated_at')
    actions = ('verify_vehicles', 'reject_vehicles')

    def _preview(self, image):
        if not image:
            return '—'
        return format_html('<a href="{0}" target="_blank"><img src="{0}" style="max-height:160px">'
                           '</a>', image.url)

    def front_preview(self, obj):
        return self._preview(obj.front_image)

    def back_preview(self, obj):
        return self._preview(obj.back_image)

    def interior_preview(self, obj):
        return self._preview(obj.interior_image)

    def registration_preview(self, obj):
        return self._preview(obj.registration_image)

    @admin.action(description='✔ Verify vehicle')
    def verify_vehicles(self, request, queryset):
        count = 0
        for vehicle in queryset.filter(status=Vehicle.Status.PENDING):
            services.verify_vehicle(vehicle, request.user)
            count += 1
        self.message_user(request, f'Verified {count} vehicle(s).', messages.SUCCESS)

    @admin.action(description='✘ Reject vehicle (with reason)')
    def reject_vehicles(self, request, queryset):
        return _ask_reason(self, request, queryset.filter(status=Vehicle.Status.PENDING),
                           'reject_vehicles', 'Reject vehicle', services.reject_vehicle)
