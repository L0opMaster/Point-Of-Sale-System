import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';
import 'terminal_id_service.dart';

/// Thin wrapper around Dio that every service in this app calls to talk to
/// the backend over HTTP. Ported from
/// `frontend-flutter-pos/lib/core/services/api_service.dart` (same shape
/// reused by `frontend_flutter_displayscreen_kitchen`) — kept close to
/// byte-identical so this app's networking behaves exactly like the rest
/// of the fleet: bearer-token auth header, 401 -> clear token + notify,
/// and friendly error messages out of `ApiException`.
///
/// The auth token is cached in SharedPreferences (see `_getAuthToken`/
/// `_clearAuthToken` below) so it survives app restarts.
class ApiService {
  ApiService() : _dio = Dio(_createDioOptions()) {
    _setupInterceptors();
  }
  final Dio _dio;

  static BaseOptions _createDioOptions() => BaseOptions(
        baseUrl: AppConfig.apiBaseUrl,
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 30),
        headers: <String, dynamic>{
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          ClientAppIdentity.headerName: ClientAppIdentity.waiterApp,
        },
      );

  static const StoreScopeRules _storeScopeRules = StoreScopeRules(
    lists: <String>{
      '/api/tables/active',
      '/api/pos/kitchen-tickets',
      '/api/products/pos-catalog',
    },
    reports: <String>{},
  );

  void _setupInterceptors() {
    _dio.interceptors.addAll(<Interceptor>[
      InterceptorsWrapper(
        onRequest: (
          final RequestOptions options,
          final RequestInterceptorHandler handler,
        ) async {
          final token = await _getAuthToken();
          if (token != null) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          if (!options.headers.containsKey('X-Terminal-Id')) {
            try {
              options.headers['X-Terminal-Id'] =
                  await TerminalIdService.getOrCreate();
            } catch (_) {
              // Ignore in headless unit tests without plugin channels.
            }
          }
          final int? storeId = resolveStoreId?.call();
          if (storeId != null &&
              _storeScopeRules.appliesTo(options.method, options.path) &&
              !options.queryParameters.containsKey('storeId')) {
            options.queryParameters['storeId'] = storeId;
          }
          handler.next(options);
        },
        onError: (
          final DioException error,
          final ErrorInterceptorHandler handler,
        ) async {
          final bool isLoginRequest =
              error.requestOptions.path.contains('/api/auth/login');
          final code = _extractCode(error.response?.data);
          if (error.response?.statusCode == 401 && !isLoginRequest) {
            // Session is no longer valid: clear the stored token and notify
            // the app so it can route back to login.
            await _clearAuthToken();
            // A terminated device is told so apart from an ordinary expired session: the login screen then says "Device Revoked".
            if (code == deviceTerminatedCode) {
              onDeviceTerminated?.call();
            }
            onUnauthorized?.call();
          } else if (error.response?.statusCode == 403 && !isLoginRequest) {
            if (code == deviceUnassignedCode) {
              onDeviceUnassigned?.call();
            } else if (code == moduleDisabledCode) {
              onModuleDisabled?.call();
            }
          }
          handler.next(error);
        },
      ),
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
                ' -> ERR ${error.response?.statusCode ?? error.type}');
            handler.next(error);
          },
        ),
    ]);
  }

  /// Optional callback invoked when the backend rejects the session (HTTP
  /// 401). Set this from app startup to trigger logout / navigate to login.
  static void Function()? onUnauthorized;

  /// The backend's `code` for a 401 from a device a manager terminated (see `DeviceContextFilter`), also sent at sign-in.
  static const String deviceTerminatedCode = 'DEVICE_TERMINATED';
  static const String deviceUnassignedCode = 'DEVICE_UNASSIGNED';
  static const String moduleDisabledCode = 'MODULE_DISABLED';

  /// Invoked, before [onUnauthorized], when the 401 says this device was terminated.
  static void Function()? onDeviceTerminated;

  /// Invoked when a 403 `DEVICE_UNASSIGNED` indicates this device is not yet assigned to a store.
  static void Function()? onDeviceUnassigned;

  /// Invoked when a 403 `MODULE_DISABLED` indicates feature modules changed mid-session.
  static void Function()? onModuleDisabled;

  /// Resolves the assigned store ID for store-scoped GET requests.
  static int? Function()? resolveStoreId;

  Future<void> _clearAuthToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConfig.authTokenKey);
  }

  Future<String?> _getAuthToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(AppConfig.authTokenKey);
  }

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

  Exception _handleError(final DioException error) {
    var message = 'An error occurred';

    if (error.response != null) {
      final statusCode = error.response!.statusCode;
      final data = error.response!.data;
      final extracted = _extractMessage(data);
      switch (statusCode) {
        case 400:
          message = extracted ?? 'Bad request';
        case 401:
          message = extracted ?? 'Unauthorized access';
        case 403:
          message = extracted ?? 'Access forbidden';
        case 404:
          message = 'Resource not found';
        case 409:
          message = extracted ?? 'Conflict';
        case 422:
          message = extracted ?? 'Validation error';
        case 429:
          message = extracted ?? 'Too many requests. Please wait a few seconds and try again.';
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

    return ApiException(
      message,
      statusCode: error.response?.statusCode,
      code: _extractCode(error.response?.data),
    );
  }

  /// The backend's machine-readable `code` (e.g. `DEVICE_TERMINATED`, `TERMINAL_ID_REQUIRED`) out of an error body, if it sent one.
  String? _extractCode(final Object? data) {
    try {
      final Object? decoded = data is String ? jsonDecode(data) : data;
      if (decoded is Map && decoded['code'] != null) {
        return decoded['code'].toString();
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  String? _extractMessage(final Object? data) {
    try {
      if (data == null) return null;
      if (data is String) {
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
  ApiException(this.message, {this.statusCode, this.code});

  final String message;
  final int? statusCode;

  /// The backend's machine-readable reason, when it sent one (e.g. `DEVICE_TERMINATED`).
  final String? code;

  @override
  String toString() => message;
}

// Singleton instance
final ApiService apiService = ApiService();

// Provider
final Provider<ApiService> apiServiceProvider =
    Provider<ApiService>((final Ref<ApiService> ref) => apiService);
