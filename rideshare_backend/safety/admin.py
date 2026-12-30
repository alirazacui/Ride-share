from django.contrib import admin

from .models import Dispute, EmergencyContact, SafetyAlert, SOSIncident


@admin.register(EmergencyContact)
class EmergencyContactAdmin(admin.ModelAdmin):
    list_display = ('user', 'name', 'relation', 'phone', 'email')
    search_fields = ('user__email', 'name', 'phone')
    raw_id_fields = ('user',)


@admin.register(SOSIncident)
class SOSIncidentAdmin(admin.ModelAdmin):
    """Read-only: SOS records are evidence. Handle them in the admin panel."""

    list_display = ('id', 'user', 'role', 'status', 'trip', 'contact_emailed', 'created_at')
    list_filter = ('status', 'role')
    search_fields = ('user__email', 'user__phone')

    def has_add_permission(self, request):
        return False

    def has_change_permission(self, request, obj=None):
        return False

    def has_delete_permission(self, request, obj=None):
        return False


class ReadOnlyAdmin(admin.ModelAdmin):
    """Evidence: decided in the admin panel, never edited here."""

    def has_add_permission(self, request):
        return False

    def has_change_permission(self, request, obj=None):
        return False

    def has_delete_permission(self, request, obj=None):
        return False


@admin.register(Dispute)
class DisputeAdmin(ReadOnlyAdmin):
    list_display = ('id', 'category', 'status', 'decision', 'reporter', 'respondent', 'created_at')
    list_filter = ('status', 'category', 'decision')


@admin.register(SafetyAlert)
class SafetyAlertAdmin(ReadOnlyAdmin):
    list_display = ('id', 'kind', 'user', 'trip', 'for_admin', 'closed_at', 'created_at')
    list_filter = ('kind', 'for_admin')
