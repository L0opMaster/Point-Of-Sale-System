// The store bar at the top of the store-dependent pages (drawer shell): top management only, with "All stores" only where the page can
// show every store together. The register and the end of day work in one store, so "All stores" is never offered - and is dropped if it
// was left on.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/permitted_store.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/company_provider.dart';
import 'package:frontend_flutter_pos/core/providers/my_stores_provider.dart';
import 'package:frontend_flutter_pos/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/core/widgets/store_dropdown_bar.dart';
import 'package:frontend_flutter_pos/features/pos/screens/drawer_shell.dart';
import 'package:frontend_flutter_pos/features/reports/screens/reports_hub_screen.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/idle_device_register.dart';
import 'fixtures/role_permissions.dart';

const _stores = [PermittedStore(id: 1, name: 'Store 1'), PermittedStore(id: 2, name: 'Store 2')];

ProviderContainer _container(List<String> roles) {
  final c = ProviderContainer(overrides: [
    companyProfileProvider.overrideWith((ref) async => {}),
    myStoresProvider.overrideWith((ref) async => _stores),
    if (roles.contains('OWNER')) storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
    currentUserProvider.overrideWithValue(User(id: 1, email: 'u@k', fullName: 'U', roles: roles, permissions: kManagerPermissions)),
  ]);
  addTearDown(c.dispose);
  addTearDown(StoreScopedReads.reset);
  return c;
}

