from datetime import date, datetime, time
from unittest import mock

from django.contrib.auth import get_user_model
from django.test import TestCase
from django.utils import timezone
from rest_framework.test import APIClient

from apps.organization.models import CompanyMember
from apps.organization.services import create_company

from .models import Attendance, Employee, Holiday, Leave


def aware(d, h, m):
    return timezone.make_aware(datetime.combine(d, time(h, m)))


def make_company(name='Test Co'):
    return create_company(name, trial=False)


def logged_in_client(company, username='admin'):
    user = get_user_model().objects.create_user(username, '', 'pw')
    CompanyMember.objects.create(user=user, company=company, role='owner')
    client = APIClient()
    res = client.post(
        '/api/auth/login/', {'username': username, 'password': 'pw'}, format='json'
    )
    client.credentials(HTTP_AUTHORIZATION='Token ' + res.data['token'])
    return client


class LateRuleTests(TestCase):
    def setUp(self):
        self.company = make_company()
        self.emp = Employee.objects.create(company=self.company, emp_code='E1', name='Test')
        self.day = date(2026, 12, 14)

    def make(self, h, m, out=None):
        a = Attendance(
            employee=self.emp,
            date=self.day,
            punch_in=aware(self.day, h, m),
            punch_out=aware(self.day, *out) if out else None,
            status='on_time',
        )
        a.recalculate()
        return a

    def test_before_grace_is_on_time(self):
        a = self.make(9, 10)
        self.assertEqual(a.status, 'on_time')
        self.assertFalse(a.is_late)

    def test_exactly_grace_is_on_time(self):
        self.assertEqual(self.make(9, 15).status, 'on_time')

    def test_after_grace_is_late_counted_from_9(self):
        a = self.make(9, 16)
        self.assertEqual(a.status, 'late')
        self.assertEqual(a.late_minutes, 16)

    def test_worked_and_overtime(self):
        a = self.make(9, 0, out=(19, 30))
        self.assertEqual(a.worked_minutes, 630)
        self.assertEqual(a.overtime_minutes, 90)
        self.assertEqual(a.early_leave_minutes, 0)

    def test_short_day_is_half_day(self):
        a = self.make(9, 0, out=(12, 0))
        self.assertEqual(a.status, 'half_day')
        self.assertEqual(a.early_leave_minutes, 360)


class ApiTests(TestCase):
    def setUp(self):
        get_user_model().objects.create_user('staff', '', 'pw')  # no company
        self.company = make_company()
        self.client = logged_in_client(self.company)
        self.emp = Employee.objects.create(
            company=self.company, emp_code='E1', name='Test', joining_date=date(2026, 1, 1)
        )

    def test_non_admin_cannot_login(self):
        res = APIClient().post('/api/auth/login/', {'username': 'staff', 'password': 'pw'})
        self.assertEqual(res.status_code, 403)

    def test_punch_flow(self):
        now = aware(date(2026, 12, 14), 9, 20)
        with mock.patch('django.utils.timezone.now', return_value=now):
            res = self.client.post(f'/api/employees/{self.emp.id}/punch-in/')
            self.assertEqual(res.status_code, 200, res.data)
            self.assertEqual(res.data['status'], 'late')
            self.assertEqual(res.data['late_minutes'], 20)
            again = self.client.post(f'/api/employees/{self.emp.id}/punch-in/')
            self.assertEqual(again.status_code, 400)
        later = aware(date(2026, 12, 14), 18, 30)
        with mock.patch('django.utils.timezone.now', return_value=later):
            res = self.client.post(f'/api/employees/{self.emp.id}/punch-out/')
            self.assertEqual(res.status_code, 200, res.data)
            self.assertEqual(res.data['worked_minutes'], 550)
            self.assertEqual(res.data['overtime_minutes'], 30)

    def test_monthly_report_counts(self):
        Holiday.objects.create(company=self.company, date=date(2026, 11, 3), name='Fest')
        Attendance.objects.create(
            employee=self.emp, date=date(2026, 11, 2), status='late',
            punch_in=aware(date(2026, 11, 2), 9, 30),
            punch_out=aware(date(2026, 11, 2), 18, 0), late_minutes=30,
            worked_minutes=510,
        )
        Attendance.objects.create(employee=self.emp, date=date(2026, 11, 4), status='leave')
        res = self.client.get('/api/reports/monthly/?month=2026-11')
        s = res.data['employees'][0]['summary']
        self.assertEqual(s['late'], 1)
        self.assertEqual(s['leave'], 1)
        self.assertEqual(s['holiday'], 1)
        self.assertEqual(s['weekly_off'], 5)  # Sundays in Nov 2026
        # 30 days - 5 Sundays - 1 holiday = 24 working; 1 late + 1 leave + 22 absent
        self.assertEqual(s['absent'], 22)
        self.assertEqual(s['working_days'], 24)
        self.assertEqual(s['total_worked_minutes'], 510)

    def test_export_returns_xlsx(self):
        res = self.client.get('/api/reports/monthly/export/?month=2026-11')
        self.assertEqual(res.status_code, 200)
        self.assertTrue(res.content.startswith(b'PK'))

    def test_new_employee_not_absent_before_added(self):
        Employee.objects.create(company=self.company, emp_code='E2', name='New')  # added "today"
        with mock.patch('django.utils.timezone.localdate', return_value=date.today()):
            res = self.client.get('/api/reports/monthly/?month=2020-01')
        names = [r['employee']['name'] for r in res.data['employees']]
        self.assertNotIn('New', names)


