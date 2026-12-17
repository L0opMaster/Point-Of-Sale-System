import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/providers/dining_session_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/dining_session_service.dart';

/// Same minimal fake as api_held_ticket_service_test.dart's — a real
/// `ApiService` talks to Dio/HTTP, so service-layer tests substitute this
/// in-memory stand-in instead.
class FakeApiService extends ApiService {
  final Map<String, dynamic> _getResponses = {};
  final Map<String, dynamic> _postResponses = {};
  final List<String> calls = [];
  final List<Object?> postBodies = [];

  void whenGet(String path, dynamic response) => _getResponses[path] = response;
  void whenPost(String path, dynamic response) =>
      _postResponses[path] = response;

  @override
  Future<T> get<T>(String path,
      {Map<String, dynamic>? queryParameters,
      T Function(Object? data)? fromJson}) async {
    calls.add('GET $path');
    if (!_getResponses.containsKey(path)) {
      throw StateError('No stub for GET $path');
    }
    return _getResponses[path] as T;
  }

  @override
  Future<T> post<T>(String path,
      {Object? data,
      Map<String, dynamic>? queryParameters,
      T Function(Object? data)? fromJson,
      Map<String, dynamic>? headers}) async {
    calls.add('POST $path');
    postBodies.add(data);
    if (!_postResponses.containsKey(path)) {
      throw StateError('No stub for POST $path');
    }
    return _postResponses[path] as T;
  }
}

Map<String, dynamic> _sessionJson({
  required int id,
  required String tableNumber,
  required String status,
}) =>
    {
      'id': id,
      'tableId': id,
      'tableNumber': tableNumber,
      'status': status,
      'orders': [
        {
          'saleId': 101,
          'saleNumber': 'TKT-2026-00101',
          'status': 'HOLD',
          'orderSource': 'WAITER',
          'grandTotal': 5.00,
        },
        {
          'saleId': 102,
          'saleNumber': 'TKT-2026-00102',
          'status': 'HOLD',
          'orderSource': 'CUSTOMER',
          'grandTotal': 4.00,
        },
      ],
      'openBill': {
        'items': [
          {
            'saleId': 101,
            'productNameEn': 'Coffee',
            'quantity': 2,
            'unitPrice': 2.50,
            'lineTotal': 5.00,
          },
        ],
        'subtotal': 9.00,
        'taxAmount': 0.00,
        'grandTotal': 9.00,
        'paidAmount': 0,
        'balanceDue': 9.00,
        'currency': 'USD',
      },
    };

