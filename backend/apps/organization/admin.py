from django.contrib import admin

from .models import Company, CompanyMember


class CompanyMemberInline(admin.TabularInline):
    model = CompanyMember
    extra = 0
    autocomplete_fields = ['user']


@admin.register(Company)
class CompanyAdmin(admin.ModelAdmin):
    list_display = ['name', 'phone', 'email', 'is_active', 'created_at']
    list_filter = ['is_active']
    search_fields = ['name']
    inlines = [CompanyMemberInline]

    def save_model(self, request, obj, form, change):
        super().save_model(request, obj, form, change)
        if not change:
            # New company from admin: settings, default leave types, trial.
            from apps.employees.models import setup_company_defaults
            from apps.subscription.services import start_trial

            setup_company_defaults(obj)
            start_trial(obj)


@admin.register(CompanyMember)
class CompanyMemberAdmin(admin.ModelAdmin):
    list_display = ['user', 'company', 'role']
    list_filter = ['company', 'role']
    autocomplete_fields = ['user']
