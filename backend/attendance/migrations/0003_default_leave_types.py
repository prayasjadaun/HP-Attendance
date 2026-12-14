from django.db import migrations

DEFAULTS = [
    ('Casual Leave', 'CL', 12, True),
    ('Sick Leave', 'SL', 6, True),
    ('Earned Leave', 'EL', 15, True),
    ('Leave Without Pay', 'LWP', None, False),
]


def create_types(apps, schema_editor):
    LeaveType = apps.get_model('attendance', 'LeaveType')
    for name, code, quota, paid in DEFAULTS:
        LeaveType.objects.get_or_create(
            code=code, defaults={'name': name, 'annual_quota': quota, 'is_paid': paid}
        )


class Migration(migrations.Migration):
    dependencies = [('attendance', '0002_leaves')]
    operations = [migrations.RunPython(create_types, migrations.RunPython.noop)]
