"""Read an uploaded spreadsheet / text file into plain rows, and turn cell
values into dates and times.

Supported: .xlsx / .xlsm (openpyxl), .xls (xlrd), .csv / .txt / .dat
(comma, semicolon, tab or pipe separated; ZKTeco / eSSL attlog.dat too).
"""

import csv
import io
import re
from datetime import date, datetime, time, timedelta

MAX_ROWS = 100_000


class ImportFileError(Exception):
    """Shown to the user as is."""


def norm(text):
    """'Employee Code' / 'emp_code' / 'EmpCode*' -> 'employeecode' / 'empcode'."""
    return re.sub(r'[^a-z0-9]', '', str(text or '').lower())


def read_rows(file_name, content):
    """Rows of cell values from the biggest sheet of the file."""
    ext = (file_name or '').lower().rsplit('.', 1)[-1] if '.' in (file_name or '') else ''
    if not content:
        raise ImportFileError('The file is empty.')
    if ext in ('xlsx', 'xlsm') or content[:2] == b'PK':
        return _read_xlsx(content)
    if ext == 'xls' or content[:8] == b'\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1':
        return _read_xls(content)
    return _read_text(content)


def _read_xlsx(content):
    from openpyxl import load_workbook

    try:
        wb = load_workbook(io.BytesIO(content), read_only=True, data_only=True)
    except Exception as e:
        raise ImportFileError('Could not open this Excel file.') from e
    best = []
    for ws in wb.worksheets:
        rows = []
        for row in ws.iter_rows(values_only=True):
            rows.append(list(row))
            if len(rows) > MAX_ROWS:
                raise ImportFileError(f'The file has more than {MAX_ROWS} rows. Split it.')
        if len(rows) > len(best):
            best = rows
    wb.close()
    return _trim(best)


def _read_xls(content):
    try:
        import xlrd
    except ImportError as e:  # pragma: no cover
        raise ImportFileError('Old .xls files are not supported here. Save it as .xlsx.') from e
    try:
        book = xlrd.open_workbook(file_contents=content)
    except Exception as e:
        # eSSL sometimes saves an HTML table with an .xls name.
        if b'<table' in content[:5000].lower():
            return _read_html_table(content)
        raise ImportFileError('Could not open this .xls file. Save it as .xlsx and try again.') from e
    best = []
    for sheet in book.sheets():
        rows = []
        for r in range(min(sheet.nrows, MAX_ROWS + 1)):
            row = []
            for c in range(sheet.ncols):
                cell = sheet.cell(r, c)
                if cell.ctype == xlrd.XL_CELL_DATE:
                    try:
                        value = xlrd.xldate_as_datetime(cell.value, book.datemode)
                    except Exception:
                        value = cell.value
                else:
                    value = cell.value
                row.append(value)
            rows.append(row)
        if len(rows) > len(best):
            best = rows
    return _trim(best)


def _read_html_table(content):
    from html.parser import HTMLParser

    class P(HTMLParser):
        def __init__(self):
            super().__init__()
            self.rows, self.row, self.cell, self.in_cell = [], None, '', False

        def handle_starttag(self, tag, attrs):
            if tag == 'tr':
                self.row = []
            elif tag in ('td', 'th'):
                self.in_cell, self.cell = True, ''

        def handle_endtag(self, tag):
            if tag in ('td', 'th') and self.row is not None:
                self.row.append(self.cell.strip())
                self.in_cell = False
            elif tag == 'tr' and self.row is not None:
                self.rows.append(self.row)
                self.row = None

        def handle_data(self, data):
            if self.in_cell:
                self.cell += data

    p = P()
    p.feed(_decode(content))
    return _trim(p.rows)


def _decode(content):
    for enc in ('utf-8-sig', 'utf-16', 'cp1252', 'latin-1'):
        try:
            text = content.decode(enc)
            if '\x00' not in text[:2000]:
                return text
        except UnicodeDecodeError:
            continue
    return content.decode('latin-1', 'replace')


def _read_text(content):
    text = _decode(content)
    lines = [ln for ln in text.splitlines() if ln.strip()]
    if not lines:
        raise ImportFileError('The file is empty.')
    if len(lines) > MAX_ROWS:
        raise ImportFileError(f'The file has more than {MAX_ROWS} rows. Split it.')
    sample = '\n'.join(lines[:50])
    try:
        delimiter = csv.Sniffer().sniff(sample, delimiters=',;\t|').delimiter
    except csv.Error:
        delimiter = '\t' if '\t' in sample else ','
    rows = list(csv.reader(lines, delimiter=delimiter))
    # attlog.dat style "  101\t2026-12-14 09:01:23\t1\t0" may also be space aligned.
    if all(len(r) <= 1 for r in rows[:20]):
        rows = [re.split(r'\s{2,}|\t', ln.strip()) for ln in lines]
    return _trim(rows)


