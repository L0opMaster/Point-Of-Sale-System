// Finance and the detailed reports on the web: expenses and other income (lists and the desktop form), Sales Summary, Detailed Sales,
// Profit & Loss, Shift History and the X / Z reports - each bound to the App Bar's store (top management: one store or every store; a branch
// manager: their own) and to its period.
import 'package:admin_panel_flutter_web/core/auth/auth_service.dart';
import 'package:admin_panel_flutter_web/core/auth/session_provider.dart';
import 'package:admin_panel_flutter_web/core/auth/session_store.dart';
import 'package:admin_panel_flutter_web/features/finance/finance_api.dart';
import 'package:admin_panel_flutter_web/features/shell/nav_registry.dart';
import 'package:admin_panel_flutter_web/features/shell/nav_state.dart';
import 'package:admin_panel_flutter_web/features/shell/web_shell.dart';
import 'package:admin_panel_flutter_web/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/admin_fixtures.dart' show lastBody, pickOption;
import 'support/fake_backend.dart';

const List<String> _finance = ['FINANCE_EXPENSES_VIEW', 'FINANCE_EXPENSES_CREATE', 'FINANCE_EXPENSES_EDIT', 'FINANCE_EXPENSES_DELETE',
  'FINANCE_INCOME_VIEW', 'FINANCE_INCOME_CREATE', 'FINANCE_INCOME_EDIT', 'FINANCE_INCOME_DELETE'];
const List<String> _reports = ['REPORTS_SALES_VIEW', 'REPORTS_PROFIT_VIEW', 'SHIFTS_HISTORY_VIEW', 'SHIFTS_XREPORT_VIEW', 'SHIFTS_ZREPORT_VIEW'];
const List<String> _all = [...ownerPermissions, ..._finance, ..._reports];

String _ago(int hours) => DateTime.now().toUtc().subtract(Duration(hours: hours)).toIso8601String();

