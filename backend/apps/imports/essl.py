"""eSSL / ZKTeco attendance files -> punches -> preview -> attendance.

Understands three shapes of file:
  1. Logs, one row per punch (eTimeTrackLite "Attendance Logs" / device logs):
     Employee Code | Employee Name | LogDate (date + time) | Direction ...
     (or separate Date and Time columns)
  2. Daily, one row per employee per day (In / Out, optionally break columns):
     Employee Code | Date | In Time | Break Out | Break In | Out Time
  3. attlog.dat from the machine (no header): UserID <tab> 2026-12-14 09:01:23 ...

Punches are stored as RawPunch rows of the company's "eSSL file import"
integration, so the same rules as live devices build the days (in, breaks,
out, late, half day) and days edited in the app are kept unless the user
chooses to replace them.
"""

from collections import defaultdict
from datetime import date, datetime, timedelta

from django.db import transaction
from django.utils import timezone

from apps.employees.models import Attendance, OfficeSettings
from apps.integrations import service
from apps.integrations.connectors import Punch
from apps.integrations.models import Integration, RawPunch

from .reader import (
    ImportFileError,
    find_header,
    norm,
    parse_date,
    parse_datetime,
    parse_time,
    read_rows,
    text,
)

FILE_PROVIDER = 'essl_file'

ID = ['employeecode', 'empcode', 'userid', 'enrollno', 'enrollnumber', 'enrollmentno', 'badgenumber',
      'badgeno', 'cardno', 'employeeid', 'empid', 'paycode', 'ecode', 'acno', 'staffcode', 'employeeno',
      'code', 'pin', 'id']
NAME = ['employeename', 'empname', 'name', 'username', 'fullname']
DATETIME = ['logdate', 'logdatetime', 'punchdatetime', 'datetime', 'checktime', 'punchtime',
            'attendancedatetime', 'timestamp', 'logtime', 'checkinout', 'swipetime']
DATE = ['attendancedate', 'date', 'punchdate', 'workdate', 'logdate', 'day']
TIME = ['time', 'punchtime', 'logtime', 'checktime', 'swipetime']
DIRECTION = ['direction', 'inout', 'punchdirection', 'punchstate', 'checktype', 'punchtype', 'iomode',
             'inoutmode', 'status', 'type', 'mode', 'state']
DAY_IN = ['intime', 'in', 'firstin', 'checkin', 'timein', 'punchin', 'in1']
DAY_BREAK_OUT = ['breakout', 'lunchout', 'breakstart', 'out1', 'lunchstart']
DAY_BREAK_IN = ['breakin', 'lunchin', 'breakend', 'in2', 'lunchend']
DAY_OUT = ['outtime', 'out', 'lastout', 'checkout', 'timeout', 'punchout', 'out2']

_DIRECTIONS = {
    'in': 'in', 'i': 'in', 'checkin': 'in', 'cin': 'in', 'entry': 'in', '0': 'in', 'dutyon': 'in',
    'out': 'out', 'o': 'out', 'checkout': 'out', 'cout': 'out', 'exit': 'out', '1': 'out', 'dutyoff': 'out',
    'breakout': 'break_out', 'breakstart': 'break_out', 'lunchout': 'break_out', '2': 'break_out',
    'breakin': 'break_in', 'breakend': 'break_in', 'lunchin': 'break_in', '3': 'break_in',
    'otin': 'in', 'overtimein': 'in', '4': 'in', 'otout': 'out', 'overtimeout': 'out', '5': 'out',
}


