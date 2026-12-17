import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/app_version.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CapturingAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    return ResponseBody.fromString('{}', 200, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('every API call carries the app version, the app name and the platform', () async {
    final adapter = _CapturingAdapter();
    final api = ApiService.forTesting(Dio(BaseOptions(baseUrl: 'http://pos.test'))..httpClientAdapter = adapter);

    await api.get<Map<String, dynamic>>('/api/products');
    await api.post<Map<String, dynamic>>('/api/inventory/adjust', data: {'productId': 1});
    await api.put<Map<String, dynamic>>('/api/products/1/cost', data: {'newCost': 1});

    expect(adapter.requests, hasLength(3));
    for (final r in adapter.requests) {
      expect(r.headers['X-App-Version'], '1.1.0+2', reason: r.path);
      expect(r.headers['X-App-Name'], 'kaknnea-pos', reason: r.path);
      expect(r.headers['X-App-Platform'], isNotEmpty, reason: r.path);
    }
  });

  test('the version in the code equals the version in pubspec.yaml', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    expect(line.substring('version:'.length).trim(), '$kAppVersionName+$kAppBuildNumber');
  });
}
