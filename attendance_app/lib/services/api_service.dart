import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../core/formatters.dart';
import '../models/import_models.dart';
import '../models/models.dart';
import 'api_logger.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.unauthorized = false});
  final String message;
  final bool unauthorized;
  @override
  String toString() => message;
}

/// All HTTP calls live here. Screens show [ApiException.message] on failure.
class ApiService {
  ApiService._() {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.baseUrl = ApiConfig.baseUrl;
          if (_token != null) options.headers['Authorization'] = 'Token $_token';
          handler.next(options);
        },
      ),
    );
    // After the base URL / token are set, so the log shows the real call.
    _dio.interceptors.add(ApiLogger());
  }

  static final ApiService instance = ApiService._();
  static const _tokenKey = 'auth_token';

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  String? _token;
  void Function()? onUnauthorized;

  Future<bool> restoreSession() async {
    await ApiConfig.load();
    _token = (await SharedPreferences.getInstance()).getString(_tokenKey);
    return _token != null;
  }

  Future<void> _saveToken(String? token) async {
    _token = token;
    final prefs = await SharedPreferences.getInstance();
    token == null ? await prefs.remove(_tokenKey) : await prefs.setString(_tokenKey, token);
  }

  Future<T> _call<T>(Future<Response> Function() request, T Function(dynamic) parse) async {
    try {
      final res = await request();
      return parse(res.data);
    } on DioException catch (e) {
      throw _toApiException(e);
    }
  }

  ApiException _toApiException(DioException e) {
    final res = e.response;
    if (res == null) {
      return ApiException('Cannot reach the server at ${ApiConfig.baseUrl}. Is it running?');
    }
    if (res.statusCode == 401) {
      onUnauthorized?.call();
      return ApiException('Session expired. Please log in again.', unauthorized: true);
    }
    final data = res.data;
    if (data is Map && data.isNotEmpty) {
      if (data['detail'] != null) return ApiException(data['detail'].toString());
      if (data['non_field_errors'] != null) {
        return ApiException((data['non_field_errors'] as List).join('\n'));
      }
      final first = data.entries.first;
      final msg = first.value is List ? (first.value as List).join(', ') : '${first.value}';
      return ApiException('${first.key.toString().replaceAll('_', ' ')}: $msg');
    }
    return ApiException('Something went wrong (${res.statusCode}).');
  }

  Map<String, String> _range(DateTimeRange r) => {'from': Fmt.apiDate(r.start), 'to': Fmt.apiDate(r.end)};

  // ---------------------------------------------------------------- auth
  Future<Map<String, dynamic>> login(String username, String password) async {
    final data = await _call(
      () => _dio.post('/auth/login/', data: {'username': username, 'password': password}),
      (d) => Map<String, dynamic>.from(d),
    );
    await _saveToken(data['token']);
    return Map<String, dynamic>.from(data['user']);
  }

  Future<Map<String, dynamic>> me() => _call(() => _dio.get('/auth/me/'), (d) => Map<String, dynamic>.from(d));

  Future<void> logout() async {
    try {
      await _dio.post('/auth/logout/');
    } catch (_) {
      // Local logout is enough when offline.
    }
    await _saveToken(null);
  }

  // ----------------------------------------------------------- dashboard
  Future<Dashboard> dashboard(DateTime date) => _call(
    () => _dio.get('/dashboard/', queryParameters: {'date': Fmt.apiDate(date)}),
    (d) => Dashboard.fromJson(d),
  );

  // ----------------------------------------------------------- employees
  Future<List<Employee>> employees({bool activeOnly = true}) => _call(
    () => _dio.get('/employees/', queryParameters: {'active': activeOnly ? 'true' : 'false'}),
    (d) => (d as List).map((e) => Employee.fromJson(e)).toList(),
  );

  Future<Employee> saveEmployee(Map<String, dynamic> body, {int? id}) => _call(
    () => id == null ? _dio.post('/employees/', data: body) : _dio.patch('/employees/$id/', data: body),
    (d) => Employee.fromJson(d),
  );

  Future<void> deactivateEmployee(int id) => _call(() => _dio.delete('/employees/$id/'), (_) {});

  Future<Attendance?> todayAttendance(int employeeId) => _call(
    () => _dio.get('/employees/$employeeId/today/'),
    (d) => d == null || d == '' ? null : Attendance.fromJson(d),
  );

  /// [time] "HH:MM" for a punch at a chosen time today; null = now.
  Future<Attendance> punchIn(int employeeId, {String? time}) => _call(
    () => _dio.post('/employees/$employeeId/punch-in/', data: {'time': ?time}),
    (d) => Attendance.fromJson(d),
  );

  Future<Attendance> punchOut(int employeeId, {String? time}) => _call(
    () => _dio.post('/employees/$employeeId/punch-out/', data: {'time': ?time}),
    (d) => Attendance.fromJson(d),
  );

  /// Set a day as present (with times) or absent.
  Future<Attendance> setDay(
    int employeeId,
    DateTime date, {
    required String status,
    DateTime? punchIn,
    DateTime? punchOut,
    String? note,
  }) => _call(
    () => _dio.put(
      '/employees/$employeeId/attendance/${Fmt.apiDate(date)}/',
      data: {
        'status': status,
        if (punchIn != null) 'punch_in': punchIn.toUtc().toIso8601String(),
        if (punchOut != null) 'punch_out': punchOut.toUtc().toIso8601String(),
        'note': ?note,
      },
    ),
    (d) => Attendance.fromJson(d),
  );

  Future<void> clearDay(int employeeId, DateTime date) =>
      _call(() => _dio.delete('/employees/$employeeId/attendance/${Fmt.apiDate(date)}/'), (_) {});

  Future<EmployeeRangeReport> employeeReport(int employeeId, DateTimeRange range) => _call(
    () => _dio.get('/employees/$employeeId/report/', queryParameters: _range(range)),
    (d) => EmployeeRangeReport.fromJson(d),
  );

  Future<List<LeaveBalance>> leaveBalance(int employeeId, int year) => _call(
    () => _dio.get('/employees/$employeeId/leave-balance/', queryParameters: {'year': year}),
    (d) => (d['balances'] as List).map((e) => LeaveBalance(Map<String, dynamic>.from(e))).toList(),
  );

  // ------------------------------------------------------------- reports
  Future<RangeReport> report(DateTimeRange range, {bool days = false}) => _call(
    () => _dio.get('/reports/', queryParameters: {..._range(range), if (days) 'days': 'true'}),
    (d) => RangeReport.fromJson(d),
  );

  Future<File> downloadExcel(DateTimeRange range) async {
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/Attendance_${Fmt.apiDate(range.start)}_${Fmt.apiDate(range.end)}.xlsx';
    try {
      await _dio.download('/reports/export/', path, queryParameters: _range(range));
    } on DioException catch (e) {
      throw _toApiException(e);
    }
    return File(path);
  }

  // -------------------------------------------------------------- leaves
  Future<List<LeaveType>> leaveTypes() => _call(
    () => _dio.get('/leave-types/'),
    (d) => (d as List).map((e) => LeaveType.fromJson(e)).toList(),
  );

  Future<void> saveLeaveType(Map<String, dynamic> body, {int? id}) => _call(
    () => id == null ? _dio.post('/leave-types/', data: body) : _dio.patch('/leave-types/$id/', data: body),
    (_) {},
  );

  Future<void> deleteLeaveType(int id) => _call(() => _dio.delete('/leave-types/$id/'), (_) {});

  Future<List<Leave>> leaves({int? employeeId, int? year, String? status, DateTimeRange? range}) => _call(
    () => _dio.get(
      '/leaves/',
      queryParameters: {
        'employee': ?employeeId,
        'year': ?year,
        'status': ?status,
        if (range != null) ..._range(range),
      },
    ),
    (d) => (d as List).map((e) => Leave.fromJson(e)).toList(),
  );

  Map<String, dynamic> _leaveBody(int employeeId, int typeId, DateTime start, DateTime end, bool half, String reason) => {
    'employee': employeeId,
    'leave_type': typeId,
    'start_date': Fmt.apiDate(start),
    'end_date': Fmt.apiDate(end),
    'is_half_day': half,
    'reason': reason,
  };

  Future<LeavePreview> previewLeave(int employeeId, int typeId, DateTime start, DateTime end, bool half) => _call(
    () => _dio.post('/leaves/preview/', data: _leaveBody(employeeId, typeId, start, end, half, '')),
    (d) => LeavePreview(Map<String, dynamic>.from(d)),
  );

  Future<Leave> applyLeave(int employeeId, int typeId, DateTime start, DateTime end, bool half, String reason) => _call(
    () => _dio.post('/leaves/', data: _leaveBody(employeeId, typeId, start, end, half, reason)),
    (d) => Leave.fromJson(d),
  );

  /// Same leave for many employees; each is checked and saved on its own.
  /// With [dryRun] nothing is saved (per-employee preview).
  Future<BulkLeaveResult> bulkLeave(
    List<int> employeeIds,
    int typeId,
    DateTime start,
    DateTime end,
    bool half,
    String reason, {
    bool dryRun = false,
  }) => _call(
    () => _dio.post('/leaves/bulk/', data: {
      'employees': employeeIds,
      'leave_type': typeId,
      'start_date': Fmt.apiDate(start),
      'end_date': Fmt.apiDate(end),
      'is_half_day': half,
      'reason': reason,
      'dry_run': dryRun,
    }),
    (d) => BulkLeaveResult(Map<String, dynamic>.from(d)),
  );

  Future<Leave> cancelLeave(int id) => _call(() => _dio.post('/leaves/$id/cancel/'), (d) => Leave.fromJson(d));

  // ------------------------------------------------- holidays + settings
  Future<List<Holiday>> holidays(int year) => _call(
    () => _dio.get('/holidays/', queryParameters: {'year': year}),
    (d) => (d as List).map((e) => Holiday.fromJson(e)).toList(),
  );

  Future<void> addHoliday(DateTime date, String name) =>
      _call(() => _dio.post('/holidays/', data: {'date': Fmt.apiDate(date), 'name': name}), (_) {});

  Future<void> deleteHoliday(int id) => _call(() => _dio.delete('/holidays/$id/'), (_) {});

  Future<OfficeSettings> settings() => _call(() => _dio.get('/settings/'), (d) => OfficeSettings.fromJson(d));

  Future<OfficeSettings> saveSettings(Map<String, dynamic> body) =>
      _call(() => _dio.put('/settings/', data: body), (d) => OfficeSettings.fromJson(d));

  // ------------------------------------------------------------- company
  Future<Company> company() => _call(() => _dio.get('/company/'), (d) => Company.fromJson(d));

  Future<Company> saveCompany(Map<String, dynamic> body) =>
      _call(() => _dio.put('/company/', data: body), (d) => Company.fromJson(d));

  // -------------------------------------------------------- subscription
  /// null when the company has no subscription record (no limits).
  Future<Subscription?> subscription() => _call(
    () => _dio.get('/subscription/'),
    (d) => d == null || d == '' ? null : Subscription.fromJson(Map<String, dynamic>.from(d)),
  );

  Future<List<Plan>> plans() => _call(
    () => _dio.get('/subscription/plans/'),
    (d) => (d as List).map((e) => Plan.fromJson(e)).toList(),
  );

  // -------------------------------------------------------- integrations
  Future<List<ProviderInfo>> providers() => _call(
    () => _dio.get('/integrations/providers/'),
    (d) => (d as List).map((e) => ProviderInfo.fromJson(e)).toList(),
  );

  Future<List<Integration>> integrations() => _call(
    () => _dio.get('/integrations/'),
    (d) => (d as List).map((e) => Integration.fromJson(e)).toList(),
  );

  Future<Integration> integration(int id) =>
      _call(() => _dio.get('/integrations/$id/'), (d) => Integration.fromJson(d));

  Future<Integration> saveIntegration(Map<String, dynamic> body, {int? id}) => _call(
    () => id == null ? _dio.post('/integrations/', data: body) : _dio.patch('/integrations/$id/', data: body),
    (d) => Integration.fromJson(d),
  );

  /// Switches it off when it already has punches (history is kept).
  Future<void> deleteIntegration(int id) => _call(() => _dio.delete('/integrations/$id/'), (_) {});

  /// (ok, message)
  Future<(bool, String)> testIntegration(int id) => _call(
    () => _dio.post('/integrations/$id/test/'),
    (d) => (d['ok'] == true, '${d['detail'] ?? ''}'),
  );

  Future<SyncResult> syncIntegration(int id) => _call(
    () => _dio.post('/integrations/$id/sync/'),
    (d) => SyncResult(Map<String, dynamic>.from(d)),
  );

  Future<List<UnmappedId>> unmappedIds(int id) => _call(
    () => _dio.get('/integrations/$id/unmapped/'),
    (d) => (d as List).map((e) => UnmappedId.fromJson(e)).toList(),
  );

  Future<List<RawPunch>> rawPunches(int id, {DateTime? date, int? employeeId}) => _call(
    () => _dio.get('/integrations/$id/punches/', queryParameters: {
      if (date != null) 'date': Fmt.apiDate(date),
      'employee': ?employeeId,
    }),
    (d) => (d as List).map((e) => RawPunch.fromJson(e)).toList(),
  );

  // ------------------------------------------------------------- imports
  Future<FormData> _fileForm(String name, List<int> bytes, [Map<String, dynamic> extra = const {}]) async =>
      FormData.fromMap({...extra, 'file': MultipartFile.fromBytes(bytes, filename: name)});

  /// Saves the employee Excel template to a temp file (to share / open).
  Future<File> downloadEmployeeTemplate() async {
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/Employees_template.xlsx';
    try {
      await _dio.download('/imports/employees/template/', path);
    } on DioException catch (e) {
      throw _toApiException(e);
    }
    return File(path);
  }

  Future<EmployeeImportPreview> previewEmployeeImport(String name, List<int> bytes) async {
    final form = await _fileForm(name, bytes);
    return _call(
      () => _dio.post('/imports/employees/preview/', data: form),
      (d) => EmployeeImportPreview(Map<String, dynamic>.from(d)),
    );
  }

  Future<EsslPreview> previewEsslImport(String name, List<int> bytes, {bool useDirection = true}) async {
    final form = await _fileForm(name, bytes, {'use_direction': useDirection ? 'true' : 'false'});
    return _call(
      () => _dio.post(
        '/imports/essl/preview/',
        data: form,
        options: Options(receiveTimeout: const Duration(minutes: 2), sendTimeout: const Duration(minutes: 2)),
      ),
      (d) => EsslPreview(Map<String, dynamic>.from(d)),
    );
  }

  /// Preview again with device IDs linked to employees ({device id: employee id}).
  /// Preview again after linking device IDs and / or fixing days.
  /// `dayEdits`: {day key: [{'at': local ISO time, 'type'}], or null to undo}.
  Future<EsslPreview> repreviewEssl(
    int batchId,
    Map<String, int> mappings, {
    Map<String, List<Map<String, String>>?>? dayEdits,
  }) => _call(
    () => _dio.post(
      '/imports/essl/$batchId/preview/',
      data: {'mappings': mappings, 'day_edits': ?dayEdits},
    ),
    (d) => EsslPreview(Map<String, dynamic>.from(d)),
  );

  /// Fix rows in the preview: `edits` {row: {field: value}}, `skip` = all skipped rows.
  Future<EmployeeImportPreview> repreviewEmployees(
    int batchId, {
    Map<String, Map<String, String>>? edits,
    List<int>? skip,
  }) => _call(
    () => _dio.post(
      '/imports/employees/$batchId/preview/',
      data: {'edits': ?edits, 'skip': ?skip},
    ),
    (d) => EmployeeImportPreview(Map<String, dynamic>.from(d)),
  );

  /// Applies a previewed import; returns the server's result counts.
  Future<Map<String, dynamic>> confirmImport(int batchId, Map<String, dynamic> body) => _call(
    () => _dio.post(
      '/imports/$batchId/confirm/',
      data: body,
      options: Options(receiveTimeout: const Duration(minutes: 3)),
    ),
    (d) => Map<String, dynamic>.from(d['result'] ?? {}),
  );

  Future<void> cancelImport(int batchId) async {
    try {
      await _dio.post('/imports/$batchId/cancel/');
    } catch (_) {
      // Only housekeeping; ignore.
    }
  }
}