Future<void> _pump(WidgetTester tester, ProviderContainer container, String route) async {
  tester.view.physicalSize = const Size(1600, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate],
      supportedLocales: const [Locale('en')],
      home: DrawerShell(initialRoute: route, routes: {route: (c) => const Scaffold(body: Center(child: Text('PAGE')))}),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _openSwitcher(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('store-switcher')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StoreScopedReads.reset();
  });

  group('which pages get which bar', () {
    test('the register, end of day and the other one-store pages: a store only', () {
      for (final r in ['/pos', '/owner-eod', '/report-x', '/open-tickets', '/tables', '/reservations', '/shifts', '/shift-history', '/receipts', '/stock-adjustments', '/inventory-counts']) {
        expect(DrawerShell.storeBarMode(r), StoreBarMode.store, reason: r);
        expect(DrawerShell.allowsAllStores(r), isFalse, reason: r);
      }
    });

    test('the combinable reports, expenses and other income: a store or all stores', () {
      for (final r in ['/report-sales-summary', '/report-sales-by-item', '/report-cogs', '/report-receipts', '/report-taxes', '/report-daily', '/report-top-products', '/report-monthly', '/report-stock-movements', '/report-z', '/report-profit-loss', '/report-income', '/report-purchase-cost', '/expenses', '/other-income']) {
        expect(DrawerShell.storeBarMode(r), StoreBarMode.storeOrAll, reason: r);
        expect(DrawerShell.allowsAllStores(r), isTrue, reason: r);
      }
    });

    test('the Reports hub, the pages with their own bar and the global pages: no shell bar', () {
      for (final r in ['/reports', '/inventory', '/inventory-valuation', '/inventory-history',
        '/purchase-orders', '/transfer-orders', '/productions', '/daily-purchases', '/inventory-summary', '/items', '/useraccount', '/settings']) {
        expect(DrawerShell.storeBarMode(r), StoreBarMode.none, reason: r);
      }
    });
  });

  group('top management', () {
    testWidgets('the register: a store switcher with NO "All stores"', (tester) async {
      await _pump(tester, _container(['OWNER']), '/pos');
      expect(find.byKey(const ValueKey('shell-store-bar')), findsOneWidget);
      await _openSwitcher(tester);
      expect(find.text('Store 1'), findsWidgets);
      expect(find.text('Store 2'), findsWidgets);
      expect(find.byKey(const ValueKey('store-switcher-all')), findsNothing);
    });

    testWidgets('end of day: a store switcher with NO "All stores"', (tester) async {
      await _pump(tester, _container(['OWNER']), '/owner-eod');
      await _openSwitcher(tester);
      expect(find.byKey(const ValueKey('store-switcher-all')), findsNothing);
    });

    testWidgets('a report: "All stores" is offered and switches the combined view on', (tester) async {
      final c = _container(['OWNER']);
      await _pump(tester, c, '/report-sales-summary');
      await _openSwitcher(tester);
      expect(find.byKey(const ValueKey('store-switcher-all')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('store-switcher-all')));
      await tester.pumpAndSettle();
      expect(c.read(storeContextProvider).allStores, isTrue);
      expect(StoreScopedReads.allStoresView, isTrue);
      // ... and the bar says so (it used to keep showing the store)
      expect(find.descendant(of: find.byKey(const ValueKey('shell-store-bar')), matching: find.text('All stores')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('shell-store-bar')), matching: find.text('Store 1')), findsNothing);
    });

    testWidgets('picking a store shows that store in the bar', (tester) async {
      final c = _container(['OWNER']);
      await _pump(tester, c, '/report-sales-summary');
      await _openSwitcher(tester);
      await tester.tap(find.text('Store 2').last);
      await tester.pumpAndSettle();
      expect(c.read(storeContextProvider).selectedId, 2);
      expect(find.descendant(of: find.byKey(const ValueKey('shell-store-bar')), matching: find.text('Store 2')), findsOneWidget);
    });

    testWidgets('the bar looks like the inventory store filter (the same strip with the store icon)', (tester) async {
      await _pump(tester, _container(['OWNER']), '/report-sales-summary');
      expect(find.descendant(of: find.byKey(const ValueKey('shell-store-bar')), matching: find.byType(StoreDropdownBar)), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('shell-store-bar')), matching: find.byIcon(Icons.store_outlined)), findsOneWidget);
    });

    testWidgets('the daily report: the bar offers a store or "All stores"', (tester) async {
      await _pump(tester, _container(['OWNER']), '/report-daily');
      expect(find.byKey(const ValueKey('shell-store-bar')), findsOneWidget);
      await _openSwitcher(tester);
      expect(find.byKey(const ValueKey('store-switcher-all')), findsOneWidget);
    });

    testWidgets('expenses: "All stores" is offered', (tester) async {
      await _pump(tester, _container(['OWNER']), '/expenses');
      await _openSwitcher(tester);
      expect(find.byKey(const ValueKey('store-switcher-all')), findsOneWidget);
    });

    testWidgets('a finance report (profit and loss): a store or "All stores"', (tester) async {
      await _pump(tester, _container(['OWNER']), '/report-profit-loss');
      expect(find.byKey(const ValueKey('shell-store-bar')), findsOneWidget);
      await _openSwitcher(tester);
      expect(find.byKey(const ValueKey('store-switcher-all')), findsOneWidget);
    });

    testWidgets('the X report works in one store: a store switcher with NO "All stores"', (tester) async {
      await _pump(tester, _container(['OWNER']), '/report-x');
      expect(find.byKey(const ValueKey('shell-store-bar')), findsOneWidget);
      await _openSwitcher(tester);
      expect(find.byKey(const ValueKey('store-switcher-all')), findsNothing);
    });

    testWidgets('the Reports hub itself: no shell bar', (tester) async {
      await _pump(tester, _container(['OWNER']), '/reports');
      expect(find.byKey(const ValueKey('shell-store-bar')), findsNothing);
    });

    testWidgets('an inventory page (it has its own filter bar): no shell bar', (tester) async {
      await _pump(tester, _container(['OWNER']), '/inventory-valuation');
      expect(find.byKey(const ValueKey('shell-store-bar')), findsNothing);
    });

    testWidgets('"All stores" left on from a report is dropped on the register', (tester) async {
      final c = _container(['OWNER']);
      c.read(storeContextProvider.notifier)
        ..select(1)
        ..selectAllStores();
      expect(c.read(storeContextProvider).allStores, isTrue);
      await _pump(tester, c, '/pos');
      expect(c.read(storeContextProvider).allStores, isFalse, reason: 'selling is bound to one store');
      expect(StoreScopedReads.allStoresView, isFalse);
    });
  });

  testWidgets('the Reports hub opens the daily report inside the shell, so the store bar is on it', (tester) async {
    tester.view.physicalSize = const Size(1600, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(overrides: [
      companyProfileProvider.overrideWith((ref) async => {}),
      myStoresProvider.overrideWith((ref) async => _stores),
      storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
      currentUserProvider.overrideWithValue(User(id: 1, email: 'u@k', fullName: 'U', roles: const ['OWNER'], permissions: kOwnerPermissions)),
    ]);
    addTearDown(c.dispose);
    addTearDown(StoreScopedReads.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate],
        supportedLocales: const [Locale('en')],
        home: DrawerShell(initialRoute: '/reports', routes: {
          '/reports': (c) => const ReportsHubScreen(),
          '/report-daily': (c) => const Scaffold(body: Center(child: Text('DAILY-PAGE'))),
        }),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shell-store-bar')), findsNothing, reason: 'the hub itself depends on no store');
    final l10n = AppLocalizations.of(tester.element(find.byType(ReportsHubScreen)));
    await tester.tap(find.text(l10n.reportsHubDailyReportTitle));
    await tester.pumpAndSettle();
    expect(find.text('DAILY-PAGE'), findsOneWidget);
    expect(find.byKey(const ValueKey('shell-store-bar')), findsOneWidget);
  });

  group('the remembered choice', () {
    testWidgets('a remembered store is restored, not overwritten by the first-store default', (tester) async {
      SharedPreferences.setMockInitialValues({'owner_active_store_1': '2'});
      final c = _container(['OWNER']);
      await _pump(tester, c, '/report-sales-summary');
      expect(c.read(storeContextProvider).selectedId, 2);
      expect(StoreScopedReads.switcherStoreId, 2);
    });

    testWidgets('a remembered "All stores" is restored on a page that allows it', (tester) async {
      SharedPreferences.setMockInitialValues({'owner_active_store_1': 'all'});
      final c = _container(['OWNER']);
      await _pump(tester, c, '/report-sales-summary');
      expect(c.read(storeContextProvider).allStores, isTrue);
    });

    testWidgets('nothing remembered: the first store is the default', (tester) async {
      final c = _container(['OWNER']);
      await _pump(tester, c, '/report-sales-summary');
      expect(c.read(storeContextProvider).selectedId, 1);
    });
  });

  group('a branch manager', () {
    for (final route in ['/pos', '/owner-eod', '/report-x', '/report-sales-summary', '/report-daily', '/report-profit-loss', '/report-purchase-cost', '/expenses', '/other-income', '/items']) {
      testWidgets('sees no switcher on $route, but a read-only strip naming the store they are locked to', (tester) async {
        StoreScopedReads.deviceStoreId = 2;
        await _pump(tester, _container(['MANAGER']), route);
        expect(find.byKey(const ValueKey('shell-store-bar')), findsNothing, reason: 'that is the switcher bar');
        expect(find.byKey(const ValueKey('store-switcher')), findsNothing);
        expect(find.byKey(const ValueKey('shell-locked-store-bar')), findsOneWidget);
        expect(find.descendant(of: find.byKey(const ValueKey('store-badge-fixed')), matching: find.text('Store 2')), findsOneWidget);
        expect(find.text('PAGE'), findsOneWidget);
      });
    }

    testWidgets('hides the locked-store strip when the user only has 1 store while resolving activeStoreId', (tester) async {
      final c = ProviderContainer(overrides: [
        idleDeviceRegister,
        companyProfileProvider.overrideWith((ref) async => {}),
        myStoresProvider.overrideWith((ref) async => const [PermittedStore(id: 3, name: 'Solo')]),
        currentUserProvider.overrideWithValue(User(id: 1, email: 'u@k', fullName: 'U', roles: const ['MANAGER'], permissions: kManagerPermissions)),
      ]);
      addTearDown(c.dispose);
      addTearDown(StoreScopedReads.reset);
      await _pump(tester, c, '/pos');
      expect(find.byKey(const ValueKey('shell-locked-store-bar')), findsNothing);
      expect(find.byKey(const ValueKey('store-badge-fixed')), findsNothing);
      expect(c.read(activeStoreIdProvider), 3);
    });

    testWidgets('single-store non-OWNER ignores stale last_used_store_id in prefs', (tester) async {
      SharedPreferences.setMockInitialValues({'last_used_store_id_1': 999});
      final c = ProviderContainer(overrides: [
        idleDeviceRegister,
        companyProfileProvider.overrideWith((ref) async => {}),
        myStoresProvider.overrideWith((ref) async => const [PermittedStore(id: 3, name: 'Solo')]),
        currentUserProvider.overrideWithValue(User(id: 1, email: 'u@k', fullName: 'U', roles: const ['MANAGER'], permissions: kManagerPermissions)),
      ]);
      addTearDown(c.dispose);
      addTearDown(StoreScopedReads.reset);
      await _pump(tester, c, '/pos');
      expect(c.read(activeStoreIdProvider), 3);
      expect(StoreScopedReads.chosenStoreId, isNull);
    });

    testWidgets('hides the store-switcher bar for a single-store OWNER while still defaulting to their store', (tester) async {
      final c = ProviderContainer(overrides: [
        companyProfileProvider.overrideWith((ref) async => {}),
        myStoresProvider.overrideWith((ref) async => const [PermittedStore(id: 3, name: 'Solo')]),
        storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
        currentUserProvider.overrideWithValue(User(id: 1, email: 'u@k', fullName: 'U', roles: const ['OWNER'], permissions: kOwnerPermissions)),
      ]);
      addTearDown(c.dispose);
      addTearDown(StoreScopedReads.reset);
      await _pump(tester, c, '/pos');
      expect(find.byKey(const ValueKey('shell-store-bar')), findsNothing);
      expect(find.byKey(const ValueKey('store-switcher')), findsNothing);
      expect(StoreScopedReads.switcherStoreId, 3);
    });

    testWidgets('single-store OWNER recovers from stale deleted storeId or allStores in prefs', (tester) async {
      SharedPreferences.setMockInitialValues({'owner_active_store_1': '999'});
      final c = ProviderContainer(overrides: [
        idleDeviceRegister,
        companyProfileProvider.overrideWith((ref) async => {}),
        myStoresProvider.overrideWith((ref) async => const [PermittedStore(id: 3, name: 'Solo')]),
        storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
        currentUserProvider.overrideWithValue(User(id: 1, email: 'u@k', fullName: 'U', roles: const ['OWNER'], permissions: kOwnerPermissions)),
      ]);
      addTearDown(c.dispose);
      addTearDown(StoreScopedReads.reset);
      await _pump(tester, c, '/pos');
      expect(c.read(storeContextProvider).selectedId, 3);
      expect(c.read(activeStoreIdProvider), 3);
      expect(StoreScopedReads.switcherStoreId, 3);
    });

    testWidgets('no strip while the store is unknown (several stores, none picked, no register)', (tester) async {
      await _pump(tester, _container(['MANAGER']), '/pos');
      expect(find.byKey(const ValueKey('shell-locked-store-bar')), findsNothing);
    });

    testWidgets('a holder of the all-stores flag gets the switcher, never the locked strip', (tester) async {
      final c = _container(['MANAGER'])..read(storePolicyProvider.notifier).state = const StorePolicy(allStoresAccess: true);
      await _pump(tester, c, '/pos');
      expect(find.byKey(const ValueKey('shell-store-bar')), findsOneWidget);
      expect(find.byKey(const ValueKey('shell-locked-store-bar')), findsNothing);
    });
  });
}
