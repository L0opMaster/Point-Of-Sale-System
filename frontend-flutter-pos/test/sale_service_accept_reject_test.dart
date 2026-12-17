import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/sale_service.dart';

/// Captures whatever gets posted so tests can assert on the exact request
/// shape sent to the backend's accept/reject endpoints.
class CapturingApiService extends ApiService {
  Object? lastPostData;
  String? lastPostPath;
  bool sawData = false;

  @override
  Future<T> post<T>(String path,
      {Object? data,
      Map<String, dynamic>? queryParameters,
      T Function(Object? data)? fromJson,
      Map<String, dynamic>? headers}) async {
    lastPostPath = path;
    lastPostData = data;
    sawData = data != null;
    return <String, dynamic>{
      'id': 42,
      'status': 'HOLD',
      'grandTotal': 18000.0,
      'paidAmount': 0.0,
      'acceptanceStatus': 'ACCEPTED',
    } as T;
  }
}

/// Simulates the backend's `requireSubmittedForReview` 400 rejection for a
/// second accept/reject attempt on an already-decided order.
class _RejectingApiService extends ApiService {
  @override
  Future<T> post<T>(String path,
      {Object? data,
      Map<String, dynamic>? queryParameters,
      T Function(Object? data)? fromJson,
      Map<String, dynamic>? headers}) async {
    throw ApiException(
        'Cannot accept an order with acceptance status ACCEPTED',
        statusCode: 400);
  }
}

void main() {
  group('SaleService.acceptOrder', () {
    test('posts to /{id}/accept with no request body', () async {
      final api = CapturingApiService();
      final service = SaleService(api);

      await service.acceptOrder(42);

      expect(api.lastPostPath, '/api/pos/sales/42/accept');
      expect(api.sawData, isFalse);
    });

    test('parses acceptanceStatus back off the response', () async {
      final api = CapturingApiService();
      final service = SaleService(api);

      final result = await service.acceptOrder(42);

      expect(result.id, 42);
      expect(result.acceptanceStatus, 'ACCEPTED');
      // status (HOLD) stays untouched by the review step.
      expect(result.status, 'HOLD');
    });

    test('surfaces the backend\'s ApiException on a duplicate accept',
        () async {
      final service = SaleService(_RejectingApiService());

      await expectLater(
        () => service.acceptOrder(42),
        throwsA(isA<ApiException>().having(
            (e) => e.message,
            'message',
            contains('acceptance status'))),
      );
    });
  });

  group('SaleService.rejectOrder', () {
    test('posts to /{id}/reject with no request body', () async {
      final api = CapturingApiService();
      final service = SaleService(api);

      await service.rejectOrder(42);

      expect(api.lastPostPath, '/api/pos/sales/42/reject');
      expect(api.sawData, isFalse);
    });

    test('surfaces the backend\'s ApiException on a duplicate reject',
        () async {
      final service = SaleService(_RejectingApiService());

      await expectLater(
        () => service.rejectOrder(42),
        throwsA(isA<ApiException>()),
      );
    });
  });
}
