// Multi-store step 3 (POS): the store of this device is the register's; with no register the user's own store is used - their only
// one (or, in a one-store shop, the only store) - and a picker is offered ONLY when they may use several. Nothing is guessed.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/permitted_store.dart';
import 'package:frontend_flutter_pos/core/providers/device_register_provider.dart';
import 'package:frontend_flutter_pos/core/providers/my_stores_provider.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/features/inventory/providers/inventory_store_provider.dart';
import 'package:frontend_flutter_pos/features/inventory/widgets/inventory_store_gate.dart';
import 'package:frontend_flutter_pos/features/inventory/widgets/store_picker_field.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inventory_store_support.dart';
import 'test_l10n_helper.dart';

const _a = PermittedStore(id: 1, name: 'Branch A');
const _b = PermittedStore(id: 2, name: 'Branch B');

List<Override> _unboundWith(List<PermittedStore> stores) => [
      ...deviceOverrides(FakeDeviceService((_) => unboundDeviceJson)),
      myStoresProvider.overrideWith((ref) async => stores),
    ];

Future<ProviderContainer> _container(List<Override> overrides) async {
  SharedPreferences.setMockInitialValues({});
  final c = ProviderContainer(overrides: overrides);
  addTearDown(c.dispose);
  c.read(deviceRegisterProvider);
  for (var i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
    c.read(inventoryStoreProvider);
  }
  return c;
}

void main() {
  tearDown(StoreScopedReads.reset);

  test('a device bound to a register uses its register store and never asks for the user stores', () async {
    var asked = false;
    final c = await _container([
      ...trustedStore(storeId: 7, storeName: 'Store Seven'),
      myStoresProvider.overrideWith((ref) async {
        asked = true;
        return [_a, _b];
      }),
    ]);
    expect(c.read(inventoryStoreIdProvider), 7);
    expect(asked, isFalse);
    expect(StoreScopedReads.currentStoreId, 7, reason: 'reads are sent for the device store');
  });

  test('no register and ONE store (membership, or the only store of a one-store shop): that store, no picker', () async {
    final c = await _container(_unboundWith([_a]));
    final s = c.read(inventoryStoreProvider);
    expect(s, isA<InventoryStoreReady>());
    expect((s as InventoryStoreReady).storeId, 1);
  });

  test('no register and SEVERAL stores: the user must pick, nothing is guessed', () async {
    final c = await _container(_unboundWith([_a, _b]));
    expect(c.read(inventoryStoreProvider), isA<InventoryStorePick>());
    expect(c.read(inventoryStoreIdProvider), isNull, reason: 'no store is used before the user picks');
    await c.read(pickedStoreIdProvider.notifier).pick(2);
    expect(c.read(inventoryStoreIdProvider), 2);
    expect(StoreScopedReads.currentStoreId, 2, reason: 'reads follow the picked store');
  });

  test('the last used store is the default', () async {
    SharedPreferences.setMockInitialValues({'last_used_store_id_${testCashier.id}': 2});
    final c = ProviderContainer(overrides: _unboundWith([_a, _b]));
    addTearDown(c.dispose);
    c.read(deviceRegisterProvider);
    c.read(pickedStoreIdProvider);
    for (var i = 0; i < 8; i++) {
      await Future<void>.delayed(Duration.zero);
      c.read(inventoryStoreProvider);
    }
    expect(c.read(inventoryStoreIdProvider), 2);
  });

  test('no register and no stores: unbound (the existing message)', () async {
    final c = await _container(_unboundWith([]));
    expect(c.read(inventoryStoreProvider), isA<InventoryStoreUnbound>());
  });

  testWidgets('the picker appears only when the user may use several stores and the device has none', (tester) async {
    SharedPreferences.setMockInitialValues({});
    Future<void> show(List<PermittedStore> stores) async {
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: _unboundWith(stores),
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Scaffold(
            body: Consumer(builder: (context, ref, _) {
              ref.watch(deviceRegisterProvider);
              return const Column(children: [StorePickerField(), Expanded(child: InventoryStoreGate(builder: _content))]);
            }),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    await show([_a, _b]);
    expect(find.byKey(const ValueKey('store-picker-field')), findsOneWidget);
    expect(find.byKey(const ValueKey('pick-store-1')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pick-store-2')));
    await tester.pumpAndSettle();
    expect(find.text('content:2'), findsOneWidget, reason: 'the chosen store is the one used');
    expect(find.byKey(const ValueKey('store-picker-field')), findsNothing);

    await show([_a]);
    expect(find.byKey(const ValueKey('store-picker-field')), findsNothing);
    expect(find.byKey(const ValueKey('pick-store-1')), findsNothing);
    expect(find.text('content:1'), findsOneWidget);
  });
}

Widget _content(BuildContext context, InventoryStoreReady store) => Text('content:${store.storeId}');
