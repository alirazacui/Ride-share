from django.conf import settings
from django.contrib import admin, messages
from django.contrib.auth.admin import UserAdmin as BaseUserAdmin
from django.db.models import Q
from django.template.response import TemplateResponse
from django.utils import timezone
from django.utils.html import format_html

from . import services
from .models import BlockedCNIC, EmailOTP, User, VerificationLog


def _ask_reason(modeladmin, request, queryset, action_name, title, handler):
    """Show a 'reason' form first; run the handler once the admin confirms."""
    if request.POST.get('apply'):
        reason = request.POST.get('reason', '').strip()
        if not reason:
            modeladmin.message_user(request, 'A reason is required.', messages.ERROR)
            return None
        for user in queryset:
            handler(user, request.user, reason)
        modeladmin.message_user(request, f'{title}: {queryset.count()} item(s).', messages.SUCCESS)
        return None
    return TemplateResponse(request, 'admin/action_reason.html', {
        **modeladmin.admin_site.each_context(request),
        'title': title, 'objects': queryset, 'action': action_name,
    })


class OverdueVerificationFilter(admin.SimpleListFilter):
    title = 'verification SLA'
    parameter_name = 'overdue'

    def lookups(self, request, model_admin):
        return (('yes', 'Pending > 24 hours'),)

    def queryset(self, request, queryset):
        if self.value() == 'yes':
            cutoff = timezone.now() - timezone.timedelta(
                hours=settings.RIDESHARE['VERIFICATION_SLA_HOURS'])
            return queryset.filter(
                Q(status=User.Status.PENDING, submitted_at__lt=cutoff)
                | Q(driver_status=User.DriverStatus.PENDING, driver_submitted_at__lt=cutoff))
        return queryset


def image_preview(field):
    def _preview(obj):
        image = getattr(obj, field)
        if not image:
            return '—'
        return format_html('<a href="{0}" target="_blank"><img src="{0}" style="max-height:160px;'
                           'border:1px solid #ccc;border-radius:4px"></a>', image.url)
    _preview.short_description = field.replace('_', ' ')
    return _preview


class VerificationLogInline(admin.TabularInline):
    model = VerificationLog
    fk_name = 'user'
    extra = 0
    can_delete = False
    readonly_fields = ('action', 'reason', 'admin', 'created_at')

    def has_add_permission(self, request, obj=None):
        return False