Map<String, Object> _routes({required List<String> permissions, required bool allStoresAccess, List<Map<String, Object>>? myStores}) => {
      ...backendRoutes(permissions: permissions, allStoresAccess: allStoresAccess),
      '/api/users/me/stores': myStores ?? [{'id': 1, 'name': 'Central'}, {'id': 2, 'name': 'Riverside'}],
      'GET /api/expenses': [
        {'id': 11, 'expenseNumber': 'EXP-11', 'expenseDate': '2026-10-28', 'categoryId': 3, 'categoryNameEn': 'Rent', 'categoryColor': '#6366f1',
          'description': 'October rent', 'amount': 400, 'paymentMethod': 'BANK_TRANSFER', 'note': 'paid early', 'status': 'APPROVED',
          'storeId': 1, 'storeName': 'Central', 'createdByName': 'Owner'},
        {'id': 12, 'expenseNumber': 'EXP-12', 'expenseDate': '2026-10-27', 'categoryId': 4, 'categoryNameEn': 'Software',
          'description': 'POS licence', 'amount': 50, 'paymentMethod': 'CARD', 'status': 'APPROVED', 'companyWide': true},
      ],
      'POST /api/expenses': {'id': 13},
      'PUT /api/expenses/11': {'id': 11},
      'DELETE /api/expenses/12': <String, Object>{},
      '/api/expense-categories': [{'id': 3, 'nameEn': 'Rent', 'active': true}, {'id': 4, 'nameEn': 'Software', 'active': true}],
      'GET /api/other-incomes': [
        {'id': 21, 'incomeNumber': 'INC-21', 'incomeDate': '2026-10-28', 'categoryId': 6, 'categoryNameEn': 'Catering', 'payerName': 'ABC Co',
          'description': 'Wedding buffet', 'amount': 300, 'paymentMethod': 'CASH', 'status': 'APPROVED', 'storeId': 2, 'storeName': 'Riverside'},
      ],
      'PUT /api/other-incomes/21': {'id': 21},
      '/api/other-income-categories': [{'id': 6, 'nameEn': 'Catering', 'active': true}],
      '/api/reports/sales-summary': {
        'totals': {'totalSales': 1234.5, 'orders': 7, 'gross': 1300, 'discount': 40, 'tax': 25.5, 'net': 1234.5, 'quantity': 30},
        'rows': {'content': [{'date': '2026-10-28', 'orders': 4, 'quantity': 18, 'gross': 800, 'discount': 20, 'tax': 15, 'net': 765}]},
      },
      '/api/reports/sales': {
        'summary': {'totalSalesCount': 120, 'totalNetSales': 5000, 'totalGrossSales': 5200, 'averageSaleAmount': 41.67},
        'sales': {'content': [
          {'saleId': 501, 'billNumber': 'B-501', 'saleDate': '2026-10-28', 'cashierName': 'Dara', 'paymentMethod': 'CASH',
            'grossAmount': 20, 'discountAmount': 1, 'taxAmount': 1, 'netAmount': 20, 'paidAmount': 20, 'balance': 0, 'status': 'PAID', 'items': [{}, {}]},
        ], 'totalElements': 120},
      },
      '/api/reports/profit-loss': {
        'totals': {'salesRevenue': 1000, 'otherIncome': 100, 'totalIncome': 1100, 'cogs': 400, 'grossProfit': 600, 'grossMarginPercent': 60,
          'expenses': 150, 'payroll': 100, 'employeeExpenses': 0, 'dailyPurchases': 50, 'dailyPurchasesIncluded': true, 'operatingExpenses': 300,
          'netProfit': 300, 'netMarginPercent': 27.3, 'costComplete': false, 'uncostedLines': 2},
        'daily': [{'date': '2026-10-28', 'saleCount': 4, 'salesRevenue': 1000, 'netProfit': 300}],
        'expenseByCategory': [{'key': 'rent', 'nameEn': 'Rent', 'amount': 150, 'count': 1}],
        'byStore': [{'storeId': 1, 'storeName': 'Central', 'saleCount': 4, 'salesRevenue': 1000, 'netProfit': 300}],
      },
      '/api/shifts/history': [
        {'id': 7, 'status': 'OPEN', 'openedAt': _ago(2), 'storeName': 'Central', 'registerName': 'Till 1', 'openedBy': 3, 'openedByName': 'Dara',
          'openingCash': 50, 'salesTotal': 120, 'salesCount': 6},
        {'id': 8, 'status': 'CLOSED', 'openedAt': _ago(30), 'closedAt': _ago(22), 'storeName': 'Riverside', 'registerName': 'Till 2', 'openedBy': 4,
          'openedByName': 'Sok', 'openingCash': 50, 'expectedCash': 300, 'closingCash': 295, 'variance': -5, 'salesTotal': 250, 'salesCount': 9},
        {'id': 9, 'status': 'CLOSED', 'openedAt': _ago(24 * 40), 'closedAt': _ago(24 * 40 - 8), 'registerName': 'Old till'},
      ],
      '/api/shifts/7/x-report': {
        'shift': {'shiftId': 7, 'registerName': 'Till 1', 'storeName': 'Central', 'openedBy': 'Dara'},
        'sales': {'salesCount': 6, 'netSales': 120},
        'payments': {'cash': 100, 'total': 120, 'byMethod': [{'method': 'CASH', 'total': 100, 'count': 5}, {'method': 'ABA', 'total': 20, 'count': 1}]},
        'cashDrawer': {'openingCash': 50, 'expectedCash': 150},
      },
      '/api/shifts/z-report/history': [
        {'shiftId': 8, 'reportNumber': 'Z-0008', 'finalizedAt': _ago(22), 'storeName': 'Riverside', 'registerName': 'Till 2', 'closingCash': 295, 'variance': -5},
      ],
      '/api/shifts/8/z-report': {
        'reportNumber': 'Z-0008',
        'shift': {'shiftId': 8, 'registerName': 'Till 2', 'storeName': 'Riverside', 'openedBy': 'Sok'},
        'sales': {'salesCount': 9, 'netSales': 250},
        'cashDrawer': {'openingCash': 50, 'expectedCash': 300, 'closingCash': 295, 'variance': -5},
      },
    };

Future<FakeBackend> _pump(WidgetTester tester, String route,
    {List<String> permissions = _all, bool allStoresAccess = true, int? store, List<Map<String, Object>>? myStores, Map<String, Object> extra = const {}}) async {
  SharedPreferences.setMockInitialValues({if (store != null) 'admin_active_store_1': '$store'});
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final backend = FakeBackend({..._routes(permissions: permissions, allStoresAccess: allStoresAccess, myStores: myStores), ...extra});
  final store0 = MemorySessionStore(SavedSession(validToken, userJson(permissions: permissions, allStoresAccess: allStoresAccess)));
  await tester.pumpWidget(ProviderScope(overrides: [authServiceProvider.overrideWithValue(authWith(backend, store0))], child: const AdminPanelApp()));
  await tester.pumpAndSettle();
  ProviderScope.containerOf(tester.element(find.byType(WebShell))).read(currentRouteProvider.notifier).state = route;
  await tester.pumpAndSettle();
  return backend;
}