class LeaveTests(TestCase):
    """Dec 2026: 13th and 20th are Sundays."""

    def setUp(self):
        from .models import LeaveType

        self.company = make_company()
        self.client = logged_in_client(self.company)
        self.emp = Employee.objects.create(
            company=self.company, emp_code='E1', name='Test', joining_date=date(2026, 1, 1)
        )
        self.cl = LeaveType.objects.get(company=self.company, code='CL')  # 12 / year, from migration
        Holiday.objects.create(company=self.company, date=date(2026, 12, 25), name='Christmas')

    def apply(self, start, end=None, half=False, lt=None):
        return self.client.post('/api/leaves/', {
            'employee': self.emp.id,
            'leave_type': (lt or self.cl).id,
            'start_date': start,
            'end_date': end or start,
            'is_half_day': half,
            'reason': 'Family',
        })

    def test_leave_skips_weekly_off_and_holiday(self):
        # 24 (Thu), 25 holiday, 26 (Sat), 27 Sunday, 28 (Mon) -> 3 days
        res = self.apply('2026-12-24', '2026-12-28')
        self.assertEqual(res.status_code, 201, res.data)
        self.assertEqual(float(res.data['days']), 3)
        statuses = dict(
            Attendance.objects.filter(employee=self.emp).values_list('date', 'status')
        )
        self.assertEqual(len(statuses), 3)
        self.assertNotIn(date(2026, 12, 25), statuses)
        bal = self.client.get(f'/api/employees/{self.emp.id}/leave-balance/?year=2026')
        cl = [b for b in bal.data['balances'] if b['code'] == 'CL'][0]
        self.assertEqual(cl['remaining'], 9)

    def test_overlap_and_balance_rejected(self):
        self.assertEqual(self.apply('2026-12-01').status_code, 201)
        self.assertEqual(self.apply('2026-12-01').status_code, 400)
        res = self.apply('2026-11-02', '2026-11-30')  # 25 working days > 11 left
        self.assertEqual(res.status_code, 400)
        self.assertIn('balance', res.data['detail'])

    def test_bulk_leave_per_employee_results(self):
        other = Employee.objects.create(company=self.company, emp_code='E2', name='Other', joining_date=date(2026, 1, 1))
        self.assertEqual(self.apply('2026-12-24').status_code, 201)  # E1 already on leave
        body = {
            'employees': [self.emp.id, other.id],
            'leave_type': self.cl.id,
            'start_date': '2026-12-24',
            'end_date': '2026-12-24',
            'reason': 'Trip',
        }
        dry = self.client.post('/api/leaves/bulk/', {**body, 'dry_run': True}, format='json')
        self.assertEqual(dry.status_code, 200, dry.data)
        self.assertEqual((dry.data['ok_count'], dry.data['failed_count']), (1, 1))
        self.assertFalse(Leave.objects.filter(employee=other).exists())
        res = self.client.post('/api/leaves/bulk/', body, format='json')
        self.assertEqual(res.status_code, 201, res.data)
        by_emp = {r['employee']: r for r in res.data['results']}
        self.assertFalse(by_emp[self.emp.id]['ok'])
        self.assertTrue(by_emp[other.id]['ok'])
        self.assertEqual(Leave.objects.filter(employee=other).count(), 1)

    def test_cancel_restores_balance_and_days(self):
        leave_id = self.apply('2026-12-01', '2026-12-02').data['id']
        res = self.client.post(f'/api/leaves/{leave_id}/cancel/')
        self.assertEqual(res.data['status'], 'cancelled')
        self.assertFalse(Attendance.objects.filter(employee=self.emp).exists())

    def test_cannot_punch_in_on_full_leave_but_can_on_half(self):
        now = aware(date(2026, 12, 14), 9, 5)
        self.apply('2026-12-14')
        with mock.patch('django.utils.timezone.now', return_value=now):
            res = self.client.post(f'/api/employees/{self.emp.id}/punch-in/')
        self.assertEqual(res.status_code, 400)
        Attendance.objects.all().delete()
        from .models import Leave
        Leave.objects.all().delete()
        self.apply('2026-12-14', half=True)
        with mock.patch('django.utils.timezone.now', return_value=now):
            res = self.client.post(f'/api/employees/{self.emp.id}/punch-in/')
        self.assertEqual(res.status_code, 200, res.data)
        self.assertEqual(res.data['leave_code'], 'CL')

    def test_range_report_counts_leave_days(self):
        self.apply('2026-12-14', half=True)
        self.apply('2026-12-15')
        res = self.client.get('/api/reports/?from=2026-12-14&to=2026-12-15&days=true')
        s = res.data['employees'][0]['summary']
        self.assertEqual(s['leave_days'], 1.5)
        self.assertEqual(s['leave_by_type'], {'CL': 1.5})
        self.assertEqual(res.data['label'], '14 Dec - 15 Dec 2026')

    def test_wfh_counts_as_present_not_leave(self):
        from .models import LeaveType

        wfh = LeaveType.objects.get(company=self.company, is_wfh=True)
        self.assertEqual(wfh.code, 'WFH')
        self.assertEqual(self.apply('2026-12-14', half=True, lt=wfh).status_code, 400)
        res = self.apply('2026-12-14', '2026-12-15', lt=wfh)
        self.assertEqual(res.status_code, 201, res.data)
        self.assertTrue(res.data['is_wfh'])
        self.assertEqual(
            set(Attendance.objects.filter(employee=self.emp).values_list('status', flat=True)),
            {'wfh'},
        )
        # CL balance untouched, WFH has no quota
        bal = self.client.get(f'/api/employees/{self.emp.id}/leave-balance/?year=2026')
        by_code = {b['code']: b for b in bal.data['balances']}
        self.assertEqual(by_code['CL']['remaining'], 12)
        self.assertEqual(by_code['WFH']['used'], 2)
        self.assertTrue(by_code['WFH']['is_wfh'])

        rep = self.client.get('/api/reports/?from=2026-12-14&to=2026-12-15&days=true')
        s = rep.data['employees'][0]['summary']
        self.assertEqual((s['wfh'], s['present'], s['leave'], s['leave_days']), (2, 2, 0, 0))
        self.assertEqual(s['attendance_percent'], 100)

        dash = self.client.get('/api/dashboard/?date=2026-12-14')
        self.assertEqual(dash.data['stats']['wfh'], 1)
        self.assertEqual(dash.data['stats']['present'], 1)
        self.assertEqual(dash.data['stats']['in_office'], 0)

        now = aware(date(2026, 12, 14), 9, 5)
        with mock.patch('django.utils.timezone.now', return_value=now):
            res = self.client.post(f'/api/employees/{self.emp.id}/punch-in/')
        self.assertEqual(res.status_code, 400)
        self.assertIn('working from home', res.data['detail'])

        self.client.post(f'/api/leaves/{Leave.objects.get().id}/cancel/')
        self.assertFalse(Attendance.objects.filter(employee=self.emp).exists())


