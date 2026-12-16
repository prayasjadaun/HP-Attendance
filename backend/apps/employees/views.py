from datetime import date, datetime

from django.db.models import Q
from django.http import HttpResponse
from django.shortcuts import get_object_or_404
from django.utils import timezone
from rest_framework import status, viewsets
from rest_framework.decorators import action, api_view
from rest_framework.response import Response

from apps.organization.tenancy import CompanyViewSetMixin, company_of

from . import leaves as leave_rules
from .excel import build_workbook
from .models import Attendance, Employee, Holiday, Leave, LeaveType, OfficeSettings
from .reports import MAX_RANGE_DAYS, build_report, month_bounds
from .serializers import (
    AttendanceEditSerializer,
    AttendanceSerializer,
    EmployeeSerializer,
    HolidaySerializer,
    LeaveSerializer,
    LeaveTypeSerializer,
    OfficeSettingsSerializer,
)


# --------------------------------------------------------------------------
# helpers
# --------------------------------------------------------------------------
def _parse_month(value):
    """'2026-12' -> (2026, 12). Defaults to the current month."""
    if not value:
        today = timezone.localdate()
        return today.year, today.month
    try:
        y, m = value.split('-')
        y, m = int(y), int(m)
        if not 1 <= m <= 12:
            raise ValueError
        return y, m
    except ValueError:
        return None


def _parse_date(value):
    if not value:
        return timezone.localdate()
    try:
        return date.fromisoformat(value)
    except ValueError:
        return None


def _parse_range(params):
    """?from=YYYY-MM-DD&to=YYYY-MM-DD, or ?month=YYYY-MM (default: this month).

    Returns (start, end) or a string error.
    """
    if params.get('from') or params.get('to'):
        try:
            start = date.fromisoformat(params.get('from', ''))
            end = date.fromisoformat(params.get('to', ''))
        except ValueError:
            return 'from and to must be YYYY-MM-DD.'
        if end < start:
            return 'to must be on or after from.'
        if (end - start).days + 1 > MAX_RANGE_DAYS:
            return f'Range can be at most {MAX_RANGE_DAYS} days.'
        return start, end
    parsed = _parse_month(params.get('month'))
    if parsed is None:
        return 'month must be YYYY-MM.'
    return month_bounds(*parsed)


def _bad(msg):
    return Response({'detail': msg}, status=status.HTTP_400_BAD_REQUEST)


def _punch_time(request):
    """Punch time = now, or an admin-supplied HH:MM for today (correction)."""
    raw = request.data.get('time')
    now = timezone.localtime()
    if not raw:
        return now, None
    try:
        t = datetime.strptime(raw, '%H:%M').time()
    except ValueError:
        return None, 'Time must be HH:MM.'
    value = timezone.make_aware(datetime.combine(now.date(), t))
    if value > now:
        return None, 'Punch time cannot be in the future.'
    return value, None


