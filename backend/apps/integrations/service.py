"""Vendor punches -> RawPunch rows -> Attendance days.

sync()           pull new punches from a vendor (called every few minutes)
ingest()         store punches (from a pull or a webhook) and rebuild days
process_day()    rebuild one employee's day from its raw punches
remap_employee() an employee's biometric ID changed: re-link their punches

Rules for turning a day's punches into in / breaks / out:
  * punches within 2 minutes of the previous one are duplicates
  * with punch types from the vendor, those are followed
  * without types, punches alternate: in, out, in, out ...
    the first is punch in, a middle out/in pair is a break, and with an even
    count the last one is punch out (odd = still in office)
  * a day edited in the app (source = manual) is never overwritten, and a
    full-day leave is kept; the raw punches stay stored either way
"""

from dataclasses import dataclass
from datetime import datetime, time, timedelta

from django.db import transaction
from django.utils import timezone

from apps.employees.models import Attendance, AttendanceBreak, Employee, OfficeSettings

from .connectors import ConnectorError, Punch  # noqa: F401
from .models import Integration, RawPunch

OVERLAP = timedelta(minutes=30)  # re-read a little to catch late-arriving logs
FIRST_SYNC_LOOKBACK = timedelta(days=2)
DUPLICATE_WINDOW = timedelta(minutes=2)
AUTO_NOTE = 'Auto check-out'


@dataclass
class IngestResult:
    received: int = 0
    new: int = 0
    unmapped: int = 0
    days_updated: int = 0

    def as_dict(self):
        return dict(self.__dict__)


# --------------------------------------------------------------------------
# pull / push
# --------------------------------------------------------------------------
def sync(integration, now=None):
    """Pull punches from the vendor. Errors are stored on the integration
    (and raised as ConnectorError)."""
    now = now or timezone.now()
    since = (
        integration.last_punch_at - OVERLAP
        if integration.last_punch_at
        else now - FIRST_SYNC_LOOKBACK
    )
    integration.last_run_at = now
    try:
        punches = list(integration.connector().fetch_punches(since, now))
    except Exception as e:  # vendor code may raise anything
        integration.last_status = Integration.STATUS_ERROR
        integration.last_error = str(e)[:2000] or e.__class__.__name__
        integration.save(update_fields=['last_run_at', 'last_status', 'last_error', 'cursor'])
        if isinstance(e, ConnectorError):
            raise
        raise ConnectorError(integration.last_error) from e
    result = ingest(integration, punches)
    integration.last_status = Integration.STATUS_OK
    integration.last_error = ''
    integration.last_success_at = now
    integration.save(
        update_fields=[
            'last_run_at', 'last_success_at', 'last_status', 'last_error', 'cursor',
            'last_punch_at',
        ]
    )
    return result


def employee_lookup(company):
    """Vendor employee id -> Employee. Biometric ID first; employees without
    one are matched by emp_code."""
    by_id = {}
    employees = list(Employee.objects.filter(company=company))
    for emp in employees:
        if not emp.biometric_id:
            by_id.setdefault(emp.emp_code, emp)
    for emp in employees:
        if emp.biometric_id:
            by_id[emp.biometric_id] = emp
    return by_id


def ingest(integration, punches):
    """Store punches (duplicates skipped) and rebuild the affected days."""
    tz = timezone.get_current_timezone()
    lookup = employee_lookup(integration.company)
    result = IngestResult(received=len(punches))
    touched = set()
    latest = integration.last_punch_at

    for p in punches:
        ext = str(p.employee_id or '').strip()[:50]
        if not ext or p.at is None:
            continue
        at = p.at if timezone.is_aware(p.at) else timezone.make_aware(p.at, tz)
        at = at.replace(microsecond=0)
        kind = p.type if p.type in dict(RawPunch.TYPE_CHOICES) else RawPunch.TYPE_UNKNOWN
        emp = lookup.get(ext)
        row, created = RawPunch.objects.get_or_create(
            integration=integration,
            external_employee_id=ext,
            punched_at=at,
            defaults={
                'company_id': integration.company_id,
                'employee': emp,
                'punch_type': kind,
                'external_id': str(p.external_id or '')[:100],
                'raw': p.raw or {},
            },
        )
        if latest is None or at > latest:
            latest = at
        if not created:
            continue
        result.new += 1
        if emp is None:
            result.unmapped += 1
        else:
            touched.add((emp.pk, timezone.localtime(at, tz).date()))

    integration.last_punch_at = latest
    if integration.pk:
        integration.save(update_fields=['last_punch_at'])
    result.days_updated = _process_many(touched)
    return result


def _process_many(pairs):
    employees = Employee.objects.in_bulk({emp_id for emp_id, _ in pairs})
    done = 0
    for emp_id, day in sorted(pairs, key=lambda x: (x[1], x[0])):
        emp = employees.get(emp_id)
        if emp is not None and process_day(emp, day) is not None:
            done += 1
    return done


# --------------------------------------------------------------------------
# day building
# --------------------------------------------------------------------------
def _day_bounds(day, tz):
    start = timezone.make_aware(datetime.combine(day, time.min), tz)
    return start, start + timedelta(days=1)


def _events(employee, day, tz):
    start, end = _day_bounds(day, tz)
    rows = RawPunch.objects.filter(
        company_id=employee.company_id,
        employee=employee,
        punched_at__gte=start,
        punched_at__lt=end,
    ).order_by('punched_at', 'id')
    events = []
    for r in rows:
        if events and r.punched_at - events[-1][0] < DUPLICATE_WINDOW:
            # Same moment twice; keep the one that says what it is.
            if events[-1][1] == RawPunch.TYPE_UNKNOWN and r.punch_type != RawPunch.TYPE_UNKNOWN:
                events[-1] = (events[-1][0], r.punch_type)
            continue
        events.append((r.punched_at, r.punch_type))
    return events


