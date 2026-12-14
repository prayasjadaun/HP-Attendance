"""Create an admin user and some demo employees / holidays.

    python manage.py seed_demo              # admin / admin123 + employees
    python manage.py seed_demo --history    # + punches & leaves for last 6 weeks
"""

import random
from datetime import date, datetime, time, timedelta

from django.contrib.auth import get_user_model
from django.core.management.base import BaseCommand

from django.utils import timezone

from attendance import leaves as leave_rules
from attendance.models import Attendance, Employee, Holiday, LeaveType, OfficeSettings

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

    def add_arguments(self, parser):
        parser.add_argument('--history', action='store_true', help='Add fake punches and leaves.')

    def handle(self, *args, **options):
        User = get_user_model()
        if not User.objects.filter(username='admin').exists():
            User.objects.create_superuser('admin', '', 'admin123')
            self.stdout.write('Created admin user: admin / admin123')
        OfficeSettings.load()
        for code, name, designation, dept in EMPLOYEES:
            Employee.objects.get_or_create(
                emp_code=code,
                defaults={
                    'name': name,
                    'designation': designation,
                    'department': dept,
                    'joining_date': date(2026, 10, 1),
                },
            )
        for d, name in [
            (date(2026, 12, 25), 'Christmas'),
            (date(2027, 1, 1), 'New Year'),
            (date(2027, 1, 26), 'Republic Day'),
        ]:
            Holiday.objects.get_or_create(date=d, defaults={'name': name})
        if options['history']:
            self._history(User.objects.get(username='admin'))
        self.stdout.write(self.style.SUCCESS('Demo data ready.'))

    def _history(self, admin):
        rnd = random.Random(7)
        office = OfficeSettings.load()
        today = timezone.localdate()
        holidays = set(Holiday.objects.values_list('date', flat=True))
        emps = list(Employee.objects.filter(is_active=True))
        cl, sl = LeaveType.objects.get(code='CL'), LeaveType.objects.get(code='SL')
        # a few leaves first so punches skip them
        plan = [(0, cl, 10, 10, False), (1, sl, 22, 21, False), (2, cl, 5, 5, True), (4, cl, 15, 13, False)]
        for idx, lt, ago_start, ago_end, half in plan:
            if idx < len(emps):
                try:
                    leave_rules.create_leave(
                        emps[idx], lt, today - timedelta(days=ago_start), today - timedelta(days=ago_end),
                        half, 'Demo leave', admin,
                    )
                except leave_rules.LeaveError:
                    pass
        tz = timezone.get_current_timezone()
        for back in range(42, 0, -1):
            d = today - timedelta(days=back)
            if d.weekday() in office.weekly_off_days or d in holidays:
                continue
            for emp in emps:
                rec = Attendance.objects.filter(employee=emp, date=d).first()
                if rec and rec.leave_id and not rec.leave.is_half_day:
                    continue
                if rnd.random() < 0.05:
                    continue  # absent
                in_min = 9 * 60 + int(rnd.triangular(-15, 45, 5))
                out_min = 18 * 60 + int(rnd.triangular(-60, 90, 10))
                if rec and rec.leave_id:
                    out_min = in_min + 4 * 60 + 30
                rec = rec or Attendance(employee=emp, date=d)
                rec.punch_in = timezone.make_aware(datetime.combine(d, time(in_min // 60, in_min % 60)), tz)
                rec.punch_out = timezone.make_aware(datetime.combine(d, time(out_min // 60, out_min % 60)), tz)
                rec.status = 'on_time'
                rec.marked_by = admin
                rec.recalculate(office)
                rec.save()
        self.stdout.write(f'Added history for {len(emps)} employees.')
