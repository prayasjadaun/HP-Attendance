import io
from datetime import date, datetime, time

from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import TestCase
from django.utils import timezone

from apps.employees.models import Attendance, Employee
from apps.employees.tests import logged_in_client, make_company

from . import employees as emp_import
from . import essl
from .reader import parse_date, parse_datetime, parse_time

DAY = date(2026, 12, 14)


def at(h, m, d=DAY):
    return timezone.make_aware(datetime.combine(d, time(h, m)))


def xlsx(rows):
    from openpyxl import Workbook

    wb = Workbook()
    for r in rows:
        wb.active.append(r)
    out = io.BytesIO()
    wb.save(out)
    return out.getvalue()


ESSL_LOGS = (
    'Employee Code,Employee Name,LogDate,Direction,Device\n'
    '101,Asha Verma,14-12-2026 09:20:11,in,Gate\n'
    '101,Asha Verma,14-12-2026 13:02:00,in,Gate\n'
    '101,Asha Verma,14-12-2026 13:40:30,in,Gate\n'
    '101,Asha Verma,14-12-2026 18:31:00,in,Gate\n'
    '205,Unknown Person,14-12-2026 09:00:00,in,Gate\n'
).encode()


class ReaderTests(TestCase):
    def test_values(self):
        self.assertEqual(parse_date('14-12-2026'), DAY)
        self.assertEqual(parse_date('14/12/2026'), DAY)
        self.assertEqual(parse_date('2026-12-14 09:00:00'), DAY)
        self.assertEqual(parse_date('14-Dec-2026'), DAY)
        self.assertEqual(parse_date(46370.0), date(2026, 12, 14))
        self.assertEqual(parse_time('9:05 PM'), time(21, 5))
        self.assertEqual(parse_time('09:05:30'), time(9, 5, 30))
        self.assertIsNone(parse_time('--:--'))
        self.assertEqual(parse_datetime('14/12/2026 09:05'), datetime(2026, 12, 14, 9, 5))


class EsslParseTests(TestCase):
    def test_logs_with_useless_direction_alternate(self):
        parsed = essl.parse('logs.csv', ESSL_LOGS)
        self.assertEqual(parsed['layout'], 'logs')
        self.assertEqual(len(parsed['punches']), 5)
        # Every punch said "in": ignored for that day.
        self.assertEqual({p['type'] for p in parsed['punches'] if p['ext'] == '101'}, {'unknown'})

    def test_daily_in_out_excel(self):
        content = xlsx([
            ['Daily Attendance Report'],
            [],
            ['Emp Code', 'Name', 'Attendance Date', 'In Time', 'Out Time', 'Status'],
            ['101', 'Asha', '14-12-2026', '09:10', '18:05', 'P'],
            ['101', 'Asha', '15-12-2026', '', '', 'A'],
        ])
        parsed = essl.parse('daily.xlsx', content)
        self.assertEqual(parsed['layout'], 'daily')
        self.assertEqual([p['type'] for p in parsed['punches']], ['in', 'out'])

    def test_attlog_dat(self):
        content = b'   101\t2026-12-14 09:01:23\t1\t0\t1\t0\n   101\t2026-12-14 18:00:02\t1\t1\t1\t0\n'
        parsed = essl.parse('attlog.dat', content)
        self.assertEqual(parsed['layout'], 'attlog')
        self.assertEqual(len(parsed['punches']), 2)

    def test_garbage_file_rejected(self):
        with self.assertRaises(essl.ImportFileError):
            essl.parse('x.csv', b'hello,world\nfoo,bar\n')


