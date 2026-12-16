"""Leave rules.

A leave covers the *working* days in its range: weekly offs, holidays and
days before the employee's tracking start are skipped. Each covered day gets
an Attendance row (status 'leave') linked to the Leave, so the daily views and
reports pick it up. A half-day leave is one day worth 0.5; the employee can
still be punched in for the other half.

Work from home is given the same way, through a leave type with is_wfh set:
its days get status 'wfh' and count as present, not as leave.
"""

from datetime import timedelta
from decimal import Decimal

from django.db import transaction
from django.db.models import Sum
from django.utils import timezone

from .models import Attendance, Holiday, Leave, LeaveType, OfficeSettings

MAX_LEAVE_SPAN_DAYS = 62


class LeaveError(Exception):
    pass


def working_dates(employee, start, end):
    office = OfficeSettings.load(employee.company)
    holidays = set(
        Holiday.objects.filter(
            company_id=employee.company_id, date__range=(start, end)
        ).values_list('date', flat=True)
    )
    first = employee.tracking_start
    out = []
    d = start
    while d <= end:
        if (
            d.weekday() not in office.weekly_off_days
            and d not in holidays
            and (first is None or d >= first)
        ):
            out.append(d)
        d += timedelta(days=1)
    return out


def used_days(employee, leave_type, year, exclude_id=None):
    qs = Leave.objects.filter(
        employee=employee,
        leave_type=leave_type,
        status=Leave.STATUS_APPROVED,
        start_date__year=year,
    )
    if exclude_id:
        qs = qs.exclude(pk=exclude_id)
    return qs.aggregate(total=Sum('days'))['total'] or Decimal('0')


def balance(employee, year):
    rows = []
    for lt in LeaveType.objects.filter(company_id=employee.company_id, is_active=True):
        used = used_days(employee, lt, year)
        quota = lt.annual_quota
        rows.append(
            {
                'leave_type': lt.id,
                'code': lt.code,
                'name': lt.name,
                'is_paid': lt.is_paid,
                'is_wfh': lt.is_wfh,
                'quota': float(quota) if quota is not None else None,
                'used': float(used),
                'remaining': float(quota - used) if quota is not None else None,
            }
        )
    return rows


def preview(employee, leave_type, start, end, is_half_day):
    """Validate a leave request; returns details or raises LeaveError."""
    if end < start:
        raise LeaveError('End date must be on or after the start date.')
    if start.year != end.year:
        raise LeaveError('Split leaves that cross a new year into two requests.')
    if (end - start).days + 1 > MAX_LEAVE_SPAN_DAYS:
        raise LeaveError(f'A leave can span at most {MAX_LEAVE_SPAN_DAYS} days.')
    if is_half_day and leave_type.is_wfh:
        raise LeaveError('Work from home is given for full days only.')
    if is_half_day and start != end:
        raise LeaveError('A half-day leave must be a single date.')
    if leave_type.company_id != employee.company_id:
        raise LeaveError('Choose a leave type.')
    if not leave_type.is_active:
        raise LeaveError(f'{leave_type.name} is disabled.')

    dates = working_dates(employee, start, end)
    if not dates:
        raise LeaveError('No working days in this range (holidays / weekly off).')

    overlap = Leave.objects.filter(
        employee=employee,
        status=Leave.STATUS_APPROVED,
        start_date__lte=end,
        end_date__gte=start,
    ).first()
    if overlap:
        kind = 'work from home' if overlap.leave_type.is_wfh else 'leave'
        raise LeaveError(
            f'{employee.name} already has {overlap.leave_type.code} {kind} '
            f'from {overlap.start_date:%d %b} to {overlap.end_date:%d %b}.'
        )

    if not is_half_day:
        punched = (
            Attendance.objects.filter(
                employee=employee, date__in=dates, punch_in__isnull=False
            )
            .order_by('date')
            .first()
        )
        if punched:
            raise LeaveError(
                f'{employee.name} was punched in on {punched.date:%d %b}. '
                + (
                    'Clear that day first.'
                    if leave_type.is_wfh
                    else 'Use a half-day leave or clear that day first.'
                )
            )

    days = Decimal('0.5') if is_half_day else Decimal(len(dates))
    quota = leave_type.annual_quota
    remaining_before = None
    if quota is not None:
        used = used_days(employee, leave_type, start.year)
        remaining_before = quota - used
        if days > remaining_before:
            raise LeaveError(
                f'Not enough {leave_type.code} balance: {remaining_before:g} left, '
                f'{days:g} needed.'
            )
    return {
        'dates': dates,
        'days': days,
        'remaining_before': remaining_before,
        'remaining_after': (remaining_before - days) if quota is not None else None,
    }


@transaction.atomic
def create_leave(employee, leave_type, start, end, is_half_day, reason, user):
    info = preview(employee, leave_type, start, end, is_half_day)
    leave = Leave.objects.create(
        employee=employee,
        leave_type=leave_type,
        start_date=start,
        end_date=end,
        is_half_day=is_half_day,
        days=info['days'],
        reason=reason,
        created_by=user,
    )
    label = f'{leave_type.code}{" (half day)" if is_half_day else ""}'
    if reason:
        label = f'{label} - {reason}'
    for d in info['dates']:
        record = Attendance.objects.filter(employee=employee, date=d).first()
        if record is None:
            record = Attendance(employee=employee, date=d)
        record.leave = leave
        record.marked_by = user
        if record.punch_in is None:
            record.status = (
                Attendance.STATUS_WFH if leave_type.is_wfh else Attendance.STATUS_LEAVE
            )
            record.note = label[:255]
            record.recalculate()
        record.save()
    return leave


@transaction.atomic
def cancel_leave(leave):
    if leave.status == Leave.STATUS_CANCELLED:
        raise LeaveError('Leave is already cancelled.')
    for record in leave.attendance_days.all():
        if record.punch_in is None:
            record.delete()
        else:
            record.leave = None
            record.save(update_fields=['leave'])
    leave.status = Leave.STATUS_CANCELLED
    leave.cancelled_at = timezone.now()
    leave.save(update_fields=['status', 'cancelled_at'])


@transaction.atomic
def set_type_kind(leave_type, is_wfh):
    """Switch a type between leave and work from home. Days already given
    move with it, so the calendar and reports stay consistent."""
    if leave_type.is_wfh == is_wfh:
        return
    old, new = (
        (Attendance.STATUS_LEAVE, Attendance.STATUS_WFH)
        if is_wfh
        else (Attendance.STATUS_WFH, Attendance.STATUS_LEAVE)
    )
    Attendance.objects.filter(
        leave__leave_type=leave_type, punch_in__isnull=True, status=old
    ).update(status=new)
    leave_type.is_wfh = is_wfh
    leave_type.save(update_fields=['is_wfh'])


@transaction.atomic
def delete_leave_type(leave_type):
    """Remove a type for good, with every leave given under it. Days the
    leaves created are removed; days with real punches are kept."""
    Attendance.objects.filter(
        leave__leave_type=leave_type, punch_in__isnull=True
    ).delete()
    Leave.objects.filter(leave_type=leave_type).delete()  # punched days: leave -> NULL
    leave_type.delete()
