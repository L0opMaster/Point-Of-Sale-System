// Phase 2 of "All stores" for inventory: the filter bar on History, Purchase Orders, Transfers, Production, Daily Purchases and the
// Summary. "All stores" is a read-only consolidated view; a branch manager gets no bar and keeps their own store's data.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/permitted_store.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/my_stores_provider.dart';
import 'package:frontend_flutter_pos/features/inventory/models/inventory_models.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/daily_purchases_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/inventory_history_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/inventory_summary_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/productions_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/purchase_orders_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/transfer_orders_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/services/inventory_all_stores_service.dart';
import 'package:frontend_flutter_pos/features/inventory/services/inventory_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_pos/features/reports/models/report_models.dart';
import 'package:frontend_flutter_pos/features/reports/services/report_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inventory_all_stores_fake.dart';
import 'fixtures/role_permissions.dart';
import 'inventory_store_support.dart';
import 'test_l10n_helper.dart';

final _l10n = AppLocalizationsEn();

const _stores = [PermittedStore(id: 1, name: 'Store 1'), PermittedStore(id: 2, name: 'Store 2')];
const _king = User(id: 7, email: 'king@k', fullName: 'King', roles: ['OWNER'], permissions: kOwnerPermissions);
const _manager = User(id: 8, email: 'mgr@k', fullName: 'Mgr', roles: ['MANAGER'], permissions: kManagerPermissions);

/// The single-store services a branch manager (or a king on a specific store) still uses.
class _Single implements InventoryService {
  final List<String> calls = [];

  @override
  Future<List<StockMovementEntry>> getMovements({int? productId, required int storeId}) async {
    calls.add('movements:$storeId');
    return const [];
  }

  @override
  Future<List<TransferOrder>> getTransferOrders() async {
    calls.add('transfers:own');
    return const [];
  }

