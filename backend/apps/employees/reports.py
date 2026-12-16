"""Attendance reports for any date range (a month, a week, a custom span).

Every day in the range gets one status per employee:
  on_time / late / half_day / absent / leave / wfh  -> from an Attendance row
  holiday / weekly_off                        -> from Holiday / OfficeSettings
  absent                                      -> past working day with no row
  not_marked                                  -> today, no row yet
  upcoming                                    -> future day
  not_joined                                  -> before the employee's start
"""

import calendar
from datetime import date, timedelta

from django.utils import timezone

from .models import Attendance, Employee, Holiday, OfficeSettings

MAX_RANGE_DAYS = 366

DAY_CODES = {
    'on_time': 'P',
    'late': 'L',
    'half_day': 'HD',
    'absent': 'A',
    'leave': 'LV',
    'wfh': 'WFH',
    'holiday': 'H',
    'weekly_off': 'WO',
    'not_marked': '-',
    'upcoming': '',
    'not_joined': '',
}


def month_bounds(year, month):
    last = calendar.monthrange(year, month)[1]
    return date(year, month, 1), date(year, month, last)


def range_label(start, end):
    if start.day == 1 and end == month_bounds(start.year, start.month)[1]:
        return start.strftime('%B %Y')
    if start == end:
        return start.strftime('%d %b %Y')
    if start.year == end.year:
        return f"{start.strftime('%d %b')} - {end.strftime('%d %b %Y')}"
    return f"{start.strftime('%d %b %Y')} - {end.strftime('%d %b %Y')}"


def _fmt_time(dt):
    return timezone.localtime(dt).strftime('%H:%M') if dt else None


def _day_entry(day, record, holidays, office, employee, today):
    entry = {
        'date': day.isoformat(),
        'weekday': day.strftime('%a'),
        'status': None,
        'holiday_name': holidays.get(day),
        'punch_in': None,
        'punch_out': None,
        'late_minutes': 0,
        'worked_minutes': 0,
        'break_minutes': 0,
        'overtime_minutes': 0,
        'note': '',
        'leave_code': None,
        'leave_days': 0,
    }
    if record is not None:
        entry.update(
            status=record.status,
            punch_in=_fmt_time(record.punch_in),
            punch_out=_fmt_time(record.punch_out),
            late_minutes=record.late_minutes,
            worked_minutes=record.worked_minutes,
            break_minutes=record.break_minutes,
            overtime_minutes=record.overtime_minutes,
            note=record.note,
        )
        if record.leave is not None:
            entry['leave_code'] = record.leave.leave_type.code
            if not record.leave.leave_type.is_wfh:
                entry['leave_days'] = 0.5 if record.leave.is_half_day else 1
        elif record.status == Attendance.STATUS_LEAVE:
            entry['leave_days'] = 1
    elif employee.tracking_start and day < employee.tracking_start:
        entry['status'] = 'not_joined'
    elif day in holidays:
        entry['status'] = 'holiday'
    elif day.weekday() in office.weekly_off_days:
        entry['status'] = 'weekly_off'
    elif day > today:
        entry['status'] = 'upcoming'
    elif day == today:
        entry['status'] = 'not_marked'
    else:
        entry['status'] = 'absent'
    return entry


def _summarise(days, office):
    counts = {
        'on_time': 0,
        'late': 0,
        'half_day': 0,
        'absent': 0,
        'leave': 0,
        'wfh': 0,
        'holiday': 0,
        'weekly_off': 0,
    }
    worked = late_mins = overtime = 0
    leave_days = 0.0
    leave_by_type = {}
    in_minutes = []
    for d in days:
        status = d['status']
        if status in counts:
            counts[status] += 1
        worked += d['worked_minutes']
        late_mins += d['late_minutes']
        overtime += d['overtime_minutes']
        leave_days += d['leave_days']
        if d['leave_code'] and d['leave_days']:
            leave_by_type[d['leave_code']] = (
                leave_by_type.get(d['leave_code'], 0) + d['leave_days']
            )
        if d['punch_in']:
            h, m = map(int, d['punch_in'].split(':'))
            in_minutes.append(h * 60 + m)

    punched = counts['on_time'] + counts['late'] + counts['half_day']
    present = punched + counts['wfh']
    working_days = present + counts['absent'] + counts['leave']
    effective_present = present - counts['half_day'] * 0.5
    avg_in = None
    if in_minutes:
        avg = round(sum(in_minutes) / len(in_minutes))
        avg_in = f'{avg // 60:02d}:{avg % 60:02d}'
    return {
        **counts,
        'present': present,
        'working_days': working_days,
        'attendance_percent': round(effective_present * 100 / working_days, 1)
        if working_days
        else 0,
        'total_worked_minutes': worked,
        'avg_worked_minutes': round(worked / punched) if punched else 0,
        'expected_minutes': working_days * office.shift_minutes,
        'total_late_minutes': late_mins,
        'total_overtime_minutes': overtime,
        'avg_punch_in': avg_in,
        'leave_days': leave_days,
        'leave_by_type': leave_by_type,
    }


def build_report(start, end, company, employees=None):
    today = timezone.localdate()
    office = OfficeSettings.load(company)
    holidays = {
        h.date: h.name
        for h in Holiday.objects.filter(company=company, date__range=(start, end))
    }
    if employees is None:
        employees = Employee.objects.filter(company=company, is_active=True)
    employees = list(employees)

    records = {}
    for rec in Attendance.objects.filter(
        employee__in=employees, date__range=(start, end)
    ).select_related('leave__leave_type'):
        records[(rec.employee_id, rec.date)] = rec

    all_days = [start + timedelta(days=i) for i in range((end - start).days + 1)]
    rows = []
    for emp in employees:
        if emp.tracking_start and emp.tracking_start > end:
            continue
        days = [
            _day_entry(d, records.get((emp.id, d)), holidays, office, emp, today)
            for d in all_days
        ]
        rows.append(
            {
                'employee': {
                    'id': emp.id,
                    'emp_code': emp.emp_code,
                    'name': emp.name,
                    'designation': emp.designation,
                    'department': emp.department,
                },
                'summary': _summarise(days, office),
                'days': days,
            }
        )

    totals_keys = [
        'present',
        'on_time',
        'late',
        'half_day',
        'absent',
        'leave',
        'wfh',
        'leave_days',
        'total_worked_minutes',
        'total_late_minutes',
        'total_overtime_minutes',
    ]
    totals = {k: sum(r['summary'][k] for r in rows) for k in totals_keys}
    return {
        'from': start.isoformat(),
        'to': end.isoformat(),
        'label': range_label(start, end),
        # kept for older clients
        'month_label': range_label(start, end),
        'holidays': [
            {'date': d.isoformat(), 'name': n} for d, n in sorted(holidays.items())
        ],
        'office': {
            'office_start': office.office_start.strftime('%H:%M'),
            'grace_until': office.grace_until.strftime('%H:%M'),
            'office_end': office.office_end.strftime('%H:%M'),
        },
        'totals': {**totals, 'employees': len(rows)},
        'employees': rows,
    }


def build_month_report(year, month, company, employees=None):
    return build_report(*month_bounds(year, month), company, employees=employees)
