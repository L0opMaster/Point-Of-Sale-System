import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/providers/connectivity_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/core/services/auth_token_store.dart';
import 'package:frontend_flutter_mobile_app/core/storage/offline_database.dart';
import 'package:frontend_flutter_mobile_app/core/sync/bootstrap_sync_service.dart';
import 'package:frontend_flutter_mobile_app/core/sync/outbox_sync_worker.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/sale_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StatusAdapter implements HttpClientAdapter {
  _StatusAdapter(this.statusCode, this.bodyJson);

  final int statusCode;
  final String bodyJson;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromString(
        bodyJson,
        statusCode,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['application/json'],
        },
      );

  @override
  void close({bool force = false}) {}
}

class _FakeSaleService extends SaleService {
  _FakeSaleService(this.handler) : super(ApiService());

  final Future<Map<String, dynamic>> Function(Map<String, dynamic> payload)
  handler;

  @override
  Future<Map<String, dynamic>> syncOfflineSale(Map<String, dynamic> payload) =>
      handler(payload);
}

class _SpyBootstrap extends BootstrapSyncService {
  _SpyBootstrap(OfflineDatabase db) : super(api: ApiService(), database: db);

  int calls = 0;
  bool? lastForce;

  @override
  Future<bool> syncNow({int? storeId, bool force = false}) async {
    calls++;
    lastForce = force;
    return true;
  }
}

