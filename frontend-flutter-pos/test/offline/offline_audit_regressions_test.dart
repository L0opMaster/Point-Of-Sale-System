import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/device_register_context.dart';
import 'package:frontend_flutter_pos/core/models/store_type.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/company_provider.dart';
import 'package:frontend_flutter_pos/core/providers/connectivity_provider.dart';
import 'package:frontend_flutter_pos/core/providers/device_register_provider.dart';
import 'package:frontend_flutter_pos/core/providers/my_stores_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/device_register_service.dart';
import 'package:frontend_flutter_pos/core/services/offline_pin_store.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/core/storage/offline_database.dart';
import 'package:frontend_flutter_pos/core/storage/web_offline_cache.dart';
import 'package:frontend_flutter_pos/core/sync/bootstrap_sync_service.dart';
import 'package:frontend_flutter_pos/core/widgets/connectivity_status_chip.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/modifier_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/shift_model.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/product_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/receipt_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/shift_provider.dart';
import 'package:frontend_flutter_pos/features/pos/screens/offline_sync_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/held_ticket_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/offline_checkout_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/sale_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/shift_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);
}

class _FakeDeviceRegisterService extends DeviceRegisterService {
  _FakeDeviceRegisterService(this.handler) : super(ApiService());

  final Future<DeviceRegisterContext> Function() handler;

  @override
  Future<DeviceRegisterContext> fetchCurrent() => handler();
}

class _FakeShiftService extends ApiShiftService {
  _FakeShiftService(this.handler, {this.forceCloseHandler}) : super(ApiService());

  final Future<Shift?> Function() handler;
  final Future<Shift> Function(int shiftId, double closingCash)? forceCloseHandler;

  @override
  Future<Shift?> getActiveShift() => handler();

  @override
  Future<Shift> forceCloseShift(
    int shiftId,
    double closingCash, {
    required String managerEmail,
    required String managerPassword,
    required String reason,
  }) =>
      forceCloseHandler != null
          ? forceCloseHandler!(shiftId, closingCash)
          : super.forceCloseShift(
              shiftId,
              closingCash,
              managerEmail: managerEmail,
              managerPassword: managerPassword,
              reason: reason,
            );
}