# --------------------------------------------------------------------------
# parsing
# --------------------------------------------------------------------------
def parse(file_name, content, use_direction=True):
    """File -> {'layout', 'punches': [{ext, name, at, type}], 'warnings'}"""
    rows = read_rows(file_name, content)
    warnings = []

    header, cols = find_header(
        rows,
        {'id': ID, 'name': NAME, 'datetime': DATETIME, 'date': DATE, 'time': TIME, 'direction': DIRECTION,
         'in': DAY_IN, 'break_out': DAY_BREAK_OUT, 'break_in': DAY_BREAK_IN, 'out': DAY_OUT},
        required=[['id'], ['datetime', 'date']],
    )
    if header is not None and ('in' in cols or 'out' in cols) and 'date' in cols:
        layout, punches = 'daily', _daily(rows[header + 1:], cols, warnings)
    elif header is not None:
        layout, punches = 'logs', _logs(rows[header + 1:], cols, use_direction, warnings)
    else:
        layout, punches = 'attlog', _attlog(rows)
        if not punches:
            raise ImportFileError(
                'Could not read punches from this file. In eSSL eTimeTrackLite export the '
                '"Attendance Logs" (or device logs) to Excel, or use the attlog.dat from the machine.'
            )
    if not punches:
        raise ImportFileError('No punches found in this file.')
    if use_direction and layout == 'logs':
        _drop_useless_directions(punches)
    punches.sort(key=lambda p: (p['ext'], p['at']))
    return {'layout': layout, 'punches': punches, 'warnings': warnings[:50]}


def _cell(row, cols, field):
    idx = cols.get(field)
    return row[idx] if idx is not None and idx < len(row) else ''


def _logs(rows, cols, use_direction, warnings):
    out = []
    for n, row in enumerate(rows, start=1):
        ext = text(_cell(row, cols, 'id'))
        if not ext:
            continue
        at = None
        if 'datetime' in cols:
            at = parse_datetime(_cell(row, cols, 'datetime'))
        if at is None and 'date' in cols:
            d = parse_date(_cell(row, cols, 'date'))
            t = parse_time(_cell(row, cols, 'time')) if 'time' in cols else None
            if t is None and 'datetime' in cols:
                t = parse_time(_cell(row, cols, 'datetime'))
            at = datetime.combine(d, t) if d and t else None
        if at is None:
            if len(warnings) < 50:
                warnings.append(f'Row {n}: no date / time, skipped.')
            continue
        kind = 'unknown'
        if use_direction and 'direction' in cols:
            kind = _DIRECTIONS.get(norm(_cell(row, cols, 'direction')), 'unknown')
        out.append({'ext': ext, 'name': text(_cell(row, cols, 'name')), 'at': at, 'type': kind})
    return out


def _daily(rows, cols, warnings):
    out = []
    for n, row in enumerate(rows, start=1):
        ext = text(_cell(row, cols, 'id'))
        day = parse_date(_cell(row, cols, 'date'))
        if not ext or day is None:
            continue
        name = text(_cell(row, cols, 'name'))
        times = []
        for field, kind in (('in', 'in'), ('break_out', 'break_out'), ('break_in', 'break_in'), ('out', 'out')):
            if field in cols:
                t = parse_time(_cell(row, cols, field))
                if t is not None:
                    times.append((datetime.combine(day, t), kind))
        # Night shift / typo: anything before the punch in is dropped.
        if times and times[0][1] == 'in':
            first = times[0][0]
            kept = [x for x in times if x[0] >= first]
            if len(kept) < len(times) and len(warnings) < 50:
                warnings.append(f'Row {n} ({ext} {day:%d-%m-%Y}): a time before punch in was skipped.')
            times = kept
        for at, kind in times:
            out.append({'ext': ext, 'name': name, 'at': at, 'type': kind})
    return out


def _attlog(rows):
    out = []
    for row in rows:
        if len(row) < 2:
            continue
        ext = text(row[0])
        at = parse_datetime(row[1])
        if at is None and len(row) >= 3:  # "101  2026-12-14  09:01:23"
            d, t = parse_date(row[1]), parse_time(row[2])
            at = datetime.combine(d, t) if d and t else None
        if ext and at is not None:
            # The state column is unreliable on most machines: let the
            # alternate in / out rule decide.
            out.append({'ext': ext, 'name': '', 'at': at, 'type': 'unknown'})
    return out


def _drop_useless_directions(punches):
    """Many machines send "in" (or "out") for every punch. When all punches
    of an employee's day share one direction, ignore it for that day."""
    days = defaultdict(list)
    for p in punches:
        days[(p['ext'], p['at'].date())].append(p)
    for items in days.values():
        kinds = {p['type'] for p in items}
        if len(items) > 1 and len(kinds) == 1:
            for p in items:
                p['type'] = 'unknown'