# --------------------------------------------------------------------------
# employees + punching
# --------------------------------------------------------------------------
class EmployeeViewSet(CompanyViewSetMixin, viewsets.ModelViewSet):
    serializer_class = EmployeeSerializer

    def get_queryset(self):
        qs = Employee.objects.filter(company=self.company)
        params = self.request.query_params
        if params.get('active', 'true') == 'true':
            qs = qs.filter(is_active=True)
        search = params.get('search')
        if search:
            qs = qs.filter(
                Q(name__icontains=search)
                | Q(emp_code__icontains=search)
                | Q(department__icontains=search)
            )
        return qs

    def destroy(self, request, *args, **kwargs):
        # Keep history: deactivate instead of deleting.
        emp = self.get_object()
        emp.is_active = False
        emp.save(update_fields=['is_active'])
        return Response(status=status.HTTP_204_NO_CONTENT)

    def perform_create(self, serializer):
        _check_employee_limit(self.company)
        emp = serializer.save(company=self.company)
        _device_ids_changed(emp)

    def perform_update(self, serializer):
        inst = serializer.instance
        if not inst.is_active and serializer.validated_data.get('is_active'):
            _check_employee_limit(self.company)  # re-activating
        before = (inst.biometric_id, inst.emp_code)
        emp = serializer.save()
        if (emp.biometric_id, emp.emp_code) != before:
            _device_ids_changed(emp)

    def _employee(self, pk):
        return get_object_or_404(Employee, pk=pk, company=self.company)

    @action(detail=True, methods=['post'], url_path='punch-in')
    def punch_in(self, request, pk=None):
        emp = self._employee(pk)
        if not emp.is_active:
            return _bad('Employee is inactive.')
        when, err = _punch_time(request)
        if err:
            return _bad(err)
        today = when.date()
        record = Attendance.objects.filter(employee=emp, date=today).first()
        if record and record.punch_in:
            return _bad(
                f'{emp.name} already punched in at '
                f'{timezone.localtime(record.punch_in):%I:%M %p}.'
            )
        if record and record.leave_id and not record.leave.is_half_day:
            if record.leave.leave_type.is_wfh:
                return _bad(
                    f'{emp.name} is working from home today. '
                    'Cancel the work from home first to punch in.'
                )
            return _bad(
                f'{emp.name} is on {record.leave.leave_type.code} leave today. '
                'Cancel the leave first to punch in.'
            )
        if record is None:
            record = Attendance(employee=emp, date=today)
        record.punch_in = when
        record.punch_out = None
        record.source = Attendance.SOURCE_MANUAL
        record.status = Attendance.STATUS_ON_TIME
        record.note = request.data.get('note', record.note) or ''
        record.marked_by = request.user
        record.recalculate()
        record.save()
        return Response(AttendanceSerializer(record).data)

    @action(detail=True, methods=['post'], url_path='punch-out')
    def punch_out(self, request, pk=None):
        emp = self._employee(pk)
        when, err = _punch_time(request)
        if err:
            return _bad(err)
        record = Attendance.objects.filter(employee=emp, date=when.date()).first()
        if record is None or record.punch_in is None:
            return _bad(f'{emp.name} has not punched in today.')
        if record.punch_out:
            return _bad(f'{emp.name} already punched out.')
        if when <= record.punch_in:
            return _bad('Punch out must be after punch in.')
        record.punch_out = when
        record.source = Attendance.SOURCE_MANUAL
        record.marked_by = request.user
        record.recalculate()
        record.save()
        return Response(AttendanceSerializer(record).data)

    @action(detail=True, methods=['get'])
    def today(self, request, pk=None):
        emp = self._employee(pk)
        record = Attendance.objects.filter(
            employee=emp, date=timezone.localdate()
        ).first()
        return Response(AttendanceSerializer(record).data if record else None)

    @action(detail=True, methods=['get'], url_path='report')
    def report(self, request, pk=None):
        emp = self._employee(pk)
        rng = _parse_range(request.query_params)
        if isinstance(rng, str):
            return _bad(rng)
        data = build_report(*rng, self.company, employees=[emp])
        row = data['employees'][0] if data['employees'] else None
        return Response(
            {
                'from': data['from'],
                'to': data['to'],
                'label': data['label'],
                'month_label': data['label'],
                'office': data['office'],
                'holidays': data['holidays'],
                'employee': EmployeeSerializer(emp).data,
                'summary': row['summary'] if row else None,
                'days': row['days'] if row else [],
            }
        )

    @action(detail=True, methods=['get'], url_path='leave-balance')
    def leave_balance(self, request, pk=None):
        emp = self._employee(pk)
        year = request.query_params.get('year')
        year = int(year) if year and year.isdigit() else timezone.localdate().year
        return Response({'year': year, 'balances': leave_rules.balance(emp, year)})

    @action(
        detail=True,
        methods=['put', 'delete'],
        url_path=r'attendance/(?P<day>\d{4}-\d{2}-\d{2})',
    )
    def attendance_day(self, request, pk=None, day=None):
        """Admin correction for any date: set times, leave, absent, or clear."""
        emp = self._employee(pk)
        the_date = _parse_date(day)
        if the_date is None:
            return _bad('Invalid date.')
        if the_date > timezone.localdate():
            return _bad('Future dates can only be set through a leave.')
        existing = (
            Attendance.objects.filter(employee=emp, date=the_date)
            .select_related('leave__leave_type')
            .first()
        )
        if existing and existing.leave_id and not existing.leave.is_half_day:
            return _bad(
                f'This day is part of a {existing.leave.leave_type.code} leave. '
                'Cancel the leave from the Leaves tab to change it.'
            )

        if request.method == 'DELETE':
            if existing:
                existing.delete()
            return Response(status=status.HTTP_204_NO_CONTENT)

        ser = AttendanceEditSerializer(data=request.data)
        ser.is_valid(raise_exception=True)
        data = ser.validated_data
        record, _ = Attendance.objects.get_or_create(
            employee=emp,
            date=the_date,
            defaults={'status': Attendance.STATUS_ABSENT},
        )
        record.marked_by = request.user
        record.source = Attendance.SOURCE_MANUAL
        record.note = data.get('note', record.note) or ''
        if data['status'] == 'present':
            for key in ('punch_in', 'punch_out'):
                value = data.get(key)
                if value and timezone.localtime(value).date() != the_date:
                    return _bad('Punch times must be on the same date.')
                if value and value > timezone.now():
                    return _bad('Punch time cannot be in the future.')
            record.punch_in = data['punch_in']
            record.punch_out = data.get('punch_out')
            record.status = Attendance.STATUS_ON_TIME
            # Keep only breaks that still sit inside the edited day.
            if record.pk:
                for b in record.breaks.all():
                    if b.start < record.punch_in or (
                        record.punch_out and (b.end or b.start) > record.punch_out
                    ):
                        b.delete()
                record.break_minutes = sum(b.minutes for b in record.breaks.all())
        else:
            record.punch_in = None
            record.punch_out = None
            record.status = data['status']
            if record.pk:
                record.breaks.all().delete()
        record.recalculate()
        record.save()
        return Response(AttendanceSerializer(record).data)


