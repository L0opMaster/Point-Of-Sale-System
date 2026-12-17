// The web shell (permanent side menu from the Phase H registry, store switcher in the App Bar) and the Global / Store Dashboard.
import 'package:admin_panel_flutter_web/core/auth/auth_service.dart';
import 'package:admin_panel_flutter_web/core/auth/session_provider.dart';
import 'package:admin_panel_flutter_web/core/auth/session_store.dart';
import 'package:admin_panel_flutter_web/core/stores/store_scope.dart';
import 'package:admin_panel_flutter_web/features/dashboard/dashboard_screen.dart';
import 'package:admin_panel_flutter_web/features/shell/nav_registry.dart';
import 'package:admin_panel_flutter_web/features/shell/nav_state.dart';
import 'package:admin_panel_flutter_web/features/shell/web_shell.dart';
import 'package:admin_panel_flutter_web/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';

AdminUser _user(List<String> permissions) => AdminUser(id: 1, email: 'u@k', fullName: 'U', roles: const [], permissions: permissions);

Future<FakeBackend> _pumpShell(
  WidgetTester tester, {
  List<String> permissions = ownerPermissions,
  bool allStoresAccess = true,
  Size size = const Size(1920, 1080),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final backend = FakeBackend(backendRoutes(permissions: permissions, allStoresAccess: allStoresAccess));
  final store = MemorySessionStore(SavedSession(validToken, userJson(permissions: permissions, allStoresAccess: allStoresAccess)));
  await tester.pumpWidget(ProviderScope(
    overrides: [authServiceProvider.overrideWithValue(authWith(backend, store))],
    child: const AdminPanelApp(),
  ));
  await tester.pumpAndSettle();
  return backend;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('NavRegistry (the Phase H format)', () {
    test('the same four sections as the POS', () {
      expect(NavRegistry.sections.map((s) => s.label), ['Operations', 'Inventory & Catalog', 'Reports & Finance', 'Administration']);
      expect(NavRegistry.routes.toSet().length, NavRegistry.routes.length, reason: 'every destination is listed once');
    });

    test('progressive disclosure: hidden entries drop out, a group of one becomes that entry, empty sections disappear', () {
      final visible = NavRegistry.visibleFor(_user(['REPORTS_SALES_VIEW', 'FINANCE_EXPENSES_VIEW']));
      expect(visible.map((s) => s.id), ['operations', 'reports-finance']);
      final finance = visible.last.items.whereType<NavEntry>().map((e) => e.route);
      expect(finance, contains('expenses'), reason: 'Finance with one visible entry shows as that entry');
      expect(visible.last.items.whereType<NavGroup>().single.id, 'reports');
      expect(NavRegistry.visibleFor(_user(const [])), isEmpty);
    });

    test('the landing page: the Dashboard when allowed, else the first page the user may open, else none', () {
      expect(NavRegistry.landingFor(_user(['REPORTS_SALES_VIEW'])), NavRegistry.home);
      expect(NavRegistry.landingFor(_user(['USERS_VIEW'])), 'useraccount');
      expect(NavRegistry.landingFor(_user(const [])), isNull);
    });
  });

  test('the store query: one store for top management, nothing for "All stores" or for a locked user', () {
    expect(const StoreSelection.store(2).query(canSwitch: true), {'storeId': 2});
    expect(const StoreSelection.allStores().query(canSwitch: true), isEmpty);
    expect(const StoreSelection.store(2).query(canSwitch: false), isEmpty);
  });

  test('four tile columns on a 1080p monitor, fewer in a narrower window', () {
    expect(DashboardGrid.columnsFor(1920 - 272 - 40), 4);
    expect(DashboardGrid.columnsFor(1366 - 272 - 40), 3);
    expect(DashboardGrid.columnsFor(900 - 76 - 40), 2);
    expect(DashboardGrid.columnsFor(400), 1);
  });

  testWidgets('the owner lands on the Global Dashboard: every store added up, no store-only tiles, no storeId sent', (tester) async {
    final backend = await _pumpShell(tester);

    expect(find.text('Global Dashboard'), findsOneWidget);
    expect(find.byKey(const ValueKey('dashboard-tile-sales')), findsOneWidget);
    expect(find.text(r'$1,234.50'), findsOneWidget);
    expect(find.text('7 orders'), findsOneWidget);
    expect(find.byKey(const ValueKey('dashboard-tile-purchases')), findsOneWidget);
    expect(find.text(r'$500.00'), findsOneWidget);
    expect(find.text(r'Expenses $100.00'), findsOneWidget, reason: 'drafts do not count');
    expect(find.text(r'Other income $20.00'), findsOneWidget);
    expect(find.byKey(const ValueKey('dashboard-tile-shifts')), findsNothing);
    expect(find.byKey(const ValueKey('dashboard-tile-held')), findsNothing);
    expect(find.byKey(const ValueKey('dashboard-pick-store-hint')), findsOneWidget);

    expect(backend.to('/api/reports/sales-summary').single.queryParameters.containsKey('storeId'), isFalse);
    expect(backend.to('/api/reports/purchase-summary').single.queryParameters['allStores'], true);
    expect(backend.to('/api/expenses').single.queryParameters.containsKey('storeId'), isFalse);
  });

  testWidgets('picking a store in the App Bar reloads the dashboard for that store, with its shifts and held tickets', (tester) async {
    final backend = await _pumpShell(tester);
    backend.requests.clear();

    await tester.tap(find.byKey(const ValueKey('store-switcher')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Riverside').last);
    await tester.pumpAndSettle();

    expect(find.text('Store Dashboard'), findsOneWidget);
    expect(backend.to('/api/reports/sales-summary').single.queryParameters['storeId'], 2);
    expect(backend.to('/api/reports/purchase-summary').single.queryParameters['storeId'], 2);
    expect(backend.to('/api/reports/purchase-summary').single.queryParameters.containsKey('allStores'), isFalse);
    expect(backend.to('/api/shifts').single.queryParameters['storeId'], 2);
    expect(find.byKey(const ValueKey('dashboard-tile-shifts')), findsOneWidget);
    expect(find.text('2'), findsOneWidget, reason: 'two open shifts');
    expect(find.text('1 awaiting approval'), findsOneWidget);
    expect(find.byKey(const ValueKey('dashboard-tile-held')), findsOneWidget);
    expect(find.byKey(const ValueKey('dashboard-pick-store-hint')), findsNothing);
    expect((await SharedPreferences.getInstance()).getString('admin_active_store_1'), '2', reason: 'remembered for the next visit');
  });

  testWidgets('a branch manager gets no switcher, sends no store, and sees their store dashboard', (tester) async {
    final backend = await _pumpShell(tester, allStoresAccess: false);
    expect(find.byKey(const ValueKey('store-switcher')), findsNothing);
    expect(find.text('Store Dashboard'), findsOneWidget);
    expect(find.byKey(const ValueKey('dashboard-tile-shifts')), findsOneWidget);
    for (final r in backend.requests) {
      expect(r.queryParameters.containsKey('storeId'), isFalse, reason: '${r.path}: the server picks their own store');
      expect(r.queryParameters.containsKey('allStores'), isFalse, reason: r.path);
    }
  });

  testWidgets('on a desktop the side menu is a permanent full menu with the section headers', (tester) async {
    await _pumpShell(tester);
    expect(find.byType(Drawer), findsNothing);
    expect(find.byKey(const ValueKey('side-menu-section-operations')), findsOneWidget);
    expect(find.byKey(const ValueKey('side-menu-section-administration')), findsOneWidget);
    expect(find.byKey(const ValueKey('side-menu-section-inventory-catalog')), findsOneWidget, reason: 'INV_SUMMARY_VIEW');
    expect(tester.getSize(find.byKey(const ValueKey('side-menu'))).width, 272);
  });

  testWidgets('in a narrow window the menu stays on screen as an icon rail', (tester) async {
    await _pumpShell(tester, size: const Size(900, 900));
    expect(find.byType(Drawer), findsNothing);
    expect(tester.getSize(find.byKey(const ValueKey('side-menu'))).width, 76);
    expect(find.byKey(const ValueKey('side-menu-section-operations')), findsNothing);
    expect(find.byKey(const ValueKey('nav-home')), findsOneWidget);
  });

  testWidgets('a tile opens its page from the menu; a page not ported yet says so', (tester) async {
    await _pumpShell(tester);
    await tester.tap(find.byKey(const ValueKey('dashboard-tile-sales')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const ValueKey('page-title'))).data, 'Sales Summary');
    expect(find.byKey(const ValueKey('sales-net')), findsOneWidget, reason: 'the Sales Summary is on the web panel now');

    ProviderScope.containerOf(tester.element(find.byType(WebShell))).read(currentRouteProvider.notifier).state = 'report-top-products';
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('not-ported-page')), findsNothing);
    expect(tester.widget<Text>(find.byKey(const ValueKey('page-title'))).data, 'Top Products');

    await tester.tap(find.byKey(const ValueKey('nav-home')));
    await tester.pumpAndSettle();
    expect(find.text('Global Dashboard'), findsOneWidget);
  });

  testWidgets('a tile that fails offers a retry and the others still show', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = FakeBackend({...backendRoutes(), '/api/reports/sales-summary': const FakeReply(500, {'message': 'boom'})});
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authServiceProvider.overrideWithValue(authWith(backend, MemorySessionStore(SavedSession(validToken, userJson())))),
      ],
      child: const AdminPanelApp(),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Could not load'), findsOneWidget);
    expect(find.text(r'$500.00'), findsOneWidget);
  });
}
