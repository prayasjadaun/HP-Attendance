"""Create an admin user and some demo employees / holidays.

    python manage.py seed_demo            # admin / admin123
"""

from datetime import date

from django.contrib.auth import get_user_model
from django.core.management.base import BaseCommand

from attendance.models import Employee, Holiday, OfficeSettings

EMPLOYEES = [
    ('HP001', 'Aarav Sharma', 'Backend Developer', 'Engineering'),
    ('HP002', 'Priya Verma', 'UI/UX Designer', 'Design'),
    ('HP003', 'Rohan Gupta', 'Flutter Developer', 'Engineering'),
    ('HP004', 'Sneha Iyer', 'HR Executive', 'HR'),
    ('HP005', 'Vikram Singh', 'Sales Manager', 'Sales'),
    ('HP006', 'Ananya Reddy', 'QA Engineer', 'Engineering'),
]


class Command(BaseCommand):
    help = 'Seed an admin user plus demo employees and holidays.'

    def handle(self, *args, **options):
        User = get_user_model()
        if not User.objects.filter(username='admin').exists():
            User.objects.create_superuser('admin', '', 'admin123')
            self.stdout.write('Created admin user: admin / admin123')
        OfficeSettings.load()
        for code, name, designation, dept in EMPLOYEES:
            Employee.objects.get_or_create(
                emp_code=code,
                defaults={'name': name, 'designation': designation, 'department': dept},
            )
        for d, name in [
            (date(2026, 12, 25), 'Christmas'),
            (date(2027, 1, 1), 'New Year'),
            (date(2027, 1, 26), 'Republic Day'),
        ]:
            Holiday.objects.get_or_create(date=d, defaults={'name': name})
        self.stdout.write(self.style.SUCCESS('Demo data ready.'))
