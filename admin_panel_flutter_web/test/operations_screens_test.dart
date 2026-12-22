import 'package:admin_panel_flutter_web/core/auth/session_provider.dart';
import 'package:admin_panel_flutter_web/core/auth/session_store.dart';
import 'package:admin_panel_flutter_web/features/shell/nav_registry.dart';
import 'package:admin_panel_flutter_web/features/shell/nav_state.dart';
import 'package:admin_panel_flutter_web/features/shell/web_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<FakeBackend> pumpRoute(
    WidgetTester tester, {
    required String route,
    required List<String> permissions,
    Map<String, Object> extraRoutes = const {},
  }) async {
    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final backend = FakeBackend({
      ...backendRoutes(permissions: permissions),
      ...extraRoutes,
    });
    final store = MemorySessionStore(SavedSession(validToken, userJson(permissions: permissions)));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authServiceProvider.overrideWithValue(authWith(backend, store)),
        currentRouteProvider.overrideWith((_) => route),
      ],
      child: const MaterialApp(home: WebShell()),
    ));
    await tester.pumpAndSettle();
    return backend;
  }

  group('NavRegistry', () {
    test('marks stores-registers and receipts as ported', () {
      expect(NavRegistry.isPorted('stores-registers'), isTrue);
      expect(NavRegistry.isPorted('receipts'), isTrue);
    });
  });

  group('StoresRegistersScreen', () {
    Map<String, Object> storesRoutes() => {
          'GET /api/stores': [
            {'id': 1, 'name': 'Central', 'storeType': 'CAFE', 'address': '123 Main', 'phone': '012345'},
            {'id': 2, 'name': 'Riverside', 'storeType': 'MINIMART', 'address': '456 River', 'phone': '098765'},
          ],
          'POST /api/stores': {'id': 3, 'name': 'Airport', 'storeType': 'MINIMART'},
          'GET /api/registers': [
            {'id': 10, 'storeId': 1, 'code': 'REG-1', 'name': 'Front Counter', 'active': true, 'inUse': false},
            {'id': 11, 'storeId': 2, 'code': 'REG-2', 'name': 'Express Lane', 'active': true, 'inUse': true},
          ],
          'POST /api/registers': {'id': 12, 'storeId': 1, 'code': 'REG-3', 'name': 'Patio', 'active': true, 'inUse': false},
          'PUT /api/registers/10': {'id': 10, 'storeId': 1, 'code': 'REG-1', 'name': 'Front Counter', 'active': false, 'inUse': false},
          'POST /api/registers/10/unbind': {'status': 'unbound'},
          'DELETE /api/registers/10': const <String, dynamic>{},
        };

    testWidgets('renders stores with Store Type chips and hides write actions when read-only', (tester) async {
      await pumpRoute(
        tester,
        route: 'stores-registers',
        permissions: const ['SHIFTS_REGISTERS_VIEW'],
        extraRoutes: storesRoutes(),
      );

      expect(tester.widget<Text>(find.byKey(const ValueKey('page-title'))).data, 'Stores & Registers');
      expect(find.text('Central'), findsAtLeastNWidgets(1));
      expect(find.text('Café'), findsOneWidget);
      expect(find.text('Minimart'), findsOneWidget);
      expect(find.text('REG-1'), findsOneWidget);
      expect(find.text('REG-2'), findsOneWidget);
      expect(find.byKey(const ValueKey('store-add')), findsNothing);
      expect(find.byKey(const ValueKey('register-add')), findsNothing);
      expect(find.byKey(const ValueKey('register-unbind-10')), findsNothing);
    });

    testWidgets('creates a store with Store Type, creates a register, toggles active, and force-unbinds', (tester) async {
      final backend = await pumpRoute(
        tester,
        route: 'stores-registers',
        permissions: const ['SHIFTS_REGISTERS_VIEW', 'SHIFTS_REGISTERS_MANAGE', 'STORE_MANAGE', 'DEVICE_TERMINATE'],
        extraRoutes: storesRoutes(),
      );

      // 1. Add Store with MINIMART type
      await tester.tap(find.byKey(const ValueKey('store-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('store-name')), 'Airport');
      await tester.tap(find.byKey(const ValueKey('store-type')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Minimart (Fast Barcode Checkout)').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('store-save')));
      await tester.pumpAndSettle();

      final storePosts = backend.requests.where((r) => r.method == 'POST' && r.path == '/api/stores').toList();
      expect(storePosts, hasLength(1));
      expect((storePosts.single.data as Map)['name'], 'Airport');
      expect((storePosts.single.data as Map)['storeType'], 'MINIMART');

      // 2. Add Register
      await tester.tap(find.byKey(const ValueKey('register-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('register-code')), 'REG-3');
      await tester.enterText(find.byKey(const ValueKey('register-name')), 'Patio');
      await tester.tap(find.byKey(const ValueKey('register-save')));
      await tester.pumpAndSettle();

      final regPosts = backend.requests.where((r) => r.method == 'POST' && r.path == '/api/registers').toList();
      expect(regPosts, hasLength(1));
      expect((regPosts.single.data as Map)['code'], 'REG-3');
      expect((regPosts.single.data as Map)['name'], 'Patio');

      // 3. Toggle register active
      await tester.tap(find.byKey(const ValueKey('register-active-10')));
      await tester.pumpAndSettle();
      final regPuts = backend.requests.where((r) => r.method == 'PUT' && r.path == '/api/registers/10').toList();
      expect(regPuts, hasLength(1));
      expect((regPuts.single.data as Map)['active'], isFalse);

      // 4. Force-unbind idle register (inUse register button is disabled)
      final inUseUnbind = tester.widget<IconButton>(find.byKey(const ValueKey('register-unbind-11')));
      expect(inUseUnbind.onPressed, isNull);

      await tester.tap(find.byKey(const ValueKey('register-unbind-10')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('register-unbind-confirm')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('register-unbind-go')));
      await tester.pumpAndSettle();

      expect(backend.requests.where((r) => r.method == 'POST' && r.path == '/api/registers/10/unbind'), hasLength(1));

      // 5. Delete idle register
      await tester.tap(find.byKey(const ValueKey('register-delete-10')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('register-delete-go')));
      await tester.pumpAndSettle();

      expect(backend.requests.where((r) => r.method == 'DELETE' && r.path == '/api/registers/10'), hasLength(1));
    });
  });

  group('ReceiptsScreen', () {
    Map<String, Object> receiptRoutes() => {
          'GET /api/pos/sales': [
            {
              'id': 501,
              'invoiceNumber': 'INV-2026-0501',
              'createdAt': '2026-12-05T09:30:00Z',
              'status': 'PAID',
              'grandTotal': 25.0,
              'currency': 'USD',
              'cashierName': 'Alice',
              'customerName': 'Walk-in',
              'paymentMethod': 'CASH',
            },
            {
              'id': 502,
              'invoiceNumber': 'INV-2026-0502',
              'createdAt': '2026-12-05T10:00:00Z',
              'status': 'REFUNDED',
              'grandTotal': 12.5,
              'currency': 'USD',
              'cashierName': 'Bob',
              'customerName': 'Jane',
              'paymentMethod': 'CARD',
            },
          ],
          'GET /api/pos/sales/501/receipt': {
            'saleId': 501,
            'invoiceNumber': 'INV-2026-0501',
            'storeName': 'Central',
            'cashierName': 'Alice',
            'customerName': 'Walk-in',
            'currency': 'USD',
            'subtotal': 25.0,
            'discountAmount': 0.0,
            'taxAmount': 0.0,
            'grandTotal': 25.0,
            'lines': [
              {'nameEn': 'Iced Latte', 'qty': 2, 'unitPrice': 12.5, 'lineTotal': 25.0, 'modifierSummary': 'Less Ice'},
            ],
            'payments': [
              {'method': 'CASH', 'amount': 25.0},
            ],
          },
          'POST /api/pos/sales/501/email': {'sent': true},
          'POST /api/pos/sales/501/refund': {'id': 900, 'amount': 10.0},
        };

    testWidgets('lists receipts, opens detail, emails receipt, and hides Refund without permission', (tester) async {
      final backend = await pumpRoute(
        tester,
        route: 'receipts',
        permissions: const ['POS_RECEIPTS_VIEW'],
        extraRoutes: receiptRoutes(),
      );

      expect(tester.widget<Text>(find.byKey(const ValueKey('page-title'))).data, 'Receipts');
      expect(find.text('INV-2026-0501'), findsOneWidget);
      expect(find.text('INV-2026-0502'), findsOneWidget);

      await tester.tap(find.text('INV-2026-0501'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('receipt-detail-dialog')), findsOneWidget);
      expect(find.text('2 × Iced Latte'), findsOneWidget);
      expect(find.text('Less Ice'), findsOneWidget);
      expect(find.byKey(const ValueKey('receipt-refund-btn')), findsNothing);

      // Email receipt
      await tester.tap(find.byKey(const ValueKey('receipt-email-btn')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('receipt-email-input')), 'guest@example.com');
      await tester.tap(find.byKey(const ValueKey('receipt-email-send')));
      await tester.pumpAndSettle();

      final emailPosts = backend.requests.where((r) => r.method == 'POST' && r.path == '/api/pos/sales/501/email').toList();
      expect(emailPosts, hasLength(1));
      expect((emailPosts.single.data as Map)['email'], 'guest@example.com');
    });

    testWidgets('processes a partial refund when POS_RECEIPTS_REFUND is granted', (tester) async {
      final backend = await pumpRoute(
        tester,
        route: 'receipts',
        permissions: const ['POS_RECEIPTS_VIEW', 'POS_RECEIPTS_REFUND'],
        extraRoutes: receiptRoutes(),
      );

      await tester.tap(find.text('INV-2026-0501'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('receipt-refund-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('receipt-refund-dialog')), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('refund-amount')), '10.00');
      await tester.enterText(find.byKey(const ValueKey('refund-reason')), 'Customer returned 1 drink');
      await tester.tap(find.byKey(const ValueKey('refund-submit')));
      await tester.pumpAndSettle();

      final refundPosts = backend.requests.where((r) => r.method == 'POST' && r.path == '/api/pos/sales/501/refund').toList();
      expect(refundPosts, hasLength(1));
      final body = refundPosts.single.data as Map;
      expect(body['amount'], 10.0);
      expect(body['method'], 'CASH');
      expect(body['reason'], 'Customer returned 1 drink');
    });
  });
}
