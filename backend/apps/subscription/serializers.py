from rest_framework import serializers

from .models import Plan, Subscription


class PlanSerializer(serializers.ModelSerializer):
    class Meta:
        model = Plan
        fields = [
            'id', 'code', 'name', 'description', 'price_monthly', 'price_yearly',
            'max_employees', 'features',
        ]


class SubscriptionSerializer(serializers.ModelSerializer):
    plan = PlanSerializer(read_only=True)
    status_label = serializers.CharField(source='get_status_display', read_only=True)
    ends_at = serializers.DateTimeField(read_only=True)
    days_left = serializers.SerializerMethodField()
    is_usable = serializers.SerializerMethodField()
    max_employees = serializers.IntegerField(read_only=True)
    active_employees = serializers.SerializerMethodField()

    class Meta:
        model = Subscription
        fields = [
            'plan', 'status', 'status_label', 'billing_cycle', 'trial_ends_at',
            'current_period_start', 'current_period_end', 'ends_at', 'days_left',
            'is_usable', 'max_employees', 'active_employees',
        ]

    def get_days_left(self, obj):
        return obj.days_left()

    def get_is_usable(self, obj):
        return obj.is_usable()

    def get_active_employees(self, obj):
        return obj.company.employees.filter(is_active=True).count()
