from django.contrib import admin

from .models import ApiLog


@admin.register(ApiLog)
class ApiLogAdmin(admin.ModelAdmin):
    list_display = ['created_at', 'direction', 'method', 'path', 'status_code', 'duration_ms', 'user', 'company']
    list_filter = ['direction', 'method', 'status_code', 'company']
    search_fields = ['path', 'user__username']
    date_hierarchy = 'created_at'
    readonly_fields = [f.name for f in ApiLog._meta.fields]

    def has_add_permission(self, request):
        return False

    def has_change_permission(self, request, obj=None):
        return False