  @override
  Future<List<PurchaseOrder>> getPurchaseOrders() async {
    calls.add('purchaseOrders:own');
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Reports implements ReportService {
  final List<String> calls = [];

  @override
  Future<PurchaseSummaryReport> purchaseSummary({required String from, required String to}) async {
    calls.add('purchaseSummary:own');
    return const PurchaseSummaryReport();
  }

  @override
  Future<List<StockMovementRow>> stockMovements({required String from, required String to}) async {
    calls.add('stockMovements:own');
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Setup {
  _Setup(this.user) : all = FakeAllStores(), single = _Single(), reports = _Reports();
  final User user;
  final FakeAllStores all;
  final _Single single;
  final _Reports reports;

  List<Override> get overrides => [
        if (user.roles.contains('OWNER')) storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
        currentUserProvider.overrideWith((ref) => user),
        myStoresProvider.overrideWith((ref) async => _stores),
        inventoryServiceProvider.overrideWithValue(single),
        inventoryAllStoresServiceProvider.overrideWithValue(all),
        reportServiceProvider.overrideWithValue(reports),
        productServiceProvider.overrideWithValue(DemoProductService()),
        ...trustedStore(storeId: 2, storeName: 'Store 2').skip(1), // the device answer; the user is set above
      ];
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pump(WidgetTester tester, Widget screen, _Setup setup) async {
  tester.view.physicalSize = const Size(1200, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: setup.overrides,
    child: MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: screen,
    ),
  ));
  await _settle(tester);
}

Future<void> _chooseAll(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('inventory-store-filter')));
  await _settle(tester);
  await tester.tap(find.byKey(const ValueKey('inventory-store-filter-all')).last);
  await _settle(tester);
}

bool _disabled(WidgetTester tester, Finder finder) {
  final w = tester.widget(finder.first);
  if (w is ElevatedButton) return w.onPressed == null;
  if (w is FloatingActionButton) return w.onPressed == null;
  throw StateError('not a button: $w');
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  group('Stock History', () {
    testWidgets('a king: All stores lists every store\'s movements with the store name', (tester) async {
      final s = _Setup(_king);
      await _pump(tester, const InventoryHistoryScreen(), s);
      expect(find.byKey(const ValueKey('inventory-store-filter-bar')), findsOneWidget);
      await _chooseAll(tester);
      expect(s.all.calls, contains('movements:all'));
      expect(find.textContaining('Store 1'), findsWidgets);
      expect(find.textContaining('Store 2'), findsWidgets);
      expect(find.byKey(const ValueKey('inventory-all-stores-banner')), findsOneWidget);
    });

    testWidgets('a branch manager: no bar, their own store only', (tester) async {
      final s = _Setup(_manager);
      await _pump(tester, const InventoryHistoryScreen(), s);
      expect(find.byKey(const ValueKey('inventory-store-filter-bar')), findsNothing);
      expect(s.single.calls, ['movements:2']);
      expect(s.all.calls, isEmpty);
    });
  });

  group('Purchase Orders', () {
    testWidgets('a king: All stores is read only - New is disabled and an order has no actions menu', (tester) async {
      final s = _Setup(_king);
      await _pump(tester, const PurchaseOrdersScreen(), s);
      await _chooseAll(tester);
      expect(s.all.calls, contains('purchaseOrders:all'));
      expect(find.text('PO-9'), findsWidgets);
      expect(_disabled(tester, find.widgetWithText(ElevatedButton, _l10n.purchaseOrdersNewButton)), isTrue);
      // the order's own actions menu (approve / receive / cancel) is switched off
      final menus = tester.widgetList<PopupMenuButton<String>>(find.byType(PopupMenuButton<String>)).where((m) => !m.enabled);
      expect(menus, isNotEmpty);
    });

    testWidgets('a branch manager: their own list, New enabled', (tester) async {
      final s = _Setup(_manager);
      await _pump(tester, const PurchaseOrdersScreen(), s);
      expect(find.byKey(const ValueKey('inventory-store-filter-bar')), findsNothing);
      expect(s.single.calls, contains('purchaseOrders:own'));
      expect(s.all.calls, isEmpty);
    });
  });

  group('Stock Transfers', () {
    testWidgets('a king: the picked store filters; All stores is read only', (tester) async {
      final s = _Setup(_king);
      await _pump(tester, const TransferOrdersScreen(), s);
      expect(s.all.calls.where((c) => c.startsWith('transfers:') && c != 'transfers:all'), isNotEmpty, reason: 'a store, not "own"');
      expect(s.single.calls, isEmpty);
      await _chooseAll(tester);
      expect(s.all.calls, contains('transfers:all'));
      expect(find.text('TR-5'), findsWidgets);
      expect(_disabled(tester, find.widgetWithText(ElevatedButton, _l10n.transferOrdersNewButton)), isTrue);
    });

    testWidgets('a branch manager: the existing list, no bar', (tester) async {
      final s = _Setup(_manager);
      await _pump(tester, const TransferOrdersScreen(), s);
      expect(find.byKey(const ValueKey('inventory-store-filter-bar')), findsNothing);
      expect(s.single.calls, ['transfers:own']);
      expect(s.all.calls, isEmpty);
    });
  });

  group('Production', () {
    testWidgets('a king: All stores lists every store\'s orders, read only', (tester) async {
      final s = _Setup(_king);
      await _pump(tester, const ProductionsScreen(), s);
      await _chooseAll(tester);
      expect(s.all.calls, contains('production:all'));
      expect(find.text('PRD-3'), findsWidgets);
      expect(_disabled(tester, find.widgetWithText(ElevatedButton, _l10n.productionsNewOrderButton)), isTrue);
    });
  });

  group('Daily Purchases', () {
    testWidgets('a king: a store filters; All stores lists every store and switches adding off', (tester) async {
      final s = _Setup(_king);
      await _pump(tester, const DailyPurchasesScreen(), s);
      expect(s.all.calls.where((c) => c.startsWith('daily:') && c != 'daily:all'), isNotEmpty);
      expect(_disabled(tester, find.byType(FloatingActionButton)), isFalse);
      await _chooseAll(tester);
      expect(s.all.calls, contains('daily:all'));
      expect(find.text('Ice'), findsWidgets);
      expect(_disabled(tester, find.byType(FloatingActionButton)), isTrue);
    });
  });

  group('Stock Summary', () {
    testWidgets('a king: All stores reads the purchase summary and movement totals for every store', (tester) async {
      final s = _Setup(_king);
      await _pump(tester, const InventorySummaryScreen(), s);
      await _chooseAll(tester);
      expect(s.all.calls, containsAll(['purchaseSummary:all', 'stockMovementRows:all']));
    });

    testWidgets('a branch manager: the normal reports, no bar', (tester) async {
      final s = _Setup(_manager);
      await _pump(tester, const InventorySummaryScreen(), s);
      expect(find.byKey(const ValueKey('inventory-store-filter-bar')), findsNothing);
      expect(s.reports.calls, containsAll(['purchaseSummary:own', 'stockMovements:own']));
      expect(s.all.calls, isEmpty);
    });
  });
}
