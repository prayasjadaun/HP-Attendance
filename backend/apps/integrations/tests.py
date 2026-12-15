from datetime import date, datetime, time
from unittest import mock

from django.test import TestCase, override_settings
from django.utils import timezone

from apps.core.models import ApiLog
from apps.employees.models import Attendance, Employee
from apps.employees.tests import logged_in_client, make_company

from . import service
from .models import Integration, RawPunch

DAY = date(2026, 12, 14)  # Monday


def at(h, m, d=DAY):
    return timezone.make_aware(datetime.combine(d, time(h, m)))


class BuildDayTests(TestCase):
    U = 'unknown'

    def test_plain_punches_alternate(self):
        pin, pout, breaks = service.build_day(
            [(at(9, 0), self.U), (at(13, 0), self.U), (at(13, 30), self.U), (at(18, 0), self.U)]
        )
        self.assertEqual((pin, pout), (at(9, 0), at(18, 0)))
        self.assertEqual(breaks, [(at(13, 0), at(13, 30))])

    def test_odd_count_still_in_office(self):
        pin, pout, breaks = service.build_day(
            [(at(9, 0), self.U), (at(13, 0), self.U), (at(13, 30), self.U)]
        )
        self.assertIsNone(pout)
        self.assertEqual(breaks, [(at(13, 0), at(13, 30))])

    def test_two_plain_punches_are_in_and_out(self):
        pin, pout, breaks = service.build_day([(at(9, 0), self.U), (at(13, 0), self.U)])
        self.assertEqual(pout, at(13, 0))
        self.assertEqual(breaks, [])

    def test_typed_open_break(self):
        pin, pout, breaks = service.build_day([(at(9, 0), 'in'), (at(13, 0), 'break_out')])
        self.assertIsNone(pout)
        self.assertEqual(breaks, [(at(13, 0), None)])

    def test_back_after_out_becomes_break(self):
        pin, pout, breaks = service.build_day(
            [(at(9, 0), 'in'), (at(17, 0), 'out'), (at(17, 40), 'in'), (at(19, 0), 'out')]
        )
        self.assertEqual(pout, at(19, 0))
        self.assertEqual(breaks, [(at(17, 0), at(17, 40))])


@override_settings(DEBUG=True)
class IntegrationFlowTests(TestCase):
    def setUp(self):
        self.company = make_company()
        self.client = logged_in_client(self.company)
        self.emp = Employee.objects.create(
            company=self.company, emp_code='HP001', name='Asha', joining_date=date(2026, 1, 1)
        )
        res = self.client.post(
            '/api/integrations/', {'provider': 'demo', 'name': 'Office device'}, format='json'
        )
        self.assertEqual(res.status_code, 201, res.data)
        self.integ = Integration.objects.get(pk=res.data['id'])
        self.hook = f'/api/integrations/hook/{self.integ.webhook_token}/'

    def push(self, *rows):
        return self.client.post(
            self.hook,
            {'punches': [{'employee_id': e, 'at': t.isoformat(), 'type': k} for e, t, k in rows]},
            format='json',
        )

    def test_webhook_builds_day_with_break(self):
        res = self.push(
            ('HP001', at(9, 20), 'unknown'),
            ('HP001', at(13, 0), 'unknown'),
            ('HP001', at(13, 45), 'unknown'),
            ('HP001', at(18, 30), 'unknown'),
        )
        self.assertEqual(res.status_code, 200, res.data)
        self.assertEqual(res.data['new'], 4)
        a = Attendance.objects.get(employee=self.emp, date=DAY)
        self.assertEqual(a.source, 'device')
        self.assertEqual(a.status, 'late')
        self.assertEqual(a.late_minutes, 20)
        self.assertEqual(a.break_minutes, 45)
        self.assertEqual(a.worked_minutes, 9 * 60 + 10 - 45)
        self.assertEqual(a.breaks.count(), 1)
        # Same punches again: nothing new.
        again = self.push(('HP001', at(9, 20), 'unknown'))
        self.assertEqual(again.data['new'], 0)

    def test_duplicate_within_two_minutes_ignored(self):
        self.push(('HP001', at(9, 0), 'unknown'), ('HP001', at(9, 1), 'unknown'))
        a = Attendance.objects.get(employee=self.emp, date=DAY)
        self.assertIsNone(a.punch_out)

    def test_manual_day_is_not_overwritten(self):
        Attendance.objects.create(
            employee=self.emp, date=DAY, punch_in=at(10, 0), status='late', source='manual'
        )
        self.push(('HP001', at(9, 0), 'in'))
        a = Attendance.objects.get(employee=self.emp, date=DAY)
        self.assertEqual(a.punch_in, at(10, 0))
        self.assertEqual(RawPunch.objects.count(), 1)  # still stored

    def test_unmapped_then_biometric_id_links_it(self):
        res = self.push(('7', at(9, 0), 'in'))
        self.assertEqual(res.data['unmapped'], 1)
        self.assertFalse(Attendance.objects.exists())
        unmapped = self.client.get(f'/api/integrations/{self.integ.pk}/unmapped/')
        self.assertEqual(unmapped.data[0]['external_employee_id'], '7')
        res = self.client.patch(
            f'/api/employees/{self.emp.pk}/', {'biometric_id': '7'}, format='json'
        )
        self.assertEqual(res.status_code, 200, res.data)
        a = Attendance.objects.get(employee=self.emp, date=DAY)
        self.assertEqual(a.punch_in, at(9, 0))

    def test_pull_sync_with_demo_connector(self):
        fake = [
            service.Punch('HP001', at(9, 5)),
            service.Punch('HP001', at(18, 10)),
        ]
        with mock.patch(
            'apps.integrations.connectors.demo.DemoConnector.fetch_punches', return_value=fake
        ):
            res = self.client.post(f'/api/integrations/{self.integ.pk}/sync/')
        self.assertEqual(res.status_code, 200, res.data)
        self.assertEqual(res.data['new'], 2)
        self.integ.refresh_from_db()
        self.assertEqual(self.integ.last_status, 'ok')
        self.assertEqual(self.integ.last_punch_at, at(18, 10))
        a = Attendance.objects.get(employee=self.emp, date=DAY)
        self.assertEqual((a.status, a.worked_minutes), ('on_time', 545))

    def test_sync_error_is_stored(self):
        from .connectors import ConnectorError

        with mock.patch(
            'apps.integrations.connectors.demo.DemoConnector.fetch_punches',
            side_effect=ConnectorError('Vendor down'),
        ):
            res = self.client.post(f'/api/integrations/{self.integ.pk}/sync/')
        self.assertEqual(res.status_code, 502)
        self.integ.refresh_from_db()
        self.assertEqual((self.integ.last_status, self.integ.last_error), ('error', 'Vendor down'))

    def test_other_company_cannot_see_integration(self):
        other = logged_in_client(make_company('Other'), username='other')
        self.assertEqual(other.get(f'/api/integrations/{self.integ.pk}/').status_code, 404)
        self.assertEqual(other.get('/api/integrations/').data, [])

    def test_secret_config_and_hook_token_not_leaked_in_logs(self):
        self.push(('HP001', at(9, 0), 'in'))
        log = ApiLog.objects.filter(path__contains='/hook/').first()
        self.assertIsNotNone(log)
        self.assertNotIn(self.integ.webhook_token, log.path)