class _StubCartService extends CartService {
  @override
  Future<void> clearCart() async {}
  @override
  Future<List<CartItem>> getCartItems() async => const <CartItem>[];
  @override
  Future<void> removeCartItem(String id) async {}
  @override
  Future<void> saveCartItems(List<CartItem> items) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ApiService.onNetworkReachable = null;
    ApiService.onNetworkUnreachable = null;
    ApiService.boundRegisterId = null;
  });

  test('ApiService calls onNetworkReachable on both HTTP 200 and HTTP 400 (production path)', () async {
    var reachableCalls = 0;
    ApiService.onNetworkReachable = () => reachableCalls++;

    var returnBadRequest = false;
    final dio = Dio(BaseOptions(baseUrl: 'https://pos.local'));
    dio.httpClientAdapter = _MockAdapter((_) async {
      if (returnBadRequest) {
        return ResponseBody.fromString('{"message":"bad"}', 400, headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        });
      }
      return ResponseBody.fromString('{"ok":true}', 200, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });
    });

    final api = ApiService.forTesting(dio);
    await api.get<Map<String, dynamic>>('/api/health');
    expect(reachableCalls, greaterThanOrEqualTo(1));

    final before400 = reachableCalls;
    returnBadRequest = true;
    await expectLater(api.get<Map<String, dynamic>>('/api/fail'), throwsA(isA<ApiException>()));
    expect(reachableCalls, greaterThan(before400));
  });

  test('productServiceProvider rethrows online 403/500 instead of returning demo products', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://pos.local'));
    dio.httpClientAdapter = _MockAdapter((_) async {
      return ResponseBody.fromString('{"message":"Forbidden"}', 403, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });
    });

    final container = ProviderContainer(
      overrides: [
        apiServiceProvider.overrideWithValue(ApiService.forTesting(dio)),
      ],
    );
    addTearDown(container.dispose);

    final svc = container.read(productServiceProvider);
    await expectLater(
      svc.getProducts(),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 403)),
    );
  });

  test('DeviceRegisterNotifier restores cached binding on offline startup without locking DeviceBindingGate', () async {
    var online = true;
    final service = _FakeDeviceRegisterService(() async {
      if (!online) {
        throw NetworkUnavailableException('Offline', causeType: DioExceptionType.connectionError);
      }
      return const DeviceRegisterContext(
        deviceKnown: true,
        deviceBound: true,
        requireRegisterBinding: true,
        registerId: 42,
        registerCode: 'REG-01',
        registerName: 'Front Counter',
        registerActive: true,
        storeId: 3,
        storeName: 'Main Store',
      );
    });

    final notifier = DeviceRegisterNotifier(service);
    await notifier.load();
    expect(notifier.state.valueOrNull?.registerId, 42);
    expect(ApiService.boundRegisterId, 42);

    online = false;
    final secondBoot = DeviceRegisterNotifier(service);
    await secondBoot.load();
    expect(secondBoot.state.hasError, isFalse);
    expect(secondBoot.state.valueOrNull?.registerId, 42);
    expect(ApiService.boundRegisterId, 42);
  });

  test('ShiftNotifier restores cached open shift when offline', () async {
    var online = true;
    final shiftSvc = _FakeShiftService(() async {
      if (!online) {
        throw NetworkUnavailableException('Offline', causeType: DioExceptionType.connectionError);
      }
      return Shift(
        id: 77,
        status: 'OPEN',
        startTime: DateTime.utc(2026, 12, 16, 8),
        openingFloat: 50.0,
      );
    });

    final firstNotifier = ShiftNotifier(shiftSvc);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(firstNotifier.state.isShiftOpen, isTrue);
    expect(firstNotifier.state.currentShift?.id, 77);

    online = false;
    final secondNotifier = ShiftNotifier(shiftSvc);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(secondNotifier.state.isShiftOpen, isTrue);
    expect(secondNotifier.state.currentShift?.id, 77);
  });

  test('CartState with taxInclusive=true matches OfflineCheckoutService grandTotal exactly', () async {
    final db = OfflineDatabase.inMemory();
    await db.open();
    addTearDown(db.close);

    await db.replaceBootstrapSnapshot(
      storeId: 1,
      settingsJson: <String, dynamic>{
        'businessName': 'VAT Inclusive Store',
        'currency': 'USD',
        'taxInclusive': true,
      },
      categoriesJson: const <Map<String, dynamic>>[],
      productsJson: const <Map<String, dynamic>>[],
      paymentMethodsJson: const <Map<String, dynamic>>[],
      customersJson: const <Map<String, dynamic>>[],
      generatedAt: '2026-12-16T09:00:00Z',
    );

    final product = Product(
      id: 5,
      sku: 'INCL-1',
      barcode: '555',
      nameEn: 'Cake',
      nameKm: 'នំ',
      cost: 5.0,
      price: 11.00,
      taxRate: 0.10,
      taxEnabled: true,
      effectiveTaxRate: 0.10,
      active: true,
      categoryId: 1,
    );

    final cart = CartState(
      taxInclusive: true,
      items: <CartItem>[
        CartItem(id: 'c1', product: product, qty: 1, addedAt: 1),
      ],
    );
    expect(cart.taxAmount, 1.00);
    expect(cart.finalTotal, 11.00);

    final res = await OfflineCheckoutService(database: db).completeOfflineCheckout(
      clientRef: 'incl-check-1',
      terminalId: 'POS-1',
      storeId: 1,
      shiftId: 1,
      cashierName: 'Staff',
      cart: cart,
      saleLinesPayload: const <Map<String, dynamic>>[
        <String, dynamic>{'productId': 5, 'quantity': 1, 'unitPrice': 11.0},
      ],
      paymentsPayload: <Map<String, dynamic>>[
        <String, dynamic>{'method': 'CASH', 'amount': cart.finalTotal},
      ],
      customerId: null,
    );
    expect(res.saleResponse.grandTotal, cart.finalTotal);
    expect(res.receiptResponse.taxAmount, 1.00);
    expect(res.receiptResponse.changeAmount, 0.00);

    final rebuilt = await OfflineCheckoutService.buildReceiptFromRecord(
      sale: res.record,
      database: db,
      cashierName: 'Staff',
    );
    expect(rebuilt.saleNumber, res.record.offlineReceiptRef);
    expect(rebuilt.total, cart.finalTotal);
    expect(rebuilt.lines, hasLength(1));
  });

  testWidgets('OfflineSyncScreen compiles and renders ledger cleanly', (tester) async {
    final db = OfflineDatabase.inMemory();
    await db.open();
    addTearDown(db.close);

    final conn = ConnectivityStatusNotifier(
      healthProbe: () async => false,
      startMonitoring: false,
    )..markOffline();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          offlineDatabaseProvider.overrideWithValue(db),
          connectivityStatusProvider.overrideWith((_) => conn),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: OfflineSyncScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Offline Sync & Cache'), findsOneWidget);
    expect(find.text('Offline Checkout Ledger'), findsOneWidget);
  });

  test('myStoresProvider caches StoreType features offline and rethrows online HTTP 403', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    const testUser = User(
      id: 11,
      email: 'barista@kaknnea.local',
      fullName: 'Barista',
      roles: <String>['CASHIER'],
    );

    final onlineDio = Dio(BaseOptions(baseUrl: 'https://pos.local'));
    onlineDio.httpClientAdapter = _MockAdapter((opts) async {
      return ResponseBody.fromString(
        jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 3,
            'code': 'CAFE-1',
            'name': 'MenaLeab Cafe',
            'storeType': 'CAFE',
            'isActive': true,
            'features': <String, dynamic>{'waitingNumber': true},
          },
        ]),
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        },
      );
    });
    final onlineApi = ApiService.forTesting(onlineDio);

    final c1 = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWithValue(testUser),
        apiServiceProvider.overrideWithValue(onlineApi),
      ],
    );
    addTearDown(c1.dispose);
    final loaded = await c1.read(myStoresProvider.future);
    expect(loaded, hasLength(1));
    expect(loaded.first.storeType, StoreType.cafe);
    expect(loaded.first.features?.waitingNumber, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final offlineDio = Dio(BaseOptions(baseUrl: 'https://pos.local'));
    offlineDio.httpClientAdapter = _MockAdapter((opts) async {
      throw DioException.connectionError(
        requestOptions: opts,
        reason: 'Offline',
      );
    });
    final offlineApi = ApiService.forTesting(offlineDio);
    final c2 = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWithValue(testUser),
        apiServiceProvider.overrideWithValue(offlineApi),
      ],
    );
    addTearDown(c2.dispose);
    final offlineStores = await c2.read(myStoresProvider.future);
    expect(offlineStores, hasLength(1));
    expect(offlineStores.first.storeType, StoreType.cafe);
    expect(offlineStores.first.features?.waitingNumber, isTrue);

    final forbiddenDio = Dio(BaseOptions(baseUrl: 'https://pos.local'));
    forbiddenDio.httpClientAdapter = _MockAdapter((opts) async {
      return ResponseBody.fromString(
        '{"message":"Forbidden"}',
        403,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        },
      );
    });
    final forbiddenApi = ApiService.forTesting(forbiddenDio);
    final c3 = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWithValue(testUser),
        apiServiceProvider.overrideWithValue(forbiddenApi),
      ],
    );
    addTearDown(c3.dispose);
    await expectLater(c3.read(myStoresProvider.future), throwsA(isA<ApiException>()));
  });

  test('companyProfileProvider falls back to SQLite cached_settings on NetworkUnavailableException', () async {
    final db = OfflineDatabase.inMemory();
    await db.open();
    addTearDown(db.close);

    final prevStoreId = StoreScopedReads.deviceStoreId;
    StoreScopedReads.deviceStoreId = 4;
    addTearDown(() => StoreScopedReads.deviceStoreId = prevStoreId);

    await db.replaceBootstrapSnapshot(
      storeId: 4,
      settingsJson: <String, dynamic>{
        'businessName': 'Offline Bistro',
        'businessAddress': 'St 200',
        'businessPhone': '012999888',
        'receiptFooter': 'See you soon!',
      },
      categoriesJson: const <Map<String, dynamic>>[],
      productsJson: const <Map<String, dynamic>>[],
      paymentMethodsJson: const <Map<String, dynamic>>[],
      customersJson: const <Map<String, dynamic>>[],
      generatedAt: '2026-12-16T09:00:00Z',
    );

    final offlineDio = Dio(BaseOptions(baseUrl: 'https://pos.local'));
    offlineDio.httpClientAdapter = _MockAdapter((opts) async {
      throw DioException.connectionError(
        requestOptions: opts,
        reason: 'Offline',
      );
    });
    final offlineApi = ApiService.forTesting(offlineDio);
    final container = ProviderContainer(
      overrides: [
        offlineDatabaseProvider.overrideWithValue(db),
        apiServiceProvider.overrideWithValue(offlineApi),
      ],
    );
    addTearDown(container.dispose);

    final profile = await container.read(companyProfileProvider.future);
    expect(profile['businessName'], 'Offline Bistro');
    expect(profile['address'], 'St 200');
    expect(profile['phone'], '012999888');
    expect(profile['receiptFooter'], 'See you soon!');
  });

  testWidgets('ConnectivityStatusChip renders Re-Login · N when reauthRequired and pendingCount > 0', (tester) async {
    final conn = ConnectivityStatusNotifier(
      healthProbe: () async => true,
      startMonitoring: false,
    )..updateQueueCounts(pendingCount: 2, conflictCount: 0, reauthRequired: true);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          connectivityStatusProvider.overrideWith((_) => conn),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: ConnectivityStatusChip(),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Re-Login · 2'), findsOneWidget);
  });

  test('OfflineCheckoutService records offlineCashierEmail and supports zero-total syncPayload', () async {
    final db = OfflineDatabase.inMemory();
    await db.open();
    addTearDown(db.close);

    await db.replaceBootstrapSnapshot(
      storeId: 1,
      settingsJson: const <String, dynamic>{'businessName': 'Zero Store', 'currency': 'USD'},
      categoriesJson: const <Map<String, dynamic>>[],
      productsJson: const <Map<String, dynamic>>[],
      paymentMethodsJson: const <Map<String, dynamic>>[],
      customersJson: const <Map<String, dynamic>>[],
      generatedAt: '2026-12-16T09:00:00Z',
    );

    final product = Product(
      id: 9,
      sku: 'ZERO-1',
      barcode: '999',
      nameEn: 'Cookie',
      nameKm: 'នំ',
      cost: 1.0,
      price: 2.0,
      taxRate: 0.0,
      taxEnabled: false,
      effectiveTaxRate: 0.0,
      active: true,
      categoryId: 1,
    );

    final cart = CartState(
      items: <CartItem>[CartItem(id: 'c1', product: product, qty: 1, addedAt: 1)],
      discount: 2.0,
      discountReason: '100% Comp',
    );

    final res = await OfflineCheckoutService(database: db).completeOfflineCheckout(
      clientRef: 'zero-ref-1',
      terminalId: 'POS-1',
      storeId: 1,
      shiftId: 1,
      cashierName: 'Second Cashier',
      offlineCashierEmail: 'cashier2@kaknnea.local',
      cart: cart,
      saleLinesPayload: const <Map<String, dynamic>>[
        <String, dynamic>{'productId': 9, 'quantity': 1, 'unitPrice': 2.0},
      ],
      paymentsPayload: const <Map<String, dynamic>>[],
      customerId: null,
    );

    expect(res.saleResponse.grandTotal, 0.0);
    final outboxItem = await db.claimNextDuePendingOutboxItem();
    expect(outboxItem, isNotNull);
    final payload = jsonDecode(outboxItem!.payloadJson) as Map<String, dynamic>;
    expect(payload['offlineCashierEmail'], 'cashier2@kaknnea.local');
    expect(payload['payments'], isEmpty);
  });

  test('OfflineDatabase.pruneSyncedHistory deletes only SYNCED rows older than retention', () async {
    final db = OfflineDatabase.inMemory();
    final sqlite = await db.open();
    addTearDown(db.close);

    for (final ref in <String>['old-synced', 'new-synced', 'old-pending', 'old-conflict']) {
      await db.recordOfflineSale(
        clientRef: ref,
        terminalShortCode: 'T1',
        storeId: 1,
        shiftId: 1,
        grandTotal: 5.0,
        paidAmount: 5.0,
        syncPayload: const <String, dynamic>{'lines': <dynamic>[], 'payments': <dynamic>[]},
        stockDeductions: const <({int productId, double qty})>[],
      );
    }

    final itemOldSynced = await db.claimNextDuePendingOutboxItem();
    expect(itemOldSynced!.clientRef, 'old-synced');
    await db.markOutboxSynced(
      outboxId: itemOldSynced.id,
      clientRef: 'old-synced',
      serverSaleId: 101,
      serverInvoiceNumber: 'INV-101',
    );
    final itemNewSynced = await db.claimNextDuePendingOutboxItem();
    expect(itemNewSynced!.clientRef, 'new-synced');
    await db.markOutboxSynced(
      outboxId: itemNewSynced.id,
      clientRef: 'new-synced',
      serverSaleId: 102,
      serverInvoiceNumber: 'INV-102',
    );
    // old-pending remains PENDING; skip it so old-conflict is claimed? Instead mark old-pending after claiming old-conflict or update directly cleanly.
    final itemThird = await db.claimNextDuePendingOutboxItem();
    final itemFourth = await db.claimNextDuePendingOutboxItem();
    await db.releaseInFlightBackToPending(itemThird!.id); // stays PENDING
    await db.markOutboxConflict(
      outboxId: itemFourth!.id,
      clientRef: 'old-conflict',
      error: '400 Conflict',
    );

    final fortyDaysAgo = DateTime.now().toUtc().subtract(const Duration(days: 40)).toIso8601String();
    for (final ref in <String>['old-synced', 'old-pending', 'old-conflict']) {
      await sqlite.update(
        'offline_sales',
        <String, Object?>{'created_at': fortyDaysAgo},
        where: 'client_ref = ?',
        whereArgs: <Object?>[ref],
      );
      await sqlite.update(
        'sync_outbox',
        <String, Object?>{'created_at': fortyDaysAgo},
        where: 'client_ref = ?',
        whereArgs: <Object?>[ref],
      );
    }

    final deletedCount = await db.pruneSyncedHistory(retention: const Duration(days: 30));
    expect(deletedCount, 1);

    final remaining = await db.listOfflineSales();
    final remainingRefs = remaining.map((e) => e.clientRef).toSet();
    expect(remainingRefs, equals(<String>{'new-synced', 'old-pending', 'old-conflict'}));
  });

  test('BootstrapSyncService honors defaultAutoCooldown unless force=true', () async {
    final db = OfflineDatabase.inMemory();
    await db.open();
    addTearDown(db.close);

    final prevStore = StoreScopedReads.deviceStoreId;
    StoreScopedReads.deviceStoreId = 2;
    addTearDown(() => StoreScopedReads.deviceStoreId = prevStore);

    var apiCalls = 0;
    final dio = Dio(BaseOptions(baseUrl: 'https://pos.local'));
    dio.httpClientAdapter = _MockAdapter((_) async {
      apiCalls++;
      return ResponseBody.fromString(
        jsonEncode(<String, dynamic>{
          'storeId': 2,
          'generatedAt': DateTime.now().toUtc().toIso8601String(),
          'settings': <String, dynamic>{'businessName': 'Store 2', 'currency': 'USD'},
          'categories': <dynamic>[],
          'products': <dynamic>[],
          'paymentMethods': <dynamic>[],
          'customers': <dynamic>[],
        }),
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        },
      );
    });

    final sync = BootstrapSyncService(
      api: ApiService.forTesting(dio),
      database: db,
    );

    expect(await sync.syncNow(storeId: 2), isTrue);
    expect(apiCalls, 1);

    // Second auto-sync within 10 minutes should skip hitting the server.
    expect(await sync.syncNow(storeId: 2), isTrue);
    expect(apiCalls, 1);

    // Explicit force=true bypasses cooldown.
    expect(await sync.syncNow(storeId: 2, force: true), isTrue);
    expect(apiCalls, 2);
  });

  test('ApiHeldTicketService returns [] offline when no local tickets exist and rethrows server releaseTicket offline', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://pos.local'));
    dio.httpClientAdapter = _MockAdapter((opts) async {
      throw DioException.connectionError(requestOptions: opts, reason: 'Offline');
    });
    final svc = ApiHeldTicketService(ApiService.forTesting(dio), _StubCartService());

    final tickets = await svc.fetchHeldTickets();
    expect(tickets, isEmpty);

    await expectLater(
      svc.releaseTicket(ticketId: '42'),
      throwsA(isA<NetworkUnavailableException>()),
    );
  });

  test('ApiHeldTicketService caches server HOLD snapshots (omitting in_progress) and serves them offline', () async {
    final prevStore = StoreScopedReads.deviceStoreId;
    StoreScopedReads.deviceStoreId = 12;
    addTearDown(() => StoreScopedReads.deviceStoreId = prevStore);
    await OfflineDatabase.instance.open();

    var online = true;
    final dio = Dio(BaseOptions(baseUrl: 'https://pos.local'));
    dio.httpClientAdapter = _MockAdapter((opts) async {
      if (!online) {
        throw DioException.connectionError(requestOptions: opts, reason: 'Offline');
      }
      return ResponseBody.fromString(
        jsonEncode([
          {'id': 501, 'status': 'HOLD', 'saleNumber': 'H-501', 'cart': <Object>[]},
          {'id': 502, 'status': 'IN_PROGRESS', 'saleNumber': 'H-502', 'cart': <Object>[]},
        ]),
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        },
      );
    });
    final svc = ApiHeldTicketService(ApiService.forTesting(dio), _StubCartService());

    final live = await svc.fetchHeldTickets();
    expect(live.length, 2);

    online = false;
    final offlineFallback = await svc.fetchHeldTickets();
    expect(offlineFallback.length, 1);
    expect(offlineFallback.single['id'], 501);
    expect(offlineFallback.single['cachedSnapshot'], isTrue);
  });

  test('WebOfflineCache stores local held tickets and filters in_progress server snapshots', () async {
    final cache = WebOfflineCache();
    final created = await cache.upsertHeldTicket({
      'status': 'open',
      'storeId': 7,
      'cart': <Object>[],
    });
    expect((created['id'] as num).toInt(), lessThan(0));
    expect(await cache.listHeldTickets(storeId: 7), hasLength(1));

    await cache.replaceCachedServerHeldTickets(
      [
        {'id': 901, 'status': 'HOLD', 'saleNumber': 'H-901'},
        {'id': 902, 'status': 'in_progress', 'saleNumber': 'H-902'},
      ],
      storeId: 7,
    );
    final snaps = await cache.getCachedServerHeldTickets(storeId: 7);
    expect(snaps.map((s) => s['id']), [901]);
    expect(snaps.single['cachedSnapshot'], isTrue);

    await cache.deleteHeldTicket(created['localId'] as String);
    expect(await cache.listHeldTickets(storeId: 7), isEmpty);
  });

  test('ProductService getPopularProducts and empty bootstrapped getCategories fall back cleanly offline', () async {
    final prevStore = StoreScopedReads.deviceStoreId;
    StoreScopedReads.deviceStoreId = 9;
    addTearDown(() => StoreScopedReads.deviceStoreId = prevStore);

    await OfflineDatabase.instance.open();
    await OfflineDatabase.instance.replaceBootstrapSnapshot(
      storeId: 9,
      settingsJson: const <String, dynamic>{'businessName': 'Store 9'},
      categoriesJson: const <Map<String, dynamic>>[],
      productsJson: const <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 301,
          'sku': 'POP-1',
          'barcode': '111',
          'nameEn': 'Popular Iced Coffee',
          'nameKm': 'កាហ្វេ',
          'price': 2.5,
          'cost': 1.0,
          'active': true,
          'categoryId': 1,
        },
      ],
      paymentMethodsJson: const <Map<String, dynamic>>[],
      customersJson: const <Map<String, dynamic>>[],
      generatedAt: '2026-12-16T10:00:00Z',
    );

    final offlineDio = Dio(BaseOptions(baseUrl: 'https://pos.local'));
    offlineDio.httpClientAdapter = _MockAdapter((opts) async {
      throw DioException.connectionError(requestOptions: opts, reason: 'Offline');
    });
    final container = ProviderContainer(
      overrides: [
        apiServiceProvider.overrideWithValue(ApiService.forTesting(offlineDio)),
      ],
    );
    addTearDown(container.dispose);
    final svc = container.read(productServiceProvider);

    final cats = await svc.getCategories();
    expect(cats, isEmpty);

    final popular = await svc.getPopularProducts(limit: 5);
    expect(popular, hasLength(1));
    expect(popular.first.id, 301);
  });

  test('ShiftNotifier.forceCloseShift clears cached shift and isolates cache per userId', () async {
    var online = true;
    final shiftSvc = _FakeShiftService(
      () async {
        if (!online) {
          throw NetworkUnavailableException(
            'offline',
            causeType: DioExceptionType.connectionError,
          );
        }
        return Shift(
          id: 88,
          status: 'OPEN',
          startTime: DateTime(2026, 12, 16, 8),
          openingFloat: 50,
        );
      },
      forceCloseHandler: (id, cash) async => Shift(
        id: id,
        status: 'CLOSED',
        startTime: DateTime(2026, 12, 16, 8),
        openingFloat: 50,
        closingCash: cash,
      ),
    );

    final user1Notifier = ShiftNotifier(shiftSvc, userId: 1);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(user1Notifier.state.isShiftOpen, isTrue);

    await user1Notifier.forceCloseShift(
      closingCash: 50,
      managerEmail: 'mgr@k',
      managerPassword: 'pass',
      reason: 'EOD',
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(user1Notifier.state.isShiftOpen, isFalse);

    online = false;
    final user1Offline = ShiftNotifier(shiftSvc, userId: 1);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(user1Offline.state.isShiftOpen, isFalse);

    // A second user's cache stays completely isolated even if user1 was open earlier.
    final user2Offline = ShiftNotifier(shiftSvc, userId: 2);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(user2Offline.state.isShiftOpen, isFalse);
  });

  test('ReceiptNotifier shows empty sales list without error when offline ledger is empty', () async {
    final db = OfflineDatabase.inMemory();
    await db.open();
    addTearDown(db.close);

    final dio = Dio(BaseOptions(baseUrl: 'https://pos.local'));
    dio.httpClientAdapter = _MockAdapter((opts) async {
      throw DioException.connectionError(requestOptions: opts, reason: 'Offline');
    });
    final notifier = ReceiptNotifier(SaleService(ApiService.forTesting(dio)), null, db);

    await notifier.loadActiveShiftSales();
    expect(notifier.state.loading, isFalse);
    expect(notifier.state.error, isNull);
    expect(notifier.state.sales, isEmpty);
  });

  test('OfflineDatabase isolates listOfflineSales and listHeldTickets by storeId', () async {
    final db = OfflineDatabase.inMemory();
    await db.open();
    addTearDown(db.close);

    await db.recordOfflineSale(
      clientRef: 's1-sale',
      terminalShortCode: 'T1',
      storeId: 1,
      shiftId: 1,
      grandTotal: 10.0,
      paidAmount: 10.0,
      syncPayload: const <String, dynamic>{'lines': <dynamic>[], 'payments': <dynamic>[]},
      stockDeductions: const <({int productId, double qty})>[],
    );
    await db.recordOfflineSale(
      clientRef: 's2-sale',
      terminalShortCode: 'T2',
      storeId: 2,
      shiftId: 2,
      grandTotal: 20.0,
      paidAmount: 20.0,
      syncPayload: const <String, dynamic>{'lines': <dynamic>[], 'payments': <dynamic>[]},
      stockDeductions: const <({int productId, double qty})>[],
    );

    await db.upsertHeldTicket(<String, dynamic>{'storeId': 1, 'status': 'HOLD', 'cart': <dynamic>[]});
    await db.upsertHeldTicket(<String, dynamic>{'storeId': 2, 'status': 'HOLD', 'cart': <dynamic>[]});

    final store1Sales = await db.listOfflineSales(storeId: 1);
    expect(store1Sales.map((s) => s.clientRef), equals(<String>['s1-sale']));
    final store2Sales = await db.listOfflineSales(storeId: 2);
    expect(store2Sales.map((s) => s.clientRef), equals(<String>['s2-sale']));

    final store1Holds = await db.listHeldTickets(storeId: 1);
    expect(store1Holds, hasLength(1));
    expect(store1Holds.first['storeId'], 1);
  });

  test('OfflinePinStore enforces maxOfflineProfileAge and clearAll wipes profiles', () async {
    final store = OfflinePinStore();
    const user = User(
      id: 55,
      email: 'staff55@k',
      fullName: 'Staff 55',
      roles: <String>['CASHIER'],
    );
    await store.cacheUserProfile(user);
    await store.setPin(userId: user.id, pin: '1357');

    final expired = await store.verifyPin(
      userId: user.id,
      pin: '1357',
      now: DateTime.now().toUtc().add(const Duration(days: 8)),
    );
    expect(expired.status, OfflinePinVerifyStatus.expired);

    await store.clearAll();
    expect(await store.listCachedProfiles(), isEmpty);
    expect(await store.hasPin(user.id), isFalse);
  });

  test('CartState clamps invoice discount against net subtotal after line discounts and buildReceiptFromRecord restores customerName', () async {
    final product = Product(
      id: 12,
      sku: 'CLAMP-1',
      barcode: '120',
      nameEn: 'Burger',
      nameKm: 'ប៊ឺហ្គឺ',
      price: 10.0,
      cost: 4.0,
      taxRate: 0.0,
      taxEnabled: false,
      effectiveTaxRate: 0.0,
      active: true,
      categoryId: 1,
    );
    final cart = CartState(
      items: <CartItem>[CartItem(id: 'c1', product: product, qty: 1, addedAt: 1, discountAmount: 2.0)],
      discount: 50,
      discountType: DiscountType.percent, // 50% of $10 gross = $5, clamped <= $8 net
    );
    expect(cart.total, 8.0);
    expect(cart.discountAmount, 5.0);
    expect(cart.finalTotal, 3.0);

    final cartOver = CartState(
      items: <CartItem>[CartItem(id: 'c1', product: product, qty: 1, addedAt: 1, discountAmount: 8.0)],
      discount: 50,
      discountType: DiscountType.percent, // 50% of $10 gross = $5 -> clamped to $2 net!
    );
    expect(cartOver.discountAmount, 2.0);
    expect(cartOver.finalTotal, 0.0);

    final db = OfflineDatabase.inMemory();
    await db.open();
    addTearDown(db.close);
    await db.replaceBootstrapSnapshot(
      storeId: 1,
      settingsJson: const <String, dynamic>{'businessName': 'Test Shop', 'currency': 'USD'},
      categoriesJson: const <Map<String, dynamic>>[],
      productsJson: const <Map<String, dynamic>>[],
      paymentMethodsJson: const <Map<String, dynamic>>[],
      customersJson: const <Map<String, dynamic>>[
        <String, dynamic>{'id': 404, 'code': 'C404', 'displayName': 'Sokha'},
      ],
      generatedAt: '2026-12-17T03:00:00Z',
    );
    final res = await OfflineCheckoutService(database: db).completeOfflineCheckout(
      clientRef: 'cust-reprint-1',
      terminalId: 'POS-1',
      storeId: 1,
      shiftId: 1,
      cashierName: 'Staff',
      cart: CartState(items: <CartItem>[CartItem(id: 'c1', product: product, qty: 1, addedAt: 1)]),
      saleLinesPayload: const <Map<String, dynamic>>[
        <String, dynamic>{'productId': 12, 'quantity': 1, 'unitPrice': 10.0},
      ],
      paymentsPayload: const <Map<String, dynamic>>[
        <String, dynamic>{'method': 'CASH', 'amount': 10.0},
      ],
      customerId: 404,
      customerName: 'Sokha',
    );
    final rebuilt = await OfflineCheckoutService.buildReceiptFromRecord(
      sale: res.record,
      database: db,
      cashierName: 'Staff',
    );
    expect(rebuilt.customerName, 'Sokha');
  });

  test('CartItem.toHeldTicketJson preserves modifierGroups, saleUnitCode, and availableSaleQty', () {
    final product = Product(
      id: 21,
      sku: 'MOD-1',
      barcode: '210',
      nameEn: 'Matcha Latte',
      nameKm: 'ម៉ាត់ឆាឡាតេ',
      price: 4.0,
      cost: 1.5,
      taxRate: 0.1,
      active: true,
      trackInventory: true,
      stock: 9.0,
      availableSaleQty: 7.0,
      saleUnitCode: 'cup',
      saleUnitAllowsFraction: false,
      categoryId: 1,
      modifierGroups: const <ModifierGroupResponse>[
        ModifierGroupResponse(
          id: 1,
          nameEn: 'Size',
          nameKm: 'ទំហំ',
          isRequired: true,
          multiSelect: false,
          active: true,
          displayOrder: 1,
          options: <ModifierOptionResponse>[
            ModifierOptionResponse(
              id: 2,
              nameEn: 'Large',
              nameKm: 'ធំ',
              priceDelta: 0.50,
              active: true,
              displayOrder: 1,
            ),
          ],
        ),
      ],
    );
    final item = CartItem(
      id: 'mod-1',
      product: product,
      qty: 2,
      addedAt: 1000,
      selectedModifiers: const <SelectedModifier>[
        SelectedModifier(
          groupId: 1,
          groupName: 'Size',
          optionId: 2,
          optionName: 'Large',
          priceDelta: 0.50,
        ),
      ],
    );

    final restored = CartItem.fromJson(item.toHeldTicketJson());
    expect(restored.product.modifierGroups.length, 1);
    expect(restored.product.modifierGroups.single.options.single.nameEn, 'Large');
    expect(restored.product.saleUnitCode, 'cup');
    expect(restored.product.availableSaleQty, 7.0);
    expect(restored.product.saleUnitAllowsFraction, isFalse);
  });

  test('DeviceRegisterNotifier and ShiftNotifier fall back cleanly on 401 during offline PIN session and isolate shift per store', () async {
    const cachedBinding = DeviceRegisterContext(
      deviceKnown: true,
      deviceBound: true,
      requireRegisterBinding: true,
      registerId: 42,
      registerCode: 'REG-01',
      registerName: 'Front Counter',
      registerActive: true,
      storeId: 1,
      storeName: 'Store 1',
    );
    final shift1 = Shift(
      id: 88,
      status: 'OPEN',
      startTime: DateTime.utc(2026, 12, 17, 1, 0),
      openingFloat: 50.0,
      storeId: 1,
      storeName: 'Store 1',
    );
    SharedPreferences.setMockInitialValues(<String, Object>{
      'cached_device_register_context_v1': jsonEncode(cachedBinding.toCacheJson()),
      'cached_active_shift_v1_7_1': jsonEncode(shift1.toJson()),
    });

    final deviceNotifier = DeviceRegisterNotifier(
      _FakeDeviceRegisterService(() async => throw ApiException('Unauthorized', statusCode: 401)),
      isOfflineSession: () => true,
    );
    await deviceNotifier.load();
    expect(deviceNotifier.state.hasError, isFalse);
    expect(deviceNotifier.state.valueOrNull?.registerId, 42);
    expect(ApiService.boundRegisterId, 42);

    var activeStoreId = 1;
    final shiftNotifier = ShiftNotifier(
      _FakeShiftService(() async => throw ApiException('Unauthorized', statusCode: 401)),
      userId: 7,
      storeIdReader: () => activeStoreId,
      isOfflineSession: () => true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(shiftNotifier.state.isShiftOpen, isTrue);
    expect(shiftNotifier.state.currentShift?.id, 88);

    activeStoreId = 2;
    await shiftNotifier.loadCurrentShift();
    expect(shiftNotifier.state.isShiftOpen, isFalse);
    expect(shiftNotifier.state.currentShift, isNull);
  });

  test('OfflineCheckoutService preserves snapshot after catalog wipe and ReceiptNotifier merges & filters offline sales', () async {
    final db = OfflineDatabase.inMemory();
    await db.open();
    addTearDown(db.close);

    final product = Product(
      id: 30,
      sku: 'SN-30',
      barcode: '300',
      nameEn: 'Croissant',
      nameKm: 'នំក្រូអាសង់',
      price: 3.0,
      cost: 1.0,
      taxRate: 0.1,
      taxEnabled: true,
      effectiveTaxRate: 0.1,
      active: true,
      trackInventory: true,
      stock: 5.0,
      availableSaleQty: 5.0,
      categoryId: 1,
    );

    await db.replaceBootstrapSnapshot(
      storeId: 1,
      settingsJson: const <String, dynamic>{'businessName': 'Bistro', 'currency': 'USD', 'taxInclusive': false},
      categoriesJson: const <Map<String, dynamic>>[],
      productsJson: <Map<String, dynamic>>[product.toCacheJson()],
      paymentMethodsJson: const <Map<String, dynamic>>[],
      customersJson: const <Map<String, dynamic>>[
        <String, dynamic>{'id': 55, 'displayName': 'Bopha Meas'},
      ],
      generatedAt: '2026-12-17T08:00:00Z',
    );

    final checkout = await OfflineCheckoutService(database: db).completeOfflineCheckout(
      clientRef: 'snap-desktop-1',
      terminalId: 'POS-1',
      storeId: 1,
      shiftId: 1,
      cashierName: 'Nita',
      cart: CartState(
        items: <CartItem>[CartItem(id: 'c1', product: product, qty: 1, addedAt: 1)],
        customerId: 55,
      ),
      saleLinesPayload: const <Map<String, dynamic>>[
        <String, dynamic>{'productId': 30, 'quantity': 1, 'unitPrice': 3.0},
      ],
      paymentsPayload: const <Map<String, dynamic>>[
        <String, dynamic>{'method': 'CASH', 'amount': 5.0},
      ],
      customerId: 55,
    );

    await db.replaceBootstrapSnapshot(
      storeId: 1,
      settingsJson: null,
      categoriesJson: const <Map<String, dynamic>>[],
      productsJson: const <Map<String, dynamic>>[],
      paymentMethodsJson: const <Map<String, dynamic>>[],
      customersJson: const <Map<String, dynamic>>[],
      generatedAt: '2026-12-17T09:00:00Z',
    );

    final rebuilt = await OfflineCheckoutService.buildReceiptFromRecord(
      sale: checkout.record,
      database: db,
      cashierName: 'Nita',
    );
    expect(rebuilt.lines.single.nameEn, 'Croissant');
    expect(rebuilt.customerName, 'Bopha Meas');
    expect(rebuilt.total, closeTo(3.3, 0.001));

    final prodNotifier = ProductNotifier(DemoProductService());
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    prodNotifier.state = ProductState(products: <Product>[product], isLoading: false);
    prodNotifier.decrementLocalStock(const <int, double>{30: 5.0});
    expect(prodNotifier.state.products.single.availableSaleQty, 0);
    expect(prodNotifier.state.products.single.outOfStock, isTrue);

    final notifier = ReceiptNotifier(
      _DateAwareReceiptSaleService(),
      null,
      db,
      () => 'Nita',
    );
    await notifier.loadActiveShiftSales(paged: true);
    expect(notifier.state.sales.length, 1);
    expect(notifier.state.sales.single.customerId, 55);
    expect(notifier.state.sales.single.customerName, 'Bopha Meas');

    await notifier.loadAllSales(status: 'VOID');
    expect(notifier.state.sales, isEmpty);

    await notifier.loadSalesForDate(DateTime(2020, 1, 1));
    expect(notifier.state.sales, isEmpty);

    await notifier.loadSalesForDate(DateTime.now());
    expect(notifier.state.sales.length, 1);
  });
}

class _DateAwareReceiptSaleService extends SaleService {
  _DateAwareReceiptSaleService() : super(ApiService());

  @override
  Future<List<SaleResponse>> getActiveShiftSales({
    String status = 'PAID',
    int? page,
    int? size,
  }) async =>
      const <SaleResponse>[];

  @override
  Future<List<SaleResponse>> listSales({
    String? query,
    String? status,
    DateTime? dateFrom,
    DateTime? dateTo,
  }) async {
    if (status == 'VOID') return const <SaleResponse>[];
    throw NetworkUnavailableException(
      'offline',
      causeType: DioExceptionType.connectionError,
    );
  }
}