class EsslApiTests(TestCase):
    def setUp(self):
        self.company = make_company()
        self.client = logged_in_client(self.company)
        self.asha = Employee.objects.create(
            company=self.company, emp_code='HP1', name='Asha Verma', biometric_id='101',
            joining_date=date(2026, 1, 1),
        )
        self.other = Employee.objects.create(
            company=self.company, emp_code='HP2', name='Unknown Person', joining_date=date(2026, 1, 1),
        )

    def upload(self):
        res = self.client.post(
            '/api/imports/essl/preview/',
            {'file': SimpleUploadedFile('logs.csv', ESSL_LOGS, content_type='text/csv')},
        )
        self.assertEqual(res.status_code, 200, res.data)
        return res.data

    def test_preview_then_confirm_with_link(self):
        data = self.upload()
        self.assertEqual(data['summary']['new'], 1)
        self.assertEqual(data['summary']['unmatched'], 1)
        row = next(r for r in data['rows'] if r['external_id'] == '101')
        self.assertEqual(row['result']['status'], 'late')
        self.assertEqual(row['result']['break_minutes'], 38)
        self.assertEqual(len(row['result']['breaks']), 1)
        u = data['unmatched'][0]
        self.assertEqual(u['external_id'], '205')
        self.assertEqual(u['suggested_employee']['id'], self.other.id)  # same name
        self.assertFalse(Attendance.objects.exists())  # preview saves nothing

        batch = data['batch']['id']
        again = self.client.post(
            f'/api/imports/essl/{batch}/preview/', {'mappings': {'205': self.other.id}}, format='json'
        )
        self.assertEqual(again.data['summary']['unmatched'], 0)

        res = self.client.post(
            f'/api/imports/{batch}/confirm/', {'mappings': {'205': self.other.id}}, format='json'
        )
        self.assertEqual(res.status_code, 200, res.data)
        self.assertEqual(res.data['result']['days_updated'], 2)
        a = Attendance.objects.get(employee=self.asha, date=DAY)
        self.assertEqual((a.source, a.status, a.break_minutes), ('device', 'late', 38))
        self.other.refresh_from_db()
        self.assertEqual(self.other.biometric_id, '205')
        # Same batch twice: refused.
        self.assertEqual(self.client.post(f'/api/imports/{batch}/confirm/', {}, format='json').status_code, 400)

    def test_excluded_rows_and_manual_days(self):
        Attendance.objects.create(
            employee=self.asha, date=DAY, punch_in=at(9, 0), status='on_time', source='manual'
        )
        data = self.upload()
        row = next(r for r in data['rows'] if r['external_id'] == '101')
        self.assertEqual(row['state'], 'manual')
        batch = data['batch']['id']
        # Default: the day marked in the app is kept.
        self.client.post(f'/api/imports/{batch}/confirm/', {'exclude': ['205|2026-12-14']}, format='json')
        a = Attendance.objects.get(employee=self.asha, date=DAY)
        self.assertEqual((a.source, a.punch_in), ('manual', at(9, 0)))
        self.assertFalse(Attendance.objects.filter(employee=self.other).exists())

    def test_replace_manual(self):
        Attendance.objects.create(
            employee=self.asha, date=DAY, punch_in=at(9, 0), status='on_time', source='manual'
        )
        batch = self.upload()['batch']['id']
        res = self.client.post(
            f'/api/imports/{batch}/confirm/', {'replace_manual': True, 'exclude': ['205|2026-12-14']}, format='json'
        )
        self.assertEqual(res.status_code, 200, res.data)
        a = Attendance.objects.get(employee=self.asha, date=DAY)
        self.assertEqual(a.source, 'device')
        self.assertEqual(timezone.localtime(a.punch_in).time(), time(9, 20, 11))

    def test_issues_per_day(self):
        content = (
            'Employee Code,Employee Name,LogDate,Direction\n'
            '101,Asha Verma,14-12-2026 09:00:00,in\n'
            '101,Asha Verma,14-12-2026 09:01:00,in\n'  # repeat within 2 min
            '205,Unknown Person,14-12-2026 09:00:00,in\n'
        ).encode()
        res = self.client.post(
            '/api/imports/essl/preview/', {'file': SimpleUploadedFile('l.csv', content, content_type='text/csv')}
        )
        rows = {r['external_id']: r for r in res.data['rows']}
        texts = [i['text'] for i in rows['101']['issues']]
        self.assertTrue(any('No punch out' in t for t in texts), texts)
        self.assertTrue(any('repeated punch' in t for t in texts), texts)
        self.assertEqual(rows['205']['issues'][0]['level'], 'error')
        self.assertEqual(res.data['summary']['errors'], 1)
        self.assertEqual(res.data['summary']['issue_rows'], 2)

    def test_unlinked_day_blocks_confirm(self):
        batch = self.upload()['batch']['id']
        res = self.client.post(f'/api/imports/{batch}/confirm/', {}, format='json')
        self.assertEqual(res.status_code, 400)
        self.assertIn('not linked', res.data['detail'])
        self.assertFalse(Attendance.objects.exists())

    def test_fix_day_in_preview(self):
        content = (
            'Employee Code,Employee Name,LogDate,Direction\n'
            '101,Asha Verma,14-12-2026 09:00:00,in\n'
        ).encode()
        res = self.client.post(
            '/api/imports/essl/preview/', {'file': SimpleUploadedFile('l.csv', content, content_type='text/csv')}
        )
        batch = res.data['batch']['id']
        self.assertEqual(res.data['rows'][0]['issues'][0]['code'], 'no_out')
        key = res.data['rows'][0]['key']
        fixed = self.client.post(
            f'/api/imports/essl/{batch}/preview/',
            {'day_edits': {key: [
                {'at': '2026-12-14T09:00:00', 'type': 'in'},
                {'at': '2026-12-14T18:00:00', 'type': 'out'},
            ]}},
            format='json',
        )
        self.assertEqual(fixed.status_code, 200, fixed.data)
        row = fixed.data['rows'][0]
        self.assertTrue(row['edited'])
        self.assertFalse([i for i in row['issues'] if i['level'] != 'info'])
        # Wrong date is refused.
        bad = self.client.post(
            f'/api/imports/essl/{batch}/preview/',
            {'day_edits': {key: [{'at': '2026-12-15T09:00:00', 'type': 'in'}]}}, format='json',
        )
        self.assertEqual(bad.status_code, 400)
        done = self.client.post(f'/api/imports/{batch}/confirm/', {}, format='json')
        self.assertEqual(done.status_code, 200, done.data)
        a = Attendance.objects.get(employee=self.asha, date=DAY)
        self.assertEqual(timezone.localtime(a.punch_out).time(), time(18, 0))

    def test_other_company_cannot_confirm(self):
        batch = self.upload()['batch']['id']
        other = logged_in_client(make_company('Other'), username='other')
        self.assertEqual(other.post(f'/api/imports/{batch}/confirm/', {}, format='json').status_code, 404)