@admin.register(User)
class UserAdmin(BaseUserAdmin):
    ordering = ('-date_joined',)
    list_display = ('email', 'first_name', 'cnic', 'status_badge', 'driver_status',
                    'is_email_verified', 'overdue', 'date_joined')
    list_filter = ('status', 'driver_status', OverdueVerificationFilter,
                   'is_email_verified', 'gender', 'is_staff')
    search_fields = ('email', 'first_name', 'last_name', 'cnic', 'phone')
    inlines = (VerificationLogInline,)
    actions = ('verify_profiles', 'reject_profiles', 'verify_drivers', 'reject_drivers',
               'ban_users', 'unban_users')

    _docs = ('profile_photo_preview', 'live_photo_preview', 'cnic_front_preview',
             'cnic_back_preview')
    _license_docs = ('license_front_preview', 'license_back_preview')
    readonly_fields = ('last_login', 'date_joined', 'submitted_at', 'verified_at',
                       'driver_submitted_at', 'driver_verified_at', 'status', 'driver_status',
                       *_docs, *_license_docs, 'account_qr_preview')

    fieldsets = (
        ('Account', {'fields': ('email', 'password', 'is_email_verified', 'is_active')}),
        ('Personal', {'fields': ('first_name', 'last_name', 'cnic', 'phone', 'gender', 'address')}),
        ('Verification', {'fields': ('status', 'rejection_reason', 'submitted_at', 'verified_at',
                                     *_docs)}),
        ('Driver', {'fields': ('driving_license_no', 'driver_status', 'driver_rejection_reason',
                               'driver_submitted_at', 'driver_verified_at', *_license_docs)}),
        ('Payment', {'fields': ('bank_name', 'account_title', 'account_number', 'account_qr_preview')}),
        ('Ratings', {'fields': ('passenger_rating', 'passenger_rating_count',
                                'driver_rating', 'driver_rating_count')}),
        ('Permissions', {'classes': ('collapse',),
                         'fields': ('is_staff', 'is_superuser', 'groups', 'user_permissions')}),
        ('Dates', {'fields': ('last_login', 'date_joined')}),
    )
    add_fieldsets = (
        (None, {'classes': ('wide',),
                'fields': ('email', 'first_name', 'cnic', 'password1', 'password2')}),
    )

    profile_photo_preview = image_preview('profile_photo')
    live_photo_preview = image_preview('live_photo')
    cnic_front_preview = image_preview('cnic_front')
    cnic_back_preview = image_preview('cnic_back')
    license_front_preview = image_preview('license_front')
    license_back_preview = image_preview('license_back')
    account_qr_preview = image_preview('account_qr')

    def save_model(self, request, obj, form, change):
        if not change:  # accounts created by admin skip the OTP step
            obj.is_email_verified = True
        super().save_model(request, obj, form, change)

    @admin.display(description='Status', ordering='status')
    def status_badge(self, obj):
        colors = {'VERIFIED': '#2e7d32', 'PENDING': '#FFA000', 'REJECTED': '#c62828',
                  'BANNED': '#000', 'INCOMPLETE': '#757575'}
        return format_html('<b style="color:{}">{}</b>', colors.get(obj.status, '#000'),
                           obj.get_status_display())

    @admin.display(boolean=True, description='>24h')
    def overdue(self, obj):
        return obj.is_verification_overdue

    # ---- actions ----
    @admin.action(description='✔ Verify profile')
    def verify_profiles(self, request, queryset):
        count = 0
        for user in queryset.filter(status=User.Status.PENDING):
            services.verify_profile(user, request.user)
            count += 1
        self.message_user(request, f'Verified {count} profile(s). Only PENDING profiles are verified.')

    @admin.action(description='✘ Reject profile (with reason)')
    def reject_profiles(self, request, queryset):
        return _ask_reason(self, request, queryset.filter(status=User.Status.PENDING),
                           'reject_profiles', 'Reject profile', services.reject_profile)

    @admin.action(description='✔ Verify driver details')
    def verify_drivers(self, request, queryset):
        count = 0
        for user in queryset.filter(driver_status=User.DriverStatus.PENDING):
            services.verify_driver(user, request.user)
            count += 1
        self.message_user(request, f'Verified {count} driver(s). Only PENDING drivers are verified.')

    @admin.action(description='✘ Reject driver details (with reason)')
    def reject_drivers(self, request, queryset):
        return _ask_reason(self, request,
                           queryset.filter(driver_status=User.DriverStatus.PENDING),
                           'reject_drivers', 'Reject driver details', services.reject_driver)

    @admin.action(description='⛔ Ban user + blacklist CNIC (with reason)')
    def ban_users(self, request, queryset):
        return _ask_reason(self, request, queryset.exclude(is_superuser=True),
                           'ban_users', 'Ban users', services.ban_user)

    @admin.action(description='Unban user')
    def unban_users(self, request, queryset):
        for user in queryset.filter(status=User.Status.BANNED):
            services.unban_user(user, request.user)
        self.message_user(request, 'Selected users have been unbanned.')


@admin.register(BlockedCNIC)
class BlockedCNICAdmin(admin.ModelAdmin):
    list_display = ('cnic', 'reason', 'blocked_by', 'created_at')
    search_fields = ('cnic',)
    readonly_fields = ('blocked_by', 'created_at')

    def save_model(self, request, obj, form, change):
        obj.blocked_by = obj.blocked_by or request.user
        super().save_model(request, obj, form, change)


@admin.register(VerificationLog)
class VerificationLogAdmin(admin.ModelAdmin):
    list_display = ('user', 'action', 'admin', 'reason', 'created_at')
    list_filter = ('action',)
    search_fields = ('user__email', 'reason')

    def has_add_permission(self, request):
        return False

    def has_change_permission(self, request, obj=None):
        return False


@admin.register(EmailOTP)
class EmailOTPAdmin(admin.ModelAdmin):
    list_display = ('user', 'purpose', 'is_used', 'attempts', 'expires_at', 'created_at')
    list_filter = ('purpose', 'is_used')
    search_fields = ('user__email',)
    readonly_fields = ('user', 'purpose', 'code_hash', 'expires_at', 'attempts', 'is_used')