def build_day(events):
    """[(time, type)] sorted -> (punch_in, punch_out, [(break_start, break_end)]).
    A break_end of None means the employee is on that break now."""
    U = RawPunch.TYPE_UNKNOWN
    punch_in = punch_out = None
    breaks = []
    open_break = None  # (start, opened_by_unknown)
    state = 'before'

    for at, kind in events:
        if state == 'before':
            punch_in, state = at, 'in'
        elif state == 'in':
            if kind in (U, RawPunch.TYPE_BREAK_OUT):
                open_break, state = (at, kind == U), 'break'
            elif kind == RawPunch.TYPE_OUT:
                punch_out, state = at, 'out'
            # 'in' / 'break_in' while already in: repeat, ignore
        elif state == 'break':
            if kind in (U, RawPunch.TYPE_BREAK_IN, RawPunch.TYPE_IN):
                breaks.append((open_break[0], at))
                open_break, state = None, 'in'
            elif kind == RawPunch.TYPE_OUT:
                # Went home from the break without a "break in" punch.
                open_break = None
                punch_out, state = at, 'out'
        elif state == 'out':
            if kind == RawPunch.TYPE_OUT:
                punch_out = at  # later out wins
            else:
                # Came back after punching out: that gap was a break.
                breaks.append((punch_out, at))
                punch_out, state = None, 'in'
                if kind == RawPunch.TYPE_BREAK_OUT:
                    open_break, state = (at, False), 'break'

    if state == 'break':
        start, by_unknown = open_break
        if by_unknown:
            punch_out = start  # even number of plain punches: the last was "out"
        else:
            breaks.append((start, None))  # on a break right now
    return punch_in, punch_out, breaks


@transaction.atomic
def process_day(employee, day):
    """Rebuild one day from its raw punches. Returns the Attendance row, or
    None when the day was left alone."""
    tz = timezone.get_current_timezone()
    record = (
        Attendance.objects.select_for_update()
        .filter(employee=employee, date=day)
        .select_related('leave')
        .first()
    )
    if record is not None and record.source == Attendance.SOURCE_MANUAL:
        half_day_leave_only = (
            record.leave_id and record.leave.is_half_day and record.punch_in is None
        )
        if not half_day_leave_only:
            return None  # edited in the app or full-day leave: app wins

    events = _events(employee, day, tz) if employee.is_active else []
    if not events:
        if record is not None and record.source == Attendance.SOURCE_DEVICE:
            _clear_device_day(record)
        return None

    punch_in, punch_out, breaks = build_day(events)
    if record is None:
        record = Attendance(employee=employee, date=day)
    record.source = Attendance.SOURCE_DEVICE
    record.marked_by = None
    record.punch_in = punch_in
    record.punch_out = punch_out
    record.status = Attendance.STATUS_ON_TIME
    if punch_out and AUTO_NOTE in record.note:
        record.note = record.note.replace(AUTO_NOTE, '').strip(' |')
    record.break_minutes = sum(
        int((end - start).total_seconds() // 60) for start, end in breaks if end
    )
    record.recalculate(OfficeSettings.load(employee.company))
    record.save()
    record.breaks.all().delete()
    AttendanceBreak.objects.bulk_create(
        AttendanceBreak(attendance=record, start=start, end=end) for start, end in breaks
    )
    return record


def _clear_device_day(record):
    """All punches of a device-built day went away (re-mapped)."""
    record.breaks.all().delete()
    if record.leave_id:
        record.punch_in = record.punch_out = None
        record.status = (
            Attendance.STATUS_WFH
            if record.leave.leave_type.is_wfh
            else Attendance.STATUS_LEAVE
        )
        record.source = Attendance.SOURCE_MANUAL
        record.recalculate()
        record.save()
    else:
        record.delete()


# --------------------------------------------------------------------------
# employee ID changes
# --------------------------------------------------------------------------
def remap_employee(employee):
    """Point raw punches at the right employee after their biometric ID or
    emp_code changed, then rebuild the affected days."""
    tz = timezone.get_current_timezone()
    company = employee.company
    lookup = employee_lookup(company)
    my_ids = {ext for ext, emp in lookup.items() if emp.pk == employee.pk}

    touched = set()
    # Punches linked to this employee under an ID that is no longer theirs.
    stale = RawPunch.objects.filter(company=company, employee=employee).exclude(
        external_employee_id__in=my_ids
    )
    for row in stale:
        touched.add((employee.pk, timezone.localtime(row.punched_at, tz).date()))
        new_owner = lookup.get(row.external_employee_id)
        row.employee = new_owner
        row.save(update_fields=['employee'])
        if new_owner:
            touched.add((new_owner.pk, timezone.localtime(row.punched_at, tz).date()))

    # Punches under this employee's IDs that are unlinked or linked elsewhere.
    claim = RawPunch.objects.filter(company=company, external_employee_id__in=my_ids).exclude(
        employee=employee
    )
    for row in claim:
        day = timezone.localtime(row.punched_at, tz).date()
        if row.employee_id:
            touched.add((row.employee_id, day))
        touched.add((employee.pk, day))
        row.employee = employee
        row.save(update_fields=['employee'])

    return _process_many(touched)
