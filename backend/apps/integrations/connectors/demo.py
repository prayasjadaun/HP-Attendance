"""Fake device data, to try the whole flow before a real vendor API exists.

Only offered when DEBUG is on. Every active employee gets a punch in around
09:00, a lunch break around 13:00 and a punch out around 18:00 on working
days; punches only "happen" once their time has passed.
"""

import random
from datetime import datetime, time, timedelta

from django.utils import timezone

from . import register
from .base import BaseConnector, ConfigField, Punch


@register
class DemoConnector(BaseConnector):
    key = 'demo'
    label = 'Demo (test data)'
    description = 'Generates fake punches for testing. Not for real use.'
    debug_only = True
    supports_webhook = True
    config_fields = [
        ConfigField(
            'send_types', 'Send punch types (in/out/break)', required=False,
            help='Off = only times, like most devices.', kind='bool',
        ),
    ]

    def fetch_punches(self, since, until):
        from apps.employees.models import Employee, OfficeSettings

        company = self.integration.company
        office = OfficeSettings.load(company)
        tz = timezone.get_current_timezone()
        typed = bool(self.config.get('send_types'))
        employees = Employee.objects.filter(company=company, is_active=True)

        day = timezone.localtime(since, tz).date()
        last = timezone.localtime(until, tz).date()
        while day <= last:
            if day.weekday() not in office.weekly_off_days:
                for emp in employees:
                    for at, kind in self._day(emp, day, tz):
                        if since < at <= until:
                            yield Punch(
                                employee_id=emp.biometric_id or emp.emp_code,
                                at=at,
                                type=kind if typed else 'unknown',
                                external_id=f'demo-{emp.pk}-{at:%Y%m%d%H%M}',
                            )
            day += timedelta(days=1)

    def parse_webhook(self, request):
        """Body: {"punches": [{"employee_id": "HP001", "at": "2026-12-15T09:05:00+05:30",
        "type": "in"}]}"""
        out = []
        for row in request.data.get('punches', []):
            at = datetime.fromisoformat(str(row['at']))
            out.append(Punch(employee_id=str(row['employee_id']), at=at, type=row.get('type', 'unknown')))
        return out

    @staticmethod
    def _day(emp, day, tz):
        rnd = random.Random(f'{emp.pk}-{day.isoformat()}')
        if rnd.random() < 0.08:
            return []  # absent

        def at(h, m):
            return timezone.make_aware(datetime.combine(day, time(0, 0)) + timedelta(hours=h, minutes=m), tz)

        start = rnd.randint(-10, 35)
        lunch = rnd.randint(0, 20)
        lunch_len = rnd.randint(25, 50)
        end = rnd.randint(-20, 60)
        return [
            (at(9, start), 'in'),
            (at(13, lunch), 'break_out'),
            (at(13, lunch + lunch_len), 'break_in'),
            (at(18, end), 'out'),
        ]
