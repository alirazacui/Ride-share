from django.contrib import admin

from .models import Booking


@admin.register(Booking)
class BookingAdmin(admin.ModelAdmin):
    list_display = ('id', 'trip', 'passenger', 'number_of_seats', 'total_fare',
                    'status', 'payment_status', 'created_at')
    list_filter = ('status', 'payment_status')
    search_fields = ('passenger__email', 'trip__driver__email', 'trip__route__name')
    raw_id_fields = ('trip', 'passenger', 'from_stop', 'to_stop')
