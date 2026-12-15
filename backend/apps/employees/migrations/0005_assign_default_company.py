"""Move everything that existed before companies into one default company.

Nothing is deleted: every employee, holiday, leave type and the office
settings row get company = the default company, and every staff user (the
people who could log in before) becomes a member of it. Rename the company
from the app (PUT /api/company/) or Django admin.
"""

from django.conf import settings
from django.db import migrations

DEFAULT_NAME = 'My Company'


def assign(apps, schema_editor):
    Company = apps.get_model('organization', 'Company')
    CompanyMember = apps.get_model('organization', 'CompanyMember')
    Employee = apps.get_model('attendance', 'Employee')
    Holiday = apps.get_model('attendance', 'Holiday')
    LeaveType = apps.get_model('attendance', 'LeaveType')
    OfficeSettings = apps.get_model('attendance', 'OfficeSettings')
    User = apps.get_model(settings.AUTH_USER_MODEL)

    staff = User.objects.filter(is_staff=True)
    has_data = (
        Employee.objects.exists()
        or Holiday.objects.exists()
        or OfficeSettings.objects.exists()
        or staff.exists()
    )
    if not has_data:
        # Fresh install: only the default leave types from 0003 exist, with
        # no company. Every new company gets its own copy, so drop these.
        LeaveType.objects.filter(company__isnull=True, leaves__isnull=True).delete()
        return

    company = Company.objects.create(name=DEFAULT_NAME)
    Employee.objects.filter(company__isnull=True).update(company=company)
    Holiday.objects.filter(company__isnull=True).update(company=company)
    LeaveType.objects.filter(company__isnull=True).update(company=company)

    # Old setup had a single row (pk=1). Keep it for the default company and
    # drop any stray extra rows (there should be none).
    office = OfficeSettings.objects.filter(company__isnull=True).order_by('pk').first()
    if office is None:
        OfficeSettings.objects.create(company=company)
    else:
        office.company = company
        office.save(update_fields=['company'])
        OfficeSettings.objects.filter(company__isnull=True).delete()

    for user in staff:
        CompanyMember.objects.get_or_create(
            user=user, defaults={'company': company, 'role': 'owner'}
        )


class Migration(migrations.Migration):
    dependencies = [
        ('attendance', '0004_companies_and_breaks'),
        ('organization', '0001_initial'),
        migrations.swappable_dependency(settings.AUTH_USER_MODEL),
    ]
    operations = [migrations.RunPython(assign, migrations.RunPython.noop)]
