"""Employees from Excel: template, preview, apply.

Rows are matched to existing employees by Employee Code: a new code is
created, a known code is updated (only the filled-in cells change).
"""

import io

from django.core.exceptions import ValidationError
from django.core.validators import validate_email
from django.db import transaction
from django.utils import timezone

from apps.employees.models import Employee

from .reader import ImportFileError, find_header, norm, parse_date, read_rows, text

# field -> (template header, normalised aliases)
FIELDS = {
    'emp_code': ('Employee Code', ['employeecode', 'empcode', 'code', 'employeeid', 'empid', 'staffcode',
                                    'employeeno', 'empno', 'ecode', 'paycode', 'id']),
    'name': ('Full Name', ['fullname', 'name', 'employeename', 'empname', 'staffname']),
    'designation': ('Designation', ['designation', 'title', 'jobtitle', 'role', 'position']),
    'department': ('Department', ['department', 'dept', 'team']),
    'phone': ('Phone', ['phone', 'mobile', 'mobileno', 'phoneno', 'contact', 'contactno', 'mobilenumber']),
    'email': ('Email', ['email', 'emailid', 'mail', 'emailaddress']),
    'joining_date': ('Joining Date', ['joiningdate', 'dateofjoining', 'doj', 'joindate', 'joinedon']),
    'biometric_id': ('Biometric ID', ['biometricid', 'deviceid', 'biometriccode', 'enrollno',
                                       'enrollmentno', 'userid', 'cardno', 'machineid']),
}
REQUIRED = ['emp_code', 'name']
REQUIRED_FIELDS = set(REQUIRED)
LIMITS = {'emp_code': 20, 'name': 120, 'designation': 120, 'department': 120, 'phone': 20, 'biometric_id': 50}


def template_xlsx():
    from openpyxl import Workbook
    from openpyxl.styles import Alignment, Font, PatternFill

    wb = Workbook()
    ws = wb.active
    ws.title = 'Employees'
    headers = [FIELDS[f][0] + (' *' if f in REQUIRED else '') for f in FIELDS]
    ws.append(headers)
    ws.append(['HP101', 'Asha Verma', 'Accountant', 'Finance', '9876543210', 'asha@example.com', '01-04-2026', '101'])
    ws.append(['HP102', 'Rahul Singh', 'Sales Executive', 'Sales', '9876500000', '', '15-06-2026', '102'])
    head = PatternFill('solid', fgColor='4F46E5')
    for cell in ws[1]:
        cell.font = Font(bold=True, color='FFFFFF')
        cell.fill = head
        cell.alignment = Alignment(vertical='center')
    for col, width in zip('ABCDEFGH', [16, 24, 20, 16, 14, 26, 14, 14]):
        ws.column_dimensions[col].width = width
    for row in ws.iter_rows(min_row=2, max_row=200):
        for cell in row:
            cell.number_format = '@'  # keep codes / phones as typed
    ws.freeze_panes = 'A2'

    help_ws = wb.create_sheet('How to fill')
    for line in [
        ['How to fill the Employees sheet'],
        [],
        ['Employee Code *', 'Required. Unique in your company. An existing code updates that employee.'],
        ['Full Name *', 'Required.'],
        ['Joining Date', 'DD-MM-YYYY, e.g. 01-04-2026. Days before it are not counted as absent.'],
        ['Biometric ID', 'The ID on your fingerprint / face machine (eSSL User ID). Blank = same as code.'],
        ['Other columns', 'Optional. Empty cells do not clear existing details.'],
        [],
        ['Delete the two example rows before importing.'],
    ]:
        help_ws.append(line)
    help_ws['A1'].font = Font(bold=True, size=13)
    help_ws.column_dimensions['A'].width = 18
    help_ws.column_dimensions['B'].width = 90

    out = io.BytesIO()
    wb.save(out)
    return out.getvalue()


# Columns that only an attendance / punch file has (an employee list never does).
ATTENDANCE_COLUMNS = {
    'date', 'attendancedate', 'punchdate', 'workdate', 'logdate', 'logdatetime', 'punchdatetime', 'datetime',
    'intime', 'outtime', 'timein', 'timeout', 'checkin', 'checkout', 'punchin', 'punchout', 'firstin', 'lastout',
    'punchtime', 'checktime', 'logtime', 'direction', 'inout',
}


def _refuse_attendance_file(header_row):
    found = {norm(text(c)) for c in header_row} & ATTENDANCE_COLUMNS
    if found:
        raise ImportFileError(
            'This looks like an attendance file (it has Date / In Time columns), not an employee list. '
            'Use Settings > Import eSSL attendance for it.'
        )


