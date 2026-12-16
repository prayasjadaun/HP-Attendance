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
    this.biometricId = '',
    this.isActive = true,
  });

  final int id;
  final String empCode;

  /// The employee's ID on the company's biometric / face device system.
  /// Empty = device punches are matched by [empCode].
  final String biometricId;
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
    biometricId: j['biometric_id'] ?? '',
    isActive: j['is_active'] ?? true,
  );

  /// The ID the device system uses for this employee.
  String get deviceId => biometricId.isNotEmpty ? biometricId : empCode;
}

/// One break inside a day; [end] is null while the employee is still on it.
class AttendanceBreak {
  AttendanceBreak({required this.start, this.end, this.minutes = 0});
  final DateTime start;
  final DateTime? end;
  final int minutes;

  bool get isOpen => end == null;

  factory AttendanceBreak.fromJson(Map<String, dynamic> j) => AttendanceBreak(
    start: _dt(j['start'])!,
    end: _dt(j['end']),
    minutes: _i(j['minutes']),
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
    this.leaveCode,
    this.leaveIsHalfDay = false,
    this.breakMinutes = 0,
    this.breaks = const [],
    this.source = 'manual',
  });

  final int id;
  final DateTime date;
  final int breakMinutes;
  final List<AttendanceBreak> breaks;

  /// 'manual' (marked in the app) or 'device' (from the biometric system).
  final String source;
  bool get fromDevice => source == 'device';
  bool get isOnBreak => isInOffice && breaks.any((b) => b.isOpen);
  final String? leaveCode;
  final bool leaveIsHalfDay;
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
    leaveCode: j['leave_code'],
    leaveIsHalfDay: j['leave_is_half_day'] ?? false,
    breakMinutes: _i(j['break_minutes']),
    breaks: ((j['breaks'] as List?) ?? [])
        .map((e) => AttendanceBreak.fromJson(Map<String, dynamic>.from(e)))
        .toList(),
    source: j['source'] ?? 'manual',
  );

  bool get isOnFullLeave => leaveCode != null && !leaveIsHalfDay && punchIn == null;

  /// Working from home: counts as present, but has no punches.
  bool get isWfh => status == 'wfh';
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
  int get wfh => _i(raw['wfh']);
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
  double get leaveDays => (raw['leave_days'] as num?)?.toDouble() ?? 0;
  Map<String, double> get leaveByType => ((raw['leave_by_type'] as Map?) ?? {})
      .map((k, v) => MapEntry(k as String, (v as num).toDouble()));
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
  int get breakMinutes => _i(raw['break_minutes']);
  int get overtimeMinutes => _i(raw['overtime_minutes']);
  String get note => raw['note'] ?? '';
  String get weekday => raw['weekday'] ?? '';
  String? get leaveCode => raw['leave_code'];
}

class EmployeeReportRow {
  EmployeeReportRow({required this.employee, required this.summary, this.days = const []});
  final Map<String, dynamic> employee;
  final ReportSummary summary;
  final List<ReportDay> days;

  int get id => employee['id'];
  String get name => employee['name'] ?? '';
  String get code => employee['emp_code'] ?? '';
  String get designation => employee['designation'] ?? '';
  String get department => employee['department'] ?? '';
}

double _d(dynamic v) => v == null ? 0 : (v as num).toDouble();

/// Company report for any date range.
class RangeReport {
  RangeReport({
    required this.from,
    required this.to,
    required this.label,
    required this.office,
    required this.totals,
    required this.rows,
    required this.holidays,
  });

  final DateTime from;
  final DateTime to;
  final String label;
  final Map<String, String> office;
  final Map<String, double> totals;
  final List<EmployeeReportRow> rows;
  final List<Map<String, dynamic>> holidays;

  int total(String k) => (totals[k] ?? 0).round();

  factory RangeReport.fromJson(Map<String, dynamic> j) => RangeReport(
    from: DateTime.parse(j['from']),
    to: DateTime.parse(j['to']),
    label: j['label'],
    office: Map<String, String>.from(j['office']),
    totals: (j['totals'] as Map).map((k, v) => MapEntry(k as String, _d(v))),
    rows: (j['employees'] as List)
        .map(
          (e) => EmployeeReportRow(
            employee: Map<String, dynamic>.from(e['employee']),
            summary: ReportSummary(Map<String, dynamic>.from(e['summary'])),
            days: ((e['days'] as List?) ?? const [])
                .map((d) => ReportDay(Map<String, dynamic>.from(d)))
                .toList(),
          ),
        )
        .toList(),
    holidays: List<Map<String, dynamic>>.from(j['holidays']),
  );
}

