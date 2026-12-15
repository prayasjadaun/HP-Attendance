from datetime import timedelta

from django.db import models
from django.utils import timezone

from apps.organization.models import Company


class Plan(models.Model):
    """What a company can buy. Prices and limits are set from Django admin."""

    code = models.SlugField(max_length=30, unique=True)
    name = models.CharField(max_length=60)
    description = models.CharField(max_length=255, blank=True)
    price_monthly = models.DecimalField(max_digits=10, decimal_places=2, default=0)
    price_yearly = models.DecimalField(max_digits=10, decimal_places=2, null=True, blank=True)
    # Empty = unlimited.
    max_employees = models.PositiveIntegerField(null=True, blank=True)
    # Feature flags, e.g. ["biometric", "multi_branch", "excel_export"].
    features = models.JSONField(default=list, blank=True)
    is_active = models.BooleanField(default=True)
    sort_order = models.PositiveSmallIntegerField(default=0)

    class Meta:
        ordering = ['sort_order', 'price_monthly']

    def __str__(self):
        return self.name


class Subscription(models.Model):
    STATUS_TRIAL = 'trial'
    STATUS_ACTIVE = 'active'
    STATUS_PAST_DUE = 'past_due'
    STATUS_EXPIRED = 'expired'
    STATUS_CANCELLED = 'cancelled'
    STATUS_CHOICES = [
        (STATUS_TRIAL, 'Trial'),
        (STATUS_ACTIVE, 'Active'),
        (STATUS_PAST_DUE, 'Payment due'),
        (STATUS_EXPIRED, 'Expired'),
        (STATUS_CANCELLED, 'Cancelled'),
    ]
    CYCLE_MONTHLY = 'monthly'
    CYCLE_YEARLY = 'yearly'
    CYCLE_CHOICES = [(CYCLE_MONTHLY, 'Monthly'), (CYCLE_YEARLY, 'Yearly')]

    GRACE_DAYS = 7  # after the period ends, before the account turns read-only

    company = models.OneToOneField(Company, on_delete=models.CASCADE, related_name='subscription')
    # Empty plan = no limits (trial, or companies from before subscriptions).
    plan = models.ForeignKey(Plan, null=True, blank=True, on_delete=models.PROTECT, related_name='subscriptions')
    status = models.CharField(max_length=10, choices=STATUS_CHOICES, default=STATUS_TRIAL)
    billing_cycle = models.CharField(max_length=10, choices=CYCLE_CHOICES, default=CYCLE_MONTHLY)
    trial_ends_at = models.DateTimeField(null=True, blank=True)
    current_period_start = models.DateTimeField(null=True, blank=True)
    # Empty = never ends.
    current_period_end = models.DateTimeField(null=True, blank=True)
    cancelled_at = models.DateTimeField(null=True, blank=True)
    # Payment gateway ids (e.g. Razorpay subscription id) go here later.
    gateway = models.CharField(max_length=20, blank=True)
    gateway_subscription_id = models.CharField(max_length=100, blank=True)
    notes = models.TextField(blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    def __str__(self):
        return f'{self.company} - {self.get_status_display()}'

    @property
    def ends_at(self):
        if self.status == self.STATUS_TRIAL:
            return self.trial_ends_at
        return self.current_period_end

    def days_left(self, now=None):
        end = self.ends_at
        if end is None:
            return None
        now = now or timezone.now()
        return max(0, (end - now).days)

    def is_usable(self, now=None):
        """Full access: trial / active, and not past the end + grace days."""
        if self.status not in (self.STATUS_TRIAL, self.STATUS_ACTIVE, self.STATUS_PAST_DUE):
            return False
        end = self.ends_at
        if end is None:
            return True
        now = now or timezone.now()
        return now <= end + timedelta(days=self.GRACE_DAYS)

    @property
    def max_employees(self):
        return self.plan.max_employees if self.plan else None

    def has_feature(self, name):
        return self.plan is None or name in (self.plan.features or [])