def parse(file_name, content):
    rows = read_rows(file_name, content)
    columns = {f: aliases for f, (label, aliases) in FIELDS.items()}
    columns = {f: [norm(FIELDS[f][0])] + a for f, a in columns.items()}
    header, cols = find_header(rows, columns, required=[['emp_code'], ['name']])
    if header is None:
        raise ImportFileError(
            'Could not find the header row. Use the template: it needs "Employee Code" and "Full Name" columns.'
        )
    _refuse_attendance_file(rows[header])
    out = []
    for i, row in enumerate(rows[header + 1:], start=header + 2):
        values = {}
        for field, idx in cols.items():
            raw = row[idx] if idx < len(row) else ''
            if field == 'joining_date':
                values[field] = raw
            else:
                values[field] = text(raw)
        if not any(text(v) for v in values.values()):
            continue  # blank line
        out.append({'row': i, 'values': {k: (v if k != 'joining_date' else _date_text(v)) for k, v in values.items()}})
    if not out:
        raise ImportFileError('No employees found under the header row.')
    return {'rows': out, 'columns': sorted(cols)}


def _date_text(v):
    """Store dates as text in the batch; parsed again on preview."""
    d = parse_date(v)
    if d is not None:
        return d.isoformat()
    return text(v)


WARN_FIELDS = {
    'twin': ('name', 'Same name exists'),
    'future_join': ('joining_date', 'Future date'),
    'phone': ('phone', 'Incomplete'),
    'no_bio': ('biometric_id', 'Missing'),
}


def _warn(code, text, level='warn'):
    return {'code': code, 'text': text, 'level': level}


def _check(company, rows):
    """Validate rows and decide create / update / skip."""
    existing = {e.emp_code.lower(): e for e in Employee.objects.filter(company=company)}
    bio_owner = {e.biometric_id: e for e in existing.values() if e.biometric_id}
    by_name = {}
    for e in existing.values():
        by_name.setdefault(e.name.strip().lower(), e)
    today = timezone.localdate()
    seen_codes, seen_bio = {}, {}
    checked = []
    for r in rows:
        v = dict(r['values'])
        errors = []
        # Per column: what is wrong with that cell, so the app can mark it.
        fields = {}

        def err(field, short, msg):
            errors.append(msg)
            fields.setdefault(field, {'level': 'error', 'short': short, 'text': msg})

        code = v.get('emp_code', '').strip()
        if not code:
            err('emp_code', 'Missing', 'Employee Code is missing.')
        if not v.get('name', '').strip():
            if not (code and code.lower() in existing):
                err('name', 'Missing', 'Full Name is missing.')
        for f, limit in LIMITS.items():
            if len(v.get(f, '') or '') > limit:
                err(f, 'Too long', f'{FIELDS[f][0]} is longer than {limit} characters.')
        if code:
            if code.lower() in seen_codes:
                n = seen_codes[code.lower()]
                err('emp_code', f'Repeats row {n}', f'Employee Code repeats row {n}.')
            seen_codes[code.lower()] = r['row']
        if v.get('email'):
            try:
                validate_email(v['email'])
            except ValidationError:
                err('email', 'Not valid', 'Email is not valid.')
        jd = v.get('joining_date') or ''
        joining = None
        if jd:
            joining = parse_date(jd)
            if joining is None:
                err('joining_date', 'Not a date', 'Joining Date is not a date (use DD-MM-YYYY).')
        bio = v.get('biometric_id', '')
        if bio:
            if bio in seen_bio:
                n = seen_bio[bio]
                err('biometric_id', f'Repeats row {n}', f'Biometric ID repeats row {n}.')
            seen_bio[bio] = r['row']
            owner = bio_owner.get(bio)
            if owner and owner.emp_code.lower() != code.lower():
                err('biometric_id', 'Already used',
                    f'Biometric ID {bio} already belongs to {owner.name} ({owner.emp_code}).')

        emp = existing.get(code.lower()) if code else None
        data = {f: (v.get(f) or '').strip() for f in FIELDS if f != 'joining_date'}
        data['joining_date'] = joining.isoformat() if joining else None
        changes = []
        if emp is not None:
            for f in FIELDS:
                new = data.get(f)
                if new in (None, ''):
                    continue  # empty cell keeps the current value
                old = getattr(emp, f)
                old = old.isoformat() if hasattr(old, 'isoformat') else (old or '')
                if str(old) != str(new):
                    changes.append({'field': f, 'label': FIELDS[f][0], 'from': old, 'to': new})
        if errors:
            action = 'error'
        elif emp is None:
            action = 'create'
        elif changes or not emp.is_active:
            action = 'update'
        else:
            action = 'same'
        # 'warn' must be fixed, skipped or kept on purpose; 'info' is only a note.
        warnings = []
        if not errors:
            twin = by_name.get(data['name'].lower()) if data['name'] else None
            if twin is not None and twin.emp_code.lower() != code.lower():
                warnings.append(_warn('twin', f'{twin.name} already exists with code {twin.emp_code}. Same person?'))
            if joining and joining > today:
                warnings.append(_warn('future_join', 'Joining Date is in the future.'))
            digits = ''.join(ch for ch in data['phone'] if ch.isdigit())
            if data['phone'] and not 10 <= len(digits) <= 13:
                warnings.append(_warn('phone', 'Phone number looks incomplete.'))
            if action == 'create' and not data['biometric_id']:
                warnings.append(_warn('no_bio', 'No Biometric ID: eSSL punches will not link to this employee.'))
            if emp is not None and not emp.is_active:
                warnings.append(_warn('restore', 'This employee is inactive and will be restored.', 'info'))
            if emp is not None and data['name'] and data['name'].lower() != emp.name.strip().lower():
                warnings.append(_warn('rename', f'Name changes from "{emp.name}".', 'info'))
        for w in warnings:
            field, short = WARN_FIELDS.get(w['code'], (None, None))
            if field and w['level'] == 'warn':
                fields.setdefault(field, {'level': 'warn', 'short': short, 'text': w['text']})
        checked.append({
            'row': r['row'], 'values': r['values'], 'data': data, 'action': action, 'errors': errors,
            'warnings': warnings, 'fields': fields,
            'changes': changes,
            'employee_id': emp.pk if emp else None, 'reactivate': bool(emp and not emp.is_active),
        })
    return checked