# --------------------------------------------------------------------------
# dashboard
# --------------------------------------------------------------------------
@api_view(['GET'])
def dashboard(request):
    day = _parse_date(request.query_params.get('date'))
    if day is None:
        return _bad('date must be YYYY-MM-DD.')
    company = company_of(request)
    office = OfficeSettings.load(company)
    holiday = Holiday.objects.filter(company=company, date=day).first()
    employees = [
        e
        for e in Employee.objects.filter(company=company, is_active=True)
        if e.tracking_start is None or e.tracking_start <= day
    ]
    records = {
        r.employee_id: r
        for r in Attendance.objects.filter(date=day, employee__in=employees)
        .select_related('leave__leave_type', 'marked_by')
        .prefetch_related('breaks')
    }
    stats = {
        'total': 0,
        'present': 0,
        'on_time': 0,
        'late': 0,
        'half_day': 0,
        'absent': 0,
        'leave': 0,
        'wfh': 0,
        'not_marked': 0,
        'in_office': 0,
        'punched_out': 0,
    }
    items = []
    for emp in employees:
        rec = records.get(emp.id)
        stats['total'] += 1
        if rec is None:
            stats['not_marked'] += 1
        else:
            stats[rec.status] += 1
            if rec.status in Attendance.PRESENT_STATUSES:
                stats['present'] += 1
                if rec.status == Attendance.STATUS_WFH:
                    pass  # present, but neither in the office nor left
                elif rec.punch_out:
                    stats['punched_out'] += 1
                else:
                    stats['in_office'] += 1
        items.append(
            {
                'employee': EmployeeSerializer(emp).data,
                'attendance': AttendanceSerializer(rec).data if rec else None,
            }
        )
    return Response(
        {
            'date': day.isoformat(),
            'is_today': day == timezone.localdate(),
            'holiday': holiday.name if holiday else None,
            'is_weekly_off': day.weekday() in office.weekly_off_days,
            'office': OfficeSettingsSerializer(office).data,
            'stats': stats,
            'employees': items,
        }
    )


# --------------------------------------------------------------------------
# holidays + settings
# --------------------------------------------------------------------------
class HolidayViewSet(CompanyViewSetMixin, viewsets.ModelViewSet):
    serializer_class = HolidaySerializer

    def get_queryset(self):
        qs = Holiday.objects.filter(company=self.company)
        year = self.request.query_params.get('year')
        if year and year.isdigit():
            qs = qs.filter(date__year=int(year))
        return qs


