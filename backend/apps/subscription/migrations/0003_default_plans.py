"""The three plans on offer. Prices / limits can be changed later in Django
admin; this only creates them if missing. Yearly = 10 x monthly (2 months free).
"""

from django.db import migrations

PLANS = [
    {
        'code': 'starter',
        'name': 'Starter',
        'description': 'For small offices and shops marking attendance from the app.',
        'price_monthly': 999,
        'price_yearly': 9990,
        'max_employees': 25,
        'features': ['leave_management', 'pdf_reports', 'excel_export'],
        'sort_order': 1,
    },
    {
        'code': 'growth',
        'name': 'Growth',
        'description': 'For growing teams with fingerprint / face attendance machines.',
        'price_monthly': 2499,
        'price_yearly': 24990,
        'max_employees': 100,
        'features': ['leave_management', 'pdf_reports', 'excel_export', 'biometric'],
        'sort_order': 2,
    },
    {
        'code': 'business',
        'name': 'Business',
        'description': 'For larger companies with many devices and branches.',
        'price_monthly': 5999,
        'price_yearly': 59990,
        'max_employees': 500,
        'features': [
            'leave_management', 'pdf_reports', 'excel_export', 'biometric',
            'multi_branch', 'priority_support',
        ],
        'sort_order': 3,
    },
]


def create(apps, schema_editor):
    Plan = apps.get_model('subscription', 'Plan')
    for p in PLANS:
        Plan.objects.get_or_create(code=p['code'], defaults=p)


def remove(apps, schema_editor):
    Plan = apps.get_model('subscription', 'Plan')
    Plan.objects.filter(code__in=[p['code'] for p in PLANS], subscriptions__isnull=True).delete()


class Migration(migrations.Migration):
    dependencies = [('subscription', '0002_existing_companies_active')]
    operations = [migrations.RunPython(create, remove)]
