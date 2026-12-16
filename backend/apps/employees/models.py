from datetime import datetime, time

from django.conf import settings
from django.db import models
from django.db.models import Q
from django.utils import timezone

from apps.organization.models import Company

DEFAULT_LEAVE_TYPES = [
    ('Casual Leave', 'CL', 12, True),
    ('Sick Leave', 'SL', 6, True),
    ('Earned Leave', 'EL', 15, True),
    ('Leave Without Pay', 'LWP', None, False),
]
# Work from home is given like a leave, but the day counts as present.
DEFAULT_WFH_TYPE = ('Work From Home', 'WFH')


def setup_company_defaults(company):
    """Office settings + default leave types for a new company."""
    OfficeSettings.objects.get_or_create(company=company)
    for name, code, quota, paid in DEFAULT_LEAVE_TYPES:
        LeaveType.objects.get_or_create(
            company=company,
            code=code,
            defaults={'name': name, 'annual_quota': quota, 'is_paid': paid},
        )
    ensure_wfh_type(company)


def ensure_wfh_type(company):
    if LeaveType.objects.filter(company=company, is_wfh=True).exists():
        return
    name, code = DEFAULT_WFH_TYPE
    if LeaveType.objects.filter(company=company, code=code).exists():
        return  # the code is taken by a custom type; admin can add one
    LeaveType.objects.create(
        company=company, name=name, code=code, annual_quota=None, is_paid=True, is_wfh=True
    )


