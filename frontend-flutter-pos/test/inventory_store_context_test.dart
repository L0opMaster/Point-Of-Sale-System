// P2C-3B: the POS inventory uses the store of the register its device is bound to - never store 1, never a guess.
// The device context goes through the real providers; only the backend answers are faked.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/permitted_store.dart';
import 'package:frontend_flutter_pos/core/providers/device_register_provider.dart';
import 'package:frontend_flutter_pos/core/providers/my_stores_provider.dart';
import 'package:frontend_flutter_pos/features/inventory/models/inventory_models.dart';
import 'package:frontend_flutter_pos/features/inventory/providers/inventory_provider.dart';
import 'package:frontend_flutter_pos/features/inventory/providers/inventory_store_provider.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/inventory_counts_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/inventory_valuation_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/services/inventory_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inventory_store_support.dart';

/// Records every store-scoped request as "kind:storeId".
class _Inventory implements InventoryService {
  final List<String> calls = [];

  StockMovementEntry _entry(int storeId) => StockMovementEntry(
        id: storeId,
        productId: 1,
        productName: 'Cola',
        storeId: storeId,
        movementType: 'ADJUSTMENT',
        quantity: 5,
      );

  @override
  Future<List<StockMovementEntry>> getMovements(
      {int? productId, required int storeId}) async {
    calls.add('movements:$storeId');
    return [_entry(storeId)];
  }

  @override
  Future<StockMovementEntry> createAdjustment(
      StockAdjustmentRequest request) async {
    calls.add('adjust:${request.storeId}');
    return _entry(request.storeId);
  }

  @override
  Future<InventoryCount> getCount(String snapshotDate,
      {required int storeId}) async {
    calls.add('count:$storeId');
    return InventoryCount(
        snapshotDate: snapshotDate, status: CountStatus.draft, items: const []);
  }

  @override
  Future<void> startCount(String snapshotDate, {required int storeId}) async =>
      calls.add('snapshot:$storeId');

  @override
  Future<void> recordCountEntry({
    required String snapshotDate,
    required int storeId,
    required int snapshotId,
    required double countedQuantity,
    String? notes,
  }) async =>
      calls.add('entry:$storeId');

  @override
  Future<void> postCount(String snapshotDate, {required int storeId}) async =>
      calls.add('post:$storeId');