class PunchEditTests(TestCase):
    def setUp(self):
        self.company = make_company()
        self.client = logged_in_client(self.company)
        self.emp = Employee.objects.create(company=self.company, emp_code='E1', name='T', joining_date=date(2026, 1, 1))

    def test_edit_punch_in_recomputes_late(self):
        now = aware(date(2026, 12, 14), 11, 0)
        with mock.patch('django.utils.timezone.now', return_value=now):
            self.client.post(f'/api/employees/{self.emp.id}/punch-in/', {'time': '09:40'})
            res = self.client.put(
                f'/api/employees/{self.emp.id}/attendance/2026-12-14/',
                {'status': 'present', 'punch_in': aware(date(2026, 12, 14), 9, 10).isoformat()},
                format='json',
            )
            self.assertEqual(res.status_code, 200, res.data)
            self.assertEqual(res.data['status'], 'on_time')
            future = self.client.put(
                f'/api/employees/{self.emp.id}/attendance/2026-12-14/',
                {'status': 'present', 'punch_in': aware(date(2026, 12, 14), 12, 0).isoformat()},
                format='json',
            )
            self.assertEqual(future.status_code, 400)


class AutoCheckoutTests(TestCase):
    def test_open_punch_closed_at_office_end(self):
        from . import auto_checkout

        tz = timezone.get_current_timezone()
        emp = Employee.objects.create(company=make_company(), emp_code='A1', name='Auto', joining_date=date(2026, 1, 1))
        a = Attendance.objects.create(
            employee=emp, date=date(2026, 12, 9),
            punch_in=timezone.make_aware(datetime(2026, 12, 9, 9, 20), tz), status='late',
        )
        # Same day, before 18:00: stays open.
        self.assertEqual(auto_checkout.run(timezone.make_aware(datetime(2026, 12, 9, 17, 0), tz)), 0)
        # After 18:00: closed at exactly 18:00.
        self.assertEqual(auto_checkout.run(timezone.make_aware(datetime(2026, 12, 9, 18, 5), tz)), 1)
        a.refresh_from_db()
        self.assertEqual(timezone.localtime(a.punch_out, tz).time(), time(18, 0))
        self.assertEqual(a.worked_minutes, 520)
        self.assertEqual(a.status, 'late')


