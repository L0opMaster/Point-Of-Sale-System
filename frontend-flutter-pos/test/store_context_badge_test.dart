import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/permitted_store.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/providers/my_stores_provider.dart';
import 'package:frontend_flutter_pos/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/core/widgets/store_context_badge.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/waiting_number_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/idle_device_register.dart';
import 'test_l10n_helper.dart';

class _NoopCartService extends CartService {
  @override
  Future<void> clearCart() async {}
  @override
  Future<List<CartItem>> getCartItems() async => [];
  @override
  Future<void> removeCartItem(String id) async {}
  @override
  Future<void> saveCartItems(List<CartItem> items) async {}
}

const _stores = [
  PermittedStore(id: 1, name: 'Store 1'),
  PermittedStore(id: 2, name: 'Store 2'),
  PermittedStore(id: 3, name: 'Store 3'),
];

User _user(List<String> roles) =>
    User(id: 7, email: 'u@k', fullName: 'U', roles: roles, permissions: const []);

Future<ProviderContainer> _pump(WidgetTester tester, {required List<String> roles, List<PermittedStore> stores = _stores}) async {
  SharedPreferences.setMockInitialValues({});
  final container = ProviderContainer(overrides: [
    idleDeviceRegister,
    if (roles.contains('OWNER')) storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
    currentUserProvider.overrideWithValue(_user(roles)),
    myStoresProvider.overrideWith((ref) async => stores),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: const MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: Scaffold(body: Center(child: StoreContextBadge(foreground: Colors.black))),
    ),
  ));
  await tester.pumpAndSettle();
  return container;
}

