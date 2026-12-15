/// Models for the Excel / eSSL import screens.
library;

DateTime? _dt(dynamic v) => v == null ? null : DateTime.parse(v as String).toLocal();
int _i(dynamic v) => v == null ? 0 : (v as num).toInt();

/// Employee as the import endpoints send it (id, name, code, device ID).
class EmployeeLite {
  EmployeeLite({required this.id, required this.name, this.empCode = '', this.biometricId = ''});
  final int id;
  final String name;
  final String empCode;
  final String biometricId;

  factory EmployeeLite.fromJson(Map<String, dynamic> j) => EmployeeLite(
    id: j['id'],
    name: j['name'] ?? '',
    empCode: j['emp_code'] ?? '',
    biometricId: j['biometric_id'] ?? '',
  );
}

/// One thing to look at in the preview.
class ImportIssue {
  const ImportIssue(this.level, this.text, [this.code = '']);

  /// error (must fix or skip) / warn (fix, skip or keep as is) / info (a note)
  final String level;
  final String text;

  /// What kind: no_out, unmatched, twin, no_bio... ('' for row errors).
  final String code;

  bool get isError => level == 'error';
  bool get isWarn => level == 'warn';
  bool get needsLook => level != 'info';

  factory ImportIssue.fromJson(dynamic j) =>
      ImportIssue('${j['level'] ?? 'info'}', '${j['text'] ?? ''}', '${j['code'] ?? ''}');
}

/// What is wrong with one cell: short label ("Missing") + full text.
class FieldIssue {
  const FieldIssue(this.level, this.short, this.text);
  final String level;
  final String short;
  final String text;
  bool get isError => level == 'error';
}

class ImportField {
  const ImportField(this.name, this.label, this.required);
  final String name;
  final String label;
  final bool required;
}

// ───────────────────────────────────────────────────────── employees

class EmployeeImportChange {
  EmployeeImportChange(this.label, this.from, this.to);
  final String label;
  final String from;
  final String to;
}

class EmployeeImportRow {
  EmployeeImportRow(this.raw);
  final Map<String, dynamic> raw;

  int get row => _i(raw['row']);
  Map<String, dynamic> get data => Map<String, dynamic>.from(raw['data'] ?? {});

  /// create / update / same / error / skip
  String get action => raw['action'] ?? 'error';
  List<String> get errors => ((raw['errors'] as List?) ?? []).map((e) => '$e').toList();
  List<ImportIssue> get warnings => ((raw['warnings'] as List?) ?? []).map(ImportIssue.fromJson).toList();

  /// Errors first, then warnings and notes.
  List<ImportIssue> get issues => [
    for (final e in errors) ImportIssue('error', e, 'error'),
    ...warnings,
  ];

  /// Warnings that must be fixed, skipped or kept on purpose.
  List<ImportIssue> get openWarnings => warnings.where((w) => w.isWarn).toList();
  bool get skipped => action == 'skip';

  /// Cell values as in the file (text), for editing.
  Map<String, String> get values =>
      {for (final e in Map<String, dynamic>.from(raw['values'] ?? {}).entries) e.key: '${e.value ?? ''}'};

  /// Problems per column: {'name': Missing, 'email': Not valid}.
  Map<String, FieldIssue> get fields => {
    for (final e in Map<String, dynamic>.from(raw['fields'] ?? {}).entries)
      e.key: FieldIssue('${e.value['level']}', '${e.value['short']}', '${e.value['text']}'),
  };
  bool get reactivate => raw['reactivate'] == true;
  List<EmployeeImportChange> get changes => ((raw['changes'] as List?) ?? [])
      .map((c) => EmployeeImportChange('${c['label']}', '${c['from'] ?? ''}', '${c['to'] ?? ''}'))
      .toList();

  String get name => '${data['name'] ?? ''}';
  String get code => '${data['emp_code'] ?? ''}';
}

class EmployeeImportPreview {
  EmployeeImportPreview(this.raw);
  final Map<String, dynamic> raw;

  int get batchId => raw['batch']['id'];
  String get fileName => raw['batch']['file_name'] ?? '';
  List<EmployeeImportRow> get rows =>
      ((raw['rows'] as List?) ?? []).map((r) => EmployeeImportRow(Map<String, dynamic>.from(r))).toList();
  int count(String action) => _i((raw['summary'] ?? {})[action]);
  int? get planLimit => raw['plan_limit'];
  int get activeEmployees => _i(raw['active_employees']);
  bool get overLimit => raw['over_limit'] == true;

  /// Column labels found in the file's header row.
  List<String> get columns => ((raw['columns'] as List?) ?? []).map((c) => '$c').toList();

