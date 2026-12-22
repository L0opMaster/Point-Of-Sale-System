import 'package:dio/dio.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../api/local_api_cache.dart';
import '../api/web_client_interceptor.dart';
import '../config/app_config.dart';
import 'session_store.dart';

/// The signed-in user: `POST /api/auth/login`, kept up to date by `GET /api/auth/me`.
class AdminUser {
  const AdminUser({
    required this.id,
    required this.email,
    this.username,
    required this.fullName,
    required this.roles,
    required this.permissions,
    this.allStoresAccess = false,
    this.enabledModules,
    this.requireDevicePlacement = false,
    this.requireDeviceRegisterBinding = true,
    this.showPosDeviceControls = true,
    this.requireDeviceSecret,
  });

  factory AdminUser.fromJson(final Map<String, dynamic> json) => AdminUser(
        id: (json['id'] as num).toInt(),
        email: json['email'] as String,
        username: json['username'] as String?,
        fullName: (json['fullName'] as String?) ?? '',
        roles: ((json['roles'] as List<dynamic>?) ?? const []).cast<String>(),
        permissions: ((json['permissions'] as List<dynamic>?) ?? const []).cast<String>(),
        allStoresAccess: json['allStoresAccess'] == true,
        enabledModules: json['enabledModules'] is List ? (json['enabledModules'] as List<dynamic>).cast<String>() : null,
        requireDevicePlacement: json['requireDevicePlacement'] == true,
        requireDeviceRegisterBinding: json['requireDeviceRegisterBinding'] != false,
        showPosDeviceControls: json['showPosDeviceControls'] != false,
        requireDeviceSecret: json['requireDeviceSecret'] as bool?,
      );

  final int id;
  final String email;
  final String? username;
  final String fullName;
  final List<String> roles;
  final List<String> permissions;

  /// Top management: the server lets this user use every store (`allStoresAccess` of `GET /api/auth/me`, SYSTEM_GLOBAL_ACCESS). Only they
  /// get the store switcher and the Global Dashboard; everyone else reads their own store.
  final bool allStoresAccess;

  /// Vendor-enabled licensed feature modules (zero-execution client gating).
  final List<String>? enabledModules;

  /// Platform POS device/register security & UI policies (`GET /api/auth/me`).
  final bool requireDevicePlacement;
  final bool requireDeviceRegisterBinding;
  final bool showPosDeviceControls;
  final bool? requireDeviceSecret;

  bool get isSuperAdmin => roles.contains('SUPER_ADMIN');

  /// Zero-execution module check: `false` when SUPER_ADMIN switched [moduleKey] OFF.
  bool hasModule(final String? moduleKey) => FeatureGate.isEnabled(enabledModules, moduleKey, isSuperAdmin: isSuperAdmin);

  String get displayName => fullName.isEmpty ? email : fullName;

  /// Does this user hold [permission] (with or without the `PERM_` prefix)? Only decides what the panel offers; the server decides.
  bool can(final String permission) => PermissionNames.holds(permissions, permission);

  /// Does this user hold any of [any]?
  bool canAny(final Iterable<String> any) => PermissionNames.holdsAny(permissions, any);

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        if (username != null) 'username': username,
        'fullName': fullName,
        'roles': roles,
        'permissions': permissions,
        'allStoresAccess': allStoresAccess,
        if (enabledModules != null) 'enabledModules': enabledModules,
        'requireDevicePlacement': requireDevicePlacement,
        'requireDeviceRegisterBinding': requireDeviceRegisterBinding,
        'showPosDeviceControls': showPosDeviceControls,
        if (requireDeviceSecret != null) 'requireDeviceSecret': requireDeviceSecret,
      };
}

/// A request the server refused, with its machine-readable reason when it sent one.
class AuthException implements Exception {
  const AuthException(this.message, {this.statusCode, this.code});

  factory AuthException.from(final DioException e, final String fallback) {
    final Object? data = e.response?.data;
    final Map<dynamic, dynamic>? json = data is Map ? data : null;
    if (e.response?.statusCode == 429) {
      final int? retry = (json?['retryAfterSeconds'] as num?)?.toInt();
      final String msg = (json?['message'] as String?) ??
          (retry != null
              ? 'Too many requests. Please wait $retry seconds and try again.'
              : 'Too many requests. Please wait a few seconds and try again.');
      return AuthException(msg, statusCode: 429, code: json?['code']?.toString() ?? 'RATE_LIMIT_EXCEEDED');
    }
    return AuthException(
      (json?['message'] as String?) ?? e.message ?? fallback,
      statusCode: e.response?.statusCode,
      code: json?['code']?.toString(),
    );
  }

  final String message;
  final int? statusCode;
  final String? code;

  @override
  String toString() => message;
}