def _trim(rows):
    out = []
    for r in rows:
        cells = ['' if v is None else (v.strip() if isinstance(v, str) else v) for v in r]
        while cells and cells[-1] == '':
            cells.pop()
        out.append(cells)
    while out and not out[-1]:
        out.pop()
    return out


# --------------------------------------------------------------------------
# headers
# --------------------------------------------------------------------------
def find_header(rows, columns, required, scan=25):
    """Find the header row. `columns` = {field: [normalised aliases]}.
    Returns (row_index, {field: column_index}) or (None, {})."""
    for i, row in enumerate(rows[:scan]):
        found = {}
        names = [norm(c) for c in row]
        for field, aliases in columns.items():
            for alias in aliases:  # aliases in priority order
                if alias in names and names.index(alias) not in found.values():
                    found[field] = names.index(alias)
                    break
        if all(any(f in found for f in group) for group in required):
            return i, found
    return None, {}


# --------------------------------------------------------------------------
# values
# --------------------------------------------------------------------------
_DATE_FORMATS = [
    '%Y-%m-%d', '%d-%m-%Y', '%d/%m/%Y', '%d.%m.%Y', '%Y/%m/%d', '%d-%b-%Y', '%d %b %Y',
    '%d-%B-%Y', '%d %B %Y', '%d-%b-%y', '%d/%m/%y', '%d-%m-%y', '%b %d, %Y', '%m/%d/%Y',
]
_TIME_FORMATS = ['%H:%M:%S', '%H:%M', '%I:%M:%S %p', '%I:%M %p', '%I:%M:%S%p', '%I:%M%p', '%H.%M']
_EXCEL_EPOCH = datetime(1899, 12, 30)


def text(value):
    """Cell as a clean string: 101.0 -> '101'."""
    if value is None:
        return ''
    if isinstance(value, float) and value.is_integer():
        return str(int(value))
    if isinstance(value, datetime):
        return value.strftime('%Y-%m-%d %H:%M:%S')
    return str(value).strip()


def parse_date(value):
    if value in (None, ''):
        return None
    if isinstance(value, datetime):
        return value.date()
    if isinstance(value, date):
        return value
    if isinstance(value, (int, float)) and 20000 < value < 80000:
        return (_EXCEL_EPOCH + timedelta(days=float(value))).date()
    s = str(value).strip()
    s = re.split(r'[ T]\d{1,2}:\d{2}', s)[0].strip() if re.search(r'\d{1,2}:\d{2}', s) else s
    for fmt in _DATE_FORMATS:
        try:
            return datetime.strptime(s, fmt).date()
        except ValueError:
            continue
    return None


def parse_time(value):
    if value in (None, ''):
        return None
    if isinstance(value, datetime):
        return value.time().replace(microsecond=0)
    if isinstance(value, time):
        return value.replace(microsecond=0)
    if isinstance(value, timedelta):
        secs = int(value.total_seconds()) % 86400
        return time(secs // 3600, secs % 3600 // 60, secs % 60)
    if isinstance(value, (int, float)) and 0 <= value < 1:
        secs = round(float(value) * 86400) % 86400
        return time(secs // 3600, secs % 3600 // 60, secs % 60)
    s = str(value).strip().upper()
    if not re.search(r'\d', s) or s.startswith('--'):
        return None
    m = re.search(r'\d{1,2}[:.]\d{2}(?::\d{2})?(?:\s*[AP]M)?', s)
    if not m:
        return None
    s = m.group(0).strip()
    for fmt in _TIME_FORMATS:
        try:
            return datetime.strptime(s, fmt).time()
        except ValueError:
            continue
    return None


def parse_datetime(value):
    """A cell holding date and time together."""
    if value in (None, ''):
        return None
    if isinstance(value, datetime):
        return value.replace(microsecond=0)
    if isinstance(value, (int, float)) and 20000 < value < 80000:
        return (_EXCEL_EPOCH + timedelta(days=float(value))).replace(microsecond=0)
    s = str(value).strip()
    d = parse_date(s)
    if d is None:
        return None
    rest = s[re.search(r'[ T]\d{1,2}:\d{2}', s).start():] if re.search(r'[ T]\d{1,2}:\d{2}', s) else ''
    t = parse_time(rest) if rest else None
    if t is None:
        return None
    return datetime.combine(d, t)