# --------------------------------------------------------------------------
# storage in the batch (JSON) and back
# --------------------------------------------------------------------------
def to_json(parsed):
    return {
        'layout': parsed['layout'],
        'warnings': parsed['warnings'],
        'punches': [{**p, 'at': p['at'].isoformat()} for p in parsed['punches']],
    }


def _punches(batch_data):
    tz = timezone.get_current_timezone()
    out = []
    for p in batch_data['punches']:
        at = datetime.fromisoformat(p['at'])
        if timezone.is_naive(at):
            at = timezone.make_aware(at, tz)
        out.append({**p, 'at': at})
    return out


def _key(ext, day):
    return f'{ext}|{day.isoformat()}'


def _effective_punches(batch_data):
    """File punches with the days edited in the preview swapped in."""
    tz = timezone.get_current_timezone()
    edits = batch_data.get('day_edits') or {}
    names, out = {}, []
    for p in _punches(batch_data):
        if p.get('name'):
            names.setdefault(p['ext'], p['name'])
        if _key(p['ext'], timezone.localtime(p['at'], tz).date()) not in edits:
            out.append(p)
    for key, items in edits.items():
        ext = key.split('|', 1)[0]
        for it in items:
            at = datetime.fromisoformat(it['at'])
            if timezone.is_naive(at):
                at = timezone.make_aware(at, tz)
            out.append({'ext': ext, 'name': names.get(ext, ''), 'at': at, 'type': it['type']})
    return out


PUNCH_TYPES = {
    RawPunch.TYPE_IN, RawPunch.TYPE_OUT, RawPunch.TYPE_BREAK_OUT, RawPunch.TYPE_BREAK_IN, RawPunch.TYPE_UNKNOWN,
}


def edit_days(batch_data, day_edits):
    """{key: [{'at', 'type'}] or None}. None puts the file's punches back."""
    if not isinstance(day_edits, dict):
        raise ImportFileError('day_edits must be {day key: punches}.')
    tz = timezone.get_current_timezone()
    keys = {_key(p['ext'], timezone.localtime(p['at'], tz).date()) for p in _punches(batch_data)}
    stored = dict(batch_data.get('day_edits') or {})
    for key, items in day_edits.items():
        if key not in keys:
            raise ImportFileError('That day is not in this file.')
        if items is None:
            stored.pop(key, None)
            continue
        if not isinstance(items, list) or not items:
            raise ImportFileError('Keep at least one punch. To leave the day out, skip it.')
        day = date.fromisoformat(key.split('|', 1)[1])
        clean = []
        for it in items:
            try:
                at = datetime.fromisoformat(str(it['at']))
            except (KeyError, TypeError, ValueError):
                raise ImportFileError('A punch time is not valid.')
            if timezone.is_aware(at):
                at = timezone.localtime(at, tz).replace(tzinfo=None)
            if at.date() != day:
                raise ImportFileError(f'Punches must be on {day:%d-%m-%Y}.')
            kind = it.get('type') or RawPunch.TYPE_UNKNOWN
            if kind not in PUNCH_TYPES:
                raise ImportFileError(f'Unknown punch type: {kind}.')
            clean.append({'at': at.isoformat(), 'type': kind})
        stored[key] = sorted(clean, key=lambda x: x['at'])
    batch_data['day_edits'] = stored
    return batch_data


# --------------------------------------------------------------------------
# preview
# --------------------------------------------------------------------------
def _employee_json(emp):
    return {'id': emp.pk, 'name': emp.name, 'emp_code': emp.emp_code, 'biometric_id': emp.biometric_id}


LONG_DAY_MINUTES = 14 * 60


def _issue(level, text, code):
    return {'level': level, 'text': text, 'code': code}


def _hm(dt, tz):
    return timezone.localtime(dt, tz).strftime('%H:%M')


