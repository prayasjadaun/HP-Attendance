"""Companies that existed before subscriptions keep full access: an active
subscription with no plan (no limits) and no end date."""

from django.db import migrations


def activate(apps, schema_editor):
    Company = apps.get_model('organization', 'Company')
    Subscription = apps.get_model('subscription', 'Subscription')
    for company in Company.objects.all():
        Subscription.objects.get_or_create(
            company=company,
            defaults={'status': 'active', 'notes': 'Existing customer before subscriptions.'},
        )


class Migration(migrations.Migration):
    dependencies = [
        ('subscription', '0001_initial'),
        ('attendance', '0005_assign_default_company'),
    ]
    operations = [migrations.RunPython(activate, migrations.RunPython.noop)]
