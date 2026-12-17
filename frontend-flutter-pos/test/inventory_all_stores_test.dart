// Phase 1 of "All stores" for inventory: the filter bar, Stock Levels and Valuation read every store for top management only, and
// nothing that writes ever sees it.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/permitted_store.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/my_stores_provider.dart';
import 'package:frontend_flutter_pos/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/features/inventory/models/inventory_models.dart';
import 'package:frontend_flutter_pos/features/inventory/providers/inventory_store_filter_provider.dart';
import 'package:frontend_flutter_pos/features/inventory/providers/inventory_store_provider.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/inventory_hub_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/inventory_valuation_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/services/inventory_all_stores_service.dart';
import 'package:frontend_flutter_pos/features/inventory/services/inventory_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inventory_all_stores_fake.dart';
import 'inventory_store_support.dart';
import 'test_l10n_helper.dart';

const _stores = [PermittedStore(id: 1, name: 'Store 1'), PermittedStore(id: 2, name: 'Store 2')];

const _king = User(id: 7, email: 'king@k', fullName: 'King', roles: ['OWNER']);
const _manager = User(id: 8, email: 'mgr@k', fullName: 'Mgr', roles: ['MANAGER']);

class _Single implements InventoryService {
  final List<String> calls = [];

  @override
  Future<InventoryValuationReport> getValuationReport({required int storeId}) async {
    calls.add('valuation:$storeId');
    return InventoryValuationReport(items: [stockRowOf(storeId, 'Store $storeId', 4)], totalValue: 8);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

Future<void> _pump(WidgetTester tester, Widget screen, List<Override> overrides) async {
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: screen,
    ),
  ));
  await tester.pumpAndSettle();
}

List<Override> _overrides(User user, _Single single, FakeAllStores all, {List<PermittedStore> stores = _stores}) => [
      if (user.roles.contains('OWNER')) storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
      currentUserProvider.overrideWith((ref) => user),
      myStoresProvider.overrideWith((ref) async => stores),
      inventoryServiceProvider.overrideWithValue(single),
      inventoryAllStoresServiceProvider.overrideWithValue(all),
      ...trustedStore(storeId: 2, storeName: 'Store 2').skip(1), // the device answer; the user is set above
    ];

Future<void> _choose(WidgetTester tester, Key itemKey) async {
  await tester.tap(find.byKey(const ValueKey('inventory-store-filter')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(itemKey).last);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _chooseStore(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(const ValueKey('inventory-store-filter')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StoreScopedReads.reset();
  });
  tearDown(StoreScopedReads.reset);

  group('Valuation', () {
    testWidgets('a king gets the filter bar; "All stores" reads every store, a store reads just that one', (tester) async {
      final single = _Single();
      final all = FakeAllStores();
      await _pump(tester, const InventoryValuationScreen(), _overrides(_king, single, all));
      expect(find.byKey(const ValueKey('inventory-store-filter-bar')), findsOneWidget);
      expect(single.calls.last, 'valuation:1', reason: 'the default store first (applied after the first frame)');
      expect(all.calls, isEmpty, reason: 'not "all" until chosen');

      await _choose(tester, const ValueKey('inventory-store-filter-all'));
      expect(all.calls, ['valuation:all']);
      expect(find.byKey(const ValueKey('inventory-all-stores-banner')), findsOneWidget);
      expect(find.byKey(const ValueKey('valuation-row-store-1-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('valuation-row-store-1-2')), findsOneWidget);

      await _chooseStore(tester, 'Store 2');
      expect(single.calls.last, 'valuation:2');
      expect(find.byKey(const ValueKey('inventory-all-stores-banner')), findsNothing);
      expect(find.byKey(const ValueKey('valuation-row-store-1-1')), findsNothing);
    });

    testWidgets('a branch manager gets no filter bar and never reads "all", even with the flag forced on', (tester) async {
      final single = _Single();
      final all = FakeAllStores();
      await _pump(tester, const InventoryValuationScreen(), _overrides(_manager, single, all));
      expect(find.byKey(const ValueKey('inventory-store-filter-bar')), findsNothing);
      final container = ProviderScope.containerOf(tester.element(find.byType(InventoryValuationScreen)));
      container.read(inventoryAllStoresProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(container.read(inventoryAllStoresActiveProvider), isFalse);
      expect(all.calls, isEmpty);
      expect(single.calls, ['valuation:2'], reason: 'their own (register) store only');
      expect(find.byKey(const ValueKey('inventory-all-stores-banner')), findsNothing);
    });
  });

  group('Stock Levels', () {
    testWidgets('a king reads stock by store: every store with names, then one store', (tester) async {
      final single = _Single();
      final all = FakeAllStores();
      await _pump(tester, const InventoryHubScreen(), _overrides(_king, single, all));
      expect(find.byKey(const ValueKey('inventory-store-filter-bar')), findsOneWidget);
      expect(all.calls.last, 'stocks:1', reason: 'the default store first (applied after the first frame)');
      expect(all.calls.where((c) => c == 'stocks:all'), isEmpty);

      await _choose(tester, const ValueKey('inventory-store-filter-all'));
      expect(all.calls.last, 'stocks:all');
      expect(find.byKey(const ValueKey('stock-row-store-1-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('stock-row-store-1-2')), findsOneWidget);

      await _chooseStore(tester, 'Store 2');
      expect(all.calls.last, 'stocks:2');
      expect(find.byKey(const ValueKey('stock-row-store-1-2')), findsNothing, reason: 'one store: no store label per row');
    });
  });

  group('writes stay on one store', () {
    test('"All stores" never changes the trusted store that adjustments and counts use', () async {
      final c = ProviderContainer(overrides: [
        storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
        currentUserProvider.overrideWith((ref) => _king),
        myStoresProvider.overrideWith((ref) async => _stores),
        ...trustedStore(storeId: 2, storeName: 'Store 2').skip(1),
      ]);
      addTearDown(c.dispose);
      c.read(myStoresProvider.future);
      await Future<void>.delayed(Duration.zero);
      c.read(storeContextProvider.notifier).select(2);
      c.read(inventoryAllStoresProvider.notifier).set(true);
      expect(c.read(inventoryAllStoresActiveProvider), isTrue);
      expect(c.read(inventoryStoreIdProvider), 2, reason: 'a write still names exactly this store');
    });

    test('picking a store anywhere leaves "All stores"', () async {
      final c = ProviderContainer(overrides: [
        storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
        currentUserProvider.overrideWith((ref) => _king),
        myStoresProvider.overrideWith((ref) async => _stores),
      ]);
      addTearDown(c.dispose);
      c.read(storeContextProvider.notifier).select(1);
      c.read(inventoryAllStoresProvider.notifier).set(true);
      c.read(storeContextProvider.notifier).select(2);
      expect(c.read(inventoryAllStoresProvider), isFalse);
    });
  });

  group('request interceptor', () {
    test('an explicit allStores read gets no storeId added (the server would answer 400)', () {
      StoreScopedReads.deviceStoreId = 2;
      final all = RequestOptions(path: '/api/inventory/stocks', method: 'GET', queryParameters: {'allStores': true});
      StoreScopedReads.addTo(all);
      expect(all.queryParameters.containsKey('storeId'), isFalse);

      final plain = RequestOptions(path: '/api/inventory/stocks', method: 'GET');
      StoreScopedReads.addTo(plain);
      expect(plain.queryParameters['storeId'], 2, reason: 'every other read is scoped exactly as before');
    });
  });
}
