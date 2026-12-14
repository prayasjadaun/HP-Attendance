DateTime? _dt(dynamic v) =>
    v == null ? null : DateTime.parse(v as String).toLocal();

int _i(dynamic v) => v == null ? 0 : (v as num).toInt();

class Employee {
  Employee({
    required this.id,
    required this.empCode,
    required this.name,
    this.designation = '',
    this.department = '',
    this.phone = '',
    this.email = '',
    this.joiningDate,
    this.isActive = true,
  });

  final int id;
  final String empCode;
  final String name;
  final String designation;
  final String department;
  final String phone;
  final String email;
  final DateTime? joiningDate;
  final bool isActive;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  factory Employee.fromJson(Map<String, dynamic> j) => Employee(
    id: j['id'],
    empCode: j['emp_code'] ?? '',
    name: j['name'] ?? '',
    designation: j['designation'] ?? '',
    department: j['department'] ?? '',
    phone: j['phone'] ?? '',
    email: j['email'] ?? '',
    joiningDate: j['joining_date'] == null
        ? null
        : DateTime.parse(j['joining_date']),
    isActive: j['is_active'] ?? true,
  );
}

class Attendance {
  Attendance({
    required this.id,
    required this.date,
    required this.status,
    this.punchIn,
    this.punchOut,
    this.isLate = false,
    this.lateMinutes = 0,
    this.workedMinutes = 0,
    this.overtimeMinutes = 0,
    this.earlyLeaveMinutes = 0,
    this.note = '',
    this.markedBy,
  });

  final int id;
  final DateTime date;
  final String status;
  final DateTime? punchIn;
  final DateTime? punchOut;
  final bool isLate;
  final int lateMinutes;
  final int workedMinutes;
  final int overtimeMinutes;
  final int earlyLeaveMinutes;
  final String note;
  final String? markedBy;

  bool get isPresent =>
      status == 'on_time' || status == 'late' || status == 'half_day';
  bool get isInOffice => punchIn != null && punchOut == null;
  bool get isPunchedOut => punchIn != null && punchOut != null;

  factory Attendance.fromJson(Map<String, dynamic> j) => Attendance(
    id: j['id'],
    date: DateTime.parse(j['date']),
    status: j['status'],
    punchIn: _dt(j['punch_in']),
    punchOut: _dt(j['punch_out']),
    isLate: j['is_late'] ?? false,
    lateMinutes: _i(j['late_minutes']),
    workedMinutes: _i(j['worked_minutes']),
    overtimeMinutes: _i(j['overtime_minutes']),
    earlyLeaveMinutes: _i(j['early_leave_minutes']),
    note: j['note'] ?? '',
    markedBy: j['marked_by_name'],
  );
}

class OfficeSettings {
  OfficeSettings({
    required this.officeStart,
    required this.graceUntil,
    required this.officeEnd,
    required this.halfDayHours,
    required this.weeklyOffs,
  });

  /// "HH:MM:SS" strings as the API sends them.
  final String officeStart;
  final String graceUntil;
  final String officeEnd;
  final double halfDayHours;
  final Set<int> weeklyOffs; // python weekday: Mon=0 .. Sun=6

  String short(String v) => v.length >= 5 ? v.substring(0, 5) : v;

  factory OfficeSettings.fromJson(Map<String, dynamic> j) => OfficeSettings(
    officeStart: j['office_start'],
    graceUntil: j['grace_until'],
    officeEnd: j['office_end'],
    halfDayHours: double.parse(j['half_day_hours'].toString()),
    weeklyOffs: (j['weekly_offs'] as String)
        .split(',')
        .where((e) => e.trim().isNotEmpty)
        .map(int.parse)
        .toSet(),
  );
}

class DashboardItem {
  DashboardItem(this.employee, this.attendance);
  final Employee employee;
  final Attendance? attendance;
}

class Dashboard {
  Dashboard({
    required this.date,
    required this.isToday,
    required this.holiday,
    required this.isWeeklyOff,
    required this.office,
    required this.stats,
    required this.items,
  });

  final DateTime date;
  final bool isToday;
  final String? holiday;
  final bool isWeeklyOff;
  final OfficeSettings office;
  final Map<String, int> stats;
  final List<DashboardItem> items;

