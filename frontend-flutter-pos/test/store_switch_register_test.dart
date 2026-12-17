import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/device_register_context.dart';
import 'package:frontend_flutter_pos/core/models/permitted_store.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/device_register_provider.dart';
import 'package:frontend_flutter_pos/core/providers/my_stores_provider.dart';
import 'package:frontend_flutter_pos/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_pos/core/providers/terminal_store_guard_provider.dart';
import 'package:frontend_flutter_pos/core/services/device_register_service.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/dining_session_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/held_ticket_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/order_notifications_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/table_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/table_selection_provider.dart';
import 'package:frontend_flutter_pos/features/pos/screens/pos_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/dining_session_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/product_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/table_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/waiting_number_service.dart';
import 'package:frontend_flutter_pos/core/widgets/terminal_store_banner.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/cart_totals.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';
import 'pos_screen_test.dart' show FakeCartService, FakeProductService, LocalHeldService;
import 'test_l10n_helper.dart';

const _stores = [PermittedStore(id: 1, name: 'Store 1'), PermittedStore(id: 2, name: 'Store 2')];

class _RecordingCart extends CartNotifier {
  _RecordingCart(Ref<CartState> ref) : super(FakeCartService(), WaitingNumberService(), ref);
  int clears = 0;

  @override
  Future<void> clear({bool releaseWaitingNumber = true}) async => clears++;
}

class _RecordingHeld extends HeldTicketNotifier {
  _RecordingHeld(Ref ref) : super(LocalHeldService(FakeCartService()), ref);
  int loads = 0;

  @override
  Future<void> loadHeldTickets() async => loads++;
}

class _StubDining implements DiningSessionService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingDining extends DiningSessionsNotifier {
  _RecordingDining() : super(_StubDining());
  int loads = 0;

  @override
  Future<void> loadOpenSessions() async => loads++;
}

class _StubTables implements TableService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingTables extends TableNotifier {
  _RecordingTables() : super(_StubTables());
  int searches = 0;

  @override
  Future<void> search({String? query, String? status, String? section, bool? isActive, int page = 0, int size = 20}) async =>
      searches++;
}