def edit(batch_data, edits=None, skip=None):
    """Change cell values of rows in the batch ({row: {field: value}}) and / or
    set which rows are skipped. Returns the changed batch data."""
    by_row = {r['row']: r for r in batch_data['rows']}
    for row, values in (edits or {}).items():
        try:
            r = by_row[int(row)]
        except (KeyError, ValueError, TypeError):
            raise ImportFileError(f'Row {row} is not in this file.')
        if not isinstance(values, dict):
            raise ImportFileError('Edits must be {field: value}.')
        for f, v in values.items():
            if f not in FIELDS:
                raise ImportFileError(f'Unknown column: {f}.')
            r['values'][f] = text(v)
    if skip is not None:
        if not isinstance(skip, list):
            raise ImportFileError('skip must be a list of row numbers.')
        try:
            batch_data['skip'] = sorted({int(x) for x in skip} & set(by_row))
        except (ValueError, TypeError):
            raise ImportFileError('skip must be a list of row numbers.')
    return batch_data


def preview(company, batch_data):
    from apps.subscription.services import subscription_of

    skip = set(batch_data.get('skip', []))
    rows = _check(company, [r for r in batch_data['rows'] if r['row'] not in skip])
    for r in batch_data['rows']:
        if r['row'] in skip:
            v = r['values']
            rows.append({
                'row': r['row'], 'values': v, 'data': {f: v.get(f) or '' for f in FIELDS}, 'action': 'skip',
                'errors': [], 'warnings': [], 'fields': {}, 'changes': [], 'employee_id': None, 'reactivate': False,
            })
    rows.sort(key=lambda r: r['row'])
    counts = {a: sum(1 for r in rows if r['action'] == a) for a in ('create', 'update', 'same', 'error', 'skip')}
    counts['warnings'] = sum(1 for r in rows if any(w['level'] == 'warn' for w in r['warnings']))
    sub = subscription_of(company)
    limit = sub.max_employees if sub else None
    active = Employee.objects.filter(company=company, is_active=True).count()
    adding = counts['create'] + sum(1 for r in rows if r['reactivate'] and r['action'] == 'update')
    return {
        'rows': rows,
        'summary': {**counts, 'total': len(rows)},
        'plan_limit': limit,
        'active_employees': active,
        'over_limit': limit is not None and active + adding > limit,
        'columns': [FIELDS[c][0] for c in batch_data.get('columns', []) if c in FIELDS],
        'fields': [{'name': f, 'label': label, 'required': f in REQUIRED_FIELDS} for f, (label, _) in FIELDS.items()],
    }


@transaction.atomic
def apply(company, batch_data, update_existing=True):
    from apps.integrations.service import remap_employee

    result = preview(company, batch_data)
    bad = result['summary']['error']
    if bad:
        raise ImportFileError(
            f'{bad} row{"" if bad == 1 else "s"} still {"has" if bad == 1 else "have"} problems. '
            'Fix or skip them, then import.'
        )
    if result['over_limit']:
        raise ImportFileError(
            f'Your plan allows {result["plan_limit"]} active employees. '
            f'This import would go over it. Remove some rows or upgrade the plan.'
        )
    created = updated = skipped = 0
    remap = []
    for r in result['rows']:
        d = r['data']
        if r['action'] == 'create':
            emp = Employee.objects.create(
                company=company,
                emp_code=d['emp_code'],
                name=d['name'],
                designation=d['designation'],
                department=d['department'],
                phone=d['phone'],
                email=d['email'],
                biometric_id=d['biometric_id'],
                joining_date=d['joining_date'],
            )
            created += 1
            remap.append(emp)
        elif r['action'] == 'update' and update_existing:
            emp = Employee.objects.get(pk=r['employee_id'])
            ids_before = (emp.biometric_id, emp.emp_code)
            for f in FIELDS:
                value = d.get(f)
                if value not in (None, ''):
                    setattr(emp, f, value)
            emp.is_active = True
            emp.save()
            updated += 1
            if (emp.biometric_id, emp.emp_code) != ids_before:
                remap.append(emp)
        else:
            skipped += 1
    for emp in remap:
        remap_employee(emp)
    return {'created': created, 'updated': updated, 'skipped': skipped}