void main() {
  String buildJwt({required int expSeconds}) {
    final hdr = base64Url
        .encode(utf8.encode('{"alg":"HS256","typ":"JWT"}'))
        .replaceAll('=', '');
    final pay = base64Url
        .encode(utf8.encode('{"sub":"u1","exp":$expSeconds}'))
        .replaceAll('=', '');
    return '$hdr.$pay.sig';
  }

  final validToken = buildJwt(expSeconds: 4102444800); // year 2100
  final expiredToken = buildJwt(expSeconds: 1577836800); // year 2020

  late OfflineDatabase db;
  late ConnectivityStatusNotifier conn;

  setUp(() async {
    db = OfflineDatabase.inMemory();
    await db.open();
    conn = ConnectivityStatusNotifier(
      healthProbe: () async => true,
      startMonitoring: false,
    );
    conn.markOnline();
  });

  tearDown(() async {
    conn.dispose();
    await db.close();
  });

  Future<void> seedPendingSale(String clientRef) async {
    await db.recordOfflineSale(
      clientRef: clientRef,
      terminalShortCode: 'T1',
      storeId: 1,
      shiftId: 1,
      grandTotal: 5.0,
      paidAmount: 5.0,
      syncPayload: <String, dynamic>{
        'lines': <Object>[],
        'payments': <Object>[],
      },
      stockDeductions: const <({int productId, double qty})>[],
    );
  }

  test(
    'FIFO drain, 401 preserves queue with reauthRequired, and 4xx conflict isolates without blocking next valid sale',
    () async {
      await seedPendingSale('sale-1');
      await seedPendingSale('sale-2');

      var call = 0;
      final sentOrder = <String>[];
      final worker = OutboxSyncWorker(
        database: db,
        saleService: _FakeSaleService((payload) async {
          call++;
          sentOrder.add(payload['clientRef'] as String);
          if (call == 1) {
            throw ApiException('Unauthorized access', statusCode: 401);
          }
          if (payload['clientRef'] == 'sale-1') {
            throw ApiException('Product deleted', statusCode: 400);
          }
          return <String, dynamic>{
            'sale': <String, dynamic>{
              'id': 99,
              'invoiceNumber': 'INV-2026-0099',
            },
            'warnings': const <String>[],
          };
        }),
        bootstrapSyncService: _SpyBootstrap(db),
        connectivityNotifier: conn,
        tokenReader: () async => validToken,
      );
      addTearDown(worker.dispose);

      await worker.drainNow();
      expect(conn.state.reauthRequired, isTrue);
      expect((await db.getOutboxCounts()).pending, 2);

      await worker.drainNow();
      expect(sentOrder, <String>['sale-1', 'sale-1', 'sale-2']);
      final counts = await db.getOutboxCounts();
      expect(counts.pending, 0);
      expect(counts.conflict, 1);

      final ledger = await db.listOfflineSales();
      final synced = ledger.firstWhere((r) => r.clientRef == 'sale-2');
      expect(synced.syncStatus, SyncOutboxStatus.synced);
      expect(synced.serverInvoiceNumber, 'INV-2026-0099');
    },
  );

  test(
    '5xx error schedules exponential backoff retry without marking conflict',
    () async {
      await seedPendingSale('sale-500');

      final worker = OutboxSyncWorker(
        database: db,
        saleService: _FakeSaleService((_) async {
          throw ApiException('Internal server error', statusCode: 500);
        }),
        bootstrapSyncService: _SpyBootstrap(db),
        connectivityNotifier: conn,
        tokenReader: () async => validToken,
      );
      addTearDown(worker.dispose);

      await worker.drainNow();
      final counts = await db.getOutboxCounts();
      expect(counts.pending, 1);
      expect(counts.conflict, 0);

      // Should not immediately claim again while next_attempt_at is in the future.
      expect(await db.claimNextDuePendingOutboxItem(), isNull);
    },
  );

  test(
    'transport failure schedules retry and switches connectivity offline',
    () async {
      await seedPendingSale('sale-net-err');

      final worker = OutboxSyncWorker(
        database: db,
        saleService: _FakeSaleService((_) async {
          throw NetworkUnavailableException(
            'Connection timeout',
            causeType: DioExceptionType.connectionTimeout,
          );
        }),
        bootstrapSyncService: _SpyBootstrap(db),
        connectivityNotifier: conn,
        tokenReader: () async => validToken,
      );
      addTearDown(worker.dispose);

      await worker.drainNow();
      expect(conn.state.online, isFalse);
      expect((await db.getOutboxCounts()).pending, 1);
    },
  );

  test(
    'locally expired JWT pauses drain with reauthRequired without hitting API',
    () async {
      await seedPendingSale('sale-expired-jwt');
      var apiCalls = 0;

      final worker = OutboxSyncWorker(
        database: db,
        saleService: _FakeSaleService((_) async {
          apiCalls++;
          return const <String, dynamic>{};
        }),
        bootstrapSyncService: _SpyBootstrap(db),
        connectivityNotifier: conn,
        tokenReader: () async => expiredToken,
      );
      addTearDown(worker.dispose);

      await worker.drainNow();
      expect(apiCalls, 0);
      expect(conn.state.reauthRequired, isTrue);
      expect((await db.getOutboxCounts()).pending, 1);
    },
  );

  test(
    'onConnectedTransition drains outbox and forces bootstrap refresh',
    () async {
      await seedPendingSale('sale-reconnect');
      final bootstrap = _SpyBootstrap(db);
      final worker = OutboxSyncWorker(
        database: db,
        saleService: _FakeSaleService((_) async {
          return <String, dynamic>{
            'sale': <String, dynamic>{
              'id': 123,
              'invoiceNumber': 'INV-2026-0123',
            },
          };
        }),
        bootstrapSyncService: bootstrap,
        connectivityNotifier: conn,
        tokenReader: () async => validToken,
      );
      addTearDown(worker.dispose);

      await worker.onConnectedTransition();
      expect((await db.getOutboxCounts()).pending, 0);
      expect(bootstrap.calls, 1);
      expect(bootstrap.lastForce, isTrue);
    },
  );

  test(
    'offline-unlocked session with zero pending sales flags reauthRequired on drain with expired/missing token',
    () async {
      final worker = OutboxSyncWorker(
        database: db,
        saleService: _FakeSaleService((_) async => const <String, dynamic>{}),
        bootstrapSyncService: _SpyBootstrap(db),
        connectivityNotifier: conn,
        tokenReader: () async => null,
        isOfflineSessionReader: () => true,
      );
      addTearDown(worker.dispose);

      await worker.drainNow();
      expect(conn.state.reauthRequired, isTrue);
    },
  );

  test(
    'syncOfflineSale 401 with deferUnauthorized triggers onDeferredUnauthorized instead of logging out mid-checkout',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await AuthTokenStore.write(validToken);

      var unauthorizedCalls = 0;
      var deferredCalls = 0;
      var revokedCalls = 0;
      ApiService.onUnauthorized = () => unauthorizedCalls++;
      ApiService.onDeferredUnauthorized = () => deferredCalls++;
      ApiService.onSessionRevoked = () => revokedCalls++;
      addTearDown(() {
        ApiService.onUnauthorized = null;
        ApiService.onDeferredUnauthorized = null;
        ApiService.onSessionRevoked = null;
      });

      final api = ApiService.forTesting(Dio())
        ..useHttpAdapter(_StatusAdapter(401, '{"message":"Expired"}'));
      final saleSvc = SaleService(api);

      await expectLater(
        saleSvc.syncOfflineSale(<String, dynamic>{'clientRef': 'bg-401'}),
        throwsA(isA<ApiException>()),
      );
      expect(unauthorizedCalls, 0);
      expect(deferredCalls, 1);
      expect(await AuthTokenStore.read(), isNull);

      // Explicit SESSION_REVOKED still forces immediate logout.
      final revokedApi = ApiService.forTesting(Dio())
        ..useHttpAdapter(
          _StatusAdapter(401, '{"code":"SESSION_REVOKED","message":"Revoked"}'),
        );
      await expectLater(
        SaleService(revokedApi).syncOfflineSale(<String, dynamic>{
          'clientRef': 'bg-revoked',
        }),
        throwsA(isA<ApiException>()),
      );
      expect(revokedCalls, 1);
      expect(unauthorizedCalls, 1);
    },
  );
}
