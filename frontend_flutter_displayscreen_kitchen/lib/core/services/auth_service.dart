import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/auth_models.dart';
import 'api_service.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import 'device_secret_store.dart';
import 'terminal_id_service.dart';

/// Ported from `frontend-flutter-pos/lib/core/services/auth_service.dart` —
/// same login/logout/session-caching contract, since this app authenticates
/// against the same backend endpoint (`POST /api/auth/login`) with the same
/// staff account used on the POS/mobile apps.
class AuthService {
  AuthService(this._apiService, [DeviceSecretStore? secrets]) : _secrets = secrets ?? SecureDeviceSecretStore();
  final ApiService _apiService;

  /// This device's secret, once it is enrolled (see DeviceEnrollmentService): sent with every sign-in.
  final DeviceSecretStore _secrets;

  /// Calls the backend to verify credentials, then caches the session
  /// locally so it survives app restarts.
  Future<AuthResponse> login(
    final String email,
    final String password, {
    final String? terminalId,
  }) async {
    // This installation's own stable id - never typed by the user and never
    // regenerated per login. The backend signs it into the token (`tid`), which
    // is how it knows which device (and so which store) the session is on.
    final request = LoginRequest(
      email: email,
      password: password,
      terminalId: terminalId ?? await TerminalIdService.getOrCreate(),
    );
    // An enrolled device proves it is itself: without the secret the server refuses its terminal id (DEVICE_SECRET_INVALID).
    final secret = await _secrets.read();
    final response = await _apiService.post<Map<String, dynamic>>(
      '/api/auth/login',
      data: request.toJson(),
      headers: secret == null ? null : {DeviceSecretHeader.name: secret},
    );

    final authResponse = AuthResponse.fromJson(response);
    await _saveAuthData(authResponse);
    return authResponse;
  }

  /// Changes the logged-in user's own password. Backend verifies
  /// `currentPassword` against the stored hash and rejects a `newPassword`
  /// identical to the old one — surfaced as an ApiException with the
  /// backend's message. The cached token stays valid (the backend doesn't
  /// rotate it on password change), so no re-login is needed after this.
  Future<void> changePassword({
    required final String currentPassword,
    required final String newPassword,
  }) async {
    await _apiService.post<Map<String, dynamic>>(
      '/api/auth/change-password',
      data: <String, String>{
        'currentPassword': currentPassword,
        'newPassword': newPassword,
      },
    );
  }

  Future<String> changeUsername({
    required final String currentPassword,
    required final String newUsername,
  }) async {
    final response = await _apiService.post<Map<String, dynamic>>(
      '/api/auth/change-username',
      data: <String, String>{
        'currentPassword': currentPassword,
        'newUsername': newUsername.trim(),
      },
    );
    return (response['username'] as String?) ?? newUsername.trim().toLowerCase();
  }

  /// Refreshes the logged-in user profile (permissions & enabledModules) from `/api/auth/me`.
  Future<User?> refreshMe() async {
    final token = await getToken();
    if (token == null) return null;
    final response = await _apiService.get<Map<String, dynamic>>('/api/auth/me');
    final user = User.fromJson(response);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConfig.userKey, json.encode(user.toJson()));
    return user;
  }

  /// Clears the cached token/user. Also called by ApiService's 401
  /// interceptor to force a re-login when the backend rejects the session.
  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConfig.authTokenKey);
    await prefs.remove(AppConfig.userKey);
  }

  /// Reads the cached bearer token. Used by ApiService to stamp the
  /// `Authorization` header on every outgoing request.
  Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(AppConfig.authTokenKey);
  }

  /// Reads the cached logged-in user, to restore the session on startup
  /// without calling the backend.
  Future<User?> getCurrentUser() async {
    final prefs = await SharedPreferences.getInstance();
    final userJson = prefs.getString(AppConfig.userKey);
    if (userJson != null) {
      final userMap = json.decode(userJson) as Map<String, dynamic>;
      return User.fromJson(userMap);
    }
    return null;
  }

  /// True when both a token and a user are cached locally. Does not verify
  /// the token is still valid on the backend (that only surfaces via a 401
  /// on the next API call).
  Future<bool> isAuthenticated() async {
    final token = await getToken();
    final user = await getCurrentUser();
    return token != null && user != null;
  }

  Future<void> _saveAuthData(final AuthResponse authResponse) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConfig.authTokenKey, authResponse.token);
    await prefs.setString(
      AppConfig.userKey,
      json.encode(authResponse.user.toJson()),
    );
  }
}

final Provider<AuthService> authServiceProvider = Provider<AuthService>(
  (final Ref<AuthService> ref) => AuthService(apiService, ref.watch(deviceSecretStoreProvider)),
);