class _StubDeviceService implements DeviceRegisterService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _RecordingCart cart;
  late _RecordingHeld held;
  late _RecordingDining dining;
  late _RecordingTables tables;

  setUp(() => SharedPreferences.setMockInitialValues({'app_language': 'en'}));
  tearDown(StoreScopedReads.reset);

  Future<ProviderContainer> pump(WidgetTester tester, {required bool deviceBound, List<String> roles = const ['OWNER']}) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    StoreScopedReads.deviceStoreId = deviceBound ? 1 : null;
    final container = ProviderContainer(overrides: [
      productServiceProvider.overrideWithValue(FakeProductService(const [])),
      cartProvider.overrideWith((ref) => cart = _RecordingCart(ref)),
      heldTicketProvider.overrideWith((ref) => held = _RecordingHeld(ref)),
      diningSessionsProvider.overrideWith((ref) => dining = _RecordingDining()),
      tableProvider.overrideWith((ref) => tables = _RecordingTables()),
      tableSelectionProvider.overrideWith((ref) => TableSelectionNotifier.withValue(null)),
      orderNotificationsProvider.overrideWith(
          (ref) => OrderNotificationsNotifier(ref, eventsOverride: const Stream.empty())),
      deviceRegisterProvider.overrideWith((ref) {
        final n = DeviceRegisterNotifier(_StubDeviceService());
        // ignore: invalid_use_of_protected_member
        n.state = AsyncValue.data(DeviceRegisterContext(
            deviceBound: deviceBound, registerId: 10, registerName: deviceBound ? 'Counter 1' : null, storeId: deviceBound ? 1 : null, storeName: deviceBound ? 'Store 1' : null));
        return n;
      }),
      myStoresProvider.overrideWith((ref) async => _stores),
      if (roles.contains('OWNER')) storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
      currentUserProvider.overrideWithValue(
          User(id: 7, email: 'o@k', fullName: 'O', roles: roles, permissions: kOwnerPermissions)),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: PosScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    // the notifiers are created lazily: instantiate them so the recordings exist
    container
      ..read(heldTicketProvider.notifier)
      ..read(diningSessionsProvider.notifier)
      ..read(tableProvider.notifier);
    return container;
  }

  Future<void> switchTo(WidgetTester tester, String name) async {
    // The drawer header no longer has a store switcher: the store is switched through the store context, as the inventory pages'
    // filter bar does. ("Store 2" -> 2.)
    final container = ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
    final notifier = container.read(storeContextProvider.notifier);
    // An owner always has a store selected (the drawer shell applies the first one at start); start from it.
    if (container.read(storeContextProvider).selectedId == null) {
      notifier.select(1);
      await tester.pumpAndSettle(); // let the register see store 1 before it is switched away from
    }
    notifier.select(int.parse(name.split(' ').last));
    await tester.pumpAndSettle();
  }

  testWidgets('switching store clears the cart and reloads held tickets, dining sessions and tables', (tester) async {
    await pump(tester, deviceBound: false);
    expect([cart.clears, held.loads, dining.loads, tables.searches], [0, 0, 0, 0], reason: 'nothing happens on first load');

    await switchTo(tester, 'Store 2');
    expect(cart.clears, 1, reason: "the previous store's cart must not be checked out in the new store");
    expect(held.loads, 1);
    expect(dining.loads, 1);
    expect(tables.searches, 1);

    // choosing the same store again changes nothing
    await switchTo(tester, 'Store 2');
    expect(cart.clears, 1);
  });

  testWidgets('the app bar names the store and the register this terminal is bound to', (tester) async {
    await pump(tester, deviceBound: true);
    expect(find.descendant(of: find.byType(AppBar), matching: find.text('Store 1 • Counter 1')), findsOneWidget);
  });

  testWidgets('an unpaired terminal\'s app bar says No Register', (tester) async {
    await pump(tester, deviceBound: false);
    expect(find.descendant(of: find.byType(AppBar), matching: find.textContaining('No Register')), findsOneWidget);
  });

  testWidgets('a store that becomes active because the DEVICE moved (not the switcher) reloads the register without a build-phase error',
      (tester) async {
    final container = await pump(tester, deviceBound: true);
    expect([cart.clears, held.loads, dining.loads, tables.searches], [0, 0, 0, 0]);

    // the device is bound to another register elsewhere: activeStoreIdProvider changes from the device provider, not from a tap
    StoreScopedReads.deviceStoreId = 3;
    // ignore: invalid_use_of_protected_member
    container.read(deviceRegisterProvider.notifier).state = const AsyncValue.data(
        DeviceRegisterContext(deviceBound: true, registerId: 30, storeId: 3, storeName: 'Store 3'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull, reason: 'no "modify a provider while the widget tree was building"');
    expect(container.read(activeStoreIdProvider), 3);
    expect(cart.clears, 1);
    expect(held.loads, 1);
    expect(dining.loads, 1);
    expect(tables.searches, 1);
  });

  testWidgets('"All stores" chosen on a page opened over the register stays on (the register underneath must not undo it)', (tester) async {
    final container = await pump(tester, deviceBound: false);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    // every drawer entry pushes its page (the drawer shell) on top of the register, which stays mounted underneath
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('A REPORT'))));
    await tester.pumpAndSettle();
    final notifier = container.read(storeContextProvider.notifier)..select(1);
    await tester.pumpAndSettle();

    notifier.selectAllStores();
    await tester.pumpAndSettle();
    expect(container.read(storeContextProvider).allStores, isTrue, reason: 'the hidden register must not switch it off');
    expect(StoreScopedReads.allStoresView, isTrue);

    // back on the register, selling is bound to one store again
    navigator.pop();
    await tester.pumpAndSettle();
    expect(container.read(storeContextProvider).allStores, isFalse);
    expect(StoreScopedReads.allStoresView, isFalse);
  });

  testWidgets('a terminal bound to Store 1 warns and blocks checkout when Store 2 is selected', (tester) async {
    final container = await pump(tester, deviceBound: true);
    expect(find.byType(TerminalStoreBanner), findsOneWidget);
    expect(find.byKey(const ValueKey('terminal-store-banner')), findsNothing);
    expect(container.read(terminalStoreMismatchProvider), isNull);

    await switchTo(tester, 'Store 2');
    final mismatch = container.read(terminalStoreMismatchProvider)!;
    expect(mismatch.terminalStoreName, 'Store 1');
    expect(mismatch.activeStoreName, 'Store 2');
    expect(find.text('Terminal is bound to Store 1. Cannot process checkout for Store 2.'), findsOneWidget);

    await switchTo(tester, 'Store 1');
    expect(container.read(terminalStoreMismatchProvider), isNull);
    expect(find.byKey(const ValueKey('terminal-store-banner')), findsNothing);
  });

  testWidgets('the banner offers a one-tap way back to the terminal store: it restores the store and re-runs the register reload', (tester) async {
    final container = await pump(tester, deviceBound: true);
    const switchBack = ValueKey('terminal-store-switch-back');
    expect(find.byKey(switchBack), findsNothing, reason: 'nothing to switch back from while the stores match');

    await switchTo(tester, 'Store 2');
    expect(find.byKey(const ValueKey('terminal-store-banner')), findsOneWidget);
    expect(find.byKey(switchBack), findsOneWidget);
    expect(find.text('Switch back to Store 1'), findsOneWidget);
    final before = [cart.clears, held.loads, dining.loads, tables.searches];

    await tester.tap(find.byKey(switchBack));
    await tester.pumpAndSettle();

    // back on the terminal's store, in the state and in the requests
    expect(container.read(storeContextProvider).selectedId, 1);
    expect(container.read(activeStoreIdProvider), 1);
    expect(StoreScopedReads.switcherStoreId, 1);
    expect(container.read(terminalStoreMismatchProvider), isNull);
    expect(find.byKey(const ValueKey('terminal-store-banner')), findsNothing);
    expect(find.byKey(switchBack), findsNothing);
    // the register's active-store listener ran for this switch like for any other: the cart is emptied, tickets / sessions / tables reload
    expect([cart.clears, held.loads, dining.loads, tables.searches], before.map((n) => n + 1).toList());
  });

  group('the banner\'s switch-back button', () {
    Future<void> pumpBanner(
      WidgetTester tester, {
      required bool showSwitchBack,
      required bool canSwitch,
      String terminalStore = 'Store 1',
      Size size = const Size(1000, 200),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          terminalStoreMismatchProvider.overrideWithValue(TerminalStoreMismatch(
              terminalStoreId: 1, terminalStoreName: terminalStore, activeStoreId: 2, activeStoreName: 'Store 2')),
          canSwitchStoreProvider.overrideWithValue(canSwitch),
        ],
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Scaffold(body: TerminalStoreBanner(showSwitchBack: showSwitchBack)),
        ),
      ));
      await tester.pumpAndSettle();
    }

    const switchBack = ValueKey('terminal-store-switch-back');

    testWidgets('is offered only where the page asks for it (the payment screen does not) and only to someone who can switch stores', (tester) async {
      await pumpBanner(tester, showSwitchBack: true, canSwitch: true);
      expect(find.byKey(switchBack), findsOneWidget);

      await pumpBanner(tester, showSwitchBack: false, canSwitch: true);
      expect(find.byKey(const ValueKey('terminal-store-banner')), findsOneWidget, reason: 'the warning itself stays');
      expect(find.byKey(switchBack), findsNothing);

      await pumpBanner(tester, showSwitchBack: true, canSwitch: false);
      expect(find.byKey(const ValueKey('terminal-store-banner')), findsOneWidget);
      expect(find.byKey(switchBack), findsNothing, reason: 'the switch is ignored for them, so a button would do nothing');
    });

    testWidgets('fits a narrow screen with a long store name', (tester) async {
      await pumpBanner(
        tester,
        showSwitchBack: true,
        canSwitch: true,
        terminalStore: 'Riverside Airport Branch Number Two',
        size: const Size(320, 480),
      );
      expect(find.byKey(switchBack), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'no overflow');
    });
  });

  testWidgets('an unpaired terminal has no store guard', (tester) async {
    final container = await pump(tester, deviceBound: false);
    await switchTo(tester, 'Store 2');
    expect(container.read(terminalStoreMismatchProvider), isNull);
  });

  chargeButtonTests();
}