class EmployeeRangeReport {
  EmployeeRangeReport({
    required this.from,
    required this.to,
    required this.label,
    required this.office,
    required this.employee,
    required this.summary,
    required this.days,
    required this.holidays,
  });

  final DateTime from;
  final DateTime to;
  final String label;
  final Map<String, String> office;
  final Employee employee;
  final ReportSummary? summary;
  final List<ReportDay> days;
  final List<Map<String, dynamic>> holidays;

  factory EmployeeRangeReport.fromJson(Map<String, dynamic> j) => EmployeeRangeReport(
    from: DateTime.parse(j['from']),
    to: DateTime.parse(j['to']),
    label: j['label'],
    office: Map<String, String>.from(j['office']),
    employee: Employee.fromJson(j['employee']),
    summary: j['summary'] == null ? null : ReportSummary(Map<String, dynamic>.from(j['summary'])),
    days: (j['days'] as List).map((d) => ReportDay(Map<String, dynamic>.from(d))).toList(),
    holidays: List<Map<String, dynamic>>.from(j['holidays']),
  );
}

class LeaveType {
  LeaveType({
    required this.id,
    required this.name,
    required this.code,
    required this.quota,
    required this.isPaid,
    required this.isActive,
    this.isWfh = false,
  });

  final int id;
  final String name;
  final String code;
  final double? quota; // null = unlimited
  final bool isPaid;
  final bool isActive;

  /// Work from home type: its days count as present, not as leave.
  final bool isWfh;

  factory LeaveType.fromJson(Map<String, dynamic> j) => LeaveType(
    id: j['id'],
    name: j['name'],
    code: j['code'],
    quota: j['annual_quota'] == null ? null : double.parse(j['annual_quota'].toString()),
    isPaid: j['is_paid'] ?? true,
    isActive: j['is_active'] ?? true,
    isWfh: j['is_wfh'] ?? false,
  );
}

class LeaveBalance {
  LeaveBalance(this.raw);
  final Map<String, dynamic> raw;

  int get typeId => raw['leave_type'];
  String get code => raw['code'];
  String get name => raw['name'];
  bool get isPaid => raw['is_paid'] ?? true;
  bool get isWfh => raw['is_wfh'] ?? false;
  double? get quota => (raw['quota'] as num?)?.toDouble();
  double get used => _d(raw['used']);
  double? get remaining => (raw['remaining'] as num?)?.toDouble();
}

class Leave {
  Leave({
    required this.id,
    required this.employeeId,
    required this.employeeName,
    required this.employeeCode,
    required this.typeId,
    required this.typeCode,
    required this.typeName,
    required this.isPaid,
    this.isWfh = false,
    required this.start,
    required this.end,
    required this.isHalfDay,
    required this.days,
    required this.reason,
    required this.status,
    required this.createdAt,
    this.createdBy,
  });

  final int id;
  final int employeeId;
  final String employeeName;
  final String employeeCode;
  final int typeId;
  final String typeCode;
  final String typeName;
  final bool isPaid;
  final bool isWfh;
  final DateTime start;
  final DateTime end;
  final bool isHalfDay;
  final double days;
  final String reason;
  final String status;
  final DateTime createdAt;
  final String? createdBy;

  bool get isCancelled => status == 'cancelled';
  bool get isSingleDay => start == end;

  factory Leave.fromJson(Map<String, dynamic> j) => Leave(
    id: j['id'],
    employeeId: j['employee'],
    employeeName: j['employee_name'] ?? '',
    employeeCode: j['employee_code'] ?? '',
    typeId: j['leave_type'],
    typeCode: j['leave_type_code'] ?? '',
    typeName: j['leave_type_name'] ?? '',
    isPaid: j['is_paid'] ?? true,
    isWfh: j['is_wfh'] ?? false,
    start: DateTime.parse(j['start_date']),
    end: DateTime.parse(j['end_date']),
    isHalfDay: j['is_half_day'] ?? false,
    days: double.parse(j['days'].toString()),
    reason: j['reason'] ?? '',
    status: j['status'],
    createdAt: DateTime.parse(j['created_at']).toLocal(),
    createdBy: j['created_by_name'],
  );
}

class LeavePreview {
  LeavePreview(this.raw);
  final Map<String, dynamic> raw;
  double get days => _d(raw['days']);
  double? get remainingAfter => (raw['remaining_after'] as num?)?.toDouble();
  int get dateCount => (raw['dates'] as List).length;
}