@api_view(['GET', 'PUT'])
def office_settings(request):
    office = OfficeSettings.load(company_of(request))
    if request.method == 'PUT':
        ser = OfficeSettingsSerializer(office, data=request.data, partial=True)
        ser.is_valid(raise_exception=True)
        ser.save()
    return Response(OfficeSettingsSerializer(office).data)


# --------------------------------------------------------------------------
# reports
# --------------------------------------------------------------------------
@api_view(['GET'])
def monthly_report(request):
    """Report for ?month= or ?from=&to=. Add ?days=true for day rows."""
    rng = _parse_range(request.query_params)
    if isinstance(rng, str):
        return _bad(rng)
    report = build_report(*rng, company_of(request))
    if request.query_params.get('days') != 'true':
        for row in report['employees']:
            row.pop('days')
    return Response(report)


@api_view(['GET'])
def monthly_report_export(request):
    rng = _parse_range(request.query_params)
    if isinstance(rng, str):
        return _bad(rng)
    report = build_report(*rng, company_of(request))
    content = build_workbook(report)
    filename = f'attendance_{rng[0]:%Y%m%d}_{rng[1]:%Y%m%d}.xlsx'
    response = HttpResponse(
        content,
        content_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    )
    response['Content-Disposition'] = f'attachment; filename="{filename}"'
    return response


# --------------------------------------------------------------------------
# leaves
# --------------------------------------------------------------------------
class LeaveTypeViewSet(CompanyViewSetMixin, viewsets.ModelViewSet):
    serializer_class = LeaveTypeSerializer

    def get_queryset(self):
        return LeaveType.objects.filter(company=self.company)

    def destroy(self, request, *args, **kwargs):
        # Deleted for good, with its leaves (punched days are kept).
        leave_rules.delete_leave_type(self.get_object())
        return Response(status=status.HTTP_204_NO_CONTENT)


def _leave_input(data, company):
    """Parse employee/type/dates from request data, or return an error."""
    emp = Employee.objects.filter(
        company=company, pk=data.get('employee'), is_active=True
    ).first()
    if emp is None:
        return 'Choose an active employee.'
    lt = LeaveType.objects.filter(company=company, pk=data.get('leave_type')).first()
    if lt is None:
        return 'Choose a leave type.'
    try:
        start = date.fromisoformat(str(data.get('start_date', '')))
        end = date.fromisoformat(str(data.get('end_date') or data.get('start_date')))
    except ValueError:
        return 'Dates must be YYYY-MM-DD.'
    half = str(data.get('is_half_day', '')).lower() in ('true', '1')
    return emp, lt, start, end, half