// Charge button of the register's cart: disabled while the terminal's store differs from the selected one.
void chargeButtonTests() {
  testWidgets('the Charge button is disabled while the terminal store and selected store differ', (tester) async {
    SharedPreferences.setMockInitialValues({'app_language': 'en'});
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    StoreScopedReads.deviceStoreId = 1;
    final container = ProviderContainer(overrides: [
      cartProvider.overrideWith((ref) => CartNotifier(FakeCartService(), WaitingNumberService(), ref)),
      deviceRegisterProvider.overrideWith((ref) {
        final n = DeviceRegisterNotifier(_StubDeviceService());
        // ignore: invalid_use_of_protected_member
        n.state = const AsyncValue.data(
            DeviceRegisterContext(deviceBound: true, registerId: 10, storeId: 1, storeName: 'Store 1'));
        return n;
      }),
      myStoresProvider.overrideWith((ref) async => _stores),
      storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
      currentUserProvider.overrideWithValue(
          User(id: 7, email: 'o@k', fullName: 'O', roles: const ['OWNER'], permissions: kOwnerPermissions)),
    ]);
    addTearDown(container.dispose);
    final cartNotifier = container.read(cartProvider.notifier);
    await cartNotifier.addItem(CartItem(
        id: 'a', product: Product.sample().copyWith(price: 5), qty: 1, addedAt: 0));
    await container.read(myStoresProvider.future);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: Scaffold(body: SingleChildScrollView(child: Consumer(builder: (c, ref, _) {
          final cart = ref.watch(cartProvider);
          return CartTotals(cart: cart, notifier: cartNotifier);
        }))),
      ),
    ));
    await tester.pumpAndSettle();

    ElevatedButton charge() =>
        tester.widget<ElevatedButton>(find.byType(ElevatedButton).last); // the prominent Charge button
    expect(charge().onPressed, isNotNull, reason: 'terminal store = selected store');

    container.read(storeContextProvider.notifier).select(2);
    await tester.pumpAndSettle();
    expect(container.read(terminalStoreMismatchProvider), isNotNull);
    expect(charge().onPressed, isNull, reason: 'blocked until the stores match again');

    container.read(storeContextProvider.notifier).select(1);
    await tester.pumpAndSettle();
    expect(charge().onPressed, isNotNull);
  });
}
