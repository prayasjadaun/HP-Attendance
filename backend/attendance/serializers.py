from rest_framework import serializers

from .models import Attendance, Employee, Holiday, Leave, LeaveType, OfficeSettings


class OfficeSettingsSerializer(serializers.ModelSerializer):
    class Meta:
        model = OfficeSettings
        fields = [
            'office_start',
            'grace_until',
            'office_end',
            'half_day_hours',
            'weekly_offs',
        ]

    def validate(self, attrs):
        start = attrs.get('office_start', self.instance and self.instance.office_start)
        grace = attrs.get('grace_until', self.instance and self.instance.grace_until)
        end = attrs.get('office_end', self.instance and self.instance.office_end)
        if not (start <= grace < end):
            raise serializers.ValidationError(
                'Timings must be: office start <= grace time < office end.'
            )
        return attrs


class EmployeeSerializer(serializers.ModelSerializer):
    class Meta:
        model = Employee
        fields = [
            'id',
            'emp_code',
            'name',
            'designation',
            'department',
            'phone',
            'email',
            'joining_date',
            'is_active',
        ]


class HolidaySerializer(serializers.ModelSerializer):
    class Meta:
        model = Holiday
        fields = ['id', 'date', 'name']


class AttendanceSerializer(serializers.ModelSerializer):
    employee_name = serializers.CharField(source='employee.name', read_only=True)
    marked_by_name = serializers.CharField(
        source='marked_by.username', read_only=True, default=None
    )
    leave_code = serializers.CharField(
        source='leave.leave_type.code', read_only=True, default=None
    )
    leave_is_half_day = serializers.BooleanField(
        source='leave.is_half_day', read_only=True, default=False
    )

    class Meta:
        model = Attendance
        fields = [
            'id',
            'employee',
            'employee_name',
            'date',
            'punch_in',
            'punch_out',
            'status',
            'is_late',
            'late_minutes',
            'worked_minutes',
            'overtime_minutes',
            'early_leave_minutes',
            'note',
            'leave',
            'leave_code',
            'leave_is_half_day',
            'marked_by_name',
            'updated_at',
        ]
        read_only_fields = [
            'leave',
            'is_late',
            'late_minutes',
            'worked_minutes',
            'overtime_minutes',
            'early_leave_minutes',
        ]


class AttendanceEditSerializer(serializers.Serializer):
    """Admin correction of a day: fix punch times or mark leave/absent."""

    punch_in = serializers.DateTimeField(required=False, allow_null=True)
    punch_out = serializers.DateTimeField(required=False, allow_null=True)
    status = serializers.ChoiceField(
        choices=['present', Attendance.STATUS_ABSENT],
        default='present',
    )
    note = serializers.CharField(required=False, allow_blank=True, max_length=255)

    def validate(self, attrs):
        if attrs['status'] == 'present':
            if not attrs.get('punch_in'):
                raise serializers.ValidationError('Punch in time is required.')
            out = attrs.get('punch_out')
            if out and out <= attrs['punch_in']:
                raise serializers.ValidationError(
                    'Punch out must be after punch in.'
                )
        return attrs


class LeaveTypeSerializer(serializers.ModelSerializer):
    class Meta:
        model = LeaveType
        fields = ['id', 'name', 'code', 'annual_quota', 'is_paid', 'is_active']

    def validate_code(self, value):
        return value.strip().upper()


class LeaveSerializer(serializers.ModelSerializer):
    employee_name = serializers.CharField(source='employee.name', read_only=True)
    employee_code = serializers.CharField(source='employee.emp_code', read_only=True)
    leave_type_code = serializers.CharField(source='leave_type.code', read_only=True)
    leave_type_name = serializers.CharField(source='leave_type.name', read_only=True)
    is_paid = serializers.BooleanField(source='leave_type.is_paid', read_only=True)
    created_by_name = serializers.CharField(
        source='created_by.username', read_only=True, default=None
    )

    class Meta:
        model = Leave
        fields = [
            'id',
            'employee',
            'employee_name',
            'employee_code',
            'leave_type',
            'leave_type_code',
            'leave_type_name',
            'is_paid',
            'start_date',
            'end_date',
            'is_half_day',
            'days',
            'reason',
            'status',
            'created_by_name',
            'created_at',
            'cancelled_at',
        ]
        read_only_fields = ['days', 'status', 'created_at', 'cancelled_at']