  factory Dashboard.fromJson(Map<String, dynamic> j) => Dashboard(
    date: DateTime.parse(j['date']),
    isToday: j['is_today'] ?? false,
    holiday: j['holiday'],
    isWeeklyOff: j['is_weekly_off'] ?? false,
    office: OfficeSettings.fromJson(j['office']),
    stats: (j['stats'] as Map).map((k, v) => MapEntry(k as String, _i(v))),
    items: (j['employees'] as List)
        .map(
          (e) => DashboardItem(
            Employee.fromJson(e['employee']),
            e['attendance'] == null
                ? null
                : Attendance.fromJson(e['attendance']),
          ),
        )
        .toList(),
  );
}

class Holiday {
  Holiday({required this.id, required this.date, required this.name});
  final int id;
  final DateTime date;
  final String name;

  factory Holiday.fromJson(Map<String, dynamic> j) =>
      Holiday(id: j['id'], date: DateTime.parse(j['date']), name: j['name']);
}

class ReportSummary {
  ReportSummary(this.raw);
  final Map<String, dynamic> raw;

  int get workingDays => _i(raw['working_days']);
  int get present => _i(raw['present']);
  int get onTime => _i(raw['on_time']);
  int get late => _i(raw['late']);
  int get halfDay => _i(raw['half_day']);
  int get absent => _i(raw['absent']);
  int get leave => _i(raw['leave']);
  int get holiday => _i(raw['holiday']);
  int get weeklyOff => _i(raw['weekly_off']);
  double get attendancePercent =>
      (raw['attendance_percent'] as num?)?.toDouble() ?? 0;
  int get totalWorked => _i(raw['total_worked_minutes']);
  int get avgWorked => _i(raw['avg_worked_minutes']);
  int get expected => _i(raw['expected_minutes']);
  int get totalLate => _i(raw['total_late_minutes']);
  int get overtime => _i(raw['total_overtime_minutes']);
  String? get avgPunchIn => raw['avg_punch_in'];
}

class ReportDay {
  ReportDay(this.raw);
  final Map<String, dynamic> raw;

  DateTime get date => DateTime.parse(raw['date']);
  String get status => raw['status'] ?? '';
  String? get holidayName => raw['holiday_name'];
  String? get punchIn => raw['punch_in'];
  String? get punchOut => raw['punch_out'];
  int get lateMinutes => _i(raw['late_minutes']);
  int get workedMinutes => _i(raw['worked_minutes']);
  int get overtimeMinutes => _i(raw['overtime_minutes']);
  String get note => raw['note'] ?? '';
}

class EmployeeReportRow {
  EmployeeReportRow({required this.employee, required this.summary});
  final Map<String, dynamic> employee;
  final ReportSummary summary;

  int get id => employee['id'];
  String get name => employee['name'] ?? '';
  String get code => employee['emp_code'] ?? '';
  String get designation => employee['designation'] ?? '';
}

class MonthReport {
  MonthReport({
    required this.label,
    required this.totals,
    required this.rows,
    required this.holidays,
  });

  final String label;
  final Map<String, int> totals;
  final List<EmployeeReportRow> rows;
  final List<Map<String, dynamic>> holidays;

  factory MonthReport.fromJson(Map<String, dynamic> j) => MonthReport(
    label: j['month_label'],
    totals: (j['totals'] as Map).map((k, v) => MapEntry(k as String, _i(v))),
    rows: (j['employees'] as List)
        .map(
          (e) => EmployeeReportRow(
            employee: Map<String, dynamic>.from(e['employee']),
            summary: ReportSummary(Map<String, dynamic>.from(e['summary'])),
          ),
        )
        .toList(),
    holidays: List<Map<String, dynamic>>.from(j['holidays']),
  );
}

class EmployeeMonthReport {
  EmployeeMonthReport({
    required this.label,
    required this.employee,
    required this.summary,
    required this.days,
  });

  final String label;
  final Employee employee;
  final ReportSummary? summary;
  final List<ReportDay> days;

  factory EmployeeMonthReport.fromJson(Map<String, dynamic> j) =>
      EmployeeMonthReport(
        label: j['month_label'],
        employee: Employee.fromJson(j['employee']),
        summary: j['summary'] == null
            ? null
            : ReportSummary(Map<String, dynamic>.from(j['summary'])),
        days: (j['days'] as List)
            .map((d) => ReportDay(Map<String, dynamic>.from(d)))
            .toList(),
      );
}
