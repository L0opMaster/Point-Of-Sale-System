// Short-term: silence some non-critical analyzer rules in this core service
// to keep onboarding focused. Remove or tighten these ignores later.
// ignore_for_file: public_member_api_docs, unnecessary_final, always_specify_types,
//   directives_ordering, type_annotate_public_apis, omit_local_variable_types

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/config/app_config.dart';
import '../../core/services/api_service.dart';
import '../../core/storage/offline_database.dart';
import '../models/auth_models.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import 'auth_token_store.dart';
import 'device_secret_store.dart';
import 'offline_pin_store.dart';
import 'terminal_id_service.dart';

class AuthService {
  AuthService(this._apiService, [DeviceSecretStore? secrets]) : _secrets = secrets ?? SecureDeviceSecretStore();
  final ApiService _apiService;

  /// This POS's device secret, once it is enrolled (see DeviceEnrollmentService): sent with every sign-in.
  final DeviceSecretStore _secrets;

  // ── ONLINE ────────────────────────────────────────────────────────────
  // Calls the backend to verify credentials. Used by:
  // core/providers/auth_provider.dart (login flow triggered from
  // features/auth/screens/login_screen.dart). On success it hands off to the
  // OFFLINE `_saveAuthData` below so the session survives app restarts.
  Future<AuthResponse> login(
    final String email,
    final String password, {
    final String? terminalId,
  }) async {
    // The POS installation's own stable id - never typed by the cashier and
    // never regenerated per login. The backend signs it into the token (`tid`).
    final request = LoginRequest(
      email: email,
      password: password,
      terminalId: terminalId ?? await TerminalIdService.getOrCreate(),
    );
    // An enrolled POS proves it is itself: without the secret the server refuses its terminal id (DEVICE_SECRET_INVALID).
    final secret = await _secrets.read();
    final response = await _apiService.post<Map<String, dynamic>>(
      '/api/auth/login',
      data: request.toJson(),
      headers: secret == null ? null : {DeviceSecretHeader.name: secret},
    );

    final authResponse = AuthResponse.fromJson(response);
    await _saveAuthData(authResponse);
    await OfflinePinStore.instance.cacheUserProfile(authResponse.user);
    return authResponse;
  }

  // ── ONLINE ────────────────────────────────────────────────────────────
  // Changes the logged-in user's own password. Backend verifies
  // `currentPassword` against the stored hash and rejects a `newPassword`
  // identical to the old one — surfaced to the caller as an ApiException
  // with the backend's message (see ApiService._handleError). The cached
  // token stays valid (the backend doesn't rotate it on password change),
  // so no re-login/`_saveAuthData` is needed here.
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
    final updated = (response['username'] as String?) ?? newUsername.trim().toLowerCase();
    final existing = await getCurrentUser();
    if (existing != null) {
      await saveUser(User(
        id: existing.id,
        email: existing.email,
        username: updated,
        fullName: existing.fullName,
        roles: existing.roles,
        permissions: existing.permissions,
        enabledModules: existing.enabledModules,
        requireDevicePlacement: existing.requireDevicePlacement,
        requireDeviceRegisterBinding: existing.requireDeviceRegisterBinding,
        showPosDeviceControls: existing.showPosDeviceControls,
        requireDeviceSecret: existing.requireDeviceSecret,
      ));
    }
    return updated;
  }

  // ── OFFLINE ───────────────────────────────────────────────────────────
  // Everything below reads/writes the locally cached session
  // (SharedPreferences keys AppConfig.authTokenKey / AppConfig.userKey) and
  // makes no network call. This is what lets the app know "am I logged in"
  // without hitting the backend, e.g. on cold start or when offline.

  /// Clears the cached token/user. Used by auth_provider.dart's logout, and
  /// by ApiService's 401 interceptor (see api_service.dart onUnauthorized)
  /// to force a re-login when the backend rejects the session.
  Future<void> logout() async {
    _apiService.clearReferenceCache();
    await OfflineDatabase.instance.clearWebCache();
    await AuthTokenStore.instance.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConfig.userKey);
  }

  /// Reads the cached bearer token from secure storage.
  Future<String?> getToken() => AuthTokenStore.instance.read();

  /// Reads the cached logged-in user. Used by auth_provider.dart to restore
  /// the session on app startup without calling the backend.
  Future<User?> getCurrentUser() async {
    final prefs = await SharedPreferences.getInstance();
    final userJson = prefs.getString(AppConfig.userKey);
    if (userJson != null) {
      final userMap = json.decode(userJson) as Map<String, dynamic>;
      return User.fromJson(userMap);
    }
    return null;
  }

  /// True when both a token and a user are cached locally. Purely an
  /// OFFLINE/local check — it does not verify the token is still valid on
  /// the backend (that only surfaces later, via a 401 on the next ONLINE
  /// call).
  Future<bool> isAuthenticated() async {
    final token = await getToken();
    final user = await getCurrentUser();
    return token != null && user != null;
  }

  /// Stores a refreshed copy of the signed-in user (new permissions after a role change).
  Future<void> saveUser(final User user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConfig.userKey, json.encode(user.toJson()));
    await OfflinePinStore.instance.cacheUserProfile(user);
  }

  /// Restores a locally unlocked offline session without a fresh network login.
  Future<void> restoreOfflineUser(final User user) async {
    await saveUser(user);
  }

  /// Persists the token in secure storage and the non-authoritative user cache in SharedPreferences.
  Future<void> _saveAuthData(final AuthResponse authResponse) async {
    await AuthTokenStore.instance.write(authResponse.token);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      AppConfig.userKey,
      json.encode(authResponse.user.toJson()),
    );
  }
}

// Provider
final Provider<AuthService> authServiceProvider = Provider<AuthService>(
  (final Ref<AuthService> ref) => AuthService(apiService, ref.watch(deviceSecretStoreProvider)),
);
