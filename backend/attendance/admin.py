from django.contrib import admin

from .models import Attendance, Employee, Holiday, Leave, LeaveType, OfficeSettings


@admin.register(Employee)
class EmployeeAdmin(admin.ModelAdmin):
    list_display = ['emp_code', 'name', 'designation', 'department', 'is_active']
    list_filter = ['is_active', 'department']
    search_fields = ['name', 'emp_code']


@admin.register(Attendance)
class AttendanceAdmin(admin.ModelAdmin):
    list_display = ['employee', 'date', 'status', 'punch_in', 'punch_out', 'late_minutes', 'worked_minutes']
    list_filter = ['status', 'date']
    search_fields = ['employee__name', 'employee__emp_code']
    date_hierarchy = 'date'

    def save_model(self, request, obj, form, change):
        obj.recalculate()
        super().save_model(request, obj, form, change)


@admin.register(Holiday)
class HolidayAdmin(admin.ModelAdmin):
    list_display = ['date', 'name']


admin.site.register(OfficeSettings)


@admin.register(LeaveType)
class LeaveTypeAdmin(admin.ModelAdmin):
    list_display = ['code', 'name', 'annual_quota', 'is_paid', 'is_active']


@admin.register(Leave)
class LeaveAdmin(admin.ModelAdmin):
    list_display = ['employee', 'leave_type', 'start_date', 'end_date', 'days', 'status']
    list_filter = ['status', 'leave_type']
    search_fields = ['employee__name']
