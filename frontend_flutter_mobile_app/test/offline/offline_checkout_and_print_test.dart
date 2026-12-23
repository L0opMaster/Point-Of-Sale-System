import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/models/auth_models.dart';
import 'package:frontend_flutter_mobile_app/core/models/permitted_store.dart';
import 'package:frontend_flutter_mobile_app/core/providers/auth_provider.dart';
import 'package:frontend_flutter_mobile_app/core/providers/connectivity_provider.dart';
import 'package:frontend_flutter_mobile_app/core/providers/currency_provider.dart';
import 'package:frontend_flutter_mobile_app/core/providers/me_provider.dart';
import 'package:frontend_flutter_mobile_app/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/core/services/store_context_service.dart';
import 'package:frontend_flutter_mobile_app/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_mobile_app/core/storage/offline_database.dart';
import 'package:frontend_flutter_mobile_app/core/widgets/connectivity_status_chip.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/modifier_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/product_models.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/shift_model.dart';
import 'package:frontend_flutter_mobile_app/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/providers/receipt_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/providers/shift_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/providers/product_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/offline_sync_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/payment_page.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/held_ticket_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/offline_checkout_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/print_actions.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/printing/printer_profile.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/printing/receipt_view_model.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/printing/thermal_printer_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/sale_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/shift_service.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CapturingThermalPrinter extends ThermalPrinterService {
  ReceiptViewModel? printed;

  @override
  Future<PrinterConfig> loadConfig() async => const PrinterConfig(
        transportType: PrinterTransportType.network,
        paperSize: PrinterPaperSize.mm80,
        networkHost: '192.168.1.250',
      );

  @override
  Future<void> printReceipt(
    BuildContext context,
    ReceiptViewModel receipt,
    PrinterConfig config, {
    double scaleOffset = 0,
    bool openCashDrawer = false,
  }) async {
    printed = receipt;
  }
}

class _RejectingHttpAdapter implements HttpClientAdapter {
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
      error: 'offline',
    );
  }

  @override
  void close({bool force = false}) {}
}

class _NoopSaleService extends SaleService {
  _NoopSaleService() : super(ApiService());

  @override
  Future<List<SaleResponse>> getActiveShiftSales({
    String status = 'PAID',
    int? page,
    int? size,
  }) async => const <SaleResponse>[];
}

class _PagedSaleService extends SaleService {
  _PagedSaleService(this.serverSales) : super(ApiService());

  final List<SaleResponse> serverSales;

  @override
  Future<List<SaleResponse>> getActiveShiftSales({
    String status = 'PAID',
    int? page,
    int? size,
  }) async {
    if (page != null && size != null) {
      return serverSales.take(size).toList();
    }
    return serverSales;
  }
}

class _HalfOnlineSaleService extends SaleService {
  _HalfOnlineSaleService() : super(ApiService());

  int createCalls = 0;
  int payCalls = 0;
  bool failPayOffline = true;

  @override
  Future<SaleResponse> createSale(Map<String, dynamic> request) async {
    createCalls++;
    return SaleResponse(
      id: 77,
      invoiceNumber: 'INV-77',
      status: 'OPEN',
      grandTotal: 5.0,
      paidAmount: 0,
    );
  }

