from rest_framework import serializers

from apps.organization.mixins import CompanyScopedSerializer

from .models import (
    Attendance,
    AttendanceBreak,
    Employee,
    Holiday,
    Leave,
    LeaveType,
    OfficeSettings,
)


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


class EmployeeSerializer(CompanyScopedSerializer):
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
            'biometric_id',
            'is_active',
        ]

    def validate_emp_code(self, value):
        value = value.strip()
        return self._unique('emp_code', value, 'An employee with this code already exists.')

    def validate_biometric_id(self, value):
        value = (value or '').strip()
        if not value:
            return ''
        return self._unique(
            'biometric_id', value, 'Another employee already has this biometric ID.'
        )


class HolidaySerializer(CompanyScopedSerializer):
    class Meta:
        model = Holiday
        fields = ['id', 'date', 'name']

    def validate_date(self, value):
        return self._unique('date', value, 'There is already a holiday on this date.')


class AttendanceBreakSerializer(serializers.ModelSerializer):
    class Meta:
        model = AttendanceBreak
        fields = ['start', 'end', 'minutes']


class AttendanceSerializer(serializers.ModelSerializer):
    breaks = AttendanceBreakSerializer(many=True, read_only=True)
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
            'break_minutes',
            'breaks',
            'source',
            'note',
            'leave',
            'leave_code',
            'leave_is_half_day',
            'marked_by_name',
            'updated_at',
        ]
        read_only_fields = [
            'break_minutes',
            'source',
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


class LeaveTypeSerializer(CompanyScopedSerializer):
    class Meta:
        model = LeaveType
        fields = ['id', 'name', 'code', 'annual_quota', 'is_paid', 'is_wfh', 'is_active']

    def validate_code(self, value):
        value = value.strip().upper()
        return self._unique('code', value, 'A leave type with this code already exists.')

    def update(self, instance, validated_data):
        # Switching leave <-> WFH also moves the days already given.
        is_wfh = validated_data.pop('is_wfh', None)
        instance = super().update(instance, validated_data)
        if is_wfh is not None:
            from .leaves import set_type_kind

            set_type_kind(instance, is_wfh)
        return instance


class LeaveSerializer(serializers.ModelSerializer):
    employee_name = serializers.CharField(source='employee.name', read_only=True)
    employee_code = serializers.CharField(source='employee.emp_code', read_only=True)
    leave_type_code = serializers.CharField(source='leave_type.code', read_only=True)
    leave_type_name = serializers.CharField(source='leave_type.name', read_only=True)
    is_paid = serializers.BooleanField(source='leave_type.is_paid', read_only=True)
    is_wfh = serializers.BooleanField(source='leave_type.is_wfh', read_only=True)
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
            'is_wfh',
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