class EmployeeImportTests(TestCase):
    def setUp(self):
        self.company = make_company()
        self.client = logged_in_client(self.company)

    def preview(self, content, name='emp.xlsx'):
        return self.client.post(
            '/api/imports/employees/preview/', {'file': SimpleUploadedFile(name, content)}
        )

    def test_template_round_trip(self):
        tpl = self.client.get('/api/imports/employees/template/')
        self.assertEqual(tpl.status_code, 200)
        res = self.preview(tpl.content)
        self.assertEqual(res.status_code, 200, res.data)
        self.assertEqual(res.data['summary']['create'], 2)
        batch = res.data['batch']['id']
        done = self.client.post(f'/api/imports/{batch}/confirm/', {}, format='json')
        self.assertEqual(done.data['result']['created'], 2)
        asha = Employee.objects.get(company=self.company, emp_code='HP101')
        self.assertEqual((asha.biometric_id, asha.joining_date), ('101', date(2026, 4, 1)))

    def test_update_errors_and_same(self):
        Employee.objects.create(company=self.company, emp_code='E1', name='Old Name', department='Ops')
        content = xlsx([
            ['Emp Code', 'Name', 'Department', 'Email', 'DOJ'],
            ['E1', 'New Name', '', '', ''],          # update name, keep department
            ['E2', '', 'Sales', '', ''],             # error: no name
            ['E3', 'Three', '', 'not-an-email', ''],  # error: email
            ['E4', 'Four', '', '', '31-31-2026'],    # error: date
            ['E5', 'Five', '', '', ''],              # create
            ['E5', 'Five again', '', '', ''],        # error: repeat
        ])
        res = self.preview(content)
        actions = [r['action'] for r in res.data['rows']]
        self.assertEqual(actions, ['update', 'error', 'error', 'error', 'create', 'error'])
        marks = {r['row']: {f: i['short'] for f, i in r['fields'].items()} for r in res.data['rows']}
        self.assertEqual(marks[3], {'name': 'Missing'})
        self.assertEqual(marks[4], {'email': 'Not valid'})
        self.assertEqual(marks[5], {'joining_date': 'Not a date'})
        self.assertEqual(marks[7]['emp_code'], 'Repeats row 6')
        batch = res.data['batch']['id']
        # Rows with problems block the import...
        blocked = self.client.post(f'/api/imports/{batch}/confirm/', {}, format='json')
        self.assertEqual(blocked.status_code, 400)
        self.assertFalse(Employee.objects.filter(company=self.company, emp_code='E5').exists())
        # ...until they are fixed in the preview or skipped.
        fixed = self.client.post(
            f'/api/imports/employees/{batch}/preview/',
            {'edits': {'3': {'name': 'Two'}, '4': {'email': 'three@x.com'}}, 'skip': [5, 7]},
            format='json',
        )
        self.assertEqual(fixed.status_code, 200, fixed.data)
        actions = [r['action'] for r in fixed.data['rows']]
        self.assertEqual(actions, ['update', 'create', 'create', 'skip', 'create', 'skip'])
        done = self.client.post(f'/api/imports/{batch}/confirm/', {}, format='json')
        self.assertEqual(done.status_code, 200, done.data)
        self.assertEqual(done.data['result']['created'], 3)
        self.assertEqual(Employee.objects.get(company=self.company, emp_code='E3').email, 'three@x.com')
        e1 = Employee.objects.get(company=self.company, emp_code='E1')
        self.assertEqual((e1.name, e1.department), ('New Name', 'Ops'))
        self.assertTrue(Employee.objects.filter(company=self.company, emp_code='E5').exists())

    def test_plan_limit_blocks_confirm(self):
        from apps.subscription.models import Plan, Subscription

        plan = Plan.objects.create(code='one', name='One', max_employees=1)
        Subscription.objects.create(company=self.company, plan=plan, status='active')
        res = self.preview(self.client.get('/api/imports/employees/template/').content)
        self.assertTrue(res.data['over_limit'])
        done = self.client.post(f'/api/imports/{res.data["batch"]["id"]}/confirm/', {}, format='json')
        self.assertEqual(done.status_code, 400)
        self.assertEqual(Employee.objects.filter(company=self.company).count(), 0)

    def test_attendance_file_is_refused(self):
        content = xlsx([
            ['Employee Code', 'Employee Name', 'Date', 'In Time', 'Out Time'],
            ['HP1', 'Asha', '01-12-2026', '09:10', ''],
            ['HP1', 'Asha', '02-12-2026', '09:12', ''],
        ])
        res = self.preview(content)
        self.assertEqual(res.status_code, 400)
        self.assertIn('Import eSSL attendance', res.data['detail'])

    def test_parse_rejects_sheet_without_header(self):
        with self.assertRaises(emp_import.ImportFileError):
            emp_import.parse('x.xlsx', xlsx([['a', 'b'], ['1', '2']]))


class EmployeeWarningTests(TestCase):
    def test_row_warnings(self):
        company = make_company()
        client = logged_in_client(company)
        Employee.objects.create(company=company, emp_code='E1', name='Asha Verma', is_active=False)
        content = xlsx([
            ['Emp Code', 'Name', 'Phone', 'DOJ', 'Biometric ID'],
            ['E1', 'Asha Verma', '', '', '7'],           # restore
            ['E9', 'asha verma', '98765', '01-01-2099', ''],  # twin, short phone, future, no bio
        ])
        res = client.post('/api/imports/employees/preview/', {'file': SimpleUploadedFile('e.xlsx', content)})
        rows = {r['data']['emp_code']: r for r in res.data['rows']}
        self.assertEqual([w['code'] for w in rows['E1']['warnings']], ['restore'])
        self.assertEqual(rows['E1']['warnings'][0]['level'], 'info')
        codes = [w['code'] for w in rows['E9']['warnings']]
        self.assertEqual(codes, ['twin', 'future_join', 'phone', 'no_bio'])
        self.assertEqual(res.data['summary']['warnings'], 1)