def _day_issues(row, state, dropped, today, tz):
    """Things to look at on one day: 'error' cannot be imported, 'warn'
    needs a look, 'info' is only for your knowledge."""
    out = []
    if state == 'unmatched':
        name = f' ({row["name_in_file"]})' if row['name_in_file'] else ''
        return [_issue('error', f'Device ID {row["external_id"]}{name} is not linked to any employee.', 'unmatched')]
    res = row['result']
    day = date.fromisoformat(row['date'])
    if state == 'inactive':
        out.append(_issue('info', 'Employee is inactive. This day is skipped.', 'inactive'))
    elif state == 'leave':
        kind = 'Work from home' if row['existing']['status'] == 'wfh' else 'Full-day leave'
        out.append(_issue('info', f'{kind} ({row["existing"]["leave_code"]}) on this day. Skipped.', 'leave'))
    elif state == 'manual':
        out.append(_issue('info', 'Already marked in the app. Kept unless you choose to replace.', 'manual'))
    if res['punch_out'] is None:
        if day < today:
            n = len(row['punches'])
            out.append(_issue('warn', f'No punch out. Only {n} punch{"" if n == 1 else "es"} on this day.', 'no_out'))
        else:
            out.append(_issue('info', 'No punch out yet (today).', 'no_out_today'))
    open_breaks = [b for b in res['breaks'] if b['end'] is None]
    if open_breaks and day < today:
        out.append(_issue('warn', 'A break was started but never ended.', 'open_break'))
    if res['worked_minutes'] > LONG_DAY_MINUTES:
        h, m = divmod(res['worked_minutes'], 60)
        out.append(_issue('warn', f'Very long day ({h}h {m}m). Check if a punch out is missing.', 'long_day'))
    long_breaks = [b for b in res['breaks'] if b['minutes'] >= 120]
    if long_breaks:
        b = long_breaks[0]['minutes']
        out.append(_issue('info', f'Long break of {b // 60}h {b % 60}m.', 'long_break'))
    if dropped:
        out.append(_issue('info', f'{dropped} repeated punch{"" if dropped == 1 else "es"} within 2 minutes ignored.', 'repeat'))
    if res['late_minutes'] > 0:
        out.append(_issue('info', f'Late by {res["late_minutes"]} min.', 'late'))
    if res['status'] == Attendance.STATUS_HALF_DAY:
        out.append(_issue('info', 'Counted as half day (worked less than the half day rule).', 'half_day'))
    old = row['existing']
    if state == 'update' and old and old['punch_in']:
        def t(v):
            return _hm(datetime.fromisoformat(v), tz) if v else '--'
        out.append(_issue(
            'info',
            f'Changes the app record {t(old["punch_in"])}-{t(old["punch_out"])} '
            f'to {t(res["punch_in"])}-{t(res["punch_out"])}.',
            'changes',
        ))
    return out


