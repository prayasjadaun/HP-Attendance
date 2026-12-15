"""Automatic check-out at office end.

The admin only records check-ins. Anyone still "in office" once the office
end time (OfficeSettings.office_end, 18:00 by default) has passed is checked
out at exactly that time, and the day's worked / overtime / half-day figures
are recalculated.
"""

import time
from datetime import datetime

from django.utils import timezone

from .models import Attendance, Company, OfficeSettings

_MIN_INTERVAL = 60  # seconds between runs triggered by requests
_last_run = 0.0


def run(now=None):
    """Close every open punch whose office end has passed, in every company.
    Returns the count."""
    tz = timezone.get_current_timezone()
    now = timezone.localtime(now or timezone.now(), tz)
    closed = 0
    for company in Company.objects.filter(is_active=True):
        closed += _run_company(company, now, tz)
    return closed


def _run_company(company, now, tz):
    office = OfficeSettings.load(company)
    today = now.date()

    open_days = Attendance.objects.filter(
        employee__company=company,
        punch_in__isnull=False,
        punch_out__isnull=True,
        date__lte=today,
    ).select_related('employee')
    if now.time() < office.office_end:
        open_days = open_days.filter(date__lt=today)

    closed = 0
    for record in open_days:
        end = timezone.make_aware(datetime.combine(record.date, office.office_end), tz)
        if record.punch_in >= end:
            continue  # punched in after office end: leave it for the admin
        record.punch_out = end
        # Still on a break at office end: the break ends there too.
        open_break = record.breaks.filter(end__isnull=True).first()
        if open_break:
            open_break.end = max(open_break.start, end)
            open_break.save(update_fields=['end'])
            record.break_minutes = sum(b.minutes for b in record.breaks.all())
        if 'Auto check-out' not in record.note:
            record.note = (f'{record.note}  |  ' if record.note else '') + 'Auto check-out'
            record.note = record.note[:255]
        record.recalculate(office)
        record.save()
        closed += 1
    return closed


def run_throttled():
    global _last_run
    if time.monotonic() - _last_run < _MIN_INTERVAL:
        return
    _last_run = time.monotonic()
    run()


class AutoCheckoutMiddleware:
    """Runs [run] (at most once a minute) before API requests."""

    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        if request.path.startswith('/api/') and not request.path.startswith('/api/auth/'):
            try:
                run_throttled()
            except Exception:  # never block the API because of this
                pass
        return self.get_response(request)
