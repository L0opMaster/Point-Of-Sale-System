// The "[Store] • [Register]" label in the app bar: which store, which register, and what it says when there is none.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/device_register_context.dart';
import 'package:frontend_flutter_pos/core/models/permitted_store.dart';
import 'package:frontend_flutter_pos/core/providers/device_register_provider.dart';
import 'package:frontend_flutter_pos/core/providers/my_stores_provider.dart';
import 'package:frontend_flutter_pos/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/device_register_service.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/core/widgets/store_register_badge.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_l10n_helper.dart';

const _bound = DeviceRegisterContext(
    deviceKnown: true, deviceBound: true, registerId: 10, registerCode: 'R1', registerName: 'Front Counter', storeId: 1, storeName: 'Sub 1');
const _unbound = DeviceRegisterContext(deviceKnown: true);
const _stores = [PermittedStore(id: 1, name: 'Sub 1'), PermittedStore(id: 2, name: 'Main Store')];

String? _label({int? active = 1, String? name = 'Sub 1', DeviceRegisterContext? device = _bound}) =>
    StoreRegisterBadge.labelFor(activeStoreId: active, activeStoreName: name, device: device, noRegister: 'No Register');

void main() {
  tearDown(StoreScopedReads.reset);

  group('label', () {
    test('a bound device: the store and the register name', () {
      expect(_label(), 'Sub 1 • Front Counter');
    });

    test('the register code stands in when the register has no name', () {
      expect(_label(device: const DeviceRegisterContext(deviceBound: true, registerCode: 'R7', storeId: 1)), 'Sub 1 • R7');
    });

    test('an unbound device says No Register', () {
      expect(_label(device: _unbound), 'Sub 1 • No Register');
    });

    test('while the device context is unknown only the store is shown - "No Register" is never guessed', () {
      expect(_label(device: null), 'Sub 1');
    });

    test('the device\'s own store name is used when the store list is not known yet', () {
      expect(_label(name: null), 'Sub 1 • Front Counter');
      expect(_label(active: null, name: null), 'Sub 1 • Front Counter');
    });

    test('an owner viewing another store: the register is tagged with the store it belongs to', () {
      expect(_label(active: 2, name: 'Main Store'), 'Main Store • Front Counter (Sub 1)');
    });

    test('nothing to say: no label', () {
      expect(_label(active: null, name: null, device: null), isNull);
      expect(_label(active: 2, name: null, device: null), isNull);
    });
  });

  group('widget', () {
    Future<ProviderContainer> pump(WidgetTester tester, {required DeviceRegisterContext? device, int? switcherStore}) async {
      SharedPreferences.setMockInitialValues({});
      StoreScopedReads.deviceStoreId = device?.storeId;
      final container = ProviderContainer(overrides: [
        deviceRegisterProvider.overrideWith((ref) {
          final n = DeviceRegisterNotifier(DeviceRegisterService(ApiService()));
          // ignore: invalid_use_of_protected_member
          n.state = device == null ? const AsyncValue.loading() : AsyncValue.data(device);
          return n;
        }),
        myStoresProvider.overrideWith((ref) async => _stores),
        storeContextProvider.overrideWith((ref) => StoreContextNotifier(userId: 7, canSwitch: true)),
      ]);
      addTearDown(container.dispose);
      if (switcherStore != null) container.read(storeContextProvider.notifier).select(switcherStore);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Scaffold(body: Row(children: [StoreRegisterBadge()])),
        ),
      ));
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('shows "Store • Register" and follows the store switcher', (tester) async {
      final container = await pump(tester, device: _bound);
      expect(find.text('Sub 1 • Front Counter'), findsOneWidget);

      container.read(storeContextProvider.notifier).select(2);
      await tester.pumpAndSettle();
      expect(find.text('Main Store • Front Counter (Sub 1)'), findsOneWidget);
    });

    testWidgets('an unbound device shows "No Register"', (tester) async {
      await pump(tester, device: _unbound, switcherStore: 1);
      expect(find.text('Sub 1 • No Register'), findsOneWidget);
    });

    testWidgets('an unknown device context shows the store alone', (tester) async {
      await pump(tester, device: null, switcherStore: 1);
      expect(find.text('Sub 1'), findsOneWidget);
      expect(find.textContaining('No Register'), findsNothing);
    });

    test('Easy Mode (showNoRegister=false) shows store alone even when unbound', () {
      expect(
        StoreRegisterBadge.labelFor(
          activeStoreId: 1,
          activeStoreName: 'Sub 1',
          device: _unbound,
          noRegister: 'No Register',
          showNoRegister: false,
        ),
        'Sub 1',
      );
    });

    testWidgets('single-store user omits store name on StoreRegisterBadge (shows register only or nothing in Easy Mode)', (tester) async {
      SharedPreferences.setMockInitialValues({});
      StoreScopedReads.deviceStoreId = 1;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          deviceRegisterProvider.overrideWith((ref) {
            final n = DeviceRegisterNotifier(DeviceRegisterService(ApiService()));
            // ignore: invalid_use_of_protected_member
            n.state = const AsyncValue.data(_bound);
            return n;
          }),
          myStoresProvider.overrideWith((ref) async => const [PermittedStore(id: 1, name: 'Main Store')]),
          storeContextProvider.overrideWith((ref) => StoreContextNotifier(userId: 7, canSwitch: false)),
        ],
        child: const MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Scaffold(body: Row(children: [StoreRegisterBadge()])),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Front Counter'), findsOneWidget);
      expect(find.textContaining('Main Store'), findsNothing);
    });
  });
}