class CompanyIsolationTests(TestCase):
    def test_each_company_sees_only_its_employees(self):
        a, b = make_company('A'), make_company('B')
        Employee.objects.create(company=a, emp_code='E1', name='From A')
        Employee.objects.create(company=b, emp_code='E1', name='From B')  # same code ok
        client = logged_in_client(a)
        names = [e['name'] for e in client.get('/api/employees/').data]
        self.assertEqual(names, ['From A'])
        b_emp = Employee.objects.get(company=b)
        self.assertEqual(client.get(f'/api/employees/{b_emp.pk}/').status_code, 404)
        self.assertEqual(client.post(f'/api/employees/{b_emp.pk}/punch-in/').status_code, 404)

    def test_duplicate_emp_code_in_same_company_rejected(self):
        a = make_company('A')
        client = logged_in_client(a)
        self.assertEqual(client.post('/api/employees/', {'emp_code': 'X', 'name': 'One'}).status_code, 201)
        res = client.post('/api/employees/', {'emp_code': 'X', 'name': 'Two'})
        self.assertEqual(res.status_code, 400)

    def test_login_returns_company_and_password_masked_in_log(self):
        a = make_company('Acme')
        logged_in_client(a)
        log = ApiLog.objects.filter(path='/api/auth/login/').first()
        self.assertIn('***', log.request_body)
        self.assertNotIn('"pw"', log.request_body)

    def test_plan_employee_limit(self):
        from apps.subscription.models import Plan, Subscription

        a = make_company('Small')
        plan = Plan.objects.create(code='tiny', name='Tiny', max_employees=1)
        Subscription.objects.create(company=a, plan=plan, status='active')
        client = logged_in_client(a)
        res = client.post('/api/employees/', {'emp_code': '1', 'name': 'A'}, format='json')
        self.assertEqual(res.status_code, 201)
        res = client.post('/api/employees/', {'emp_code': '2', 'name': 'B'}, format='json')
        self.assertEqual(res.status_code, 403)
        self.assertIn('Tiny', res.data['detail'])
        sub = client.get('/api/subscription/').data
        self.assertEqual((sub['max_employees'], sub['active_employees']), (1, 1))

    def test_default_plans_and_biometric_feature(self):
        from apps.subscription.models import Plan, Subscription

        self.assertEqual(
            list(Plan.objects.values_list('code', flat=True)), ['starter', 'growth', 'business']
        )
        a = make_company('Shop')
        Subscription.objects.create(company=a, plan=Plan.objects.get(code='starter'), status='active')
        client = logged_in_client(a, username='shop')
        with self.settings(DEBUG=True):
            res = client.post('/api/integrations/', {'provider': 'demo'}, format='json')
        self.assertEqual(res.status_code, 403)
        self.assertIn('Starter', res.data['detail'])
        self.assertEqual(len(client.get('/api/subscription/plans/').data), 3)