class LeaveViewSet(viewsets.ReadOnlyModelViewSet):
    """List / create / cancel leaves. Leaves are never edited: cancel and redo."""

    serializer_class = LeaveSerializer

    def get_queryset(self):
        qs = Leave.objects.filter(employee__company=company_of(self.request)).select_related(
            'employee', 'leave_type', 'created_by'
        )
        p = self.request.query_params
        if p.get('employee'):
            qs = qs.filter(employee_id=p['employee'])
        if p.get('status'):
            qs = qs.filter(status=p['status'])
        if p.get('year', '').isdigit():
            qs = qs.filter(start_date__year=int(p['year']))
        start = _parse_date(p['from']) if p.get('from') else None
        end = _parse_date(p['to']) if p.get('to') else None
        if start:
            qs = qs.filter(end_date__gte=start)
        if end:
            qs = qs.filter(start_date__lte=end)
        return qs

    def create(self, request):
        parsed = _leave_input(request.data, company_of(request))
        if isinstance(parsed, str):
            return _bad(parsed)
        emp, lt, start, end, half = parsed
        try:
            leave = leave_rules.create_leave(
                emp, lt, start, end, half, (request.data.get('reason') or '').strip(), request.user
            )
        except leave_rules.LeaveError as e:
            return _bad(str(e))
        return Response(LeaveSerializer(leave).data, status=status.HTTP_201_CREATED)

    @action(detail=False, methods=['post'])
    def preview(self, request):
        parsed = _leave_input(request.data, company_of(request))
        if isinstance(parsed, str):
            return _bad(parsed)
        emp, lt, start, end, half = parsed
        try:
            info = leave_rules.preview(emp, lt, start, end, half)
        except leave_rules.LeaveError as e:
            return _bad(str(e))
        return Response(
            {
                'days': float(info['days']),
                'dates': [d.isoformat() for d in info['dates']],
                'remaining_before': None
                if info['remaining_before'] is None
                else float(info['remaining_before']),
                'remaining_after': None
                if info['remaining_after'] is None
                else float(info['remaining_after']),
            }
        )

    @action(detail=False, methods=['post'])
    def bulk(self, request):
        """Same leave for many employees at once.

        Body: employees=[ids], leave_type, start_date, end_date, is_half_day,
        reason, dry_run. Each employee is checked and saved on its own, so one
        employee's clash or low balance does not block the others. With
        dry_run=true nothing is saved (preview for every employee).
        """
        data = request.data
        ids = data.get('employees') or []
        if not isinstance(ids, list) or not ids:
            return _bad('Choose at least one employee.')
        try:
            ids = list(dict.fromkeys(int(i) for i in ids))
        except (TypeError, ValueError):
            return _bad('Invalid employee list.')
        if len(ids) > 500:
            return _bad('Too many employees in one request.')
        company = company_of(request)
        lt = LeaveType.objects.filter(company=company, pk=data.get('leave_type')).first()
        if lt is None:
            return _bad('Choose a leave type.')
        try:
            start = date.fromisoformat(str(data.get('start_date', '')))
            end = date.fromisoformat(str(data.get('end_date') or data.get('start_date')))
        except ValueError:
            return _bad('Dates must be YYYY-MM-DD.')
        half = str(data.get('is_half_day', '')).lower() in ('true', '1')
        dry_run = str(data.get('dry_run', '')).lower() in ('true', '1')
        reason = (data.get('reason') or '').strip()

        employees = {
            e.pk: e
            for e in Employee.objects.filter(company=company, pk__in=ids, is_active=True)
        }
        results = []
        for emp_id in ids:
            emp = employees.get(emp_id)
            row = {'employee': emp_id, 'name': emp.name if emp else '', 'emp_code': emp.emp_code if emp else ''}
            if emp is None:
                results.append({**row, 'ok': False, 'error': 'Employee not found or inactive.'})
                continue
            try:
                if dry_run:
                    info = leave_rules.preview(emp, lt, start, end, half)
                    days = info['days']
                    remaining = info['remaining_after']
                    leave_id = None
                else:
                    leave = leave_rules.create_leave(emp, lt, start, end, half, reason, request.user)
                    days = leave.days
                    remaining = None
                    leave_id = leave.pk
            except leave_rules.LeaveError as e:
                results.append({**row, 'ok': False, 'error': str(e)})
                continue
            results.append(
                {
                    **row,
                    'ok': True,
                    'days': float(days),
                    'remaining_after': None if remaining is None else float(remaining),
                    'leave': leave_id,
                }
            )
        ok = sum(1 for r in results if r['ok'])
        return Response(
            {'dry_run': dry_run, 'ok_count': ok, 'failed_count': len(results) - ok, 'results': results},
            status=status.HTTP_200_OK if dry_run or ok == 0 else status.HTTP_201_CREATED,
        )

    @action(detail=True, methods=['post'])
    def cancel(self, request, pk=None):
        leave = self.get_object()
        try:
            leave_rules.cancel_leave(leave)
        except leave_rules.LeaveError as e:
            return _bad(str(e))
        return Response(LeaveSerializer(leave).data)


def _check_employee_limit(company):
    from rest_framework.exceptions import PermissionDenied

    from apps.subscription.services import LimitReached, check_employee_limit

    try:
        check_employee_limit(company)
    except LimitReached as e:
        raise PermissionDenied(str(e)) from e  # {"detail": "..."}


def _device_ids_changed(employee):
    """An employee's biometric ID / code changed: claim any device punches
    that were waiting for this ID and rebuild those days."""
    from apps.integrations.service import remap_employee

    remap_employee(employee)