  /// Every column the import knows, in order.
  List<ImportField> get fields => ((raw['fields'] as List?) ?? [])
      .map((f) => ImportField('${f['name']}', '${f['label']}', f['required'] == true))
      .toList();
}

// ────────────────────────────────────────────────────────────── eSSL

class FilePunch {
  FilePunch(this.at, this.type);
  final DateTime at;
  final String type;

  String get label => switch (type) {
    'in' => 'In',
    'out' => 'Out',
    'break_out' => 'Break start',
    'break_in' => 'Break end',
    _ => 'Punch',
  };
}

class ImportBreak {
  ImportBreak(this.start, this.end, this.minutes);
  final DateTime start;
  final DateTime? end;
  final int minutes;
}

/// What the day will look like after importing.
class EsslDayResult {
  EsslDayResult(this.raw);
  final Map<String, dynamic> raw;

  DateTime? get punchIn => _dt(raw['punch_in']);
  DateTime? get punchOut => _dt(raw['punch_out']);
  List<ImportBreak> get breaks => ((raw['breaks'] as List?) ?? [])
      .map((b) => ImportBreak(_dt(b['start'])!, _dt(b['end']), _i(b['minutes'])))
      .toList();
  int get breakMinutes => _i(raw['break_minutes']);
  int get workedMinutes => _i(raw['worked_minutes']);
  int get lateMinutes => _i(raw['late_minutes']);
  int get overtimeMinutes => _i(raw['overtime_minutes']);
  String get status => raw['status'] ?? '';
}

class EsslDayRow {
  EsslDayRow(this.raw);
  final Map<String, dynamic> raw;

  String get key => raw['key'];
  String get externalId => '${raw['external_id']}';
  String get nameInFile => raw['name_in_file'] ?? '';
  DateTime get date => DateTime.parse(raw['date']);
  List<FilePunch> get punches =>
      ((raw['punches'] as List?) ?? []).map((p) => FilePunch(_dt(p['at'])!, p['type'] ?? 'unknown')).toList();
  EmployeeLite? get employee =>
      raw['employee'] == null ? null : EmployeeLite.fromJson(Map<String, dynamic>.from(raw['employee']));

  /// new / update / same / manual / leave / unmatched / inactive
  String get state => raw['state'] ?? 'new';
  EsslDayResult? get result =>
      raw['result'] == null ? null : EsslDayResult(Map<String, dynamic>.from(raw['result']));
  Map<String, dynamic>? get existing =>
      raw['existing'] == null ? null : Map<String, dynamic>.from(raw['existing']);

  String get title => employee?.name ?? (nameInFile.isNotEmpty ? nameInFile : 'Device ID $externalId');

  List<ImportIssue> get issues => ((raw['issues'] as List?) ?? []).map(ImportIssue.fromJson).toList();

  /// Has an error or a warning (not only info notes).
  bool get needsLook => issues.any((i) => i.needsLook);

  /// Punches were changed in the preview.
  bool get edited => raw['edited'] == true;
}

class EsslUnmatched {
  EsslUnmatched(this.raw);
  final Map<String, dynamic> raw;

  String get externalId => '${raw['external_id']}';
  String get nameInFile => raw['name_in_file'] ?? '';
  int get punches => _i(raw['punches']);
  int get days => _i(raw['days']);
  EmployeeLite? get suggested => raw['suggested_employee'] == null
      ? null
      : EmployeeLite.fromJson(Map<String, dynamic>.from(raw['suggested_employee']));
}

class EsslPreview {
  EsslPreview(this.raw);
  final Map<String, dynamic> raw;

  int get batchId => raw['batch']['id'];
  String get fileName => raw['batch']['file_name'] ?? '';

  /// logs / daily / attlog
  String get layout => raw['layout'] ?? '';
  List<String> get warnings => ((raw['warnings'] as List?) ?? []).map((e) => '$e').toList();
  Map<String, dynamic> get summary => Map<String, dynamic>.from(raw['summary'] ?? {});
  int count(String key) => _i(summary[key]);
  DateTime? get from => summary['from'] == null ? null : DateTime.parse(summary['from']);
  DateTime? get to => summary['to'] == null ? null : DateTime.parse(summary['to']);
  List<EsslUnmatched> get unmatched =>
      ((raw['unmatched'] as List?) ?? []).map((u) => EsslUnmatched(Map<String, dynamic>.from(u))).toList();
  List<EsslDayRow> get rows =>
      ((raw['rows'] as List?) ?? []).map((r) => EsslDayRow(Map<String, dynamic>.from(r))).toList();
}
