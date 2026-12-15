from datetime import timedelta

from django.utils import timezone

from .models import Subscription

TRIAL_DAYS = 14


class LimitReached(Exception):
    pass


def start_trial(company, days=TRIAL_DAYS):
    sub, _ = Subscription.objects.get_or_create(
        company=company,
        defaults={
            'status': Subscription.STATUS_TRIAL,
            'trial_ends_at': timezone.now() + timedelta(days=days),
        },
    )
    return sub


def subscription_of(company):
    """The company's subscription (companies without one get unlimited access,
    like the ones that existed before subscriptions)."""
    return Subscription.objects.select_related('plan').filter(company=company).first()


def check_employee_limit(company):
    """Raise LimitReached if the plan does not allow one more active employee."""
    sub = subscription_of(company)
    limit = sub.max_employees if sub else None
    if limit is None:
        return
    count = company.employees.filter(is_active=True).count()
    if count >= limit:
        raise LimitReached(
            f'Your {sub.plan.name} plan allows {limit} active employees. '
            'Upgrade the plan to add more.'
        )
