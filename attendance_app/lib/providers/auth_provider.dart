import 'package:flutter/foundation.dart';

import '../services/api_service.dart';

enum AuthState { unknown, loggedOut, loggedIn }

class AuthProvider extends ChangeNotifier {
  AuthProvider() {
    _api.onUnauthorized = _expire;
  }

  final _api = ApiService.instance;
  AuthState state = AuthState.unknown;
  String adminName = '';

  Future<void> bootstrap() async {
    final hasToken = await _api.restoreSession();
    if (!hasToken) {
      state = AuthState.loggedOut;
    } else {
      try {
        final me = await _api.me();
        adminName = me['name'] ?? '';
        state = AuthState.loggedIn;
      } on ApiException catch (e) {
        // Offline with a saved token: let the admin in, screens will show errors.
        state = e.unauthorized ? AuthState.loggedOut : AuthState.loggedIn;
      }
    }
    notifyListeners();
  }

  Future<void> login(String username, String password) async {
    final user = await _api.login(username, password);
    adminName = user['name'] ?? username;
    state = AuthState.loggedIn;
    notifyListeners();
  }

  Future<void> logout() async {
    await _api.logout();
    _expire();
  }

  void _expire() {
    if (state == AuthState.loggedOut) return;
    state = AuthState.loggedOut;
    notifyListeners();
  }
}