class BulkLeaveRow {
  BulkLeaveRow(this.raw);
  final Map<String, dynamic> raw;
  int get employeeId => raw['employee'];
  String get name => raw['name'] ?? '';
  String get empCode => raw['emp_code'] ?? '';
  bool get ok => raw['ok'] == true;
  String? get error => raw['error'];
  double get days => _d(raw['days']);
  double? get remainingAfter => (raw['remaining_after'] as num?)?.toDouble();
}

class BulkLeaveResult {
  BulkLeaveResult(this.raw);
  final Map<String, dynamic> raw;
  int get okCount => raw['ok_count'] ?? 0;
  int get failedCount => raw['failed_count'] ?? 0;
  List<BulkLeaveRow> get results => (raw['results'] as List).map((e) => BulkLeaveRow(Map<String, dynamic>.from(e))).toList();

  /// Working days of the leave (same dates for everyone).
  double? get days {
    for (final r in results) {
      if (r.ok) return r.days;
    }
    return null;
  }
}


// ──────────────────────────────────────────────────────────── company

class Company {
  Company({
    required this.id,
    required this.name,
    this.address = '',
    this.phone = '',
    this.email = '',
    this.gstin = '',
  });

  final int id;
  final String name;
  final String address;
  final String phone;
  final String email;
  final String gstin;

  factory Company.fromJson(Map<String, dynamic> j) => Company(
    id: j['id'],
    name: j['name'] ?? '',
    address: j['address'] ?? '',
    phone: j['phone'] ?? '',
    email: j['email'] ?? '',
    gstin: j['gstin'] ?? '',
  );
}

// ─────────────────────────────────────────────────────── subscription

class Plan {
  Plan({
    required this.id,
    required this.name,
    this.description = '',
    this.priceMonthly = 0,
    this.priceYearly,
    this.maxEmployees,
    this.features = const [],
  });

  final int id;
  final String name;
  final String description;
  final double priceMonthly;
  final double? priceYearly;

  /// null = unlimited.
  final int? maxEmployees;
  final List<String> features;

  factory Plan.fromJson(Map<String, dynamic> j) => Plan(
    id: j['id'],
    name: j['name'] ?? '',
    description: j['description'] ?? '',
    priceMonthly: double.tryParse('${j['price_monthly']}') ?? 0,
    priceYearly: j['price_yearly'] == null ? null : double.tryParse('${j['price_yearly']}'),
    maxEmployees: j['max_employees'],
    features: ((j['features'] as List?) ?? []).map((e) => '$e').toList(),
  );
}

class Subscription {
  Subscription({
    required this.status,
    required this.statusLabel,
    this.plan,
    this.billingCycle = 'monthly',
    this.endsAt,
    this.daysLeft,
    this.isUsable = true,
    this.maxEmployees,
    this.activeEmployees = 0,
  });

  /// trial / active / past_due / expired / cancelled
  final String status;
  final String statusLabel;

  /// null = no plan attached (trial or older account): no limits.
  final Plan? plan;
  final String billingCycle;

  /// null = never ends.
  final DateTime? endsAt;
  final int? daysLeft;
  final bool isUsable;
  final int? maxEmployees;
  final int activeEmployees;

  bool get isTrial => status == 'trial';

  factory Subscription.fromJson(Map<String, dynamic> j) => Subscription(
    status: j['status'] ?? 'active',
    statusLabel: j['status_label'] ?? '',
    plan: j['plan'] == null ? null : Plan.fromJson(Map<String, dynamic>.from(j['plan'])),
    billingCycle: j['billing_cycle'] ?? 'monthly',
    endsAt: _dt(j['ends_at']),
    daysLeft: j['days_left'],
    isUsable: j['is_usable'] ?? true,
    maxEmployees: j['max_employees'],
    activeEmployees: _i(j['active_employees']),
  );
}

// ─────────────────────────────────────────────────────── integrations

class ProviderField {
  ProviderField({
    required this.name,
    required this.label,
    this.required = true,
    this.secret = false,
    this.help = '',
    this.kind = 'text',
  });
  final String name;
  final String label;
  final bool required;
  final bool secret;
  final String help;

  /// text / url / number / bool
  final String kind;
  bool get isSwitch => kind == 'bool';

  factory ProviderField.fromJson(Map<String, dynamic> j) => ProviderField(
    name: j['name'],
    label: j['label'] ?? j['name'],
    required: j['required'] ?? true,
    secret: j['secret'] ?? false,
    help: j['help'] ?? '',
    kind: j['kind'] ?? 'text',
  );
}

/// A biometric / face device vendor the server can talk to.
class ProviderInfo {
  ProviderInfo({
    required this.key,
    required this.label,
    this.description = '',
    this.supportsPull = true,
    this.supportsWebhook = false,
    this.fields = const [],
  });

