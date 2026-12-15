from django.apps import AppConfig


class EmployeesConfig(AppConfig):
    """Employees and everything recorded about them: attendance, breaks,
    leaves, holidays and office timings.

    The label stays 'attendance' so the existing tables (attendance_employee,
    attendance_attendance, ...) and migration history are kept as they are.
    """

    name = 'apps.employees'
    label = 'attendance'
    verbose_name = 'Employees & attendance'
