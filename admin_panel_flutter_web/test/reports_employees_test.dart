// The Tier 1 desktop screens: the Reports Hub (card grid, permission-gated) and the Employee List (a sortable data table whose store filter
// is the panel's own store selection).
import 'package:admin_panel_flutter_web/core/auth/auth_service.dart';
import 'package:admin_panel_flutter_web/core/auth/session_provider.dart';
import 'package:admin_panel_flutter_web/core/auth/session_store.dart';
import 'package:admin_panel_flutter_web/features/reports/reports_hub_screen.dart';
import 'package:admin_panel_flutter_web/features/shell/nav_registry.dart';
import 'package:admin_panel_flutter_web/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';

const List<String> _hrAndReports = [
  ...ownerPermissions,
  'HR_EMPLOYEES_VIEW', 'HR_EMPLOYEES_SALARY_VIEW', 'HR_EMPLOYEES_DELETE', //
  'REPORTS_STAFF_VIEW', 'REPORTS_DAILY_VIEW', 'REPORTS_PROFIT_VIEW', 'SHIFTS_ZREPORT_VIEW',
];

const List<Map<String, Object>> _employees = [
  {'id': 1, 'fullName': 'Alice', 'employeeCode': 'E-001', 'position': 'Cashier', 'storeId': 1, 'storeName': 'Central', 'status': 'ACTIVE', 'baseSalary': 500},
  {'id': 2, 'fullName': 'Bob', 'storeId': 2, 'storeName': 'Riverside', 'status': 'ACTIVE', 'baseSalary': 700},
  {'id': 3, 'fullName': 'Chan', 'storeId': 2, 'storeName': 'Riverside', 'status': 'INACTIVE', 'baseSalary': 300},
  {'id': 4, 'fullName': 'Dara', 'status': 'ACTIVE', 'baseSalary': 400},
];

AdminUser _user(List<String> permissions) => AdminUser(id: 1, email: 'u@k', fullName: 'U', roles: const [], permissions: permissions);

Future<FakeBackend> _pump(WidgetTester tester, {List<String> permissions = _hrAndReports, bool allStoresAccess = true}) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final backend = FakeBackend({
    ...backendRoutes(permissions: permissions, allStoresAccess: allStoresAccess),
    '/api/employees': _employees,
    '/api/employees/3': <String, Object>{},
  });
  final store = MemorySessionStore(SavedSession(validToken, userJson(permissions: permissions, allStoresAccess: allStoresAccess)));
  await tester.pumpWidget(ProviderScope(
    overrides: [authServiceProvider.overrideWithValue(authWith(backend, store))],
    child: const AdminPanelApp(),
  ));
  await tester.pumpAndSettle();
  return backend;
}

Future<void> _open(WidgetTester tester, String group, String route) async {
  if (find.byKey(ValueKey('nav-$route')).evaluate().isEmpty) {
    await tester.tap(find.byKey(ValueKey('nav-group-$group')));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.byKey(ValueKey('nav-$route')));
  await tester.pumpAndSettle();
}

