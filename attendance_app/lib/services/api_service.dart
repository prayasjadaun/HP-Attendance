import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../core/formatters.dart';
import '../models/models.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.unauthorized = false});
  final String message;
  final bool unauthorized;
  @override
  String toString() => message;
}

/// All HTTP calls live here. Screens call these and show [ApiException.message].
class ApiService {
  ApiService._() {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (_token != null) {
            options.headers['Authorization'] = 'Token $_token';
          }
          handler.next(options);
        },
      ),
    );
  }

  static final ApiService instance = ApiService._();
  static const _tokenKey = 'auth_token';

  final Dio _dio = Dio(
    BaseOptions(
      baseUrl: ApiConfig.baseUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  String? _token;

  /// Called by the auth layer when the server rejects the token.
  void Function()? onUnauthorized;

  Future<bool> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString(_tokenKey);
    return _token != null;
  }

  Future<void> _saveToken(String? token) async {
    _token = token;
    final prefs = await SharedPreferences.getInstance();
    if (token == null) {
      await prefs.remove(_tokenKey);
    } else {
      await prefs.setString(_tokenKey, token);
    }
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
      return ApiException(
        'Cannot reach server. Check your internet / server address.',
      );
    }
    if (res.statusCode == 401) {
      onUnauthorized?.call();
      return ApiException('Session expired. Please log in again.', unauthorized: true);
    }
    final data = res.data;
    if (data is Map) {
      if (data['detail'] != null) return ApiException(data['detail'].toString());
      if (data['non_field_errors'] != null) {
        return ApiException((data['non_field_errors'] as List).join('\n'));
      }
      final first = data.entries.first;
      final msg = first.value is List ? (first.value as List).join(', ') : '${first.value}';
      return ApiException('${first.key.replaceAll('_', ' ')}: $msg');
    }
    return ApiException('Something went wrong (${res.statusCode}).');
  }

  // ---------------------------------------------------------------- auth
  Future<Map<String, dynamic>> login(String username, String password) async {
    final data = await _call(
      () => _dio.post('/auth/login/', data: {'username': username, 'password': password}),
      (d) => Map<String, dynamic>.from(d),
    );
    await _saveToken(data['token']);
    return Map<String, dynamic>.from(data['user']);
  }

  Future<Map<String, dynamic>> me() =>
      _call(() => _dio.get('/auth/me/'), (d) => Map<String, dynamic>.from(d));

  Future<void> logout() async {
    try {
      await _dio.post('/auth/logout/');
    } catch (_) {
      // Logging out locally is enough if the server is unreachable.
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
    () => id == null
        ? _dio.post('/employees/', data: body)
        : _dio.patch('/employees/$id/', data: body),
    (d) => Employee.fromJson(d),
  );

  Future<void> deactivateEmployee(int id) =>
      _call(() => _dio.delete('/employees/$id/'), (_) {});

  Future<Attendance?> todayAttendance(int employeeId) => _call(
    () => _dio.get('/employees/$employeeId/today/'),
    (d) => d == null || d == '' ? null : Attendance.fromJson(d),
  );

  Future<Attendance> punchIn(int employeeId, {String? time, String? note}) => _call(
    () => _dio.post('/employees/$employeeId/punch-in/', data: {
      'time': ?time,
      'note': ?note,
    }),
    (d) => Attendance.fromJson(d),
  );

  Future<Attendance> punchOut(int employeeId, {String? time}) => _call(
    () => _dio.post('/employees/$employeeId/punch-out/', data: {'time': ?time}),
    (d) => Attendance.fromJson(d),
  );

  /// status: present | leave | absent
  Future<void> setDay(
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
    (_) {},
  );

  Future<void> clearDay(int employeeId, DateTime date) => _call(
    () => _dio.delete('/employees/$employeeId/attendance/${Fmt.apiDate(date)}/'),
    (_) {},
  );

  Future<EmployeeMonthReport> employeeReport(int employeeId, DateTime month) => _call(
    () => _dio.get(
      '/employees/$employeeId/report/',
      queryParameters: {'month': Fmt.apiMonth(month)},
    ),
    (d) => EmployeeMonthReport.fromJson(d),
  );

  // ------------------------------------------------------------- reports
  Future<MonthReport> monthReport(DateTime month) => _call(
    () => _dio.get('/reports/monthly/', queryParameters: {'month': Fmt.apiMonth(month)}),
    (d) => MonthReport.fromJson(d),
  );

  /// Downloads the Excel report to a temp file and returns it.
  Future<File> downloadMonthExcel(DateTime month) async {
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/attendance_${Fmt.apiMonth(month)}.xlsx';
    try {
      await _dio.download(
        '/reports/monthly/export/',
        path,
        queryParameters: {'month': Fmt.apiMonth(month)},
      );
    } on DioException catch (e) {
      throw _toApiException(e);
    }
    return File(path);
  }

  // ------------------------------------------------- holidays + settings
  Future<List<Holiday>> holidays(int year) => _call(
    () => _dio.get('/holidays/', queryParameters: {'year': year}),
    (d) => (d as List).map((e) => Holiday.fromJson(e)).toList(),
  );

  Future<void> addHoliday(DateTime date, String name) => _call(
    () => _dio.post('/holidays/', data: {'date': Fmt.apiDate(date), 'name': name}),
    (_) {},
  );

  Future<void> deleteHoliday(int id) =>
      _call(() => _dio.delete('/holidays/$id/'), (_) {});

  Future<OfficeSettings> settings() =>
      _call(() => _dio.get('/settings/'), (d) => OfficeSettings.fromJson(d));

  Future<OfficeSettings> saveSettings(Map<String, dynamic> body) =>
      _call(() => _dio.put('/settings/', data: body), (d) => OfficeSettings.fromJson(d));
}
