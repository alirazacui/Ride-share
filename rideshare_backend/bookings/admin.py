from django.contrib import admin

from .models import Booking, Payment, Review


@admin.register(Booking)
class BookingAdmin(admin.ModelAdmin):
    list_display = ('id', 'trip', 'passenger', 'number_of_seats', 'total_fare',
                    'status', 'payment_status', 'created_at')
    list_filter = ('status', 'payment_status')
    search_fields = ('passenger__email', 'trip__driver__email', 'trip__route__name')
    raw_id_fields = ('trip', 'passenger', 'from_stop', 'to_stop')


@admin.register(Review)
class ReviewAdmin(admin.ModelAdmin):
    """Read only: removing a rating must also correct the average (panel > Ratings)."""

    list_display = ('id', 'score', 'reviewee', 'reviewee_role', 'reviewer', 'created_at')
    list_filter = ('score', 'reviewee_role')
    search_fields = ('reviewee__email', 'reviewer__email', 'comment')

    def has_add_permission(self, request):
        return False

    def has_change_permission(self, request, obj=None):
        return False

    def has_delete_permission(self, request, obj=None):
        return False


@admin.register(Payment)
class PaymentAdmin(admin.ModelAdmin):
    """Read only: decisions are made in the panel, which also tells both people."""

    list_display = ('id', 'booking', 'amount', 'method', 'settled_at', 'created_at')
    list_filter = ('method', 'booking__payment_status')

    def has_add_permission(self, request):
        return False

    def has_change_permission(self, request, obj=None):
        return False

    def has_delete_permission(self, request, obj=None):
        return False