  @override
  Future<SaleResponse> paySale(
    int saleId,
    List<Map<String, dynamic>> payments, {
    String? idempotencyKey,
  }) async {
    payCalls++;
    if (failPayOffline) {
      throw NetworkUnavailableException(
        'dropped mid-payment',
        causeType: DioExceptionType.connectionError,
      );
    }
    return SaleResponse(
      id: saleId,
      invoiceNumber: 'INV-77',
      status: 'PAID',
      grandTotal: 5.0,
      paidAmount: 5.0,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late OfflineDatabase db;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    db = OfflineDatabase.inMemory();
    await db.open();
    await db.replaceBootstrapSnapshot(
      storeId: 1,
      settingsJson: <String, dynamic>{
        'businessName': 'Offline Bistro',
        'businessAddress': 'Street 1',
        'businessPhone': '012345678',
        'currency': 'USD',
        'taxInclusive': false,
        'exchangeRateKhr': 4100,
      },
      categoriesJson: const <Map<String, dynamic>>[],
      productsJson: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 10,
          'sku': 'LATTE',
          'nameEn': 'Iced Latte',
          'price': 4.00,
          'effectiveTaxRate': 0.10,
          'taxRate': 0.10,
          'taxEnabled': true,
          'trackInventory': true,
          'availableSaleQty': 8.0,
        },
      ],
      paymentMethodsJson: const <Map<String, dynamic>>[],
      customersJson: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 55,
          'displayName': 'Bopha Meas',
          'phone': '012888999',
        },
      ],
      generatedAt: '2026-12-17T08:00:00Z',
    );
  });

  tearDown(() async {
    await db.close();
  });

  Product latteProduct() => Product.fromJson(<String, dynamic>{
        'id': 10,
        'nameEn': 'Iced Latte',
        'price': 4.00,
        'effectiveTaxRate': 0.10,
        'taxRate': 0.10,
        'taxEnabled': true,
        'trackInventory': true,
        'availableSaleQty': 8.0,
        'active': true,
        'sellable': true,
      });

  test(
    'OfflineCheckoutService computes tax/modifier math, restores customerName, decrements stock, and supports \$0.00 comp',
    () async {
      final svc = OfflineCheckoutService(database: db);
      final item = CartItem(
        id: 'l1',
        product: latteProduct(),
        qty: 2,
        addedAt: 0,
        selectedModifiers: const <SelectedModifier>[
          SelectedModifier(
            groupId: 1,
            groupName: 'Size',
            optionId: 2,
            optionName: 'Large',
            priceDelta: 1.00,
          ),
        ],
      );
      // 2 * (4.00 + 1.00) = 10.00 subtotal; -2.00 discount = 8.00; +10% tax = 8.80
      final cart = CartState(
        items: <CartItem>[item],
        discount: 2.00,
        discountType: DiscountType.fixed,
        customerId: 55,
      );

      final result = await svc.completeOfflineCheckout(
        clientRef: 'offline-ref-math-1',
        terminalId: 'MOB-01',
        storeId: 1,
        shiftId: 4,
        cashierName: 'Nita',
        cart: cart,
        saleLinesPayload: <Map<String, dynamic>>[
          <String, dynamic>{
            'productId': 10,
            'quantity': 2,
            'unitPrice': 5.00,
          },
        ],
        paymentsPayload: const <Map<String, dynamic>>[
          <String, dynamic>{'method': 'CASH', 'amount': 10.00},
        ],
        customerId: 55,
      );

      expect(result.saleResponse.grandTotal, closeTo(8.80, 0.001));
      expect(result.saleResponse.paidAmount, closeTo(8.80, 0.001));
      expect(result.saleResponse.customerName, 'Bopha Meas');
      expect(result.receiptResponse.customerName, 'Bopha Meas');
      expect(result.receiptResponse.changeAmount, closeTo(1.20, 0.001));
      expect(result.receiptResponse.businessName, 'Offline Bistro');

      final prods = await db.queryCachedProducts(storeId: 1);
      expect((prods.first['availableSaleQty'] as num).toDouble(), 6.0);

      // $0.00 comp checkout (empty payments)
      final compCart = CartState(
        items: <CartItem>[
          CartItem(id: 'l2', product: latteProduct(), qty: 1, addedAt: 0),
        ],
        discount: 4.00,
        discountType: DiscountType.fixed,
      );
      final compResult = await svc.completeOfflineCheckout(
        clientRef: 'offline-ref-comp-1',
        terminalId: 'MOB-01',
        storeId: 1,
        shiftId: 4,
        cashierName: 'Nita',
        cart: compCart,
        saleLinesPayload: <Map<String, dynamic>>[
          <String, dynamic>{
            'productId': 10,
            'quantity': 1,
            'unitPrice': 4.00,
          },
        ],
        paymentsPayload: const <Map<String, dynamic>>[],
        customerId: null,
      );
      expect(compResult.saleResponse.grandTotal, 0.0);
      expect(compResult.saleResponse.paidAmount, 0.0);
      expect((await db.getOutboxCounts()).pending, 2);
    },
  );

  testWidgets(
    'PaymentPage blocks session bill, loyalty reward, and server held ticket offline, while allowing \$0.00 comp & local checkout',
    (tester) async {
      Widget harness({required Widget child}) {
        return ProviderScope(
          key: UniqueKey(),
          overrides: [
            offlineDatabaseProvider.overrideWithValue(db),
            connectivityStatusProvider.overrideWith(
              (_) => ConnectivityStatusNotifier(
                healthProbe: () async => false,
                startMonitoring: false,
              )..markOffline(),
            ),
            cartServiceProvider.overrideWithValue(LocalCartService()),
            saleServiceProvider.overrideWithValue(_NoopSaleService()),
            currencyCodeProvider.overrideWith((_) async => 'USD'),
            tenderCurrenciesProvider.overrideWith(
              (_) async => const <String, TenderCurrency>{
                'USD': TenderCurrency(code: 'USD', symbol: r'$', ratePerUsd: 1),
              },
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              ref.watch(cartProvider);
              return MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: child,
              );
            },
          ),
        );
      }

      void setCart(CartState cart) {
        final container = ProviderScope.containerOf(
          tester.element(find.byType(PaymentPage)),
        );
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        container.read(cartProvider.notifier).state = cart;
      }

      // 1) Dining session settlement blocked offline
      await tester.pumpWidget(
        harness(
          child: const PaymentPage(total: 10.0, sessionId: 99),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('payment-offline-banner')),
          matching: find.textContaining(
            'Online connection required to settle table bill',
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Exact'));
      await tester.pump();
      await tester.tap(find.textContaining('Charge'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.textContaining(
            'Online connection required to settle table bill',
          ),
        ),
        findsOneWidget,
      );

      // 2) Server held ticket (> 0) blocked offline
      await tester.pumpWidget(
        harness(
          child: const PaymentPage(total: 10.0, heldTicketId: 42),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('payment-offline-banner')),
          matching: find.textContaining(
            'Server held ticket #42 requires an internet connection',
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Exact'));
      await tester.pump();
      await tester.tap(find.textContaining('Charge'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.textContaining(
            'Server held ticket #42 requires an internet connection',
          ),
        ),
        findsOneWidget,
      );

      // 3) Loyalty reward blocked offline
      await tester.pumpWidget(
        harness(
          child: const PaymentPage(total: 3.0, customerId: 55),
        ),
      );
      await tester.pumpAndSettle();
      setCart(
        CartState(
          items: <CartItem>[
            CartItem(id: 'c1', product: latteProduct(), qty: 1, addedAt: 0),
          ],
          customerId: 55,
          redeemedRewardId: 7,
          loyalty: 1.0,
        ),
      );
      await tester.pump();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('payment-offline-banner')),
          matching: find.textContaining(
            'Loyalty reward redemption requires internet',
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Exact'));
      await tester.pump();
      await tester.tap(find.textContaining('Charge'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.textContaining(
            'Loyalty reward redemption requires internet',
          ),
        ),
        findsOneWidget,
      );

      // 4) $0.00 comp allowed offline without entering cash
      await tester.pumpWidget(
        harness(
          child: const PaymentPage(
            total: 0.0,
            saleLines: <Map<String, dynamic>>[
              <String, dynamic>{
                'productId': 10,
                'quantity': 1,
                'unitPrice': 4.0,
              },
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      setCart(
        CartState(
          items: <CartItem>[
            CartItem(id: 'c2', product: latteProduct(), qty: 1, addedAt: 0),
          ],
          discount: 4.0,
        ),
      );
      await tester.pump();
      await tester.tap(find.textContaining('Charge'));
      await tester.pumpAndSettle();
      expect(find.text('Payment Complete'), findsOneWidget);
      expect((await db.getOutboxCounts()).pending, 1);
    },
  );

  testWidgets(
    'PrintActions prints offline local ReceiptViewModel without calling /api/pos/sales/{id}/receipt',
    (tester) async {
      final printer = _CapturingThermalPrinter();
      final adapter = _RejectingHttpAdapter();
      final api = ApiService.forTesting(Dio())..useHttpAdapter(adapter);

      await db.recordOfflineSale(
        clientRef: 'print-ref-1',
        terminalShortCode: 'MOB1',
        storeId: 1,
        shiftId: 1,
        grandTotal: 4.40,
        paidAmount: 4.40,
        syncPayload: <String, dynamic>{
          'storeId': 1,
          'lines': <Map<String, dynamic>>[
            <String, dynamic>{
              'productId': 10,
              'quantity': 1,
              'unitPrice': 4.00,
            },
          ],
          'payments': <Map<String, dynamic>>[
            <String, dynamic>{'method': 'CASH', 'amount': 5.00},
          ],
        },
        stockDeductions: const <({int productId, double qty})>[],
      );

      late PrintResult result;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            offlineDatabaseProvider.overrideWithValue(db),
            apiServiceProvider.overrideWithValue(api),
            thermalPrinterServiceProvider.overrideWithValue(printer),
            currencyCodeProvider.overrideWith((_) async => 'USD'),
            tenderCurrenciesProvider.overrideWith(
              (_) async => const <String, TenderCurrency>{
                'USD': TenderCurrency(code: 'USD', symbol: r'$', ratePerUsd: 1),
              },
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    final sales = await db.listOfflineSales(storeId: 1);
                    final receipt =
                        await OfflineCheckoutService.buildReceiptFromRecord(
                          sale: sales.first,
                          database: db,
                          cashierName: 'Nita',
                        );
                    if (!context.mounted) return;
                    result = await ref
                        .read(printActionsProvider)
                        .printReceiptResponse(
                          context,
                          receipt,
                          jobName: 'offline_test',
                        );
                  },
                  child: const Text('Print Offline'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Print Offline'));
      await tester.pumpAndSettle();

      expect(result.ok, isTrue);
      expect(adapter.requests, 0);
      expect(printer.printed?.businessName, 'Offline Bistro');
      expect(printer.printed?.lines.first.name, 'Iced Latte');
    },
  );

  test(
    'OfflineCheckoutService snapshot preserves line metadata and tax after catalog wipe',
    () async {
      final svc = OfflineCheckoutService(database: db);
      final cart = CartState(
        items: <CartItem>[
          CartItem(id: 'snap-1', product: latteProduct(), qty: 1, addedAt: 0),
        ],
        customerId: 55,
      );

      final result = await svc.completeOfflineCheckout(
        clientRef: 'snap-ref-1',
        terminalId: 'TERM-SNAP',
        storeId: 1,
        shiftId: 1,
        cashierName: 'Nita',
        cart: cart,
        saleLinesPayload: const <Map<String, dynamic>>[
          <String, dynamic>{'productId': 10, 'quantity': 1, 'unitPrice': 4.0},
        ],
        paymentsPayload: const <Map<String, dynamic>>[
          <String, dynamic>{'method': 'CASH', 'amount': 5.0},
        ],
        customerId: 55,
      );

      // Simulate later bootstrap wipe deleting product #10 & customer #55.
      await db.replaceBootstrapSnapshot(
        storeId: 1,
        settingsJson: null,
        categoriesJson: const <Map<String, dynamic>>[],
        productsJson: const <Map<String, dynamic>>[],
        paymentMethodsJson: const <Map<String, dynamic>>[],
        customersJson: const <Map<String, dynamic>>[],
        generatedAt: '2026-12-17T05:00:00Z',
      );

      final rebuilt = await OfflineCheckoutService.buildReceiptFromRecord(
        sale: result.record,
        database: db,
        cashierName: 'Nita',
      );
      expect(rebuilt.lines.first.nameEn, 'Iced Latte');
      expect(rebuilt.customerName, 'Bopha Meas');
      expect(rebuilt.subtotal, 4.0);
      expect(rebuilt.taxAmount, 0.4);
      expect(rebuilt.total, 4.4);
    },
  );

  testWidgets(
    'ConnectivityStatusChip and OfflineSyncScreen meet contrast and semantic accessibility guidelines',
    (tester) async {
      final semHandle = tester.ensureSemantics();

      await db.recordOfflineSale(
        clientRef: 'a11y-conflict-1',
        terminalShortCode: 'MOB1',
        storeId: 1,
        shiftId: 1,
        grandTotal: 4.40,
        paidAmount: 4.40,
        syncPayload: const <String, dynamic>{'storeId': 1, 'lines': <dynamic>[]},
        stockDeductions: const <({int productId, double qty})>[],
      );
      final outbox = await db.claimNextDuePendingOutboxItem();
      await db.markOutboxConflict(
        outboxId: outbox!.id,
        clientRef: 'a11y-conflict-1',
        error: 'Stock conflict on server',
      );

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            offlineDatabaseProvider.overrideWithValue(db),
            connectivityStatusProvider.overrideWith(
              (_) => ConnectivityStatusNotifier(
                healthProbe: () async => false,
                startMonitoring: false,
              )
                ..markOffline()
                ..updateQueueCounts(pendingCount: 1, conflictCount: 1),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
              child: const Scaffold(
                body: Column(
                  children: [
                    ConnectivityStatusChip(),
                    Expanded(child: OfflineSyncScreen()),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.dragUntilVisible(
        find.text('Offline Checkout Ledger'),
        find.byType(ListView).first,
        const Offset(0, -250),
      );
      await tester.pumpAndSettle();
      expect(find.text('Offline Checkout Ledger'), findsOneWidget);
      await tester.dragUntilVisible(
        find.text('Sync conflict'),
        find.byType(ListView).first,
        const Offset(0, -250),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sync conflict'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semHandle.dispose();
    },
  );

  testWidgets(
    'ConnectivityStatusChip shows Re-Login with 0 pending sales and reauth banner fits 2.0x narrow viewport',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            offlineDatabaseProvider.overrideWithValue(db),
            connectivityStatusProvider.overrideWith(
              (_) => ConnectivityStatusNotifier(
                healthProbe: () async => true,
                startMonitoring: false,
              )
                ..markOnline()
                ..updateQueueCounts(
                  pendingCount: 0,
                  conflictCount: 0,
                  reauthRequired: true,
                ),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
              child: const Scaffold(
                body: Column(
                  children: [
                    ConnectivityStatusChip(),
                    Expanded(child: OfflineSyncScreen()),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Re-Login'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'ReceiptNotifier retains unsynced offline sales when searching a paged active shift list',
    () async {
      await db.recordOfflineSale(
        clientRef: 'pending-search-1',
        terminalShortCode: 'MOB1',
        storeId: 1,
        shiftId: 1,
        grandTotal: 4.40,
        paidAmount: 4.40,
        syncPayload: const <String, dynamic>{'storeId': 1, 'lines': <dynamic>[]},
        stockDeductions: const <({int productId, double qty})>[],
      );

      final serverSales = List<SaleResponse>.generate(
        30,
        (i) => SaleResponse(
          id: i + 1,
          invoiceNumber: 'INV-${i + 1}',
          status: 'PAID',
          grandTotal: 5.0,
          paidAmount: 5.0,
        ),
      );
      final notifier = ReceiptNotifier(
        _PagedSaleService(serverSales),
        db,
        () => 'Nita',
      );

      await notifier.loadActiveShiftSales(paged: true);
      expect(notifier.state.sales.any((s) => s.id < 0), isTrue);

      notifier.setSearchQuery('OFF-');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(notifier.state.sales.any((s) => s.id < 0), isTrue);
      expect(notifier.state.filteredSales.length, 1);
    },
  );

  testWidgets(
    'PaymentPage does not queue duplicate offline sale when createSale succeeded before paySale drops offline',
    (tester) async {
      final halfOnline = _HalfOnlineSaleService();
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            offlineDatabaseProvider.overrideWithValue(db),
            connectivityStatusProvider.overrideWith(
              (_) => ConnectivityStatusNotifier(
                healthProbe: () async => true,
                startMonitoring: false,
              )..markOnline(),
            ),
            cartServiceProvider.overrideWithValue(LocalCartService()),
            saleServiceProvider.overrideWithValue(halfOnline),
            currencyCodeProvider.overrideWith((_) async => 'USD'),
            tenderCurrenciesProvider.overrideWith(
              (_) async => const <String, TenderCurrency>{
                'USD': TenderCurrency(code: 'USD', symbol: r'$', ratePerUsd: 1),
              },
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const PaymentPage(
              total: 5.0,
              saleLines: <Map<String, dynamic>>[
                <String, dynamic>{'productId': 10, 'quantity': 1, 'unitPrice': 5.0},
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Exact'));
      await tester.pump();
      await tester.tap(find.textContaining('Charge'));
      await tester.pumpAndSettle();

      expect(halfOnline.createCalls, 1);
      expect(halfOnline.payCalls, 1);
      expect((await db.getOutboxCounts()).pending, 0);
      expect(
        find.textContaining('Sale INV-77 was already created on the server'),
        findsOneWidget,
      );

      // Reconnect and retry: must call paySale(77) without calling createSale again.
      halfOnline.failPayOffline = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(halfOnline.createCalls, 1);
      expect(halfOnline.payCalls, 2);
      expect(find.text('Payment Complete'), findsOneWidget);
      expect((await db.getOutboxCounts()).pending, 0);
    },
  );

  testWidgets(
    'PaymentPage blocks table orders and unauthorized over-limit discounts offline',
    (tester) async {
      final cashier = User(
        id: 7,
        email: 'cashier@test.local',
        fullName: 'Cashier',
        roles: const <String>['CASHIER'],
        permissions: const <String>['POS_REGISTER_SELL', 'POS_REGISTER_PAY'],
      );
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            offlineDatabaseProvider.overrideWithValue(db),
            connectivityStatusProvider.overrideWith(
              (_) => ConnectivityStatusNotifier(
                healthProbe: () async => false,
                startMonitoring: false,
              )..markOffline(),
            ),
            currentUserProvider.overrideWithValue(cashier),
            storePolicyProvider.overrideWith(
              (_) => const StorePolicy(discountLimitPercent: 10),
            ),
            cartServiceProvider.overrideWithValue(LocalCartService()),
            saleServiceProvider.overrideWithValue(_NoopSaleService()),
            currencyCodeProvider.overrideWith((_) async => 'USD'),
            tenderCurrenciesProvider.overrideWith(
              (_) async => const <String, TenderCurrency>{
                'USD': TenderCurrency(code: 'USD', symbol: r'$', ratePerUsd: 1),
              },
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              ref.watch(cartProvider);
              return MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: const PaymentPage(
                  total: 2.0,
                  saleLines: <Map<String, dynamic>>[
                    <String, dynamic>{
                      'productId': 10,
                      'quantity': 1,
                      'unitPrice': 4.0,
                    },
                  ],
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(PaymentPage)),
      );
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      container.read(cartProvider.notifier).state = CartState(
        items: <CartItem>[
          CartItem(id: 'c1', product: latteProduct(), qty: 1, addedAt: 0),
        ],
        discount: 2.0,
      );
      await tester.pump();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('payment-offline-banner')),
          matching: find.textContaining('Discount exceeds your offline limit'),
        ),
        findsOneWidget,
      );

      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      container.read(cartProvider.notifier).state = CartState(
        items: <CartItem>[
          CartItem(id: 'c2', product: latteProduct(), qty: 1, addedAt: 0),
        ],
        tableId: 3,
      );
      await tester.pump();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('payment-offline-banner')),
          matching: find.textContaining(
            'Online connection required to settle table bill',
          ),
        ),
        findsOneWidget,
      );
    },
  );

  test(
    'ProductNotifier.decrementLocalStock updates in-memory stock immediately after offline sale',
    () {
      final notifier = ProductNotifier(DemoProductService());
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      notifier.state = ProductState(
        products: <Product>[latteProduct()],
        isLoading: false,
      );
      notifier.decrementLocalStock(const <int, double>{10: 8.0});

      final updated = notifier.state.products.single;
      expect(updated.availableSaleQty, 0);
      expect(updated.stock, 0);
      expect(updated.outOfStock, isTrue);
    },
  );

  test(
    'ReceiptNotifier offline fallback restores customerName on SaleResponse',
    () async {
      final svc = OfflineCheckoutService(database: db);
      await svc.completeOfflineCheckout(
        clientRef: 'cust-ref-1',
        terminalId: 'T1',
        storeId: 1,
        shiftId: 1,
        cashierName: 'Nita',
        cart: CartState(
          items: <CartItem>[
            CartItem(id: 'c1', product: latteProduct(), qty: 1, addedAt: 0),
          ],
          customerId: 55,
        ),
        saleLinesPayload: const <Map<String, dynamic>>[
          <String, dynamic>{'productId': 10, 'quantity': 1, 'unitPrice': 4.0},
        ],
        paymentsPayload: const <Map<String, dynamic>>[
          <String, dynamic>{'method': 'CASH', 'amount': 4.4},
        ],
        customerId: 55,
      );

      final adapter = _RejectingHttpAdapter();
      final offlineApi = ApiService.forTesting(Dio())..useHttpAdapter(adapter);
      final notifier = ReceiptNotifier(
        SaleService(offlineApi),
        db,
        () => 'Nita',
      );
      await notifier.loadActiveShiftSales();

      expect(notifier.state.sales.length, 1);
      expect(notifier.state.sales.single.customerId, 55);
      expect(notifier.state.sales.single.customerName, 'Bopha Meas');
    },
  );

  test(
    'ApiHeldTicketService.holdTicket rethrows offline for server held tickets (id > 0) instead of duplicating locally',
    () async {
      final adapter = _RejectingHttpAdapter();
      final offlineApi = ApiService.forTesting(Dio())..useHttpAdapter(adapter);
      final heldSvc = ApiHeldTicketService(offlineApi, LocalCartService());

      await expectLater(
        heldSvc.holdTicket(
          ticketData: <String, dynamic>{
            'id': '42',
            'status': 'open',
            'cart': <Object>[],
          },
        ),
        throwsA(isA<NetworkUnavailableException>()),
      );
    },
  );

  test(
    'ApiHeldTicketService caches server HOLD snapshots (omitting in_progress) and serves them offline',
    () async {
      final prevStore = StoreScopedReads.deviceStoreId;
      StoreScopedReads.deviceStoreId = 15;
      addTearDown(() => StoreScopedReads.deviceStoreId = prevStore);
      await OfflineDatabase.instance.open();

      var online = true;
      final dio = Dio(BaseOptions(baseUrl: 'https://pos.local'));
      dio.httpClientAdapter = _ToggleOnlineAdapter((opts) async {
        if (!online) {
          throw DioException.connectionError(requestOptions: opts, reason: 'Offline');
        }
        return ResponseBody.fromString(
          jsonEncode([
            {'id': 601, 'status': 'HOLD', 'saleNumber': 'H-601', 'cart': <Object>[]},
            {'id': 602, 'status': 'IN_PROGRESS', 'saleNumber': 'H-602', 'cart': <Object>[]},
          ]),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });
      final heldSvc = ApiHeldTicketService(
        ApiService.forTesting(dio),
        LocalCartService(),
      );

      final live = await heldSvc.fetchHeldTickets();
      expect(live.length, 2);

      online = false;
      final offlineFallback = await heldSvc.fetchHeldTickets();
      expect(offlineFallback.length, 1);
      expect(offlineFallback.single['id'], 601);
      expect(offlineFallback.single['cachedSnapshot'], isTrue);
    },
  );

  test(
    'CartItem.toHeldTicketJson preserves modifierGroups, units, and availableSaleQty across resume',
    () {
      final product = latteProduct().copyWith(
        saleUnitCode: 'cup',
        availableSaleQty: 7.0,
        saleUnitAllowsFraction: false,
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
      expect(restored.selectedModifiers.single.optionId, 2);
    },
  );

  test(
    'StoreContextNotifier and ShiftNotifier fall back to cached store & store-scoped shift during offline PIN session on 401',
    () async {
      const store1 = PermittedStore(
        id: 1,
        name: 'Store 1',
        storeType: 'MINIMART',
      );
      final storeJson = jsonEncode(<Map<String, dynamic>>[store1.toJson()]);
      final shift1 = Shift(
        id: 88,
        status: 'OPEN',
        startTime: DateTime.utc(2026, 12, 17, 1, 0),
        openingFloat: 50.0,
        storeId: 1,
        storeName: 'Store 1',
      );
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cached_store_context_v1_7': storeJson,
        'cached_active_shift_v1_7_1': jsonEncode(shift1.toJson()),
      });

      final storeNotifier = StoreContextNotifier(
        _ThrowingStoreService(ApiException('Unauthorized', statusCode: 401)),
        userId: 7,
        isOfflineSession: () => true,
      );
      await pumpEventQueue();
      expect(storeNotifier.state.isReady, isTrue);
      expect(storeNotifier.state.selectedId, 1);

      var activeStoreId = 1;
      final shiftNotifier = ShiftNotifier(
        _ThrowingShiftService(ApiException('Unauthorized', statusCode: 401)),
        userId: 7,
        storeIdReader: () => activeStoreId,
        isOfflineSession: () => true,
      );
      await pumpEventQueue();
      expect(shiftNotifier.state.isShiftOpen, isTrue);
      expect(shiftNotifier.state.currentShift?.id, 88);

      // Switching to store 2 must not reuse store 1's cached shift.
      activeStoreId = 2;
      await shiftNotifier.loadCurrentShift();
      expect(shiftNotifier.state.isShiftOpen, isFalse);
      expect(shiftNotifier.state.currentShift, isNull);
    },
  );

  test(
    'ReceiptNotifier.loadAllSales(status: PAID) includes pending offline receipts and loadSalesForDate filters by day',
    () async {
      await db.recordOfflineSale(
        clientRef: 'day-filter-1',
        terminalShortCode: 'T1',
        storeId: 1,
        shiftId: 1,
        grandTotal: 4.4,
        paidAmount: 4.4,
        syncPayload: const <String, dynamic>{
          'storeId': 1,
          'lines': <dynamic>[],
          'payments': <dynamic>[],
        },
        stockDeductions: const <({int productId, double qty})>[],
      );

      final adapter = _RejectingHttpAdapter();
      final offlineApi = ApiService.forTesting(Dio())..useHttpAdapter(adapter);
      final notifier = ReceiptNotifier(
        _DateAwareSaleService(offlineApi),
        db,
        () => 'Nita',
      );

      await notifier.loadAllSales(status: 'PAID');
      expect(notifier.state.sales.length, 1);

      final farPast = DateTime(2020, 1, 1);
      await notifier.loadSalesForDate(farPast);
      expect(notifier.state.sales, isEmpty);

      await notifier.loadSalesForDate(DateTime.now());
      expect(notifier.state.sales.length, 1);
    },
  );

  testWidgets(
    'PaymentPage blocks offline checkout when requireShiftForSales is true and no shift is open',
    (tester) async {
      await db.replaceBootstrapSnapshot(
        storeId: 1,
        settingsJson: <String, dynamic>{
          'businessName': 'Shift Required Bistro',
          'currency': 'USD',
          'taxInclusive': false,
          'requireShiftForSales': true,
        },
        categoriesJson: const <Map<String, dynamic>>[],
        productsJson: const <Map<String, dynamic>>[],
        paymentMethodsJson: const <Map<String, dynamic>>[],
        customersJson: const <Map<String, dynamic>>[],
        generatedAt: '2026-12-17T08:00:00Z',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            offlineDatabaseProvider.overrideWithValue(db),
            connectivityStatusProvider.overrideWith(
              (_) => ConnectivityStatusNotifier(
                healthProbe: () async => false,
                startMonitoring: false,
              )..markOffline(),
            ),
            cartServiceProvider.overrideWithValue(LocalCartService()),
            saleServiceProvider.overrideWithValue(_NoopSaleService()),
            shiftServiceProvider.overrideWithValue(
              _ThrowingShiftService(
                NetworkUnavailableException(
                  'offline',
                  causeType: DioExceptionType.connectionError,
                ),
              ),
            ),
            currencyCodeProvider.overrideWith((_) async => 'USD'),
            tenderCurrenciesProvider.overrideWith(
              (_) async => const <String, TenderCurrency>{
                'USD': TenderCurrency(code: 'USD', symbol: r'$', ratePerUsd: 1),
              },
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const PaymentPage(total: 4.4),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('payment-offline-banner')),
          matching: find.textContaining(
            'An open shift is required before selling offline',
          ),
        ),
        findsOneWidget,
      );
    },
  );
}

class _ThrowingStoreService implements StoreContextService {
  _ThrowingStoreService(this.error);
  final Object error;

  @override
  Future<List<PermittedStore>> fetchMyStores() async => throw error;
}

class _ThrowingShiftService extends ShiftService {
  _ThrowingShiftService(this.error) : super(ApiService());
  final Object error;

  @override
  Future<Shift?> getCurrentShift() async => throw error;

  @override
  Future<Shift> openShift(double openingCash, {required int storeId}) async =>
      throw error;

  @override
  Future<Shift> closeShift(int shiftId, double closingCash) async => throw error;

  @override
  Future<Map<String, dynamic>> getClosePrecheck(int shiftId) async =>
      throw error;

  @override
  Future<List<Shift>> getShiftHistory() async => throw error;
}

class _DateAwareSaleService extends SaleService {
  _DateAwareSaleService(super.api);

  @override
  Future<List<SaleResponse>> listSales({
    String? query,
    String? status,
    DateTime? dateFrom,
    DateTime? dateTo,
  }) async {
    if (status == 'PAID') return const <SaleResponse>[];
    throw NetworkUnavailableException(
      'offline',
      causeType: DioExceptionType.connectionError,
    );
  }
}

class _ToggleOnlineAdapter implements HttpClientAdapter {
  _ToggleOnlineAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}
