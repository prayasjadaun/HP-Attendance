import 'package:shared_preferences/shared_preferences.dart';

/// Backend base URL. Defaults to the Mac (works in the iOS simulator).
/// On a real iPhone set the Mac's Wi-Fi IP from the login screen, or build with
///   flutter run --dart-define=API_URL=http://192.168.1.20:8000/api
class ApiConfig {
  ApiConfig._();

  static const String _override = String.fromEnvironment('API_URL');
  static const String defaultUrl = 'http://192.168.1.8:8000/api';
  static const _key = 'server_url';

  static String baseUrl = _override.isNotEmpty ? _override : defaultUrl;

  static Future<void> load() async {
    final saved = (await SharedPreferences.getInstance()).getString(_key);
    if (saved != null && saved.isNotEmpty) baseUrl = saved;
  }

  /// Accepts "192.168.1.20", "192.168.1.20:8000" or a full URL.
  static Future<String> save(String input) async {
    var v = input.trim();
    if (v.isEmpty) {
      v = _override.isNotEmpty ? _override : defaultUrl;
    } else {
      if (!v.startsWith('http')) v = 'http://$v';
      final uri = Uri.parse(v);
      final port = uri.hasPort ? uri.port : 8000;
      final path = uri.path.isEmpty || uri.path == '/' ? '/api' : uri.path.replaceAll(RegExp(r'/$'), '');
      v = '${uri.scheme}://${uri.host}:$port$path';
    }
    baseUrl = v;
    await (await SharedPreferences.getInstance()).setString(_key, v);
    return v;
  }
}
