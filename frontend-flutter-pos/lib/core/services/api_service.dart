// Short-term: silence some non-critical analyzer rules in this core service
// to keep onboarding focused. Remove or tighten these ignores later.
// ignore_for_file: public_member_api_docs, unnecessary_final, always_specify_types,
//   avoid_annotating_with_dynamic, avoid_print, type_annotate_public_apis,
//   omit_local_variable_types, always_put_control_body_on_new_line,
//   avoid_catches_without_on_clauses

import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:pos_core_commons/pos_core_commons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';
import '../config/app_version.dart';
import 'auth_token_store.dart';
import 'device_headers.dart';
import 'local_reference_cache.dart';
import 'store_scoped_reads.dart';
import 'terminal_id_service.dart';

/// ONLINE: thin wrapper around Dio that every Api***Service in the app calls
/// to talk to the backend over HTTP (get/post/put/patch/delete/download/
/// upload). Used by: core/services/auth_service.dart, and every
/// Api***Service under features/pos/services/ (cart, table, held ticket,
/// settings, ...) when its SWITCH POINT flag in AppConfig selects the
/// network-backed implementation.
///
/// It also contains a small OFFLINE piece: the auth token is cached in
/// SharedPreferences (see `_getAuthToken`/`_clearAuthToken` below) so it
/// survives app restarts and doesn't need to be re-sent on every call.
class ApiService {
  /// Download bytes from an endpoint (e.g., for PDF or image files)
  Future<Uint8List> getBytes(
    final String path, {
    final Map<String, dynamic>? queryParameters,
  }) async {
    try {
      final response = await _dio.get(
        path,
        queryParameters: queryParameters,
        options: Options(responseType: ResponseType.bytes),
      );
      return response.data as Uint8List;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// PATCH request
  Future<T> patch<T>(
    final String path, {
    final Object? data,
    final Map<String, dynamic>? queryParameters,
    final T Function(Object? data)? fromJson,
  }) async {
    try {
      final response = await _dio.patch(
        path,
        data: data,
        queryParameters: queryParameters,
      );
      return fromJson != null ? fromJson(response.data) : response.data as T;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  ApiService()
      : _dio = Dio(_createDioOptions()),
        _useSecureStorage = true {
    _setupInterceptors();
  }
  /// Test-only: the same interceptors over a caller-supplied [Dio] (so a test
  /// can swap its HTTP adapter and inspect what is actually sent).
  @visibleForTesting
  ApiService.forTesting(final Dio dio)
      : _dio = dio,
        _useSecureStorage = false {
    _setupInterceptors();
  }

  final Dio _dio;
  final bool _useSecureStorage;
  final LocalReferenceCache _refCache = LocalReferenceCache();

  /// Clears locally cached reference GET responses in memory.
  void clearReferenceCache() => _refCache.clear();

  static BaseOptions _createDioOptions() => BaseOptions(
        baseUrl: AppConfig.apiBaseUrl,
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 30),
        headers: <String, dynamic>{
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          ClientAppIdentity.headerName: ClientAppIdentity.posDesktop,
        },
      );

  void _setupInterceptors() {
    _dio.interceptors.addAll(<Interceptor>[
      // Auth interceptor
      InterceptorsWrapper(
        onRequest: (
          final RequestOptions options,
          final RequestInterceptorHandler handler,
        ) async {
          // Say which build this is, on every request (the backend only logs it).
          options.headers.addAll(AppVersionHeaders.build());
          // Add auth token if available
          final token = await _getAuthToken();
          if (token != null) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          // Shift / payment / POS requests also say which device and register
          // they come from (see DeviceHeaders); everything else is untouched.
          if (DeviceHeaders.carriesDeviceContext(options.path)) {
            options.headers.addAll(DeviceHeaders.build(
              options.path,
              terminalId: await TerminalIdService.getOrCreate(),
              registerId: boundRegisterId,
            ));
          }
          // Store-scoped reads (reports, receipts, shift and purchasing lists) say which store they are for.
          // Reads are network-first so updates made in Admin or other terminals appear immediately;
          // LocalReferenceCache provides the offline fallback copy if transport fails.
          StoreScopedReads.addTo(options);
          handler.next(options);
        },
        onResponse: (
          final Response<dynamic> response,
          final ResponseInterceptorHandler handler,
        ) {
          onNetworkReachable?.call();
          final String method = response.requestOptions.method.toUpperCase();
          if (method == 'GET') {
            final int code = response.statusCode ?? 0;
            if (code >= 200 && code < 300) {
              _refCache.write(response.requestOptions, response.data);
            }
          } else if (method == 'POST' || method == 'PUT' || method == 'PATCH' || method == 'DELETE') {
            _refCache.invalidateForMutation(response.requestOptions.path);
          }
          handler.next(response);
        },
        onError: (
          final DioException error,
          final ErrorInterceptorHandler handler,
        ) async {
          if (error.response != null) {
            onNetworkReachable?.call();
          }
          final String path = error.requestOptions.path;
          final bool isCredentialCheck = path.endsWith('/api/auth/login') ||
              path.endsWith('/auth/login') ||
              path.endsWith('/api/approvals') ||
              path.endsWith('/api/auth/change-password') ||
              path.endsWith('/auth/change-password');
          if (error.response?.statusCode == 401 && !isCredentialCheck) {
            final String? bodyCode = _bodyCode(error.response?.data);
            final bool forcedTerminate =
                bodyCode == 'SESSION_REVOKED' ||
                bodyCode == deviceTerminatedCode;
            final bool deferUnauthorized =
                error.requestOptions.extra[deferUnauthorizedExtraKey] == true &&
                !forcedTerminate;
            // Session is no longer valid: clear the stored token and notify
            // the app so it can route back to login (unless a background sync
            // worker requested deferred re-auth on plain session expiry).
            await _clearAuthToken();
            // SESSION_REVOKED = the server ended this session on purpose (role or password change, account switched off):
            // tell the app first, so the login screen can say why.
            if (bodyCode == 'SESSION_REVOKED') {
              onSessionRevoked?.call();
            }
            // DEVICE_TERMINATED = an administrator terminated this device: tell the app so Login shows the Device Terminated banner.
            if (bodyCode == deviceTerminatedCode) {
              onDeviceTerminated?.call();
            }
            if (deferUnauthorized) {
              onDeferredUnauthorized?.call();
            } else {
              onUnauthorized?.call();
            }
          } else if (_isCacheFallbackError(error)) {
            if (error.response == null && _isReachabilityError(error)) {
              onNetworkUnreachable?.call();
            }
            if (LocalReferenceCache.isCacheable(error.requestOptions)) {
              final Object? stale = _refCache.read(error.requestOptions, allowStale: true);
              if (stale != null) {
                handler.resolve(
                  Response<dynamic>(
                    requestOptions: error.requestOptions,
                    statusCode: 200,
                    data: stale,
                  ),
                );
                return;
              }
            }
          } else if (error.response?.statusCode == 403 &&
              _bodyCode(error.response?.data) != 'APPROVAL_REQUIRED') {
            // The server says this user may not do that: the app re-reads its permissions (GET /api/auth/me).
            onForbidden?.call();
          } else if (error.response?.statusCode == 429) {
            // Friendly message for rate-limit responses without logging the user out.
            final dynamic data = error.response?.data;
            final String msg = (data is Map && data['message'] is String)
                ? data['message'] as String
                : 'Too many requests. Please wait a few seconds and try again.';
            return handler.next(error.copyWith(message: msg));
          }
          handler.next(error);
        },
      ),
      // Lightweight logging interceptor. Only logs method, path, status and
      // duration in debug builds. It never logs request/response bodies or
      // headers, which previously leaked the login password and bearer token
      // into device logs.
      if (kDebugMode)
        InterceptorsWrapper(
          onRequest: (final RequestOptions options,
              final RequestInterceptorHandler handler) {
            options.extra['startTime'] = DateTime.now().millisecondsSinceEpoch;
            handler.next(options);
          },
          onResponse: (final Response<dynamic> response,
              final ResponseInterceptorHandler handler) {
            final start = response.requestOptions.extra['startTime'] as int?;
            final ms = start != null
                ? DateTime.now().millisecondsSinceEpoch - start
                : null;
            debugPrint(
                'API ${response.requestOptions.method} ${response.requestOptions.path}'
                ' -> ${response.statusCode}${ms != null ? ' (${ms}ms)' : ''}');
            handler.next(response);
          },
          onError: (final DioException error,
              final ErrorInterceptorHandler handler) {
            debugPrint(
                'API ${error.requestOptions.method} ${error.requestOptions.path}'
                ' -> ERR ${error.response?.statusCode ?? error.type}'
                ' | ${error.message} | ${error.error}');
            handler.next(error);
          },
        ),
    ]);
  }

  static const String deferUnauthorizedExtraKey = 'deferUnauthorized';

  /// Optional callback invoked when the backend rejects the session (HTTP 401).
  /// Set this from app startup (e.g. to trigger logout / navigate to login).
  static void Function()? onUnauthorized;

  /// Invoked instead of [onUnauthorized] for background sync 401s (non-revoked),
  /// so an active cashier checkout is not aborted mid-screen.
  static void Function()? onDeferredUnauthorized;

  /// Called (before [onUnauthorized]) when the 401 carries `code: SESSION_REVOKED`.
  static void Function()? onSessionRevoked;

  /// Backend code returned when this device has been terminated by an administrator.
  static const String deviceTerminatedCode = 'DEVICE_TERMINATED';

  /// Called (before [onUnauthorized]) when a 401 carries `code: DEVICE_TERMINATED`.
  static void Function()? onDeviceTerminated;

  /// Called when a 403 carries `code: FORBIDDEN`, so the app can refresh the user's permissions.
  static void Function()? onForbidden;

  /// The `code` field of an error body, if it has one.
  static String? _bodyCode(final Object? data) {
    try {
      final Object? decoded = data is String ? jsonDecode(data) : data;
      if (decoded is Map && decoded['code'] != null) {
        return decoded['code'].toString();
      }
    } catch (_) {}
    return null;
  }

  static Map<String, dynamic>? _bodyMap(final Object? data) {
    try {
      final Object? decoded = data is String ? jsonDecode(data) : data;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  /// The register the backend reports for this device (null while unbound or
  /// unknown). Kept by DeviceRegisterNotifier; only ever echoed back to the
  /// backend, which decides.
  static int? boundRegisterId;

  /// Called when the backend says this device's register is not the one the
  /// POS believed (a manager changed the binding). The app refreshes its
  /// register context; the failed request is NEVER retried automatically.
  static void Function()? onRegisterMismatch;

  /// Notifies live reachability tracking whenever a request succeeds or fails
  /// due to transport/server unreachability.
  static void Function()? onNetworkUnreachable;
  static void Function()? onNetworkReachable;

  static bool _isReachabilityError(final DioException error) {
    return error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.connectionError ||
        (error.type == DioExceptionType.unknown && error.response == null);
  }

  static bool _isCacheFallbackError(final DioException error) {
    if (error.response == null) return _isReachabilityError(error);
    final int? code = error.response?.statusCode;
    return code == 502 || code == 503 || code == 504;
  }

  /// Lightweight reachability check against the permitAll Spring Boot health endpoint.
  Future<bool> checkHealth({
    final Duration timeout = const Duration(seconds: 3),
  }) async {
    try {
      final response = await _dio.get<dynamic>(
        '/actuator/health',
        options: Options(
          sendTimeout: timeout,
          receiveTimeout: timeout,
        ),
      );
      return response.statusCode != null && response.statusCode! < 500;
    } catch (_) {
      return false;
    }
  }

  Future<void> _clearAuthToken() async {
    _refCache.clear();
    if (_useSecureStorage) {
      await AuthTokenStore.instance.clear();
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConfig.authTokenKey);
  }

  Future<String?> _getAuthToken() async {
    if (_useSecureStorage) return AuthTokenStore.instance.read();
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(AppConfig.authTokenKey);
  }

  // Generic HTTP methods
  Future<T> get<T>(
    final String path, {
    final Map<String, dynamic>? queryParameters,
    final T Function(Object? data)? fromJson,
  }) async {
    try {
      final response = await _dio.get(path, queryParameters: queryParameters);
      return fromJson != null ? fromJson(response.data) : response.data as T;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// Background GET whose plain 401 expiry triggers [onDeferredUnauthorized]
  /// instead of interrupting an active cashier session via [onUnauthorized].
  Future<T> getBackground<T>(
    final String path, {
    final Map<String, dynamic>? queryParameters,
    final T Function(Object? data)? fromJson,
  }) async {
    try {
      final response = await _dio.get(
        path,
        queryParameters: queryParameters,
        options: Options(
          extra: const <String, dynamic>{deferUnauthorizedExtraKey: true},
        ),
      );
      return fromJson != null ? fromJson(response.data) : response.data as T;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<T> post<T>(
    final String path, {
    final Object? data,
    final Map<String, dynamic>? queryParameters,
    final T Function(Object? data)? fromJson,
    // extra headers of this one request (the login's device secret)
    final Map<String, dynamic>? headers,
  }) async {
    try {
      final response = await _dio.post(
        path,
        data: data,
        queryParameters: queryParameters,
        options: headers == null ? null : Options(headers: headers),
      );
      return fromJson != null ? fromJson(response.data) : response.data as T;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// Background POST whose plain 401 expiry triggers [onDeferredUnauthorized]
  /// instead of interrupting an active cashier session via [onUnauthorized].
  Future<T> postBackground<T>(
    final String path, {
    final Object? data,
    final Map<String, dynamic>? queryParameters,
    final T Function(Object? data)? fromJson,
    final Map<String, dynamic>? headers,
  }) async {
    try {
      final response = await _dio.post(
        path,
        data: data,
        queryParameters: queryParameters,
        options: Options(
          headers: headers,
          extra: const <String, dynamic>{deferUnauthorizedExtraKey: true},
        ),
      );
      return fromJson != null ? fromJson(response.data) : response.data as T;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<T> put<T>(
    final String path, {
    final Object? data,
    final Map<String, dynamic>? queryParameters,
    final T Function(Object? data)? fromJson,
  }) async {
    try {
      final response = await _dio.put(
        path,
        data: data,
        queryParameters: queryParameters,
      );
      return fromJson != null ? fromJson(response.data) : response.data as T;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<T> delete<T>(
    final String path, {
    final Map<String, dynamic>? queryParameters,
    final T Function(Object? data)? fromJson,
  }) async {
    try {
      final response = await _dio.delete(
        path,
        queryParameters: queryParameters,
      );
      return fromJson != null ? fromJson(response.data) : response.data as T;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  // File download
  Future<Response> download(final String url, final String savePath) async {
    try {
      return await _dio.download(url, savePath);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// Upload a file via multipart/form-data, from raw [bytes] rather than a
  /// filesystem path — `MultipartFile.fromFile` needs `dart:io` and throws
  /// `Unsupported operation` on Flutter web (an `XFile` from `image_picker`
  /// on web has no real filesystem path anyway, just a blob URL), while
  /// `MultipartFile.fromBytes` works identically on every platform.
  /// Returns the response body as a Map (expected: {url, path}).
  Future<Map<String, dynamic>> uploadFile(
    final String path, {
    required final List<int> bytes,
    required final String filename,
    final String fieldName = 'file',
  }) async {
    try {
      final formData = FormData.fromMap(<String, dynamic>{
        fieldName: MultipartFile.fromBytes(bytes, filename: filename),
      });
      final response = await _dio.post(path, data: formData);
      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Exception _handleError(final DioException error) {
    var message = 'An error occurred';

    if (error.response != null) {
      final statusCode = error.response!.statusCode;
      final data = error.response!.data;
      final extracted = _extractMessage(data);
      switch (statusCode) {
        case 400:
          message = DeviceHeaders.friendlyMessage(extracted ?? 'Bad request');
          if ((extracted != null && DeviceHeaders.isRegisterMismatch(extracted)) || _bodyCode(data) == 'DEVICE_NOT_REGISTERED') {
            // the register context is stale (rebound, or never bound): reload it so the Register / Shift screens close or reopen
            onRegisterMismatch?.call();
          }
        case 401:
          final String? code401 = _bodyCode(data);
          if (code401 == 'SESSION_REVOKED') {
            message = extracted ?? 'Your session ended, please log in again';
          } else if (code401 == deviceTerminatedCode) {
            message = extracted ?? 'This device has been terminated by an administrator';
          } else {
            message = 'Unauthorized access';
          }
        case 403:
          // Surface the server's explanation for actionable 403 codes (device unplaced, disabled module/feature, approval, explicit forbid).
          final String? code403 = _bodyCode(data);
          message = (code403 == 'FORBIDDEN' ||
                  code403 == 'APPROVAL_REQUIRED' ||
                  code403 == 'DEVICE_UNPLACED' ||
                  code403 == 'DEVICE_UNASSIGNED' ||
                  code403 == 'MODULE_DISABLED' ||
                  code403 == 'FEATURE_DISABLED')
              ? (extracted ?? 'You do not have permission to do this')
              : 'You do not have permission to do this';
        case 404:
          message = 'Resource not found';
        case 409:
          message = extracted ?? 'Conflict';
        case 422:
          message = extracted ?? 'Validation error';
        case 500:
          message = extracted ?? 'Internal server error';
        default:
          message = 'Server error: $statusCode';
      }
    } else if (error.type == DioExceptionType.connectionTimeout) {
      message = 'Connection timeout';
    } else if (error.type == DioExceptionType.receiveTimeout) {
      message = 'Receive timeout';
    } else if (error.type == DioExceptionType.sendTimeout) {
      message = 'Send timeout';
    } else if (error.type == DioExceptionType.cancel) {
      message = 'Request cancelled';
    } else {
      message = error.message ?? 'Network error';
    }

    final body = error.response == null ? null : _bodyMap(error.response!.data);
    if (error.response == null && _isReachabilityError(error)) {
      return NetworkUnavailableException(
        message,
        causeType: error.type,
      );
    }
    return ApiException(
      message,
      statusCode: error.response?.statusCode,
      code: body?['code']?.toString(),
      actionType: body?['actionType']?.toString(),
      targetId: (body?['targetId'] as num?)?.toInt(),
      amount: (body?['amount'] as num?)?.toDouble(),
    );
  }

  String? _extractMessage(final data) {
    try {
      if (data == null) return null;
      if (data is String) {
        // Try decode JSON string
        final decoded = jsonDecode(data);
        if (decoded is Map && decoded['message'] != null) {
          return decoded['message'].toString();
        }
        return data;
      }
      if (data is Map && data['message'] != null) {
        return data['message'].toString();
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}

/// A lightweight API error that preserves HTTP status and a friendly message.
class ApiException implements Exception {
  ApiException(
    this.message, {
    this.statusCode,
    this.code,
    this.actionType,
    this.targetId,
    this.amount,
  });

  final String message;
  final int? statusCode;

  /// The server's machine-readable reason (`FORBIDDEN`, `APPROVAL_REQUIRED`, `SESSION_REVOKED`, ...), if it sent one.
  final String? code;

  /// For `APPROVAL_REQUIRED`: the action to approve, and what the approval token must be bound to.
  final String? actionType;
  final int? targetId;
  final double? amount;

  /// 403 + `APPROVAL_REQUIRED`: a manager's approval would let this action through.
  bool get isApprovalRequired => statusCode == 403 && code == 'APPROVAL_REQUIRED';

  /// 403 for any other reason: this user may not do that.
  bool get isForbidden => statusCode == 403 && !isApprovalRequired;

  /// 401 + `SESSION_REVOKED`.
  bool get isSessionRevoked => statusCode == 401 && code == 'SESSION_REVOKED';

  /// Transport/timeout error indicating the server cannot currently be reached.
  bool get isNetworkUnavailable => this is NetworkUnavailableException;

  @override
  String toString() => message;
}

/// Raised when HTTP transport fails before any server response is received
/// (offline Wi-Fi, server down, DNS/socket timeout). Callers use this to trigger
/// local offline fallbacks instead of treating the failure as a 4xx business rejection.
class NetworkUnavailableException extends ApiException {
  NetworkUnavailableException(
    super.message, {
    required this.causeType,
  });

  final DioExceptionType causeType;
}

// Singleton instance
final ApiService apiService = ApiService();

// Provider
final Provider<ApiService> apiServiceProvider =
    Provider<ApiService>((final Ref<ApiService> ref) => apiService);