  @override
  Future<InventoryValuationReport> getValuationReport(
      {required int storeId}) async {
    calls.add('valuation:$storeId');
    return InventoryValuationReport();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

ProviderContainer _container(_Inventory inventory, FakeDeviceService device) {
  final c = ProviderContainer(overrides: [
    inventoryServiceProvider.overrideWithValue(inventory),
    ...deviceOverrides(device),
    // a user with no store of their own: a device with no register of its own then has no store at all
    myStoresProvider.overrideWith((ref) async => const <PermittedStore>[]),
  ]);
  addTearDown(c.dispose);
  return c;
}

Future<void> _settle() async {
  for (var i = 0; i < 15; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('providers', () {
    test("store 2 from the device context is sent by every inventory request",
        () async {
      final inventory = _Inventory();
      final c = _container(
          inventory,
          FakeDeviceService(
              (_) => boundDeviceJson(storeId: 2, storeName: 'Two')));
      await storeReady(c);
      expect(c.read(inventoryStoreIdProvider), 2);

      await c.read(movementsProvider.notifier).load();
      await c
          .read(movementsProvider.notifier)
          .createAdjustment(productId: 1, quantity: 3, reason: 'r');
      final count = c.read(inventoryCountProvider.notifier);
      await count.load();
      await count.startCount();
      await count.recordEntry(snapshotId: 9, countedQuantity: 4);
      await count.post();
      await c.read(inventoryValuationProvider.notifier).loadReport();

      expect(inventory.calls.toSet(), {
        'movements:2',
        'adjust:2',
        'count:2',
        'snapshot:2',
        'entry:2',
        'post:2',
        'valuation:2',
      });
      expect(inventory.calls.where((x) => x.endsWith(':1')), isEmpty,
          reason: 'never store 1');
    });

    test(
        'no request is made while the device context is loading; writes fail before sending',
        () async {
      final inventory = _Inventory();
      final pending = Completer<Map<String, dynamic>>();
      final c = _container(inventory, FakeDeviceService((_) => pending.future));
      c.read(deviceRegisterProvider);
      await _settle();
      expect(c.read(inventoryStoreProvider), isA<InventoryStoreLoading>());

      await c.read(movementsProvider.notifier).load();
      await c.read(inventoryCountProvider.notifier).load();
      await c.read(inventoryValuationProvider.notifier).loadReport();
      await expectLater(
          c
              .read(movementsProvider.notifier)
              .createAdjustment(productId: 1, quantity: 1),
          throwsA(isA<InventoryStoreUnavailableException>()));
      await expectLater(c.read(inventoryCountProvider.notifier).startCount(),
          throwsA(isA<InventoryStoreUnavailableException>()));
      await expectLater(
          c
              .read(inventoryCountProvider.notifier)
              .recordEntry(snapshotId: 1, countedQuantity: 1),
          throwsA(isA<InventoryStoreUnavailableException>()));
      await expectLater(c.read(inventoryCountProvider.notifier).post(),
          throwsA(isA<InventoryStoreUnavailableException>()));
      expect(inventory.calls, isEmpty);

      pending.complete(boundDeviceJson(storeId: 2));
      await _settle();
      expect(c.read(inventoryStoreIdProvider), 2);
      await c.read(movementsProvider.notifier).load();
      expect(inventory.calls, ['movements:2']);
    });

    test(
        'an unbound device has no store: nothing is requested and store 1 is not used',
        () async {
      final inventory = _Inventory();
      final c =
          _container(inventory, FakeDeviceService((_) => unboundDeviceJson));
      c.read(deviceRegisterProvider);
      c.listen(inventoryStoreProvider, (_, __) {}); // the user's own stores are read while it is watched
      await _settle();
      expect(c.read(inventoryStoreProvider), isA<InventoryStoreUnbound>());
      expect(c.read(inventoryStoreIdProvider), isNull);

      await c.read(movementsProvider.notifier).load();
      await c.read(inventoryCountProvider.notifier).load();
      await c.read(inventoryValuationProvider.notifier).loadReport();
      await expectLater(
          c
              .read(movementsProvider.notifier)
              .createAdjustment(productId: 1, quantity: 1),
          throwsA(isA<InventoryStoreUnavailableException>()));
      expect(inventory.calls, isEmpty);
    });

    test('a device on an inactive register has no usable store either',
        () async {
      final c = _container(_Inventory(),
          FakeDeviceService((_) => boundDeviceJson(storeId: 2, active: false)));
      c.read(deviceRegisterProvider);
      c.listen(inventoryStoreProvider, (_, __) {}); // the user's own stores are read while it is watched
      await _settle();
      expect(c.read(inventoryStoreProvider), isA<InventoryStoreUnbound>());
    });

    test(
        'a context-loading error triggers no inventory call, and a retry recovers',
        () async {
      final inventory = _Inventory();
      final device = FakeDeviceService((call) =>
          call == 0 ? throw Exception('offline') : boundDeviceJson(storeId: 2));
      final c = _container(inventory, device);
      c.read(deviceRegisterProvider);
      await _settle();
      expect(c.read(inventoryStoreProvider), isA<InventoryStoreFailed>());
      await c.read(movementsProvider.notifier).load();
      expect(inventory.calls, isEmpty);

      await c.read(deviceRegisterProvider.notifier).refresh();
      await _settle();
      expect(c.read(inventoryStoreIdProvider), 2);
      await c.read(movementsProvider.notifier).load();
      expect(inventory.calls, ['movements:2']);
    });

    test(
        "a change of store drops the previous store's data instead of showing it",
        () async {
      final inventory = _Inventory();
      final device = FakeDeviceService(
          (call) => boundDeviceJson(storeId: call == 0 ? 2 : 3));
      final c = _container(inventory, device);
      await storeReady(c);
      await c.read(movementsProvider.notifier).load();
      expect(c.read(movementsProvider).value!.single.storeId, 2);

      await c
          .read(deviceRegisterProvider.notifier)
          .refresh(); // the backend now says store 3
      await _settle();
      expect(c.read(inventoryStoreIdProvider), 3);
      expect(c.read(movementsProvider).value, isNull,
          reason: "store 2's movements are gone, not shown as store 3's");

      await c.read(movementsProvider.notifier).load();
      expect(inventory.calls, ['movements:2', 'movements:3']);
      expect(c.read(movementsProvider).value!.single.storeId, 3);
    });

    test('logging out clears the store: nothing is requested afterwards',
        () async {
      final inventory = _Inventory();
      final c = _container(
          inventory, FakeDeviceService((_) => boundDeviceJson(storeId: 2)));
      await storeReady(c);
      c.read(deviceRegisterProvider.notifier).clear();
      await _settle();
      expect(c.read(inventoryStoreIdProvider), isNull);
      await c.read(movementsProvider.notifier).load();
      expect(inventory.calls, isEmpty);
    });
  });

  group('screens', () {
    Future<void> pump(WidgetTester tester, _Inventory inventory,
        FakeDeviceService device, Widget screen) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          inventoryServiceProvider.overrideWithValue(inventory),
          ...deviceOverrides(device)
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: screen,
        ),
      ));
    }

    testWidgets(
        'counts: a spinner and no request while the device context loads, then store 2',
        (tester) async {
      final inventory = _Inventory();
      final pending = Completer<Map<String, dynamic>>();
      await pump(tester, inventory, FakeDeviceService((_) => pending.future),
          const InventoryCountsScreen());
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      expect(inventory.calls, isEmpty);

      pending.complete(boundDeviceJson(storeId: 2, storeName: 'Store Two'));
      await tester.pumpAndSettle();
      expect(inventory.calls, ['count:2']);
      expect(find.text('Store: Store Two'), findsOneWidget);
    });

    testWidgets(
        'counts: an unbound device sees what to do, makes no request, and does not fall back to store 1',
        (tester) async {
      final inventory = _Inventory();
      await pump(tester, inventory, FakeDeviceService((_) => unboundDeviceJson),
          const InventoryCountsScreen());
      await tester.pumpAndSettle();
      expect(find.text('This device is not assigned to a register'),
          findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(inventory.calls, isEmpty);
      expect(find.textContaining('Store:'), findsNothing);
    });

    testWidgets('counts: a context error is recoverable with Retry',
        (tester) async {
      final inventory = _Inventory();
      final device = FakeDeviceService((call) =>
          call == 0 ? throw Exception('offline') : boundDeviceJson(storeId: 2));
      await pump(tester, inventory, device, const InventoryCountsScreen());
      await tester.pumpAndSettle();
      expect(find.text("Couldn't load this device's store"), findsOneWidget);
      expect(inventory.calls, isEmpty);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(inventory.calls, ['count:2']);
      expect(find.text("Couldn't load this device's store"), findsNothing);
    });

    testWidgets(
        'valuation: loads for the device store only, and not at all without one',
        (tester) async {
      final ok = _Inventory();
      await pump(
          tester,
          ok,
          FakeDeviceService((_) => boundDeviceJson(storeId: 2)),
          const InventoryValuationScreen());
      await tester.pumpAndSettle();
      expect(ok.calls, ['valuation:2']);

      final none = _Inventory();
      await pump(tester, none, FakeDeviceService((_) => unboundDeviceJson),
          const InventoryValuationScreen());
      await tester.pumpAndSettle();
      expect(none.calls, isEmpty);
      expect(find.text('This device is not assigned to a register'),
          findsOneWidget);
    });

    testWidgets("a store change reloads the count for the new store",
        (tester) async {
      final inventory = _Inventory();
      final device = FakeDeviceService((call) => boundDeviceJson(
          storeId: call == 0 ? 2 : 3, storeName: call == 0 ? 'Two' : 'Three'));
      await pump(tester, inventory, device, const InventoryCountsScreen());
      await tester.pumpAndSettle();
      expect(inventory.calls, ['count:2']);

      final container = ProviderScope.containerOf(
          tester.element(find.byType(InventoryCountsScreen)));
      await container.read(deviceRegisterProvider.notifier).refresh();
      await tester.pumpAndSettle();
      expect(inventory.calls, ['count:2', 'count:3']);
      expect(find.text('Store: Three'), findsOneWidget);
      expect(find.text('Store: Two'), findsNothing);
    });
  });
}