/// Signs the admin panel in and out, and keeps the session across page reloads.
///
/// The panel has no device, so it never sends a `terminalId`: it declares itself the web client instead (`X-Client: web` on every
/// request, see [WebClientInterceptor], and `clientType: web` in the login body), which is the backend's one exemption from the
/// "every staff sign-in is a device sign-in" rule.
///
/// The token and the user are saved in [SessionStore] (localStorage on the web) and read back by [restore] when the panel starts, so a
/// reload keeps the user signed in until the token expires or the server answers 401.
class AuthService {
  AuthService({Dio? dio, SessionStore? store, LocalApiCache? cache})
      : _dio = dio ??
            Dio(BaseOptions(
              baseUrl: AppConfig.apiBaseUrl,
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 30),
              sendTimeout: const Duration(seconds: 30),
            )),
        _store = store ?? SharedPrefsSessionStore(),
        _cache = cache ?? LocalApiCache(persistToPrefs: store == null || store is SharedPrefsSessionStore) {
    _dio.interceptors
      ..add(WebClientInterceptor())
      ..add(BearerTokenInterceptor(() => _token))
      ..add(LocalReadCacheInterceptor(_cache))
      ..add(InterceptorsWrapper(onError: (e, handler) {
        // the session was revoked or has expired on the server: sign out
        // (a wrong password at login or self-service credential change is not a session ending)
        final path = e.requestOptions.path;
        final isCredentialCheck = path == loginPath ||
            path == '/api/auth/change-password' ||
            path == '/api/auth/change-username';
        if (e.response?.statusCode == 401 && _token != null && !isCredentialCheck) {
          onUnauthorized?.call();
        } else if (e.response?.statusCode == 403 && _token != null && path != '/api/auth/me') {
          onForbidden?.call();
        }
        handler.next(e);
      }));
  }

  static const String loginPath = '/api/auth/login';

  final Dio _dio;
  final SessionStore _store;
  final LocalApiCache _cache;
  String? _token;
  AdminUser? _user;

  /// Clears all locally cached API reads in memory and browser storage.
  Future<void> clearLocalCache() => _cache.clear();

  /// Called when the server answers 401 to a signed-in request (the session provider signs out).
  void Function()? onUnauthorized;

  /// Called when the server answers 403 (e.g. MODULE_DISABLED or revoked permission) so the panel refreshes `/api/auth/me`.
  void Function()? onForbidden;

  /// The client every admin API call goes through (it carries the web client header and the bearer token).
  Dio get client => _dio;

  /// The signed-in user, while the token has not expired.
  AdminUser? get currentUser => _token != null && !isJwtExpired(_token!) ? _user : null;

  /// The session saved by an earlier visit, or null (none, unreadable, or its token has expired - then it is forgotten).
  Future<AdminUser?> restore() async {
    final SavedSession? saved = await _store.read();
    if (saved == null) return null;
    if (isJwtExpired(saved.token)) {
      await _store.clear();
      return null;
    }
    try {
      _token = saved.token;
      _user = AdminUser.fromJson(saved.user);
      _cache.setScope(_user?.id);
      return _user;
    } catch (_) {
      await logout();
      return null;
    }
  }

  Future<AdminUser> login(final String email, final String password) async {
    try {
      final Response<Map<String, dynamic>> response = await _dio.post<Map<String, dynamic>>(
        loginPath,
        data: {'email': email.trim(), 'password': password, 'clientType': WebClientIdentity.web},
      );
      final Map<String, dynamic> body = response.data ?? const {};
      _token = body['token'] as String?;
      _user = AdminUser.fromJson(body['user'] as Map<String, dynamic>);
      _cache.setScope(_user?.id);
    } on DioException catch (e) {
      throw AuthException.from(e, 'Could not sign in');
    }
    // the login answer has no store scope: `/me` says whether this user may see every store
    try {
      await refreshMe();
    } on AuthException {
      await _save();
    }
    return _user!;
  }

  /// `GET /api/auth/me`: the user's current permissions and store scope (a role edited since sign-in takes effect without a new one).
  Future<AdminUser> refreshMe() async {
    try {
      final Response<Map<String, dynamic>> response = await _dio.get<Map<String, dynamic>>('/api/auth/me');
      final Map<String, dynamic> me = response.data ?? const {};
      final AdminUser? old = _user;
      _user = AdminUser.fromJson({
        ...?old?.toJson(),
        ...me,
        // the POS's order: `permissions`, else `effectivePermissions` (equal today; the latter is for a future per-store role)
        'permissions': me['permissions'] ?? me['effectivePermissions'] ?? old?.permissions ?? const <String>[],
      });
      _cache.setScope(_user?.id);
      await _save();
      return _user!;
    } on DioException catch (e) {
      throw AuthException.from(e, 'Could not refresh the session');
    }
  }

  Future<String> changeUsername({
    required final String currentPassword,
    required final String newUsername,
  }) async {
    try {
      final Response<Map<String, dynamic>> response = await _dio.post<Map<String, dynamic>>(
        '/api/auth/change-username',
        data: {'currentPassword': currentPassword, 'newUsername': newUsername.trim()},
      );
      final String updated = (response.data?['username'] as String?) ?? newUsername.trim().toLowerCase();
      if (_user != null) {
        _user = AdminUser.fromJson({..._user!.toJson(), 'username': updated});
        await _save();
      }
      return updated;
    } on DioException catch (e) {
      throw AuthException.from(e, 'Could not change username');
    }
  }

  Future<void> changePassword({
    required final String currentPassword,
    required final String newPassword,
  }) async {
    try {
      await _dio.post<Map<String, dynamic>>(
        '/api/auth/change-password',
        data: {'currentPassword': currentPassword, 'newPassword': newPassword},
      );
    } on DioException catch (e) {
      throw AuthException.from(e, 'Could not change password');
    }
  }

  Future<void> logout() async {
    _token = null;
    _user = null;
    _cache.setScope(null);
    await _cache.clear();
    await _store.clear();
  }

  Future<void> _save() async {
    final String? token = _token;
    final AdminUser? user = _user;
    if (token != null && user != null) await _store.write(SavedSession(token, user.toJson()));
  }
}