class OfficeSettings(models.Model):
    """Office timing rules, one row per company."""

    company = models.OneToOneField(
        Company, on_delete=models.CASCADE, related_name='office_settings'
    )

    office_start = models.TimeField(default=time(9, 0))
    grace_until = models.TimeField(
        default=time(9, 15),
        help_text='Punch-in after this time is marked late.',
    )
    office_end = models.TimeField(default=time(18, 0))
    half_day_hours = models.DecimalField(
        max_digits=4,
        decimal_places=2,
        default=4.5,
        help_text='Worked less than this many hours = half day.',
    )
    # Python weekday numbers, comma separated (Mon=0 ... Sun=6).
    weekly_offs = models.CharField(max_length=20, default='6')

    class Meta:
        verbose_name_plural = 'Office settings'

    def __str__(self):
        return f'Office settings ({self.company})'

    @classmethod
    def load(cls, company):
        obj, _ = cls.objects.get_or_create(company=company)
        return obj

    @property
    def weekly_off_days(self):
        return {int(d) for d in self.weekly_offs.split(',') if d.strip() != ''}

    @property
    def shift_minutes(self):
        start = datetime.combine(datetime.min, self.office_start)
        end = datetime.combine(datetime.min, self.office_end)
        return int((end - start).total_seconds() // 60)


class Employee(models.Model):
    company = models.ForeignKey(Company, on_delete=models.CASCADE, related_name='employees')
    emp_code = models.CharField(max_length=20)
    name = models.CharField(max_length=120)
    designation = models.CharField(max_length=120, blank=True)
    department = models.CharField(max_length=120, blank=True)
    phone = models.CharField(max_length=20, blank=True)
    email = models.EmailField(blank=True)
    joining_date = models.DateField(null=True, blank=True)
    # The employee's ID on the company's biometric / face device system.
    # Empty = match device punches by emp_code.
    biometric_id = models.CharField(max_length=50, blank=True)
    is_active = models.BooleanField(default=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['name']
        constraints = [
            models.UniqueConstraint(
                fields=['company', 'emp_code'], name='unique_company_emp_code'
            ),
            models.UniqueConstraint(
                fields=['company', 'biometric_id'],
                condition=~Q(biometric_id=''),
                name='unique_company_biometric_id',
            ),
        ]

    def __str__(self):
        return f'{self.name} ({self.emp_code})'

    @property
    def tracking_start(self):
        """First day attendance is expected: joining date, else the day added."""
        if self.joining_date:
            return self.joining_date
        return timezone.localdate(self.created_at) if self.created_at else None


class Holiday(models.Model):
    company = models.ForeignKey(Company, on_delete=models.CASCADE, related_name='holidays')
    date = models.DateField()
    name = models.CharField(max_length=120)

    class Meta:
        ordering = ['date']
        constraints = [
            models.UniqueConstraint(fields=['company', 'date'], name='unique_company_holiday')
        ]

    def __str__(self):
        return f'{self.date} - {self.name}'


class Attendance(models.Model):
    STATUS_ON_TIME = 'on_time'
    STATUS_LATE = 'late'
    STATUS_HALF_DAY = 'half_day'
    STATUS_ABSENT = 'absent'
    STATUS_LEAVE = 'leave'
    STATUS_WFH = 'wfh'
    STATUS_CHOICES = [
        (STATUS_ON_TIME, 'On time'),
        (STATUS_LATE, 'Late'),
        (STATUS_HALF_DAY, 'Half day'),
        (STATUS_ABSENT, 'Absent'),
        (STATUS_LEAVE, 'Leave'),
        (STATUS_WFH, 'Work from home'),
    ]
    PRESENT_STATUSES = {STATUS_ON_TIME, STATUS_LATE, STATUS_HALF_DAY, STATUS_WFH}
    # Days with no punches of their own (worked time etc. stay at zero).
    NO_PUNCH_STATUSES = {STATUS_ABSENT, STATUS_LEAVE, STATUS_WFH}

    SOURCE_MANUAL = 'manual'
    SOURCE_DEVICE = 'device'
    SOURCE_CHOICES = [
        (SOURCE_MANUAL, 'Marked in app'),
        (SOURCE_DEVICE, 'Biometric device'),
    ]

    employee = models.ForeignKey(
        Employee, on_delete=models.CASCADE, related_name='attendances'
    )
    date = models.DateField()
    punch_in = models.DateTimeField(null=True, blank=True)
    punch_out = models.DateTimeField(null=True, blank=True)
    status = models.CharField(max_length=12, choices=STATUS_CHOICES)
    is_late = models.BooleanField(default=False)
    late_minutes = models.PositiveIntegerField(default=0)
    worked_minutes = models.PositiveIntegerField(default=0)
    overtime_minutes = models.PositiveIntegerField(default=0)
    early_leave_minutes = models.PositiveIntegerField(default=0)
    # Sum of the day's AttendanceBreak rows; taken off worked time.
    break_minutes = models.PositiveIntegerField(default=0)
    source = models.CharField(max_length=10, choices=SOURCE_CHOICES, default=SOURCE_MANUAL)
    note = models.CharField(max_length=255, blank=True)
    leave = models.ForeignKey(
        'Leave',
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='attendance_days',
    )
    marked_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
    )
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ['-date']
        constraints = [
            models.UniqueConstraint(
                fields=['employee', 'date'], name='unique_employee_day'
            )
        ]

    def __str__(self):
        return f'{self.employee.name} {self.date} {self.status}'

    def recalculate(self, office=None):
        """Derive late / worked / overtime / status from the punch times."""
        if self.status in self.NO_PUNCH_STATUSES:
            self.is_late = False
            self.late_minutes = 0
            self.worked_minutes = 0
            self.overtime_minutes = 0
            self.early_leave_minutes = 0
            self.break_minutes = 0
            return
        if self.punch_in is None:
            return

        office = office or OfficeSettings.load(self.employee.company)
        tz = timezone.get_current_timezone()
        punch_in = timezone.localtime(self.punch_in, tz)
        start = timezone.make_aware(datetime.combine(self.date, office.office_start), tz)
        grace = timezone.make_aware(datetime.combine(self.date, office.grace_until), tz)
        end = timezone.make_aware(datetime.combine(self.date, office.office_end), tz)

        self.is_late = punch_in > grace
        self.late_minutes = (
            int((punch_in - start).total_seconds() // 60) if self.is_late else 0
        )

        if self.punch_out:
            punch_out = timezone.localtime(self.punch_out, tz)
            self.worked_minutes = max(
                0,
                int((punch_out - punch_in).total_seconds() // 60) - self.break_minutes,
            )
            self.overtime_minutes = max(
                0, int((punch_out - end).total_seconds() // 60)
            )
            self.early_leave_minutes = max(
                0, int((end - punch_out).total_seconds() // 60)
            )
            half_day_minutes = float(office.half_day_hours) * 60
            if self.worked_minutes < half_day_minutes:
                self.status = self.STATUS_HALF_DAY
                return
        else:
            self.worked_minutes = 0
            self.overtime_minutes = 0
            self.early_leave_minutes = 0

        self.status = self.STATUS_LATE if self.is_late else self.STATUS_ON_TIME


class AttendanceBreak(models.Model):
    """One break inside a day (break out -> break in). end is empty while the
    employee is still on the break."""

    attendance = models.ForeignKey(Attendance, on_delete=models.CASCADE, related_name='breaks')
    start = models.DateTimeField()
    end = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ['start']

    def __str__(self):
        return f'{self.attendance} break {self.start:%H:%M}'

    @property
    def minutes(self):
        if self.end is None:
            return 0
        return max(0, int((self.end - self.start).total_seconds() // 60))


class LeaveType(models.Model):
    company = models.ForeignKey(Company, on_delete=models.CASCADE, related_name='leave_types')
    name = models.CharField(max_length=60)
    code = models.CharField(max_length=8)
    annual_quota = models.DecimalField(
        max_digits=5,
        decimal_places=1,
        null=True,
        blank=True,
        help_text='Days per calendar year. Empty = no limit.',
    )
    is_paid = models.BooleanField(default=True)
    # Work from home: the days count as present, not as leave.
    is_wfh = models.BooleanField(default=False)
    is_active = models.BooleanField(default=True)

    class Meta:
        ordering = ['id']
        constraints = [
            models.UniqueConstraint(fields=['company', 'code'], name='unique_company_leave_code')
        ]

    def __str__(self):
        return f'{self.name} ({self.code})'


class Leave(models.Model):
    STATUS_APPROVED = 'approved'
    STATUS_CANCELLED = 'cancelled'
    STATUS_CHOICES = [
        (STATUS_APPROVED, 'Approved'),
        (STATUS_CANCELLED, 'Cancelled'),
    ]

    employee = models.ForeignKey(
        Employee, on_delete=models.CASCADE, related_name='leaves'
    )
    leave_type = models.ForeignKey(
        LeaveType, on_delete=models.PROTECT, related_name='leaves'
    )
    start_date = models.DateField()
    end_date = models.DateField()
    is_half_day = models.BooleanField(default=False)
    days = models.DecimalField(max_digits=5, decimal_places=1)
    reason = models.CharField(max_length=255, blank=True)
    status = models.CharField(
        max_length=10, choices=STATUS_CHOICES, default=STATUS_APPROVED
    )
    created_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
    )
    created_at = models.DateTimeField(auto_now_add=True)
    cancelled_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ['-start_date', '-id']

    def __str__(self):
        return f'{self.employee.name} {self.leave_type.code} {self.start_date}..{self.end_date}'
