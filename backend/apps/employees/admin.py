from django.contrib import admin

from .models import (
    Attendance,
    AttendanceBreak,
    Employee,
    Holiday,
    Leave,
    LeaveType,
    OfficeSettings,
)


@admin.register(Employee)
class EmployeeAdmin(admin.ModelAdmin):
    list_display = ['emp_code', 'name', 'company', 'designation', 'department', 'biometric_id', 'is_active']
    list_filter = ['company', 'is_active', 'department']
    search_fields = ['name', 'emp_code', 'biometric_id']


class AttendanceBreakInline(admin.TabularInline):
    model = AttendanceBreak
    extra = 0


@admin.register(Attendance)
class AttendanceAdmin(admin.ModelAdmin):
    list_display = ['employee', 'date', 'status', 'source', 'punch_in', 'punch_out', 'late_minutes', 'break_minutes', 'worked_minutes']
    list_filter = ['employee__company', 'status', 'source', 'date']
    search_fields = ['employee__name', 'employee__emp_code']
    date_hierarchy = 'date'
    inlines = [AttendanceBreakInline]

    def save_model(self, request, obj, form, change):
        obj.recalculate()
        super().save_model(request, obj, form, change)


@admin.register(Holiday)
class HolidayAdmin(admin.ModelAdmin):
    list_display = ['date', 'name', 'company']
    list_filter = ['company']


@admin.register(OfficeSettings)
class OfficeSettingsAdmin(admin.ModelAdmin):
    list_display = ['company', 'office_start', 'grace_until', 'office_end']


@admin.register(LeaveType)
class LeaveTypeAdmin(admin.ModelAdmin):
    list_display = ['code', 'name', 'company', 'annual_quota', 'is_paid', 'is_wfh', 'is_active']
    list_filter = ['company']


@admin.register(Leave)
class LeaveAdmin(admin.ModelAdmin):
    list_display = ['employee', 'leave_type', 'start_date', 'end_date', 'days', 'status']
    list_filter = ['employee__company', 'status', 'leave_type']
    search_fields = ['employee__name']