Map<String, dynamic> _q(FakeBackend b, String path) => b.to(path).last.queryParameters;

String? _text(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key))).data;

void main() {
  group('Expenses and other income', () {
    testWidgets('a wide table with category, amount, note and store, scoped to the App Bar', (tester) async {
      var b = await _pump(tester, 'expenses');
      expect(_q(b, '/api/expenses').keys.toSet(), {'from', 'to'}, reason: 'every store: no store named');
      expect(find.byKey(const ValueKey('finance-table-expense')), findsOneWidget);
      expect(_text(tester, 'finance-total'), r'2 of 2 · total $450.00');
      expect(find.text('Company-wide'), findsOneWidget);
      expect(find.text('paid early'), findsOneWidget);
      expect(find.text('Central'), findsWidgets);

      b = await _pump(tester, 'expenses', store: 2);
      expect(_q(b, '/api/expenses')['storeId'], 2);

      b = await _pump(tester, 'expenses', permissions: [...ownerPermissions], allStoresAccess: false, myStores: [{'id': 1, 'name': 'Central'}]);
      expect(_q(b, '/api/expenses').containsKey('storeId'), isFalse, reason: 'a branch manager: the server answers with their store');
      expect(find.byKey(const ValueKey('finance-add')), findsNothing, reason: 'viewing is not adding');
      expect(find.byKey(const ValueKey('finance-edit-11')), findsNothing);
      expect(find.byKey(const ValueKey('finance-delete-12')), findsNothing);
    });

    testWidgets('a new expense for the App Bar\'s store, from the two-pane form', (tester) async {
      final b = await _pump(tester, 'expenses', store: 2);
      await tester.tap(find.byKey(const ValueKey('finance-add')));
      await tester.pumpAndSettle();
      expect(_text(tester, 'form-title'), 'New expense');
      await pickOption(tester, find.byKey(const ValueKey('finance-form-category-2')), 'Rent');
      await tester.enterText(find.byKey(const ValueKey('finance-description')), 'Generator fuel');
      await tester.enterText(find.byKey(const ValueKey('finance-amount')), '35.5');
      await tester.enterText(find.byKey(const ValueKey('finance-date')), '2026-10-29');
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'POST', '/api/expenses'), {
        'expenseDate': '2026-10-29', 'categoryId': 3, 'description': 'Generator fuel', 'amount': 35.5, 'paymentMethod': 'CASH',
        'reference': null, 'note': null, 'storeId': 2,
      });
      expect(find.byKey(const ValueKey('finance-table-expense')), findsOneWidget, reason: 'back on the list');
    });

    testWidgets('on "All stores" the form asks for a store; Company-wide sends no store', (tester) async {
      final b = await _pump(tester, NavRegistry.expenseForm);
      await pickOption(tester, find.byKey(const ValueKey('finance-form-category-2')), 'Software');
      await tester.enterText(find.byKey(const ValueKey('finance-description')), 'Cloud backup');
      await tester.enterText(find.byKey(const ValueKey('finance-amount')), '12');
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('form-error')), findsOneWidget);
      expect(b.to('/api/expenses').where((r) => r.method == 'POST'), isEmpty, reason: 'never a guessed store');

      await pickOption(tester, find.byKey(const ValueKey('finance-store-2')), 'Company-wide (no single store)');
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      final body = lastBody(b, 'POST', '/api/expenses');
      expect(body['companyWide'], true);
      expect(body.containsKey('storeId'), isFalse);
    });

    testWidgets('a branch manager\'s row goes to their own store; editing income keeps its payer', (tester) async {
      var b = await _pump(tester, NavRegistry.expenseForm, allStoresAccess: false, myStores: [{'id': 1, 'name': 'Central'}]);
      expect(find.byKey(const ValueKey('finance-store-locked')), findsOneWidget);
      await pickOption(tester, find.byKey(const ValueKey('finance-form-category-2')), 'Rent');
      await tester.enterText(find.byKey(const ValueKey('finance-description')), 'Ice');
      await tester.enterText(find.byKey(const ValueKey('finance-amount')), '3');
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'POST', '/api/expenses')['storeId'], 1);

      b = await _pump(tester, 'other-income');
      expect(_q(b, '/api/other-incomes').keys.toSet(), {'from', 'to'});
      expect(find.text('ABC Co · Wedding buffet'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('finance-edit-21')));
      await tester.pumpAndSettle();
      expect(_text(tester, 'form-title'), 'Edit INC-21');
      expect(tester.widget<TextField>(find.byKey(const ValueKey('finance-payer'))).controller!.text, 'ABC Co');
      await tester.enterText(find.byKey(const ValueKey('finance-amount')), '320');
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      final body = lastBody(b, 'PUT', '/api/other-incomes/21');
      expect((body['incomeDate'], body['payerName'], body['amount'], body['storeId']), ('2026-10-28', 'ABC Co', 320.0, 2));
    });

    testWidgets('delete asks first', (tester) async {
      final b = await _pump(tester, 'expenses');
      await tester.tap(find.byKey(const ValueKey('finance-delete-12')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('finance-delete-confirm')));
      await tester.pumpAndSettle();
      expect(b.requests.where((r) => r.method == 'DELETE' && r.path == '/api/expenses/12'), hasLength(1));
    });

    test('each finance form opens with its own create or edit right and highlights its list', () {
      expect(NavRegistry.menuRouteOf(NavRegistry.expenseForm), 'expenses');
      expect(NavRegistry.menuRouteOf(NavRegistry.incomeForm), 'other-income');
      expect(FinanceKind.income.formRoute, NavRegistry.incomeForm);
      final clerk = AdminUser(id: 1, email: 'c@k', fullName: 'C', roles: const [], permissions: const ['FINANCE_INCOME_CREATE']);
      expect(NavRegistry.entryOf(NavRegistry.incomeForm)!.visibleTo(clerk), isTrue);
      expect(NavRegistry.entryOf(NavRegistry.expenseForm)!.visibleTo(clerk), isFalse);
    });
  });

  group('Sales reports', () {
    testWidgets('sales summary: the period and the store, figures over one row per day', (tester) async {
      var b = await _pump(tester, 'report-sales-summary', store: 2);
      final q = _q(b, '/api/reports/sales-summary');
      expect((q['storeId'], q.containsKey('from'), q.containsKey('to')), (2, true, true));
      expect(_text(tester, 'sales-net'), r'$1,234.50');
      expect(_text(tester, 'sales-orders'), '7');
      expect(_text(tester, 'sales-day-net-2026-10-28'), r'$765.00');
      expect(find.text('Riverside'), findsWidgets, reason: 'the scope chip names the store');

      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      final today = _q(b, '/api/reports/sales-summary');
      expect(today['from'], today['to']);

      b = await _pump(tester, 'report-sales-summary');
      expect(_q(b, '/api/reports/sales-summary').containsKey('storeId'), isFalse);
      expect(find.text('Every store'), findsOneWidget);
    });

    testWidgets('detailed sales: a server-side page of sales, the next page asked for', (tester) async {
      final b = await _pump(tester, 'report-receipts', store: 1);
      expect(_text(tester, 'page-title'), 'Detailed Sales');
      expect((_q(b, '/api/reports/sales')['page'], _q(b, '/api/reports/sales')['size'], _q(b, '/api/reports/sales')['storeId']), (0, 50, 1));
      expect(_text(tester, 'detail-count'), '120');
      expect(_text(tester, 'sale-net-501'), r'$20.00');
      expect(_text(tester, 'sales-pager'), '1–1 of 120');
      await tester.tap(find.byKey(const ValueKey('sales-next')));
      await tester.pumpAndSettle();
      expect(_q(b, '/api/reports/sales')['page'], 1);
    });

    testWidgets('profit & loss: the statement, the incomplete-cost warning, by store, and the day-to-day purchases switch', (tester) async {
      final b = await _pump(tester, 'report-profit-loss');
      final q = _q(b, '/api/reports/profit-loss');
      expect((q['includeDailyPurchases'], q.containsKey('storeId')), (true, false));
      expect(_text(tester, 'pl-netProfit'), r'$300.00');
      expect(_text(tester, 'pl-cogs'), r'− $400.00');
      expect(find.byKey(const ValueKey('pl-uncosted')), findsOneWidget);
      expect(find.byKey(const ValueKey('pl-by-store')), findsOneWidget);
      expect(find.text('Day-to-day purchases'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pl-daily-purchases')));
      await tester.pumpAndSettle();
      expect(_q(b, '/api/reports/profit-loss')['includeDailyPurchases'], false);
      await tester.tap(find.byKey(const ValueKey('pl-mode-purchases')));
      await tester.pumpAndSettle();
      expect(_q(b, '/api/reports/profit-loss')['profitMode'], 'PURCHASES');
    });
  });

  group('Shifts', () {
    testWidgets('shift history: the period\'s shifts, X on a running one and Z on a closed one', (tester) async {
      final b = await _pump(tester, 'shift-history', store: 1);
      expect(_q(b, '/api/shifts/history'), {'storeId': 1});
      expect(_text(tester, 'shifts-count'), '2 shifts', reason: 'the 40-day-old shift is outside the last 7 days');
      expect(find.byKey(const ValueKey('shift-x-7')), findsOneWidget);
      expect(find.byKey(const ValueKey('shift-z-8')), findsOneWidget);
      expect(find.byKey(const ValueKey('shift-z-7')), findsNothing);
      expect(find.byKey(const ValueKey('shift-force-close-7')), findsNothing,
          reason: 'force close requires SHIFTS_CURRENT_FORCE_CLOSE');
      await tester.tap(find.byKey(const ValueKey('shift-x-7')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shift-report-dialog')), findsOneWidget);
      expect(b.to('/api/shifts/7/x-report'), hasLength(1));
      expect(find.text('  ABA (1)'), findsOneWidget, reason: 'payment methods as their own lines');
    });

    testWidgets('shift history: Force close appears on OPEN shifts with SHIFTS_CURRENT_FORCE_CLOSE and posts /close', (tester) async {
      final b = await _pump(
        tester,
        'shift-history',
        store: 1,
        permissions: [..._all, 'SHIFTS_CURRENT_FORCE_CLOSE'],
        extra: {
          'POST /api/shifts/7/close': {
            'id': 7,
            'status': 'CLOSED',
            'openedAt': _ago(2),
            'closedAt': _ago(0),
            'storeName': 'Central',
            'registerName': 'Till 1',
            'openedByName': 'Dara',
          },
        },
      );
      expect(find.byKey(const ValueKey('shift-force-close-7')), findsOneWidget);
      expect(find.byKey(const ValueKey('shift-force-close-8')), findsNothing, reason: 'closed shifts cannot be force-closed');

      await tester.tap(find.byKey(const ValueKey('shift-force-close-7')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shift-force-close-dialog')), findsOneWidget);

      // Validation guard: missing counted cash does not hit the server
      await tester.tap(find.byKey(const ValueKey('force-close-submit')));
      await tester.pump();
      expect(find.byKey(const ValueKey('force-close-error')), findsOneWidget);
      expect(b.to('/api/shifts/7/close'), isEmpty);

      await tester.enterText(find.byKey(const ValueKey('force-close-cash')), '150');
      await tester.enterText(find.byKey(const ValueKey('force-close-reason')), 'Abandoned till');
      await tester.enterText(find.byKey(const ValueKey('force-close-password')), 'secret');
      await tester.tap(find.byKey(const ValueKey('force-close-submit')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('shift-force-close-dialog')), findsNothing);
      expect(b.to('/api/shifts/7/close'), hasLength(1));
      expect(lastBody(b, 'POST', '/api/shifts/7/close'), {
        'closingCash': 150.0,
        'forceClose': true,
        'managerEmail': 'owner@k',
        'managerPassword': 'secret',
        'overrideReason': 'Abandoned till',
      });
      expect(find.text('Shift #7 force-closed'), findsOneWidget);
      expect(b.to('/api/shifts/history').length, greaterThanOrEqualTo(2));
    });

    testWidgets('X report: a running shift is chosen from the list (the web has no register of its own)', (tester) async {
      var b = await _pump(tester, 'report-x');
      expect(_text(tester, 'x-list-title'), '1 running shifts · Every store');
      await tester.tap(find.byKey(const ValueKey('x-item-7')));
      await tester.pumpAndSettle();
      expect(_text(tester, 'x-sales-netSales'), r'$120.00');
      expect(b.to('/api/shifts/x-report/current'), isEmpty);

      b = await _pump(tester, 'report-x', permissions: [...ownerPermissions.where((p) => p != 'SHIFTS_HISTORY_VIEW'), 'SHIFTS_XREPORT_VIEW']);
      expect(find.byKey(const ValueKey('x-needs-history')), findsOneWidget);
    });

    testWidgets('Z report: the finalized shifts of the store, the stored snapshot on the right', (tester) async {
      final b = await _pump(tester, 'report-z', store: 2);
      expect(_q(b, '/api/shifts/z-report/history')['storeId'], 2);
      await tester.tap(find.byKey(const ValueKey('z-item-8')));
      await tester.pumpAndSettle();
      expect(b.to('/api/shifts/8/z-report'), hasLength(1));
      expect(_text(tester, 'z-cashDrawer-variance'), r'-$5.00');
      expect(_text(tester, 'z-sales-salesCount'), '9');
    });
  });
}
