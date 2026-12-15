from django.contrib import admin

from .models import Integration, RawPunch


@admin.register(Integration)
class IntegrationAdmin(admin.ModelAdmin):
    list_display = ['company', 'provider', 'name', 'is_active', 'last_status', 'last_success_at']
    list_filter = ['provider', 'is_active', 'last_status']
    readonly_fields = ['webhook_token', 'last_run_at', 'last_success_at', 'last_punch_at', 'last_error']


@admin.register(RawPunch)
class RawPunchAdmin(admin.ModelAdmin):
    list_display = ['punched_at', 'external_employee_id', 'employee', 'punch_type', 'integration']
    list_filter = ['company', 'integration', 'punch_type']
    search_fields = ['external_employee_id', 'employee__name']
    date_hierarchy = 'punched_at'
    raw_id_fields = ['employee']
