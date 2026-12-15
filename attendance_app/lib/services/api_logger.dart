import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Prints every API call in debug builds:
///   → POST /api/imports/essl/preview/  files: attendance.xlsx (7165 bytes)
///   ← 400 POST /api/imports/essl/preview/ (84 ms)  {"detail": "..."}
/// Tokens / passwords are masked and file bytes are never printed.
/// Release builds print nothing.
class ApiLogger extends Interceptor {
  static const _secret = {'password', 'old_password', 'new_password', 'token', 'key', 'api_key', 'secret', 'config'};
  static const _maxBody = 800;
  static const _startKey = '_log_started';

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (kDebugMode) {
      options.extra[_startKey] = DateTime.now();
      final body = _describe(options.data);
      debugPrint('[API] → ${options.method} ${_path(options)}${body.isEmpty ? '' : '  $body'}');
    }
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    if (kDebugMode) {
      final o = response.requestOptions;
      final body = o.responseType == ResponseType.json ? _describe(response.data) : '<${o.responseType.name}>';
      debugPrint('[API] ← ${response.statusCode} ${o.method} ${_path(o)} (${_ms(o)} ms)  $body');
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (kDebugMode) {
      final o = err.requestOptions;
      final res = err.response;
      final what = res == null
          ? 'NO RESPONSE (${err.type.name}): ${err.message ?? err.error}'
          : '${res.statusCode}  ${_describe(res.data)}';
      debugPrint('[API] ✗ ${o.method} ${_path(o)} (${_ms(o)} ms)  $what');
    }
    handler.next(err);
  }

  String _path(RequestOptions o) {
    final q = o.queryParameters.isEmpty ? '' : '?${Uri(queryParameters: _mask(o.queryParameters).map((k, v) => MapEntry(k, '$v'))).query}';
    return '${o.baseUrl}${o.path}$q';
  }

  int _ms(RequestOptions o) {
    final started = o.extra[_startKey];
    return started is DateTime ? DateTime.now().difference(started).inMilliseconds : -1;
  }

  String _describe(dynamic data) {
    if (data == null) return '';
    if (data is FormData) {
      final fields = {for (final f in data.fields) f.key: f.value};
      final files = data.files.map((f) => '${f.value.filename} (${f.value.length} bytes)').join(', ');
      return [
        if (fields.isNotEmpty) 'fields: ${jsonEncode(_mask(fields))}',
        if (files.isNotEmpty) 'files: $files',
      ].join('  ');
    }
    String text;
    try {
      text = data is String ? data : jsonEncode(_mask(data));
    } catch (_) {
      text = '<${data.runtimeType}>';
    }
    return text.length <= _maxBody ? text : '${text.substring(0, _maxBody)}… (${text.length} chars)';
  }

  dynamic _mask(dynamic v) {
    if (v is Map) {
      return {for (final e in v.entries) '${e.key}': _secret.contains('${e.key}'.toLowerCase()) ? '***' : _mask(e.value)};
    }
    if (v is List) return v.map(_mask).toList();
    return v;
  }
}
