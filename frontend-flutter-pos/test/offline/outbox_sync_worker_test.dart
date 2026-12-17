import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/app_config.dart';
import 'package:frontend_flutter_pos/core/providers/connectivity_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/storage/offline_database.dart';
import 'package:frontend_flutter_pos/core/sync/bootstrap_sync_service.dart';
import 'package:frontend_flutter_pos/core/sync/outbox_sync_worker.dart';
import 'package:frontend_flutter_pos/features/pos/services/sale_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StatusAdapter implements HttpClientAdapter {
  _StatusAdapter(this.statusCode, this.bodyJson);

  final int statusCode;
  final String bodyJson;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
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

  final Future<Map<String, dynamic>> Function(Map<String, dynamic> payload) handler;

  @override
  Future<Map<String, dynamic>> syncOfflineSale(Map<String, dynamic> payload) =>
      handler(payload);
}

class _NoopBootstrap extends BootstrapSyncService {
  _NoopBootstrap(OfflineDatabase db)
      : super(api: ApiService(), database: db);

  @override
  Future<bool> syncNow({int? storeId, bool force = false}) async => true;
}

void main() {
  String buildJwt({required int expSeconds}) {
    final hdr = base64Url.encode(utf8.encode('{"alg":"HS256","typ":"JWT"}')).replaceAll('=', '');
    final pay = base64Url.encode(utf8.encode('{"sub":"u1","exp":$expSeconds}')).replaceAll('=', '');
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
      syncPayload: <String, dynamic>{'lines': <Object>[], 'payments': <Object>[]},
      stockDeductions: const <({int productId, double qty})>[],
    );
  }

  test('401 preserves queue and signals reauthRequired; 4xx conflict isolates without blocking next valid sale', () async {
    await seedPendingSale('sale-1');
    await seedPendingSale('sale-2');

    var call = 0;
    final worker = OutboxSyncWorker(
      database: db,
      saleService: _FakeSaleService((payload) async {
        call++;
        if (call == 1) {
          throw ApiException('Unauthorized access', statusCode: 401);
        }
        if (payload['clientRef'] == 'sale-1') {
          throw ApiException('Product deleted', statusCode: 400);
        }
        return <String, dynamic>{
          'sale': <String, dynamic>{'id': 99, 'invoiceNumber': 'INV-2026-0099'},
          'warnings': const <String>[],
        };
      }),
      bootstrapSyncService: _NoopBootstrap(db),
      connectivityNotifier: conn,
      tokenReader: () async => validToken,
    );
    addTearDown(worker.dispose);

    // First pass hits 401 on sale-1 -> stops cleanly without deleting sales.
    await worker.drainNow();
    expect(conn.state.reauthRequired, isTrue);
    expect((await db.getOutboxCounts()).pending, 2);

    // After re-login, sale-1 hits 400 -> isolated as CONFLICT; sale-2 still syncs!
    await worker.drainNow();
    final counts = await db.getOutboxCounts();
    expect(counts.pending, 0);
    expect(counts.conflict, 1);

    final ledger = await db.listOfflineSales();
    final synced = ledger.firstWhere((r) => r.clientRef == 'sale-2');
    expect(synced.syncStatus, SyncOutboxStatus.synced);
    expect(synced.serverInvoiceNumber, 'INV-2026-0099');
  });

  test('transport failure schedules retry and switches connectivity offline', () async {
    await seedPendingSale('sale-net-err');

    final worker = OutboxSyncWorker(
      database: db,
      saleService: _FakeSaleService((_) async {
        throw NetworkUnavailableException('Connection timeout', causeType: DioExceptionType.connectionTimeout);
      }),
      bootstrapSyncService: _NoopBootstrap(db),
      connectivityNotifier: conn,
      tokenReader: () async => validToken,
    );
    addTearDown(worker.dispose);

    await worker.drainNow();
    expect(conn.state.online, isFalse);
    expect((await db.getOutboxCounts()).pending, 1);
  });

  test('locally expired JWT pauses drain with reauthRequired without hitting API or logging out', () async {
    await seedPendingSale('sale-expired-jwt');
    var apiCalls = 0;

    final worker = OutboxSyncWorker(
      database: db,
      saleService: _FakeSaleService((_) async {
        apiCalls++;
        return const <String, dynamic>{};
      }),
      bootstrapSyncService: _NoopBootstrap(db),
      connectivityNotifier: conn,
      tokenReader: () async => expiredToken,
    );
    addTearDown(worker.dispose);

    await worker.drainNow();
    expect(apiCalls, 0);
    expect(conn.state.reauthRequired, isTrue);
    expect((await db.getOutboxCounts()).pending, 1);
  });

  test('syncOfflineSale 401 with deferUnauthorized triggers onDeferredUnauthorized instead of logging out mid-checkout', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      AppConfig.authTokenKey: validToken,
    });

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

    final dio = Dio(BaseOptions(baseUrl: 'https://pos.local'))
      ..httpClientAdapter = _StatusAdapter(401, '{"message":"Expired"}');
    final api = ApiService.forTesting(dio);
    final saleSvc = SaleService(api);

    await expectLater(
      saleSvc.syncOfflineSale(<String, dynamic>{'clientRef': 'bg-401'}),
      throwsA(isA<ApiException>()),
    );
    expect(unauthorizedCalls, 0);
    expect(deferredCalls, 1);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(AppConfig.authTokenKey), isNull);

    final revokedDio = Dio(BaseOptions(baseUrl: 'https://pos.local'))
      ..httpClientAdapter = _StatusAdapter(
        401,
        '{"code":"SESSION_REVOKED","message":"Revoked"}',
      );
    final revokedApi = ApiService.forTesting(revokedDio);
    await expectLater(
      SaleService(revokedApi).syncOfflineSale(<String, dynamic>{'clientRef': 'bg-revoked'}),
      throwsA(isA<ApiException>()),
    );
    expect(revokedCalls, 1);
    expect(unauthorizedCalls, 1);
  });

  test('offline-unlocked session with zero pending sales flags reauthRequired on expired token drain', () async {
    final worker = OutboxSyncWorker(
      database: db,
      saleService: _FakeSaleService((_) async => const <String, dynamic>{}),
      bootstrapSyncService: _NoopBootstrap(db),
      connectivityNotifier: conn,
      tokenReader: () async => null,
      isOfflineSessionReader: () => true,
    );
    addTearDown(worker.dispose);

    await worker.drainNow();
    expect(conn.state.reauthRequired, isTrue);
  });
}
