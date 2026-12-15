from django.contrib import admin

from .models import Plan, Subscription


@admin.register(Plan)
class PlanAdmin(admin.ModelAdmin):
    list_display = ['name', 'code', 'price_monthly', 'price_yearly', 'max_employees', 'is_active']
    prepopulated_fields = {'code': ['name']}


@admin.register(Subscription)
class SubscriptionAdmin(admin.ModelAdmin):
    list_display = ['company', 'plan', 'status', 'billing_cycle', 'trial_ends_at', 'current_period_end']
    list_filter = ['status', 'plan']
    search_fields = ['company__name']