Future<void> _pickInDropdown(WidgetTester tester, String key, String option) async {
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

String _appBarStore(WidgetTester tester) {
  final dropdown = tester.widget<DropdownButton<String>>(find.byKey(const ValueKey('store-switcher')));
  return dropdown.value!;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Reports Hub', () {
    test('every card opens a page the shell knows, with the same permission rule', () {
      for (final HubSection s in ReportsHubScreen.sections) {
        for (final HubReport r in s.reports) {
          final NavEntry? entry = NavRegistry.entryOf(r.route);
          expect(entry, isNotNull, reason: r.route);
          expect(entry!.permissions.toSet(), r.permissions.toSet(), reason: r.route);
        }
      }
    });

    test('a card shows only with its category view; an empty section is not drawn', () {
      final salesOnly = ReportsHubScreen.visibleFor(_user(['REPORTS_SALES_VIEW']));
      expect(salesOnly.map((s) => s.id), ['sales', 'other', 'performance']);
      expect(salesOnly.first.reports.map((r) => r.route), isNot(contains('report-sales-by-employee')));

      final staffOnly = ReportsHubScreen.visibleFor(_user(['REPORTS_STAFF_VIEW']));
      expect(staffOnly.single.reports.map((r) => r.route), ['report-sales-by-employee', 'report-discounts']);
      expect(ReportsHubScreen.visibleFor(_user(const [])), isEmpty);
    });

    testWidgets('a card grid across the desktop; a hub-only report opens with the hub highlighted in the menu', (tester) async {
      await _pump(tester);
      await _open(tester, 'reports', 'reports');
      expect(tester.widget<Text>(find.byKey(const ValueKey('page-title'))).data, 'Reports Hub');
      expect(find.byKey(const ValueKey('reports-section-sales')), findsOneWidget);
      expect(find.byKey(const ValueKey('reports-section-profit')), findsOneWidget);

      // four across: the first four sales cards share one row
      final tops = ['report-sales-summary', 'report-sales-by-item', 'report-sales-by-category', 'report-sales-by-employee']
          .map((r) => tester.getTopLeft(find.byKey(ValueKey('report-card-$r'))).dy)
          .toSet();
      expect(tops.length, 1);
      expect(tester.getTopLeft(find.byKey(const ValueKey('report-card-report-sales-by-payment-type'))).dy, greaterThan(tops.single));

      await tester.tap(find.byKey(const ValueKey('report-card-report-top-products')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const ValueKey('page-title'))).data, 'Top Products');
      expect(find.byKey(const ValueKey('not-ported-page')), findsNothing);
      expect(tester.widget<ListTile>(find.byKey(const ValueKey('nav-reports'))).selected, isTrue);
    });
  });

  group('Employee List', () {
    testWidgets('a desktop table with the Store and salary columns, sorted by name, every store at first', (tester) async {
      await _pump(tester);
      await _open(tester, 'employees', 'employeelist');
      expect(find.byKey(const ValueKey('employees-table')), findsOneWidget);
      for (final label in ['Name', 'Position', 'Department', 'Store', 'Phone', 'Email', 'Hire date', 'Base salary', 'Status']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('4 of 4 employees'), findsOneWidget);
      expect(find.text(r'$700.00'), findsOneWidget);
      expect(find.text('No store'), findsWidgets, reason: "Dara's store cell");
      final ys = ['Alice', 'Bob', 'Chan', 'Dara'].map((n) => tester.getTopLeft(find.text(n)).dy).toList();
      expect(ys, orderedEquals([...ys]..sort()));

      await tester.tap(find.text('Base salary'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Chan')).dy, lessThan(tester.getTopLeft(find.text('Bob')).dy), reason: '300 before 700');
    });

    testWidgets('the store filter follows the App Bar, moves it, and keeps "No store" to itself', (tester) async {
      await _pump(tester);
      await _open(tester, 'employees', 'employeelist');

      await _pickInDropdown(tester, 'store-switcher', 'Riverside');
      expect(find.text('2 of 4 employees'), findsOneWidget, reason: 'the App Bar store filters the list');
      expect(find.text('Alice'), findsNothing);
      expect(tester.widget<DropdownButton<int>>(find.byKey(const ValueKey('store-filter'))).value, 2);

      await _pickInDropdown(tester, 'store-filter', 'Central');
      expect(_appBarStore(tester), '1', reason: 'picking a store in the list moves the App Bar');
      expect(find.text('1 of 4 employees'), findsOneWidget);
      expect(find.text('Alice'), findsOneWidget);

      await _pickInDropdown(tester, 'store-filter', 'No store');
      expect(find.text('1 of 4 employees'), findsOneWidget);
      expect(find.text('Dara'), findsOneWidget);
      expect(_appBarStore(tester), '1', reason: '"No store" is the list\'s own choice');

      await _pickInDropdown(tester, 'store-switcher', 'All stores');
      expect(find.text('4 of 4 employees'), findsOneWidget, reason: 'an App Bar change leaves "No store"');
      expect(tester.widget<DropdownButton<int>>(find.byKey(const ValueKey('store-filter'))).value, isNot(-1));
    });

    testWidgets('a branch manager: no Store column, no store filter, no salary without its right', (tester) async {
      await _pump(tester, allStoresAccess: false, permissions: const ['HR_EMPLOYEES_VIEW']);
      await tester.tap(find.byKey(const ValueKey('nav-employeelist')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('store-filter')), findsNothing);
      expect(find.text('Store'), findsNothing);
      expect(find.text('Base salary'), findsNothing);
      expect(find.byType(Checkbox), findsNothing, reason: 'no delete right, no selection');
      expect(find.text('4 of 4 employees'), findsOneWidget);
    });

    testWidgets('search and status are asked of the server', (tester) async {
      final backend = await _pump(tester);
      await _open(tester, 'employees', 'employeelist');
      await tester.enterText(find.byKey(const ValueKey('employees-search')), 'ali');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(backend.to('/api/employees').last.queryParameters['q'], 'ali');

      await _pickInDropdown(tester, 'employees-status-filter', 'Inactive');
      expect(backend.to('/api/employees').last.queryParameters, {'q': 'ali', 'status': 'INACTIVE'});
    });

    testWidgets('selected rows are deleted after a confirmation, then the list reloads', (tester) async {
      final backend = await _pump(tester);
      await _open(tester, 'employees', 'employeelist');
      final before = backend.to('/api/employees').length;

      // the header's select-all is the first checkbox; the rows follow in name order (Alice, Bob, Chan, Dara)
      await tester.tap(find.byType(Checkbox).at(3));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('employees-delete-selected')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('employees-delete-confirm')));
      await tester.pumpAndSettle();

      final deletes = backend.requests.where((r) => r.method == 'DELETE').toList();
      expect(deletes.single.path, '/api/employees/3');
      expect(find.text('Deleted 1 employee'), findsOneWidget);
      expect(backend.to('/api/employees').length, greaterThan(before));
    });
  });
}