def preview(company, batch_data, mappings=None):
    """What importing would do, day by day. `mappings` = {device id: employee}."""
    tz = timezone.get_current_timezone()
    office = OfficeSettings.load(company)
    lookup = service.employee_lookup(company)
    for ext, emp in (mappings or {}).items():
        lookup[ext] = emp
    punches = _effective_punches(batch_data)
    edited = set((batch_data.get('day_edits') or {}).keys())
    today = timezone.localdate()

    groups = defaultdict(list)
    names = {}
    for p in punches:
        day = timezone.localtime(p['at'], tz).date()
        groups[(p['ext'], day)].append(p)
        if p.get('name'):
            names.setdefault(p['ext'], p['name'])

    matched = {lookup[ext] for ext, _ in groups if ext in lookup}
    days = {d for _, d in groups}
    existing = {}
    stored = defaultdict(list)
    if matched and days:
        lo, hi = min(days), max(days)
        for a in Attendance.objects.filter(
            employee__in=matched, date__range=(lo, hi)
        ).select_related('leave'):
            existing[(a.employee_id, a.date)] = a
        start = timezone.make_aware(datetime.combine(lo, datetime.min.time()), tz)
        end = timezone.make_aware(datetime.combine(hi + timedelta(days=1), datetime.min.time()), tz)
        for r in RawPunch.objects.filter(
            company=company, employee__in=matched, punched_at__gte=start, punched_at__lt=end
        ):
            stored[(r.employee_id, timezone.localtime(r.punched_at, tz).date())].append(
                (r.punched_at, r.punch_type)
            )

    rows = []
    unmatched = defaultdict(lambda: {'punches': 0, 'days': 0})
    for (ext, day), items in sorted(groups.items(), key=lambda x: (x[0][1], x[0][0])):
        emp = lookup.get(ext)
        row = {
            'key': _key(ext, day),
            'external_id': ext,
            'name_in_file': names.get(ext, ''),
            'date': day.isoformat(),
            'punches': [{'at': p['at'].isoformat(), 'type': p['type']} for p in items],
            'employee': _employee_json(emp) if emp else None,
            'existing': None,
            'edited': _key(ext, day) in edited,
        }
        if emp is None:
            u = unmatched[ext]
            u['punches'] += len(items)
            u['days'] += 1
            row.update(state='unmatched', result=None)
            row['issues'] = _day_issues(row, 'unmatched', 0, today, tz)
            rows.append(row)
            continue

        # Same de-duplication and in / break / out rules as live devices.
        events = sorted({(p['at'], p['type']) for p in items} | set(stored.get((emp.pk, day), [])))
        dedup = []
        for at, kind in events:
            if dedup and at - dedup[-1][0] < service.DUPLICATE_WINDOW:
                continue
            dedup.append((at, kind))
        pin, pout, breaks = service.build_day(dedup)
        a = Attendance(employee=emp, date=day, punch_in=pin, punch_out=pout, status=Attendance.STATUS_ON_TIME)
        a.break_minutes = sum(int((e - s).total_seconds() // 60) for s, e in breaks if e)
        a.recalculate(office)
        row['result'] = {
            'punch_in': pin.isoformat() if pin else None,
            'punch_out': pout.isoformat() if pout else None,
            'breaks': [
                {'start': s.isoformat(), 'end': e.isoformat() if e else None,
                 'minutes': int((e - s).total_seconds() // 60) if e else 0}
                for s, e in breaks
            ],
            'break_minutes': a.break_minutes,
            'worked_minutes': a.worked_minutes,
            'late_minutes': a.late_minutes,
            'overtime_minutes': a.overtime_minutes,
            'status': a.status,
        }
        old = existing.get((emp.pk, day))
        if old is not None:
            row['existing'] = {
                'punch_in': old.punch_in.isoformat() if old.punch_in else None,
                'punch_out': old.punch_out.isoformat() if old.punch_out else None,
                'status': old.status,
                'source': old.source,
                'leave_code': old.leave.leave_type.code if old.leave_id else None,
            }
        if not emp.is_active:
            state = 'inactive'
        elif old is None:
            state = 'new'
        elif old.leave_id and not old.leave.is_half_day:
            state = 'leave'  # full-day leave is never replaced
        elif old.source == Attendance.SOURCE_MANUAL and (old.punch_in or old.status == Attendance.STATUS_ABSENT):
            state = 'manual'  # kept unless "replace" is chosen
        elif (old.punch_in, old.punch_out) == (pin, pout):
            state = 'same'
        else:
            state = 'update'
        row['state'] = state
        # File punches that did not survive de-duplication (exact or within 2 min).
        dropped = len(items) - len({(p['at'], p['type']) for p in items} & set(dedup))
        row['issues'] = _day_issues(row, state, dropped, today, tz)
        rows.append(row)

    # Help linking: an employee whose name equals the name in the file.
    by_name = {}
    for emp in lookup.values():
        by_name.setdefault(emp.name.strip().lower(), emp)
    from apps.employees.models import Employee

    for emp in Employee.objects.filter(company=company, is_active=True):
        by_name.setdefault(emp.name.strip().lower(), emp)
    unmatched_list = []
    for ext, info in sorted(unmatched.items()):
        name = names.get(ext, '')
        guess = by_name.get(name.strip().lower()) if name else None
        unmatched_list.append({
            'external_id': ext, 'name_in_file': name, **info,
            'suggested_employee': _employee_json(guess) if guess else None,
        })

    states = defaultdict(int)
    levels = defaultdict(int)
    for r in rows:
        states[r['state']] += 1
        for i in r['issues']:
            levels[i['level']] += 1
    all_days = sorted(days)
    return {
        'layout': batch_data.get('layout'),
        'warnings': batch_data.get('warnings', []),
        'summary': {
            'punches': len(punches),
            'rows': len(rows),
            'employees': len({r['external_id'] for r in rows}),
            'from': all_days[0].isoformat() if all_days else None,
            'to': all_days[-1].isoformat() if all_days else None,
            **{s: states.get(s, 0) for s in ('new', 'update', 'same', 'manual', 'leave', 'unmatched', 'inactive')},
            'issue_rows': sum(1 for r in rows if any(i['level'] != 'info' for i in r['issues'])),
            'errors': levels['error'],
            'warnings': levels['warn'] + len(batch_data.get('warnings', [])),
        },
        'unmatched': unmatched_list,
        'rows': rows,
    }


# --------------------------------------------------------------------------
# apply
# --------------------------------------------------------------------------
def file_integration(company):
    """The company's hidden integration that file imports are stored under."""
    integ, _ = Integration.objects.get_or_create(
        company=company, provider=FILE_PROVIDER, defaults={'name': 'eSSL file import'}
    )
    if not integ.is_active:
        integ.is_active = True
        integ.save(update_fields=['is_active'])
    return integ


def resolve_mappings(company, raw):
    """{device id: employee id} from the app -> {device id: Employee}."""
    from apps.employees.models import Employee

    out = {}
    for ext, emp_id in (raw or {}).items():
        if emp_id in (None, ''):
            continue
        emp = Employee.objects.filter(company=company, pk=emp_id).first()
        if emp is None:
            raise ImportFileError(f'Employee for device ID {ext} was not found.')
        out[str(ext)] = emp
    if len({e.pk for e in out.values()}) < len(out):
        raise ImportFileError('Two device IDs are linked to the same employee.')
    return out


@transaction.atomic
def apply(company, batch_data, exclude=(), mappings=None, replace_manual=False):
    """Store the chosen punches and rebuild those days."""
    from apps.employees.models import Employee

    mappings = mappings or {}
    exclude = set(exclude or [])
    tz = timezone.get_current_timezone()
    punches = _effective_punches(batch_data)
    lookup = {**service.employee_lookup(company), **mappings}
    missing = {
        _key(p['ext'], timezone.localtime(p['at'], tz).date())
        for p in punches if p['ext'] not in lookup
    } - exclude
    if missing:
        n = len(missing)
        raise ImportFileError(
            f'{n} day{"" if n == 1 else "s"} {"has" if n == 1 else "have"} a device ID that is not linked. '
            'Link it to an employee or skip those days.'
        )
    # 1. Linking: the device ID becomes the employee's biometric ID.
    for ext, emp in mappings.items():
        clash = Employee.objects.filter(company=company, biometric_id=ext).exclude(pk=emp.pk).first()
        if clash:
            raise ImportFileError(f'Device ID {ext} already belongs to {clash.name}.')
        if emp.biometric_id != ext:
            emp.biometric_id = ext
            emp.save(update_fields=['biometric_id'])
            service.remap_employee(emp)

    lookup = service.employee_lookup(company)
    chosen, pairs = [], set()
    for p in punches:
        day = timezone.localtime(p['at'], tz).date()
        if _key(p['ext'], day) in exclude:
            continue
        chosen.append(Punch(employee_id=p['ext'], at=p['at'], type=p['type']))
        emp = lookup.get(p['ext'])
        if emp is not None:
            pairs.add((emp.pk, day))

    # 2. Days edited in the app are kept, unless the user chose to replace them.
    replaced = 0
    if replace_manual:
        for emp_id, day in pairs:
            replaced += (
                Attendance.objects.filter(employee_id=emp_id, date=day, source=Attendance.SOURCE_MANUAL)
                .exclude(leave__isnull=False, leave__is_half_day=False)
                .update(source=Attendance.SOURCE_DEVICE)
            )

    integ = file_integration(company)
    result = service.ingest(integ, chosen)
    days = service._process_many(pairs)
    now = timezone.now()
    Integration.objects.filter(pk=integ.pk).update(
        last_run_at=now, last_success_at=now, last_status=Integration.STATUS_OK, last_error=''
    )
    return {
        'punches': len(chosen),
        'new_punches': result.new,
        'days_updated': days,
        'manual_replaced': replaced,
        'not_linked': result.unmapped,
    }
