"""Excel export for the monthly report."""

from io import BytesIO

from openpyxl import Workbook
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.utils import get_column_letter

from .reports import DAY_CODES

HEADER_FILL = PatternFill('solid', fgColor='1E5AA8')
HEADER_FONT = Font(bold=True, color='FFFFFF')
THIN = Side(style='thin', color='E2E5EA')
BORDER = Border(left=THIN, right=THIN, top=THIN, bottom=THIN)
CENTER = Alignment(horizontal='center', vertical='center')

CODE_FILLS = {
    'P': 'D7F2DF',
    'L': 'FDEBC8',
    'HD': 'FFF4C2',
    'A': 'F8D4D4',
    'LV': 'DCE6F5',
    'WFH': 'D5F0EE',
    'H': 'E9DDF7',
    'WO': 'EEEEEE',
}


def hours(minutes):
    return f'{minutes // 60}h {minutes % 60:02d}m'


def _header(ws, row, values):
    for col, value in enumerate(values, start=1):
        cell = ws.cell(row=row, column=col, value=value)
        cell.fill = HEADER_FILL
        cell.font = HEADER_FONT
        cell.alignment = CENTER
        cell.border = BORDER


def _autosize(ws, min_width=6, max_width=28):
    for col in ws.columns:
        letter = get_column_letter(col[0].column)
        width = max(len(str(c.value or '')) for c in col) + 2
        ws.column_dimensions[letter].width = max(min_width, min(width, max_width))


def build_workbook(report):
    wb = Workbook()
    title = report['month_label']

    # --- Summary -----------------------------------------------------------
    ws = wb.active
    ws.title = 'Summary'
    ws['A1'] = f'Attendance Summary - {title}'
    ws['A1'].font = Font(bold=True, size=14)
    office = report['office']
    ws['A2'] = (
        f"Office {office['office_start']} - {office['office_end']}, "
        f"late after {office['grace_until']}"
    )
    headers = [
        'Emp Code', 'Name', 'Department', 'Working Days', 'Present', 'On Time',
        'Late', 'Half Day', 'Absent', 'Leave', 'Leave Days', 'WFH', 'Holidays', 'Weekly Off',
        'Attendance %', 'Total Worked', 'Avg / Day', 'Total Late',
        'Overtime', 'Avg Punch In',
    ]
    _header(ws, 4, headers)
    row = 5
    for item in report['employees']:
        e, s = item['employee'], item['summary']
        values = [
            e['emp_code'], e['name'], e['department'], s['working_days'],
            s['present'], s['on_time'], s['late'], s['half_day'], s['absent'],
            s['leave'], s['leave_days'], s['wfh'], s['holiday'], s['weekly_off'], s['attendance_percent'],
            hours(s['total_worked_minutes']), hours(s['avg_worked_minutes']),
            hours(s['total_late_minutes']), hours(s['total_overtime_minutes']),
            s['avg_punch_in'] or '-',
        ]
        for col, v in enumerate(values, start=1):
            c = ws.cell(row=row, column=col, value=v)
            c.border = BORDER
            if col > 3:
                c.alignment = CENTER
        row += 1
    ws.freeze_panes = 'C5'
    _autosize(ws)

    # --- Daily register ----------------------------------------------------
    ws = wb.create_sheet('Daily Register')
    days = report['employees'][0]['days'] if report['employees'] else []
    _header(
        ws,
        1,
        ['Emp Code', 'Name']
        + [f"{d['date'][8:10]}/{d['date'][5:7]}\n{d['weekday']}" for d in days]
        + ['P', 'L', 'HD', 'A', 'LV', 'WFH'],
    )
    ws.row_dimensions[1].height = 30
    for r, item in enumerate(report['employees'], start=2):
        s = item['summary']
        ws.cell(row=r, column=1, value=item['employee']['emp_code']).border = BORDER
        ws.cell(row=r, column=2, value=item['employee']['name']).border = BORDER
        for c, d in enumerate(item['days'], start=3):
            code = DAY_CODES.get(d['status'], '')
            cell = ws.cell(row=r, column=c, value=code)
            cell.alignment = CENTER
            cell.border = BORDER
            if code in CODE_FILLS:
                cell.fill = PatternFill('solid', fgColor=CODE_FILLS[code])
        tail = [s['on_time'], s['late'], s['half_day'], s['absent'], s['leave'], s['wfh']]
        for i, v in enumerate(tail):
            cell = ws.cell(row=r, column=3 + len(days) + i, value=v)
            cell.alignment = CENTER
            cell.border = BORDER
            cell.font = Font(bold=True)
    for c in range(3, 3 + len(days)):
        ws.column_dimensions[get_column_letter(c)].width = 6
    ws.column_dimensions['A'].width = 10
    ws.column_dimensions['B'].width = 22
    ws.freeze_panes = 'C2'
    legend_row = len(report['employees']) + 3
    ws.cell(
        row=legend_row,
        column=2,
        value='P=On time  L=Late  HD=Half day  A=Absent  LV=Leave  H=Holiday  WO=Weekly off',
    ).font = Font(italic=True, color='6B7280')

    # --- Late arrivals -----------------------------------------------------
    ws = wb.create_sheet('Late Arrivals')
    _header(ws, 1, ['Date', 'Emp Code', 'Name', 'Punch In', 'Late By'])
    r = 2
    late_rows = [
        (d, item['employee'])
        for item in report['employees']
        for d in item['days']
        if d['late_minutes'] > 0
    ]
    late_rows.sort(key=lambda x: (x[0]['date'], x[1]['name']))
    for d, e in late_rows:
        for c, v in enumerate(
            [d['date'], e['emp_code'], e['name'], d['punch_in'], hours(d['late_minutes'])],
            start=1,
        ):
            ws.cell(row=r, column=c, value=v).border = BORDER
        r += 1
    _autosize(ws)

    # --- Holidays ----------------------------------------------------------
    ws = wb.create_sheet('Holidays')
    _header(ws, 1, ['Date', 'Holiday'])
    for r, h in enumerate(report['holidays'], start=2):
        ws.cell(row=r, column=1, value=h['date']).border = BORDER
        ws.cell(row=r, column=2, value=h['name']).border = BORDER
    _autosize(ws)

    buf = BytesIO()
    wb.save(buf)
    return buf.getvalue()