class LeaveTypeManageTests(TestCase):
    def setUp(self):
        from .models import LeaveType

        self.company = make_company()
        self.client = logged_in_client(self.company)
        self.emp = Employee.objects.create(
            company=self.company, emp_code='E1', name='Test', joining_date=date(2026, 1, 1)
        )
        # A custom WFH type made before the WFH kind existed.
        LeaveType.objects.filter(company=self.company, is_wfh=True).delete()
        self.lt = LeaveType.objects.create(company=self.company, name='Home', code='HOME')

    def give(self, day):
        return self.client.post('/api/leaves/', {
            'employee': self.emp.id, 'leave_type': self.lt.id,
            'start_date': day, 'end_date': day,
        })

    def test_switch_used_type_to_wfh_moves_days(self):
        self.assertEqual(self.give('2026-12-14').status_code, 201)
        res = self.client.patch(f'/api/leave-types/{self.lt.id}/', {'is_wfh': True}, format='json')
        self.assertEqual(res.status_code, 200, res.data)
        self.assertEqual(Attendance.objects.get(employee=self.emp).status, 'wfh')
        self.client.patch(f'/api/leave-types/{self.lt.id}/', {'is_wfh': False}, format='json')
        self.assertEqual(Attendance.objects.get(employee=self.emp).status, 'leave')

    def test_delete_used_type_removes_it_and_its_days(self):
        from .models import LeaveType

        self.give('2026-12-14')
        punched = Attendance.objects.create(
            employee=self.emp, date=date(2026, 12, 15), status='on_time',
            punch_in=aware(date(2026, 12, 15), 9, 0),
        )
        Leave.objects.filter(leave_type=self.lt).update(end_date=date(2026, 12, 15))
        punched.leave = Leave.objects.get()
        punched.save()
        res = self.client.delete(f'/api/leave-types/{self.lt.id}/')
        self.assertEqual(res.status_code, 204)
        self.assertFalse(LeaveType.objects.filter(pk=self.lt.id).exists())
        self.assertFalse(Leave.objects.exists())
        punched.refresh_from_db()
        self.assertIsNone(punched.leave_id)
        self.assertEqual(Attendance.objects.count(), 1)
