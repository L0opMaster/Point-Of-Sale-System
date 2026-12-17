import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';

/// Answers the app's HTTP calls with canned JSON so a screen can be built with
/// its real services and providers, without a backend. The longest matching
/// path wins; an unknown path is a 404 with an empty body.
class FakeBackend implements HttpClientAdapter {
  FakeBackend(this.routes, {this.fallback});

  /// Answer for a path no route matches (200). Null means 404.
  final Object? fallback;

  /// path prefix -> JSON body (a List or Map).
  final Map<String, Object> routes;
  final List<String> requests = [];

  /// Points the shared [apiService] at this fake. Call once per test.
  void install() => apiService.useHttpAdapter(this);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add('${options.method} ${options.path}');
    final keys = routes.keys.where(options.path.startsWith).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    if (keys.isEmpty && fallback != null) {
      return ResponseBody.fromString(
        jsonEncode(fallback),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    if (keys.isEmpty) {
      return ResponseBody.fromString(
        '{}',
        404,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode(routes[keys.first]),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
