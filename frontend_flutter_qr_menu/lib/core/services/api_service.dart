import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../config/app_config.dart';

/// Thin Dio wrapper matching the shape of `frontend-flutter-pos` /
/// `frontend_flutter_mobile`'s `ApiService` (same error-mapping table), but
/// deliberately simpler: every endpoint this app calls under
/// `/api/public/qr/**` is unauthenticated, so there is no auth-token
/// interceptor here.
class ApiService {
  ApiService() : _dio = Dio(_createDioOptions()) {
    if (kDebugMode) {
      _dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            debugPrint('API -> ${options.method} ${options.path}');
            handler.next(options);
          },
          onResponse: (response, handler) {
            debugPrint(
              'API <- ${response.requestOptions.method} '
              '${response.requestOptions.path} -> ${response.statusCode}',
            );
            handler.next(response);
          },
          onError: (error, handler) {
            debugPrint(
              'API <- ${error.requestOptions.method} '
              '${error.requestOptions.path} -> ERR ${error.response?.statusCode ?? error.type}',
            );
            handler.next(error);
          },
        ),
      );
    }
  }

  final Dio _dio;

  static BaseOptions _createDioOptions() => BaseOptions(
    baseUrl: AppConfig.apiBaseUrl,
    connectTimeout: const Duration(seconds: 20),
    receiveTimeout: const Duration(seconds: 20),
    headers: <String, dynamic>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'X-Client-App': 'QR_MENU',
    },
  );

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
  }) async {
    try {
      final response = await _dio.post(
        path,
        data: data,
        queryParameters: queryParameters,
      );
      return fromJson != null ? fromJson(response.data) : response.data as T;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  ApiException _handleError(final DioException error) {
    if (error.response != null) {
      final statusCode = error.response!.statusCode;
      final extracted = _extractMessage(error.response!.data);
      final code = _extractCode(error.response!.data);
      switch (statusCode) {
        case 400:
          return ApiException(
            extracted ?? 'Bad request',
            statusCode: statusCode,
            code: code,
            isNetworkError: false,
          );
        case 403:
          return ApiException(
            extracted ?? 'QR ordering is currently disabled',
            statusCode: statusCode,
            code: code,
            isNetworkError: false,
          );
        case 404:
          return ApiException(
            extracted ?? 'Not found',
            statusCode: statusCode,
            code: code,
            isNetworkError: false,
          );
        case 429:
          return ApiException(
            extracted ?? 'Too many requests. Please wait a few seconds and try again.',
            statusCode: statusCode,
            code: code,
            isNetworkError: false,
          );
        default:
          return ApiException(
            extracted ??
                'Server error${statusCode != null ? ' ($statusCode)' : ''}',
            statusCode: statusCode,
            code: code,
            isNetworkError: false,
          );
      }
    }

    // No response at all -> connection/timeout/DNS failure. Always treated
    // as a network error so the UI can show the "check your connection"
    // messaging and, critically, never clear the customer's cart.
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.connectionError:
        return const ApiException('Network error', isNetworkError: true);
      case DioExceptionType.cancel:
        return const ApiException('Request cancelled', isNetworkError: true);
      default:
        return ApiException(
          error.message ?? 'Network error',
          isNetworkError: true,
        );
    }
  }

  String? _extractCode(final dynamic data) {
    try {
      final dynamic decoded = data is String ? jsonDecode(data) : data;
      if (decoded is Map && decoded['code'] != null) {
        return decoded['code'].toString();
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  String? _extractMessage(final dynamic data) {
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

/// A lightweight API error preserving HTTP status, a friendly message, and
/// whether this looked like a connectivity problem (vs. a backend-rejected
/// request) so callers can show distinct messaging.
class ApiException implements Exception {
  const ApiException(
    this.message, {
    this.statusCode,
    this.code,
    this.isNetworkError = false,
  });

  final String message;
  final int? statusCode;
  final String? code;
  final bool isNetworkError;

  @override
  String toString() => message;
}