void main() {
  setUp(StoreScopedReads.reset);
  tearDown(StoreScopedReads.reset);

  testWidgets('an OWNER gets the switcher, defaulting to the first store', (tester) async {
    await _pump(tester, roles: ['OWNER']);
    expect(find.byKey(const ValueKey('store-switcher')), findsOneWidget);
    expect(find.byKey(const ValueKey('store-badge-fixed')), findsNothing);
    expect(find.text('Store 1'), findsOneWidget);
    expect(StoreScopedReads.switcherStoreId, 1);
  });

  testWidgets('switching store updates the active store and the storeId sent on store-scoped reads', (tester) async {
    final container = await _pump(tester, roles: ['OWNER']);

    await tester.tap(find.byKey(const ValueKey('store-switcher')));
    await tester.pumpAndSettle();
    expect(find.text('All stores'), findsOneWidget);
    await tester.tap(find.text('Store 3').last);
    await tester.pumpAndSettle();

    expect(container.read(activeStoreIdProvider), 3);
    expect(StoreScopedReads.currentStoreId, 3);
    final options = RequestOptions(path: '/api/pos/sales', method: 'GET');
    StoreScopedReads.addTo(options);
    expect(options.queryParameters['storeId'], 3);
    // a switch bumps the epoch so pages reload
    expect(container.read(storeContextProvider).epoch, greaterThan(0));
  });

  testWidgets('"All stores" leaves reports unscoped but keeps other reads on the selected store', (tester) async {
    final container = await _pump(tester, roles: ['OWNER']);
    await tester.tap(find.byKey(const ValueKey('store-switcher')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('store-switcher-all')));
    await tester.pumpAndSettle();

    expect(container.read(activeStoreIdProvider), isNull);
    final report = RequestOptions(path: '/api/reports/sales-summary', method: 'GET');
    StoreScopedReads.addTo(report);
    expect(report.queryParameters.containsKey('storeId'), isFalse);
    final tables = RequestOptions(path: '/api/tables', method: 'GET');
    StoreScopedReads.addTo(tables);
    expect(tables.queryParameters['storeId'], 1);
  });

  testWidgets('showFixedBadge: false hides the locked user\'s badge but never the owner\'s switcher', (tester) async {
    Future<void> pumpWith(String role) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(overrides: [
    idleDeviceRegister,
        if (role == 'OWNER') storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
        currentUserProvider.overrideWithValue(_user([role])),
        myStoresProvider.overrideWith((ref) async => _stores),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Scaffold(body: Center(child: StoreContextBadge(showFixedBadge: false))),
        ),
      ));
      await tester.pumpAndSettle();
    }

    StoreScopedReads.deviceStoreId = 1;
    await pumpWith('CASHIER');
    expect(find.byKey(const ValueKey('store-badge-fixed')), findsNothing);
    expect(find.byKey(const ValueKey('store-switcher')), findsNothing);
    await pumpWith('OWNER');
    expect(find.byKey(const ValueKey('store-switcher')), findsOneWidget);
  });

  testWidgets('a non-owner in multi-store sees a fixed badge, never the switcher, and cannot change store', (tester) async {
    StoreScopedReads.deviceStoreId = 2;
    final container = await _pump(tester, roles: ['CASHIER'], stores: _stores);
    expect(find.byKey(const ValueKey('store-switcher')), findsNothing);
    expect(find.byKey(const ValueKey('store-badge-fixed')), findsOneWidget);
    expect(find.text('Store 2'), findsOneWidget);

    container.read(storeContextProvider.notifier).select(3); // ignored: not an owner
    expect(StoreScopedReads.switcherStoreId, isNull);
  });

  testWidgets('single-store users (staff or owner) hide store badge and switcher completely', (tester) async {
    await _pump(tester, roles: ['CASHIER'], stores: const [PermittedStore(id: 2, name: 'Solo Store')]);
    expect(find.byKey(const ValueKey('store-switcher')), findsNothing);
    expect(find.byKey(const ValueKey('store-badge-fixed')), findsNothing);
    expect(find.text('Solo Store'), findsNothing);

    final ownerContainer = await _pump(tester, roles: ['OWNER'], stores: const [PermittedStore(id: 2, name: 'Solo Store')]);
    expect(find.byKey(const ValueKey('store-switcher')), findsNothing);
    expect(find.byKey(const ValueKey('store-badge-fixed')), findsNothing);
    expect(find.text('Solo Store'), findsNothing);
    expect(ownerContainer.read(activeStoreIdProvider), 2);
  });

  testWidgets('a device-bound cashier is locked to the register\'s store', (tester) async {
    StoreScopedReads.deviceStoreId = 3;
    await _pump(tester, roles: ['CASHIER'], stores: _stores);
    expect(find.text('Store 3'), findsOneWidget);
    expect(find.byKey(const ValueKey('store-switcher')), findsNothing);
  });

  testWidgets('a non-owner with all-stores access (HQ admin) also gets the switcher', (tester) async {
    final container = await _pump(tester, roles: ['HQ_ADMIN']);
    expect(find.byKey(const ValueKey('store-switcher')), findsNothing);

    container.read(storePolicyProvider.notifier).state = const StorePolicy(allStoresAccess: true);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('store-switcher')), findsOneWidget);
  });

  testWidgets('"All stores" is not offered where allowAllStores is false (the Register)', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(overrides: [
    idleDeviceRegister,
      storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
      currentUserProvider.overrideWithValue(_user(['OWNER'])),
      myStoresProvider.overrideWith((ref) async => _stores),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: Scaffold(body: Center(child: StoreContextBadge(allowAllStores: false))),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('store-switcher')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('store-switcher-all')), findsNothing);
  });

  testWidgets('leaveAllStores returns to the selected store, so selling is never "All stores"', (tester) async {
    final container = await _pump(tester, roles: ['OWNER']);
    final notifier = container.read(storeContextProvider.notifier);
    notifier.select(2);
    notifier.selectAllStores();
    expect(container.read(storeContextProvider).allStores, isTrue);
    expect(StoreScopedReads.allStoresView, isTrue);

    notifier.leaveAllStores();
    expect(container.read(storeContextProvider).allStores, isFalse);
    expect(StoreScopedReads.allStoresView, isFalse);
    expect(container.read(activeStoreIdProvider), 2);
  });

  group('switching store with items in the cart', () {
    Future<ProviderContainer> pumpWithCart(WidgetTester tester, {required bool withItem}) async {
      SharedPreferences.setMockInitialValues({'app_language': 'en'});
      final container = ProviderContainer(overrides: [
    idleDeviceRegister,
        storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
        currentUserProvider.overrideWithValue(_user(['OWNER'])),
        myStoresProvider.overrideWith((ref) async => _stores),
        cartProvider.overrideWith((ref) => CartNotifier(_NoopCartService(), WaitingNumberService(), ref)),
      ]);
      addTearDown(container.dispose);
      if (withItem) {
        await container.read(cartProvider.notifier).addItem(
            CartItem(id: 'a', product: Product.sample().copyWith(price: 5), qty: 1, addedAt: 0));
      }
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Scaffold(body: Center(child: StoreContextBadge(foreground: Colors.black))),
        ),
      ));
      await tester.pumpAndSettle();
      return container;
    }

    Future<void> pick(WidgetTester tester, String name) async {
      await tester.tap(find.byKey(const ValueKey('store-switcher')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(CheckedPopupMenuItem<int>), matching: find.text(name)));
      await tester.pumpAndSettle();
    }

    testWidgets('an empty cart switches immediately, with no dialog', (tester) async {
      final container = await pumpWithCart(tester, withItem: false);
      await pick(tester, 'Store 2');
      expect(find.text('Discard Cart?'), findsNothing);
      expect(container.read(storeContextProvider).selectedId, 2);
    });

    testWidgets('Cancel keeps the store and the cart', (tester) async {
      final container = await pumpWithCart(tester, withItem: true);
      await pick(tester, 'Store 2');
      expect(find.text('Discard Cart?'), findsOneWidget);
      expect(find.text('Switching stores will clear the current cart items. Do you want to proceed?'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(container.read(storeContextProvider).selectedId, 1);
      expect(container.read(cartProvider).items, isNotEmpty);
    });

    testWidgets('Discard & Switch clears the cart and switches', (tester) async {
      final container = await pumpWithCart(tester, withItem: true);
      await pick(tester, 'Store 2');
      await tester.tap(find.text('Discard & Switch'));
      await tester.pumpAndSettle();
      expect(container.read(storeContextProvider).selectedId, 2);
      expect(container.read(cartProvider).items, isEmpty);
    });

    testWidgets('re-picking the current store does not ask', (tester) async {
      await pumpWithCart(tester, withItem: true);
      await pick(tester, 'Store 1');
      expect(find.text('Discard Cart?'), findsNothing);
    });
  });
}