  final String key;
  final String label;
  final String description;
  final bool supportsPull;
  final bool supportsWebhook;
  final List<ProviderField> fields;

  factory ProviderInfo.fromJson(Map<String, dynamic> j) => ProviderInfo(
    key: j['key'],
    label: j['label'] ?? j['key'],
    description: j['description'] ?? '',
    supportsPull: j['supports_pull'] ?? true,
    supportsWebhook: j['supports_webhook'] ?? false,
    fields: ((j['config_fields'] as List?) ?? [])
        .map((e) => ProviderField.fromJson(Map<String, dynamic>.from(e)))
        .toList(),
  );
}

class Integration {
  Integration({
    required this.id,
    required this.provider,
    required this.providerLabel,
    this.name = '',
    this.config = const {},
    this.isActive = true,
    this.syncIntervalMinutes = 5,
    this.supportsPull = true,
    this.supportsWebhook = false,
    this.webhookUrl,
    this.lastRunAt,
    this.lastSuccessAt,
    this.lastPunchAt,
    this.lastStatus = 'new',
    this.lastError = '',
    this.unmappedCount = 0,
  });

  final int id;
  final String provider;
  final String providerLabel;
  final String name;

  /// Settings as the server returns them (secret values masked).
  final Map<String, dynamic> config;
  final bool isActive;
  final int syncIntervalMinutes;

  /// False for file uploads (eSSL import): nothing to sync or test.
  final bool supportsPull;
  final bool supportsWebhook;
  final String? webhookUrl;
  final DateTime? lastRunAt;
  final DateTime? lastSuccessAt;
  final DateTime? lastPunchAt;

  /// new / ok / error
  final String lastStatus;
  final String lastError;
  final int unmappedCount;

  String get title => name.isNotEmpty ? name : providerLabel;
  bool get hasError => lastStatus == 'error';

  factory Integration.fromJson(Map<String, dynamic> j) => Integration(
    id: j['id'],
    provider: j['provider'] ?? '',
    providerLabel: j['provider_label'] ?? j['provider'] ?? '',
    name: j['name'] ?? '',
    config: Map<String, dynamic>.from(j['config'] ?? {}),
    isActive: j['is_active'] ?? true,
    syncIntervalMinutes: _i(j['sync_interval_minutes']),
    supportsPull: j['supports_pull'] ?? true,
    supportsWebhook: j['supports_webhook'] ?? false,
    webhookUrl: j['webhook_url'],
    lastRunAt: _dt(j['last_run_at']),
    lastSuccessAt: _dt(j['last_success_at']),
    lastPunchAt: _dt(j['last_punch_at']),
    lastStatus: j['last_status'] ?? 'new',
    lastError: j['last_error'] ?? '',
    unmappedCount: _i(j['unmapped_count']),
  );
}

/// A device ID that sent punches but matches no employee yet.
class UnmappedId {
  UnmappedId({required this.externalId, required this.punches, this.lastPunchAt});
  final String externalId;
  final int punches;
  final DateTime? lastPunchAt;

  factory UnmappedId.fromJson(Map<String, dynamic> j) => UnmappedId(
    externalId: '${j['external_employee_id']}',
    punches: _i(j['punches']),
    lastPunchAt: _dt(j['last_punch_at']),
  );
}

/// A punch exactly as the vendor sent it.
class RawPunch {
  RawPunch({required this.id, required this.externalId, required this.at, this.type = 'unknown', this.employeeId, this.employeeName});
  final int id;
  final String externalId;
  final DateTime at;
  final String type;
  final int? employeeId;
  final String? employeeName;

  String get typeLabel => switch (type) {
    'in' => 'Punch in',
    'out' => 'Punch out',
    'break_out' => 'Break start',
    'break_in' => 'Break end',
    _ => 'Punch',
  };

  factory RawPunch.fromJson(Map<String, dynamic> j) => RawPunch(
    id: j['id'],
    externalId: '${j['external_employee_id']}',
    at: _dt(j['punched_at'])!,
    type: j['punch_type'] ?? 'unknown',
    employeeId: j['employee'],
    employeeName: j['employee_name'],
  );
}

class SyncResult {
  SyncResult(this.raw);
  final Map<String, dynamic> raw;
  int get received => _i(raw['received']);
  int get added => _i(raw['new']);
  int get unmapped => _i(raw['unmapped']);
  int get daysUpdated => _i(raw['days_updated']);

  String get summary => added == 0
      ? 'No new punches'
      : '$added new punch${added == 1 ? '' : 'es'}, $daysUpdated day${daysUpdated == 1 ? '' : 's'} updated'
          '${unmapped > 0 ? ', $unmapped not linked' : ''}';
}
