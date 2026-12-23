import 'package:admin_panel_flutter_web/core/auth/session_provider.dart';
import 'package:admin_panel_flutter_web/core/auth/session_store.dart';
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
    tester.view.physicalSize = const Size(1920, 1080);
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

  testWidgets('SalesByModifierScreen renders modifier rows', (tester) async {
    await pumpRoute(
      tester,
      route: 'report-sales-by-modifier',
      permissions: const ['REPORTS_SALES_VIEW'],
      extraRoutes: {
        'GET /api/reports/sales-by-modifier': {
          'content': [
            {'groupName': 'Milk', 'optionName': 'Oat Milk', 'quantity': 14, 'revenue': 21.0},
          ],
          'page': 0,
          'size': 20,
          'totalElements': 1,
          'totalPages': 1,
        },
      },
    );
    expect(find.byKey(const ValueKey('sales-by-modifier-table')), findsOneWidget);
    expect(find.text('Oat Milk'), findsOneWidget);
  });

  testWidgets('IncomeReportScreen renders totals, channels, and rows', (tester) async {
    await pumpRoute(
      tester,
      route: 'report-income',
      permissions: const ['REPORTS_FINANCE_VIEW'],
      extraRoutes: {
        'GET /api/reports/income': {
          'totals': {
            'salesRevenue': 500,
            'otherIncome': 50,
            'totalIncome': 550,
            'taxCollected': 25,
            'cashReceivedOnSales': 450,
            'receivableOutstanding': 50,
          },
          'byChannel': [
            {'key': 'POS', 'nameEn': 'POS Register', 'amount': 500, 'count': 12},
          ],
          'rows': [
            {'date': '2026-12-05', 'documentNumber': 'INV-100', 'channel': 'POS', 'counterparty': 'Walk-in', 'amount': 500, 'cashReceived': 450, 'outstanding': 50},
          ],
        },
      },
    );
    expect(find.byKey(const ValueKey('income-report-table')), findsOneWidget);
    expect(find.text('POS Register'), findsOneWidget);
    expect(find.text('INV-100'), findsOneWidget);
  });

  testWidgets('CogsReportScreen renders KPIs and COGS rows', (tester) async {
    await pumpRoute(
      tester,
      route: 'report-cogs',
      permissions: const ['REPORTS_PROFIT_VIEW'],
      extraRoutes: {
        'GET /api/reports/cogs': {
          'costMethod': 'WAC',
          'totals': {'lineCount': 1, 'revenue': 100, 'cogs': 40, 'grossProfit': 60, 'grossMarginPercent': 60.0, 'uncostedLines': 0},
          'rows': [
            {'date': '2026-12-05', 'saleNumber': 'S-01', 'productNameEn': 'Espresso', 'quantitySold': 10, 'unitCost': 4, 'revenue': 100, 'cogs': 40, 'grossProfit': 60},
          ],
        },
      },
    );
    expect(find.byKey(const ValueKey('cogs-report-table')), findsOneWidget);
    expect(find.text('Espresso'), findsOneWidget);
    expect(find.byKey(const ValueKey('cogs-incomplete-warning')), findsNothing);
  });

  testWidgets('CogsReportScreen warns when uncosted lines exist', (tester) async {
    await pumpRoute(
      tester,
      route: 'report-cogs',
      permissions: const ['REPORTS_PROFIT_VIEW'],
      extraRoutes: {
        'GET /api/reports/cogs': {
          'costMethod': 'WAC',
          'totals': {
            'lineCount': 1,
            'revenue': 100,
            'cogs': 0,
            'grossProfit': 100,
            'grossMarginPercent': 100.0,
            'uncostedLines': 1,
            'uncostedRevenue': 100,
            'costComplete': false,
          },
          'rows': [
            {'date': '2026-12-05', 'saleNumber': 'S-01', 'productNameEn': 'Coca', 'quantitySold': 10, 'unitCost': null, 'costKnown': false, 'revenue': 100, 'cogs': 0, 'grossProfit': null},
          ],
        },
      },
    );
    expect(find.byKey(const ValueKey('cogs-incomplete-warning')), findsOneWidget);
    expect(find.text('Not recorded'), findsOneWidget);
  });

  testWidgets('PurchaseCostReportScreen renders totals and supplier rows with RECEIVED default', (tester) async {
    final backend = await pumpRoute(
      tester,
      route: 'report-purchase-cost',
      permissions: const ['REPORTS_PROFIT_VIEW'],
      extraRoutes: {
        'GET /api/reports/purchase-cost': {
          'costBasis': 'RECEIVED',
          'totals': {'suppliers': 1, 'totalPurchaseCost': 320, 'netPurchaseCost': 300, 'dailyPurchases': 20, 'outstandingValue': 80},
          'suppliers': [
            {'supplierName': 'Mekong Beans', 'purchaseOrders': 3, 'billedValue': 300, 'paidValue': 220, 'outstandingValue': 80, 'costValue': 300},
          ],
          'daily': const [],
        },
      },
    );
    expect(find.byKey(const ValueKey('purchase-cost-table')), findsOneWidget);
    expect(find.text('Mekong Beans'), findsOneWidget);
    expect(
      backend.to('/api/reports/purchase-cost').last.queryParameters['costBasis'],
      'RECEIVED',
    );
  });

  testWidgets('DailyReportScreen renders summary, payments, and top products', (tester) async {
    await pumpRoute(
      tester,
      route: 'report-daily',
      permissions: const ['REPORTS_DAILY_VIEW'],
      extraRoutes: {
        'GET /api/reports/daily': {
          'summary': {'date': '2026-12-05', 'grossSales': 200, 'netSales': 190, 'salesCount': 8, 'discounts': 10, 'tax': 15, 'totalSales': 190},
          'payments': [
            {'method': 'CASH', 'count': 6, 'total': 150},
          ],
          'topProducts': [
            {'nameEn': 'Matcha Latte', 'quantity': 5, 'total': 25},
          ],
          'cashiers': const [],
          'shifts': const [],
        },
      },
    );
    expect(find.byKey(const ValueKey('daily-payments-table')), findsOneWidget);
    expect(find.text('CASH'), findsOneWidget);
    expect(find.text('Matcha Latte'), findsOneWidget);
  });

  testWidgets('TopProductsReportScreen renders rows', (tester) async {
    await pumpRoute(
      tester,
      route: 'report-top-products',
      permissions: const ['REPORTS_SALES_VIEW'],
      extraRoutes: {
        'GET /api/reports/top-products': [
          {'productId': 1, 'nameEn': 'Cappuccino', 'quantity': 42, 'total': 168},
        ],
      },
    );
    expect(find.byKey(const ValueKey('top-products-table')), findsOneWidget);
    expect(find.text('Cappuccino'), findsOneWidget);
  });

  testWidgets('MonthlySalesReportScreen renders rows', (tester) async {
    await pumpRoute(
      tester,
      route: 'report-monthly',
      permissions: const ['REPORTS_SALES_VIEW'],
      extraRoutes: {
        'GET /api/reports/monthly': [
          {'month': '2026-12', 'total': 4200, 'count': 180},
        ],
      },
    );
    expect(find.byKey(const ValueKey('monthly-sales-table')), findsOneWidget);
    expect(find.text('2026-12'), findsOneWidget);
  });

  testWidgets('StockMovementsReportScreen renders rows', (tester) async {
    await pumpRoute(
      tester,
      route: 'report-stock-movements',
      permissions: const ['REPORTS_INVENTORY_VIEW'],
      extraRoutes: {
        'GET /api/reports/stock-movements': [
          {'productId': 9, 'productNameEn': 'Whole Milk', 'movementType': 'SALE', 'quantity': -3, 'createdAt': '2026-12-05T08:00:00Z'},
        ],
      },
    );
    expect(find.byKey(const ValueKey('stock-movements-table')), findsOneWidget);
    expect(find.text('Whole Milk'), findsOneWidget);
  });
}
