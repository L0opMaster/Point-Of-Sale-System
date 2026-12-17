// Multi-store step 12 (decision 39): the mobile store switcher. Users with more than one store pick the current store from the More header
// (and the app bar); it changes the store for every screen and is remembered per user; single-store users see no switcher. All-stores users
// also get "All stores" on the report screens (reports only).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/providers/me_provider.dart';
import 'package:frontend_flutter_mobile_app/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_mobile_app/core/widgets/store_switcher.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/store_context_support.dart';

Map<String, Object?> _row(int id, String name) => {'id': id, 'name': name, 'address': null};

ScriptedBackend _backend(List<Map<String, Object?>> stores) => ScriptedBackend((call) {
      if (call.path == '/api/users/me/stores') return (200, stores);
      return (200, <Object>[]);
    });

Future<ProviderContainer> _pump(WidgetTester tester, ScriptedBackend backend,
    {bool allStores = false, bool includeAll = false, Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  tester.view.physicalSize = const Size(412, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(StoreScopedReads.reset);
  backend.install();
  final container = ProviderContainer(overrides: [
    signedInAs(testUser),
    storePolicyProvider.overrideWith((ref) => StorePolicy(allStoresAccess: allStores)),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(body: Center(child: StoreSwitcher(includeAllStores: includeAll))),
    ),
  ));
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('a single-store user sees no switcher', (tester) async {
    await _pump(tester, _backend([_row(5, 'Store A')]));
    expect(find.byKey(const ValueKey('store-switcher')), findsNothing);
  });

  testWidgets('several stores: the switcher names the current store, changes it for every screen and remembers it', (tester) async {
    final backend = _backend([_row(5, 'Store A'), _row(9, 'Store B')]);
    final c = await _pump(tester, backend, prefs: {'last_used_store_id_${testUser.id}': 5});
    expect(find.byKey(const ValueKey('store-switcher')), findsOneWidget);
    expect(find.text('Store A'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('store-switcher')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Store B').last);
    await tester.pumpAndSettle();
    expect(c.read(selectedStoreIdProvider), 9);
    await tester.runAsync(() => apiService.get<dynamic>('/api/pos/sales'));
    expect(backend.calls.last.query['storeId'], 9);
    expect((await SharedPreferences.getInstance()).getInt('last_used_store_id_${testUser.id}'), 9, reason: 'remembered per user');
  });

  testWidgets('"All stores" is offered to an all-stores user on a report screen, and only changes the reports', (tester) async {
    final backend = _backend([_row(5, 'Store A'), _row(9, 'Store B')]);
    final c = await _pump(tester, backend, allStores: true, includeAll: true, prefs: {'last_used_store_id_${testUser.id}': 5});
    await tester.tap(find.byKey(const ValueKey('store-switcher')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('store-switcher-all')));
    await tester.pumpAndSettle();
    expect(c.read(allStoresViewProvider), isTrue);
    await tester.runAsync(() => apiService.get<dynamic>('/api/reports/monthly'));
    expect(backend.calls.last.query.containsKey('storeId'), isFalse, reason: 'the report is the combined view');
    await tester.runAsync(() => apiService.get<dynamic>('/api/finance/ap-summary'));
    expect(backend.calls.last.query.containsKey('storeId'), isFalse);
    await tester.runAsync(() => apiService.get<dynamic>('/api/pos/sales'));
    expect(backend.calls.last.query['storeId'], 5, reason: 'everything else stays on the selected store');
    // choosing a store again leaves the combined view
    await tester.tap(find.byKey(const ValueKey('store-switcher')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Store B').last);
    await tester.pumpAndSettle();
    expect(c.read(allStoresViewProvider), isFalse);
    await tester.runAsync(() => apiService.get<dynamic>('/api/reports/monthly'));
    expect(backend.calls.last.query['storeId'], 9);
  });

  testWidgets('a user who may not use every store is never offered "All stores"', (tester) async {
    await _pump(tester, _backend([_row(5, 'Store A'), _row(9, 'Store B')]), allStores: false, includeAll: true);
    await tester.tap(find.byKey(const ValueKey('store-switcher')));
    await tester.pumpAndSettle();
    expect(find.text('Store B'), findsWidgets, reason: 'the menu is open');
    expect(find.byKey(const ValueKey('store-switcher-all')), findsNothing);
  });

  testWidgets('dropping to a single store hides the switcher and clears "All stores"', (tester) async {
    var stores = [_row(5, 'Store A'), _row(9, 'Store B')];
    final backend = ScriptedBackend((call) {
      if (call.path == '/api/users/me/stores') return (200, stores);
      return (200, <Object>[]);
    });
    final c = await _pump(tester, backend, allStores: true, includeAll: true, prefs: {'last_used_store_id_${testUser.id}': 5});
    await tester.tap(find.byKey(const ValueKey('store-switcher')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('store-switcher-all')));
    await tester.pumpAndSettle();
    expect(c.read(allStoresViewProvider), isTrue);

    stores = [_row(5, 'Store A')];
    await tester.runAsync(() => c.read(storeContextProvider.notifier).load());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('store-switcher')), findsNothing);
    expect(c.read(allStoresViewProvider), isFalse);
    expect(StoreScopedReads.allStoresView, isFalse);
  });
}