void main() {
  group('ApiDiningSessionService', () {
    late FakeApiService fakeApi;
    late ApiDiningSessionService service;

    setUp(() {
      fakeApi = FakeApiService();
      service = ApiDiningSessionService(fakeApi);
    });

    test('listOpen calls GET /api/pos/dining-sessions/open and maps every row', () async {
      fakeApi.whenGet('/api/pos/dining-sessions/open', [
        _sessionJson(id: 501, tableNumber: 'T1', status: 'OPEN'),
        _sessionJson(id: 502, tableNumber: 'T2', status: 'OPEN'),
      ]);

      final sessions = await service.listOpen();

      expect(fakeApi.calls, ['GET /api/pos/dining-sessions/open']);
      expect(sessions, hasLength(2));
      expect(sessions[0].id, 501);
      expect(sessions[0].tableNumber, 'T1');
      expect(sessions[0].orders, hasLength(2));
      expect(sessions[0].openBill?.grandTotal, 9.00);
      expect(sessions[1].id, 502);
      expect(sessions[1].tableNumber, 'T2');
    });

    test('listOpen returns an empty list when no table has an open bill', () async {
      fakeApi.whenGet('/api/pos/dining-sessions/open', <dynamic>[]);

      final sessions = await service.listOpen();

      expect(sessions, isEmpty);
    });

    test('getById calls GET /api/pos/dining-sessions/{id} and maps the session', () async {
      fakeApi.whenGet(
        '/api/pos/dining-sessions/501',
        _sessionJson(id: 501, tableNumber: 'T1', status: 'OPEN'),
      );

      final session = await service.getById(501);

      expect(fakeApi.calls, ['GET /api/pos/dining-sessions/501']);
      expect(session.id, 501);
      expect(session.tableNumber, 'T1');
      expect(session.isOpen, isTrue);
      expect(session.orders.map((o) => o.saleId), containsAll([101, 102]));
      expect(session.openBill?.items.single.productNameEn, 'Coffee');
    });

    test('sendToKitchen calls POST /api/pos/dining-sessions/{id}/send-to-kitchen and returns how many were sent', () async {
      fakeApi.whenPost('/api/pos/dining-sessions/501/send-to-kitchen', [
        {'id': 900, 'saleId': 102},
      ]);

      final sentCount = await service.sendToKitchen(501);

      expect(fakeApi.calls, ['POST /api/pos/dining-sessions/501/send-to-kitchen']);
      expect(sentCount, 1);
    });

    test('sendToKitchen returns 0 when nothing was unsent, without throwing', () async {
      fakeApi.whenPost('/api/pos/dining-sessions/501/send-to-kitchen', <dynamic>[]);

      final sentCount = await service.sendToKitchen(501);

      expect(sentCount, 0);
    });

    test('moveTable calls POST /api/pos/dining-sessions/{id}/move-table with the target table and returns the moved session', () async {
      fakeApi.whenPost('/api/pos/dining-sessions/501/move-table',
          _sessionJson(id: 501, tableNumber: 'A2', status: 'OPEN'));

      final moved = await service.moveTable(501, 7);

      expect(fakeApi.calls, ['POST /api/pos/dining-sessions/501/move-table']);
      expect(fakeApi.postBodies.single, {'targetTableId': 7});
      expect(moved.tableNumber, 'A2');
    });

    test('payOpenBill calls POST /api/pos/dining-sessions/{id}/pay with the payments, never a per-Sale endpoint', () async {
      fakeApi.whenPost('/api/pos/dining-sessions/501/pay', {
        'billNumber': 'BILL-501',
        'sessionId': 501,
        'tableId': 1,
        'tableNumber': 'T1',
        'saleIds': [101, 102],
        'items': [
          {
            'saleId': 101,
            'productNameEn': 'Coffee',
            'quantity': 2,
            'unitPrice': 2.50,
            'lineTotal': 5.00,
          },
          {
            'saleId': 102,
            'productNameEn': 'Cake',
            'quantity': 1,
            'unitPrice': 4.00,
            'lineTotal': 4.00,
          },
        ],
        'subtotal': 9.00,
        'taxAmount': 0.00,
        'grandTotal': 9.00,
        'amountPaid': 9.00,
        'changeAmount': 0.00,
        'currency': 'USD',
        'paidAt': '2026-08-28T02:00:00Z',
      });

      final receipt = await service.payOpenBill(
        501,
        [
          {'method': 'CASH', 'amount': 9.00}
        ],
      );

      expect(fakeApi.calls, ['POST /api/pos/dining-sessions/501/pay']);
      expect(fakeApi.calls.any((c) => c.contains('/api/pos/sales/')), isFalse);
      expect(
        fakeApi.postBodies.single,
        {
          'payments': [
            {'method': 'CASH', 'amount': 9.00}
          ]
        },
      );
      expect(receipt.sessionId, 501);
      expect(receipt.saleIds, containsAll([101, 102]));
      // The combined bill contains items from EVERY Sale on the session,
      // not just the first one.
      expect(receipt.items, hasLength(2));
      expect(receipt.items.map((i) => i.saleId), containsAll([101, 102]));
      expect(receipt.grandTotal, 9.00);
      expect(receipt.amountPaid, 9.00);
    });

    test('creditOpenBill calls POST /api/pos/dining-sessions/{id}/credit with the customer, never a per-Sale endpoint', () async {
      fakeApi.whenPost('/api/pos/dining-sessions/501/credit', {
        'billNumber': 'BILL-501',
        'sessionId': 501,
        'tableId': 1,
        'tableNumber': 'T1',
        'saleIds': [101, 102],
        'items': [
          {
            'saleId': 101,
            'productNameEn': 'Coffee',
            'quantity': 2,
            'unitPrice': 2.50,
            'lineTotal': 5.00,
          },
          {
            'saleId': 102,
            'productNameEn': 'Cake',
            'quantity': 1,
            'unitPrice': 4.00,
            'lineTotal': 4.00,
          },
        ],
        'subtotal': 9.00,
        'taxAmount': 0.00,
        'grandTotal': 9.00,
        'customerId': 7,
        'customerName': 'Jane Doe',
        'creditAmount': 9.00,
        'dueAt': '2026-09-27T00:00:00Z',
        'currency': 'USD',
        'creditedAt': '2026-08-28T02:00:00Z',
      });

      final receipt = await service.creditOpenBill(
        501,
        customerId: 7,
        dueDate: '2026-09-27',
      );

      expect(fakeApi.calls, ['POST /api/pos/dining-sessions/501/credit']);
      expect(fakeApi.calls.any((c) => c.contains('/api/pos/sales/')), isFalse);
      expect(
        fakeApi.postBodies.single,
        {'customerId': 7, 'dueDate': '2026-09-27'},
      );
      expect(receipt.sessionId, 501);
      expect(receipt.customerId, 7);
      expect(receipt.items, hasLength(2));
      expect(receipt.creditAmount, 9.00);
    });
  });

  group('DiningSessionsNotifier (read-only provider)', () {
    test('loadOpenSessions populates state.sessions on success', () async {
      final fakeApi = FakeApiService();
      fakeApi.whenGet('/api/pos/dining-sessions/open', [
        _sessionJson(id: 501, tableNumber: 'T1', status: 'OPEN'),
      ]);

      final container = ProviderContainer(overrides: [
        diningSessionServiceProvider
            .overrideWithValue(ApiDiningSessionService(fakeApi)),
      ]);
      addTearDown(container.dispose);

      expect(container.read(diningSessionsProvider).sessions, isEmpty);

      await container.read(diningSessionsProvider.notifier).loadOpenSessions();

      final state = container.read(diningSessionsProvider);
      expect(state.loading, isFalse);
      expect(state.error, isNull);
      expect(state.sessions, hasLength(1));
      expect(state.sessions.single.tableNumber, 'T1');
    });

    test('loadOpenSessions surfaces a failure via state.error without throwing', () async {
      final fakeApi = FakeApiService(); // no stub registered -> throws StateError

      final container = ProviderContainer(overrides: [
        diningSessionServiceProvider
            .overrideWithValue(ApiDiningSessionService(fakeApi)),
      ]);
      addTearDown(container.dispose);

      await container.read(diningSessionsProvider.notifier).loadOpenSessions();

      final state = container.read(diningSessionsProvider);
      expect(state.loading, isFalse);
      expect(state.error, isNotNull);
      expect(state.sessions, isEmpty);
    });

    test('payOpenBill removes the now-closed session from the list on success', () async {
      final fakeApi = FakeApiService();
      // Before payment: session 501 is still open.
      fakeApi.whenGet('/api/pos/dining-sessions/open', [
        _sessionJson(id: 501, tableNumber: 'T1', status: 'OPEN'),
      ]);
      fakeApi.whenPost('/api/pos/dining-sessions/501/pay', {
        'sessionId': 501,
        'saleIds': [101, 102],
        'items': [],
        'subtotal': 9.00,
        'taxAmount': 0.00,
        'grandTotal': 9.00,
        'amountPaid': 9.00,
        'changeAmount': 0.00,
      });

      final container = ProviderContainer(overrides: [
        diningSessionServiceProvider
            .overrideWithValue(ApiDiningSessionService(fakeApi)),
      ]);
      addTearDown(container.dispose);

      await container.read(diningSessionsProvider.notifier).loadOpenSessions();
      expect(container.read(diningSessionsProvider).sessions, hasLength(1));

      // After payment: the backend no longer returns it (balanceDue == 0,
      // session CLOSED) — simulate that by swapping the GET stub before the
      // notifier's post-payment reload runs.
      fakeApi.whenGet('/api/pos/dining-sessions/open', <dynamic>[]);

      await container
          .read(diningSessionsProvider.notifier)
          .payOpenBill(501, [
        {'method': 'CASH', 'amount': 9.00}
      ]);

      final state = container.read(diningSessionsProvider);
      expect(state.sessions, isEmpty,
          reason: 'a successfully paid session must be refreshed away, not linger in the list');
      expect(
        fakeApi.calls,
        ['GET /api/pos/dining-sessions/open', 'POST /api/pos/dining-sessions/501/pay', 'GET /api/pos/dining-sessions/open'],
      );
    });

    test('creditOpenBill removes the now-closed session from the list on success', () async {
      final fakeApi = FakeApiService();
      fakeApi.whenGet('/api/pos/dining-sessions/open', [
        _sessionJson(id: 501, tableNumber: 'T1', status: 'OPEN'),
      ]);
      fakeApi.whenPost('/api/pos/dining-sessions/501/credit', {
        'sessionId': 501,
        'saleIds': [101, 102],
        'items': [],
        'subtotal': 9.00,
        'taxAmount': 0.00,
        'grandTotal': 9.00,
        'customerId': 7,
        'creditAmount': 9.00,
      });

      final container = ProviderContainer(overrides: [
        diningSessionServiceProvider
            .overrideWithValue(ApiDiningSessionService(fakeApi)),
      ]);
      addTearDown(container.dispose);

      await container.read(diningSessionsProvider.notifier).loadOpenSessions();
      expect(container.read(diningSessionsProvider).sessions, hasLength(1));

      fakeApi.whenGet('/api/pos/dining-sessions/open', <dynamic>[]);

      await container
          .read(diningSessionsProvider.notifier)
          .creditOpenBill(501, customerId: 7);

      final state = container.read(diningSessionsProvider);
      expect(state.sessions, isEmpty,
          reason: 'a successfully credited session must be refreshed away, not linger in the list');
    });
  });

  test('diningSessionServiceProvider exposes an ApiDiningSessionService by default', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      container.read(diningSessionServiceProvider),
      isA<ApiDiningSessionService>(),
    );
  });
}
