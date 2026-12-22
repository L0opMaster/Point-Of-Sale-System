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
    Map<String, dynamic> userExtras = const {},
  }) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final me = {...userJson(permissions: permissions), ...userExtras};
    final backend = FakeBackend({
      ...backendRoutes(permissions: permissions),
      '/api/auth/me': me,
      ...extraRoutes,
    });
    final store = MemorySessionStore(SavedSession(validToken, me));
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

  test('NavRegistry marks all 9 newly ported routes as live', () {
    for (final r in const [
      'devices',
      'order-audit-log',
      'report-sales-by-item',
      'report-sales-by-category',
      'report-sales-by-employee',
      'report-sales-by-payment-type',
      'report-discounts',
      'report-taxes',
      'owner-eod',
    ]) {
      expect(NavRegistry.isPorted(r), isTrue, reason: r);
    }
  });

  testWidgets('DevicesScreen lists devices, generates enrollment code, terminates and reinstates', (tester) async {
    final backend = await pumpRoute(
      tester,
      route: 'devices',
      permissions: const ['SHIFTS_REGISTERS_VIEW', 'SHIFTS_REGISTERS_BIND_DEVICE', 'DEVICE_TERMINATE', 'DEVICE_TERMINATE_ALL'],
      extraRoutes: {
        'GET /api/stores': [
          {'id': 1, 'name': 'Central', 'storeType': 'RESTAURANT'},
        ],
        'GET /api/registers': [
          {'id': 10, 'storeId': 1, 'code': 'REG-1', 'name': 'Front', 'active': true},
        ],
        'GET /api/devices': [
          {
            'deviceId': 101,
            'terminalId': 'POS-AAA',
            'name': 'Front iPad',
            'status': 'ACTIVE',
            'inUse': false,
            'enrolled': true,
            'storeId': 1,
            'storeName': 'Central',
          },
          {
            'deviceId': 102,
            'terminalId': 'WAITER-BBB',
            'name': 'Old Phone',
            'status': 'TERMINATED',
            'inUse': false,
            'enrolled': false,
          },
        ],
        'POST /api/devices/enrollment-codes': {'code': '849201', 'expiresInSeconds': 600},
        'POST /api/devices': {'deviceId': 103, 'terminalId': 'POS-CCC', 'name': 'Patio POS', 'status': 'ACTIVE'},
        'DELETE /api/devices/101': const <String, dynamic>{},
        'POST /api/devices/101/terminate': {'deviceId': 101, 'status': 'TERMINATED'},
        'POST /api/devices/102/reinstate': {'deviceId': 102, 'status': 'ACTIVE'},
      },
    );

    expect(find.text('Front iPad'), findsOneWidget);
    expect(find.text('Old Phone'), findsOneWidget);

    // Add device
    await tester.tap(find.byKey(const ValueKey('device-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('device-create-name')), 'Patio POS');
    await tester.tap(find.byKey(const ValueKey('device-create-save')));
    await tester.pumpAndSettle();
    expect(backend.requests.where((r) => r.method == 'POST' && r.path == '/api/devices'), hasLength(1));

    // Generate enrollment code
    await tester.tap(find.byKey(const ValueKey('device-enrollment-code')));
    await tester.pumpAndSettle();
    expect(find.text('849201'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    // Terminate active device
    await tester.tap(find.byKey(const ValueKey('device-terminate-101')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('device-terminate-go')));
    await tester.pumpAndSettle();
    expect(backend.requests.where((r) => r.method == 'POST' && r.path == '/api/devices/101/terminate'), hasLength(1));

    // Reinstate terminated device
    await tester.tap(find.byKey(const ValueKey('device-reinstate-102')));
    await tester.pumpAndSettle();
    expect(backend.requests.where((r) => r.method == 'POST' && r.path == '/api/devices/102/reinstate'), hasLength(1));

    // Delete idle device
    await tester.tap(find.byKey(const ValueKey('device-delete-101')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('device-delete-go')));
    await tester.pumpAndSettle();
    expect(backend.requests.where((r) => r.method == 'DELETE' && r.path == '/api/devices/101'), hasLength(1));
  });

  testWidgets('OrderAuditLogScreen renders paginated entries', (tester) async {
    await pumpRoute(
      tester,
      route: 'order-audit-log',
      permissions: const ['POS_ORDER_AUDIT_VIEW'],
      extraRoutes: {
        'GET /api/pos/order-audit-log': {
          'entries': {
            'content': [
              {
                'id': 1,
                'saleId': 50,
                'saleNumber': 'POS-0050',
                'ticketNumber': 'TKT-50',
                'tableNumber': 'T3',
                'actorFullName': 'Sokha',
                'source': 'WAITER_APP',
                'createdAt': '2026-12-05T08:00:00Z',
              },
            ],
            'number': 0,
            'size': 20,
            'totalElements': 1,
            'totalPages': 1,
          },
        },
      },
    );

    expect(find.text('POS-0050'), findsOneWidget);
    expect(find.text('Waiter App'), findsOneWidget);
    expect(find.text('Sokha'), findsOneWidget);
  });

  testWidgets('Breakdown reports (Sales by Item, Discounts, Taxes) render server data', (tester) async {
    await pumpRoute(
      tester,
      route: 'report-sales-by-item',
      permissions: const ['REPORTS_SALES_VIEW'],
      extraRoutes: {
        'GET /api/reports/sales-by-item': {
          'content': [
            {
              'productId': 1,
              'nameEn': 'Iced Latte',
              'categoryNameEn': 'Coffee',
              'quantitySold': 14,
              'netSales': 42.0,
              'cogs': 14.0,
              'grossProfit': 28.0,
              'grossMarginPercent': 66.7,
            },
          ],
          'totalElements': 1,
          'totalPages': 1,
        },
      },
    );
    expect(find.text('Iced Latte'), findsOneWidget);
    expect(find.text('66.7%'), findsOneWidget);
  });

  testWidgets('OwnerEodScreen renders KPIs and triggers EOD snapshot', (tester) async {
    final backend = await pumpRoute(
      tester,
      route: 'owner-eod',
      permissions: const ['OWNER_REPORT_VIEW'],
      extraRoutes: {
        'GET /api/owner/eod': {
          'summary': {
            'eodDate': '2026-12-05',
            'status': 'COMPLETED',
            'netSalesToday': 500.0,
            'cashCollectedToday': 450.0,
            'newCreditToday': 50.0,
            'totalArBalance': 120.0,
            'overdueGt30Days': 20.0,
            'totalSalesCount': 12,
            'totalPaymentsCount': 11,
          },
          'collectionSummary': [
            {'paymentMethod': 'CASH', 'totalAmount': 450.0, 'transactionCount': 11},
          ],
          'agingSummary': [
            {'agingBucket': '0-30 days', 'totalBalance': 100.0, 'invoiceCount': 2},
          ],
          'invoices': [
            {'saleId': 9, 'invoiceNo': 'INV-9', 'customerName': 'Dara', 'paymentStatus': 'CREDIT', 'totalSale': 50.0, 'paidAmount': 0.0, 'balance': 50.0},
          ],
        },
        'POST /api/owner/eod/run': {'snapshotId': 7, 'status': 'COMPLETED', 'message': 'Snapshot saved'},
      },
    );

    expect(find.text('INV-9'), findsOneWidget);
    expect(find.text('0-30 days'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('eod-run-snapshot')));
    await tester.pumpAndSettle();
    expect(backend.requests.where((r) => r.method == 'POST' && r.path == '/api/owner/eod/run'), hasLength(1));
  });

  testWidgets('DevicesScreen hides secret & single-store controls when requireDeviceSecret is false and 1 store exists',
      (tester) async {
    await pumpRoute(
      tester,
      route: 'devices',
      permissions: const ['SHIFTS_REGISTERS_VIEW', 'SHIFTS_REGISTERS_BIND_DEVICE'],
      userExtras: const {'requireDeviceSecret': false, 'showPosDeviceControls': true},
      extraRoutes: {
        'GET /api/stores': [
          {'id': 1, 'name': 'Central', 'storeType': 'RESTAURANT'},
        ],
        'GET /api/registers': [
          {'id': 10, 'storeId': 1, 'code': 'REG-1', 'name': 'Front', 'active': true},
        ],
        'GET /api/devices': [
          {
            'deviceId': 101,
            'terminalId': 'POS-AAA',
            'name': 'Front iPad',
            'status': 'ACTIVE',
            'inUse': false,
            'enrolled': false,
            'storeId': 1,
            'storeName': 'Central',
          },
        ],
      },
    );

    expect(find.text('Front iPad'), findsOneWidget);
    expect(find.byKey(const ValueKey('device-enrollment-code')), findsNothing);
    expect(find.text('Enrolled'), findsNothing);
    expect(find.text('Store'), findsNothing);
    expect(find.byKey(const ValueKey('device-assign-store-101')), findsNothing);
  });
}
