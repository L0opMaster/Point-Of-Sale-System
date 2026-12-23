// Inventory & Catalog on the web: the item list and form (the opening-stock rule), stock levels, counts, suppliers, purchase orders and
// transfers - and the store each one reads or writes (top management: the App Bar's store or every store; a branch manager: their own).
import 'package:admin_panel_flutter_web/core/auth/auth_service.dart';
import 'package:admin_panel_flutter_web/core/auth/session_provider.dart';
import 'package:admin_panel_flutter_web/core/auth/session_store.dart';
import 'package:admin_panel_flutter_web/features/catalog/catalog_api.dart';
import 'package:admin_panel_flutter_web/features/shell/nav_registry.dart';
import 'package:admin_panel_flutter_web/features/shell/nav_state.dart';
import 'package:admin_panel_flutter_web/features/shell/web_shell.dart';
import 'package:admin_panel_flutter_web/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/admin_fixtures.dart' show lastBody, pickOption;
import 'support/fake_backend.dart';

const List<String> _catalog = ['CATALOG_ITEMS_VIEW', 'CATALOG_ITEMS_CREATE', 'CATALOG_ITEMS_EDIT', 'CATALOG_ITEMS_DELETE', 'CATALOG_CATEGORIES_VIEW',
  'CATALOG_CATEGORIES_CREATE', 'CATALOG_CATEGORIES_EDIT', 'CATALOG_MODIFIERS_VIEW', 'CATALOG_MODIFIERS_CREATE', 'CATALOG_MODIFIERS_EDIT', 'CATALOG_MODIFIERS_DELETE'];
const List<String> _inventory = ['INV_STOCK_LEVELS_VIEW', 'INV_PURCHASES_VIEW', 'INV_PURCHASES_CREATE', 'INV_PURCHASES_APPROVE', 'INV_PURCHASES_CANCEL',
  'INV_TRANSFERS_VIEW', 'INV_TRANSFERS_CREATE', 'INV_TRANSFERS_COMPLETE', 'INV_TRANSFERS_CANCEL', 'INV_COUNTS_VIEW', 'INV_COUNTS_START', 'INV_COUNTS_ENTER',
  'INV_COUNTS_POST', 'INV_SUPPLIERS_VIEW', 'INV_SUPPLIERS_MANAGE'];
const List<String> _all = [...ownerPermissions, ..._catalog, ..._inventory, 'INV_ADJUSTMENTS_STOCK_IN', 'COST_VIEW'];

const _products = {
  'content': [
    {'id': 1, 'sku': 'SKU-1', 'barcode': '111', 'nameEn': 'Rice 5kg', 'nameKm': 'អង្ករ', 'price': 10, 'cost': 6, 'categoryId': 1, 'categoryNameEn': 'Grocery',
      'trackInventory': true, 'purchasable': true, 'stock': 3, 'lowStockThreshold': 5, 'active': true, 'stockUnitCode': 'BAG'},
    {'id': 2, 'sku': 'SKU-2', 'barcode': '222', 'nameEn': 'Coffee', 'nameKm': 'កាហ្វេ', 'price': 2.5, 'cost': 1, 'categoryId': 2, 'categoryNameEn': 'Drinks',
      'trackInventory': false, 'purchasable': false, 'stock': 0, 'active': true},
  ],
  'last': true,
};

Map<String, Object> _routes({required List<String> permissions, required bool allStoresAccess, List<Map<String, Object>>? myStores}) => {
      ...backendRoutes(permissions: permissions, allStoresAccess: allStoresAccess),
      '/api/users/me/stores': myStores ?? [{'id': 1, 'name': 'Central'}, {'id': 2, 'name': 'Riverside'}],
      'GET /api/products': _products,
      'POST /api/products': {'id': 9, 'sku': 'NEW', 'nameEn': 'Beans'},
      'PUT /api/products/1': {'id': 1, 'sku': 'SKU-1', 'nameEn': 'Rice 5kg'},
      '/api/products/generate-sku': {'sku': 'SKU-777'},
      '/api/categories': [{'id': 1, 'nameEn': 'Grocery', 'nameKm': 'គ្រឿងទេស', 'active': true}, {'id': 2, 'nameEn': 'Drinks', 'nameKm': 'ភេសជ្ជៈ', 'active': true}],
      '/api/units': {'content': [{'id': 1, 'code': 'BAG', 'nameEn': 'Bag'}], 'last': true},
      'GET /api/modifiers/groups': [
        {'id': 4, 'nameEn': 'Size', 'nameKm': 'ទំហំ', 'required': true, 'options': [{'id': 41, 'nameEn': 'Large', 'nameKm': 'ធំ', 'priceDelta': 0.5}]},
      ],
      '/api/modifiers/groups/4/options': {'id': 42},
      '/api/inventory/stocks': [
        {'productId': 1, 'productNameEn': 'Rice 5kg', 'productCode': 'SKU-1', 'quantity': 3, 'lowStockThreshold': 5, 'unitCost': 6, 'totalValue': 18, 'storeId': 1, 'storeName': 'Central'},
        {'productId': 1, 'productNameEn': 'Rice 5kg', 'productCode': 'SKU-1', 'quantity': 0, 'lowStockThreshold': 5, 'storeId': 2, 'storeName': 'Riverside'},
      ],
      '/api/suppliers': [{'id': 7, 'name': 'Mekong Foods', 'phone': '012', 'active': true}],
      'GET /api/purchase-orders': [
        {'id': 30, 'referenceNumber': 'PO-30', 'supplierName': 'Mekong Foods', 'storeId': 1, 'storeName': 'Central', 'status': 'DRAFT', 'totalAmount': 60, 'lines': [{'productId': 1}]},
        {'id': 31, 'referenceNumber': 'PO-31', 'supplierName': 'Mekong Foods', 'storeId': 2, 'storeName': 'Riverside', 'status': 'SUBMITTED', 'lines': <Object>[]},
      ],
      'POST /api/purchase-orders': {'id': 32, 'referenceNumber': 'PO-32'},
      '/api/purchase-orders/30/submit': {'id': 30},
      'GET /api/inventory/transfers': [
        {'id': 50, 'transferNumber': 'TR-50', 'fromStoreId': 1, 'fromStoreName': 'Central', 'toStoreId': 2, 'toStoreName': 'Riverside', 'status': 'DRAFT',
          'lines': [{'productId': 1, 'productNameEn': 'Rice 5kg', 'quantity': 2}]},
      ],
      'POST /api/inventory/transfers': {'id': 51},
      '/api/inventory/transfers/50/complete': {'id': 50},
      '/api/stores/destinations': [{'id': 1, 'name': 'Central'}, {'id': 2, 'name': 'Riverside'}],
      'GET /api/inventory/counts': [
        {'snapshotId': 81, 'productId': 1, 'productNameEn': 'Rice 5kg', 'expectedQuantity': 3},
        {'snapshotId': 82, 'productId': 3, 'productNameEn': 'Sugar', 'expectedQuantity': 4, 'countedQuantity': 3, 'varianceQuantity': -1, 'countStatus': 'COUNTED'},
      ],
      'POST /api/inventory/counts/entry': <String, Object>{},
      'POST /api/inventory/counts/post': <String, Object>{},
    };

/// The panel at [route], signed in with [permissions]: top management by default (on [store], or every store), a branch manager with
/// [allStoresAccess] false.
Future<FakeBackend> _pump(WidgetTester tester, String route,
    {List<String> permissions = _all, bool allStoresAccess = true, int? store, List<Map<String, Object>>? myStores, Map<String, Object> extra = const {}}) async {
  SharedPreferences.setMockInitialValues({if (store != null) 'admin_active_store_1': '$store'});
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final backend = FakeBackend({..._routes(permissions: permissions, allStoresAccess: allStoresAccess, myStores: myStores), ...extra});
  final store0 = MemorySessionStore(SavedSession(validToken, userJson(permissions: permissions, allStoresAccess: allStoresAccess)));
  await tester.pumpWidget(ProviderScope(overrides: [authServiceProvider.overrideWithValue(authWith(backend, store0))], child: const AdminPanelApp()));
  await tester.pumpAndSettle();
  ProviderScope.containerOf(tester.element(find.byType(WebShell))).read(currentRouteProvider.notifier).state = route;
  await tester.pumpAndSettle();
  return backend;
}

Map<String, dynamic> _q(FakeBackend b, String path) => b.to(path).last.queryParameters;

AdminUser _user(List<String> p) => AdminUser(id: 1, email: 'u@k', fullName: 'U', roles: const [], permissions: p);

void main() {
  test('opening stock: INV_ADJUSTMENTS_STOCK_IN - nothing else, not the retired INVENTORY_ADJUST', () {
    expect(CatalogAccess.canWriteOpeningStock(_user(['INV_ADJUSTMENTS_STOCK_IN'])), isTrue);
    expect(CatalogAccess.canWriteOpeningStock(_user(['INVENTORY_ADJUST'])), isFalse);
    expect(CatalogAccess.canWriteOpeningStock(_user(['CATALOG_ITEMS_CREATE', 'INV_ADJUSTMENTS_CREATE', 'PRODUCT_MANAGE'])), isFalse);
  });

  group('Items', () {
    testWidgets('a wide table: SKU, name, category, price, cost, current stock with its level', (tester) async {
      await _pump(tester, 'items');
      for (final c in ['SKU', 'Name', 'Category', 'Price', 'Cost', 'Current stock', 'Status']) {
        expect(find.text(c), findsOneWidget, reason: c);
      }
      expect(find.text('SKU-1'), findsOneWidget);
      expect(find.text('Grocery'), findsOneWidget);
      expect(find.text('3 BAG'), findsOneWidget);
      expect(find.text('Low'), findsOneWidget);
      expect(find.text('Not tracked'), findsOneWidget, reason: 'Coffee');
    });

    testWidgets('the stock column follows the store: every store, the picked one, a branch manager\'s own', (tester) async {
      var b = await _pump(tester, 'items');
      expect(_q(b, '/api/products').containsKey('storeId'), isFalse, reason: 'All stores: every store added up');
      b = await _pump(tester, 'items', store: 2);
      expect(_q(b, '/api/products')['storeId'], 2);
      b = await _pump(tester, 'items', allStoresAccess: false, myStores: [{'id': 1, 'name': 'Central'}]);
      expect(_q(b, '/api/products').containsKey('storeId'), isFalse, reason: 'the server answers with their own store');
    });
  });

  group('Item form', () {
    testWidgets('two panes: basic information left, pricing / units / inventory right', (tester) async {
      await _pump(tester, NavRegistry.productForm);
      final basic = tester.getTopLeft(find.text('Basic information'));
      final pricing = tester.getTopLeft(find.text('Pricing'));
      expect(pricing.dx, greaterThan(basic.dx + 400));
      expect((pricing.dy - basic.dy).abs(), lessThan(5));
    });

    testWidgets('with the stock-in right a new item takes opening stock, into the picked store', (tester) async {
      final b = await _pump(tester, NavRegistry.productForm, store: 2);
      await tester.enterText(find.byKey(const ValueKey('product-name-en')), 'Beans');
      await tester.enterText(find.byKey(const ValueKey('product-name-km')), 'សណ្តែក');
      await tester.tap(find.byKey(const ValueKey('product-generate-sku')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('product-barcode')), '333');
      await pickOption(tester, find.byType(DropdownButtonFormField<int>).first, 'Grocery');
      await tester.enterText(find.byKey(const ValueKey('product-price')), '4');
      await tester.ensureVisible(find.byKey(const ValueKey('product-track')));
      await tester.tap(find.byKey(const ValueKey('product-track')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('product-initial-stock')), findsOneWidget);
      expect(find.text('Store: Riverside'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('product-initial-stock')), '12');
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      final body = lastBody(b, 'POST', '/api/products');
      expect((body['sku'], body['initialStock'], body['storeId'], body['trackInventory']), ('SKU-777', 12.0, 2, true));
    });

    testWidgets('without the stock-in right there is no opening stock at all', (tester) async {
      final b = await _pump(tester, NavRegistry.productForm, permissions: [...ownerPermissions, ..._catalog]);
      await tester.ensureVisible(find.byKey(const ValueKey('product-track')));
      await tester.tap(find.byKey(const ValueKey('product-track')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('product-initial-stock')), findsNothing);
      expect(find.byKey(const ValueKey('product-no-opening-stock')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('product-name-en')), 'Beans');
      await tester.enterText(find.byKey(const ValueKey('product-name-km')), 'សណ្តែក');
      await tester.enterText(find.byKey(const ValueKey('product-sku')), 'B-1');
      await tester.enterText(find.byKey(const ValueKey('product-barcode')), '333');
      await pickOption(tester, find.byType(DropdownButtonFormField<int>).first, 'Grocery');
      await tester.enterText(find.byKey(const ValueKey('product-price')), '4');
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      final body = lastBody(b, 'POST', '/api/products');
      expect(body['initialStock'], 0);
      expect(body['cost'], isNull);
      expect(body.containsKey('storeId'), isFalse);
    });

    testWidgets('opening stock on "All stores" is refused until a store is picked: never a guessed store', (tester) async {
      final b = await _pump(tester, NavRegistry.productForm);
      await tester.enterText(find.byKey(const ValueKey('product-name-en')), 'Beans');
      await tester.enterText(find.byKey(const ValueKey('product-name-km')), 'សណ្តែក');
      await tester.enterText(find.byKey(const ValueKey('product-sku')), 'B-1');
      await tester.enterText(find.byKey(const ValueKey('product-barcode')), '333');
      await pickOption(tester, find.byType(DropdownButtonFormField<int>).first, 'Grocery');
      await tester.enterText(find.byKey(const ValueKey('product-price')), '4');
      await tester.ensureVisible(find.byKey(const ValueKey('product-track')));
      await tester.tap(find.byKey(const ValueKey('product-track')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('inventory-pick-store')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('product-initial-stock')), '12');
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('form-error')), findsOneWidget);
      expect(b.requests.where((r) => r.method == 'POST' && r.path == '/api/products'), isEmpty);
    });

    testWidgets('editing shows the stock and the cost read-only and keeps the cost on record', (tester) async {
      final b = await _pump(tester, 'items');
      await tester.tap(find.byKey(const ValueKey('item-edit-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('product-stock-readonly')), findsOneWidget);
      expect(find.byKey(const ValueKey('product-cost-readonly')), findsOneWidget);
      expect(find.byKey(const ValueKey('product-initial-stock')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      final body = lastBody(b, 'PUT', '/api/products/1');
      expect((body['cost'], body['initialStock'], body.containsKey('storeId')), (6.0, 0.0, false));
    });

    testWidgets('Adjust cost dialog calls PUT /api/products/{id}/cost when permitted', (tester) async {
      final b = await _pump(
        tester,
        'items',
        permissions: const [..._all, 'CATALOG_ITEMS_COST_ADJUST'],
        extra: {
          'PUT /api/products/1/cost': {
            'id': 1,
            'sku': 'SKU-1',
            'barcode': '111',
            'nameEn': 'Rice 5kg',
            'nameKm': 'អង្ករ',
            'price': 10,
            'cost': 7.5,
            'categoryId': 1,
          },
        },
      );
      await tester.tap(find.byKey(const ValueKey('item-edit-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('product-adjust-cost')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('adjust-cost-input')), '7.50');
      await tester.enterText(find.byKey(const ValueKey('adjust-cost-reason')), 'Supplier increase');
      await tester.tap(find.byKey(const ValueKey('adjust-cost-confirm')));
      await tester.pumpAndSettle();
      final body = lastBody(b, 'PUT', '/api/products/1/cost');
      expect(body, {'newCost': 7.5, 'reason': 'Supplier increase'});
    });
  });

  group('Stock levels', () {
    testWidgets('every store with a Store column; the picked store; a branch manager\'s own without asking', (tester) async {
      var b = await _pump(tester, 'inventory');
      expect(_q(b, '/api/inventory/stocks'), {'allStores': true});
      expect(find.text('Store'), findsOneWidget);
      expect(find.textContaining('1 low · 1 out'), findsOneWidget);

      b = await _pump(tester, 'inventory', store: 1);
      expect(_q(b, '/api/inventory/stocks'), {'storeId': 1});
      expect(find.text('Store'), findsNothing);

      b = await _pump(tester, 'inventory', allStoresAccess: false, myStores: [{'id': 1, 'name': 'Central'}]);
      expect(_q(b, '/api/inventory/stocks'), isEmpty, reason: 'nothing is sent: the server picks their store');
      expect(find.byKey(const ValueKey('store-switcher')), findsNothing);
    });
  });

  group('Purchase orders', () {
    testWidgets('scoped like the stock, with the transitions each status and right allow', (tester) async {
      var b = await _pump(tester, 'purchase-orders');
      expect(_q(b, '/api/purchase-orders'), isEmpty, reason: 'every store: no store named (the list has no all-stores flag)');
      expect(find.byKey(const ValueKey('po-submit-30')), findsOneWidget);
      expect(find.byKey(const ValueKey('po-cancel-30')), findsOneWidget);
      expect(find.byKey(const ValueKey('po-approve-31')), findsOneWidget);
      expect(find.text('Store'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('po-submit-30')));
      await tester.pumpAndSettle();
      expect(b.to('/api/purchase-orders/30/submit'), hasLength(1));

      b = await _pump(tester, 'purchase-orders', store: 2);
      expect(_q(b, '/api/purchase-orders'), {'storeId': 2});

      b = await _pump(tester, 'purchase-orders', permissions: [...ownerPermissions, 'INV_PURCHASES_VIEW'], allStoresAccess: false, myStores: [{'id': 1, 'name': 'Central'}]);
      expect(_q(b, '/api/purchase-orders'), isEmpty);
      expect(find.byKey(const ValueKey('po-submit-30')), findsNothing, reason: 'no create right');
      expect(find.byKey(const ValueKey('po-new')), findsNothing);
    });

    testWidgets('a new order: suppliers from the shared read, lines from the catalogue, saved for the picked store', (tester) async {
      final b = await _pump(tester, NavRegistry.purchaseOrderForm, permissions: [...ownerPermissions, 'INV_PURCHASES_VIEW', 'INV_PURCHASES_CREATE', 'CATALOG_ITEMS_VIEW'], store: 1);
      expect(b.to('/api/suppliers'), isNotEmpty, reason: 'readable with INV_PURCHASES_VIEW alone');
      await pickOption(tester, find.byType(DropdownButtonFormField<int>).first, 'Mekong Foods');
      await tester.enterText(find.byKey(const ValueKey('line-picker-field')), 'rice');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rice 5kg · SKU-1').last);
      await tester.pumpAndSettle();
      expect(find.text('Coffee · SKU-2'), findsNothing, reason: 'not purchasable');
      await tester.enterText(find.byKey(const ValueKey('line-qty-1')), '10');
      await tester.pump();
      expect(find.text(r'Subtotal $60.00'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      final body = lastBody(b, 'POST', '/api/purchase-orders');
      expect((body['supplierId'], body['storeId']), (7, 1));
      expect(body['lines'], [{'productId': 1, 'quantity': 10.0, 'unitCost': 6.0}]);
    });

    testWidgets('on "All stores" the order asks for a store instead of guessing one', (tester) async {
      final b = await _pump(tester, NavRegistry.purchaseOrderForm);
      expect(find.byKey(const ValueKey('inventory-pick-store')), findsOneWidget);
      await pickOption(tester, find.byType(DropdownButtonFormField<int>).first, 'Mekong Foods');
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('form-error')), findsOneWidget);
      expect(b.requests.where((r) => r.method == 'POST' && r.path == '/api/purchase-orders'), isEmpty);
    });

    testWidgets('the supplier list opens from the menu for a purchase viewer (the shared read)', (tester) async {
      await _pump(tester, 'suppliers', permissions: [...ownerPermissions, 'INV_PURCHASES_VIEW']);
      expect(NavRegistry.entryOf('suppliers')!.visibleTo(_user(['INV_PURCHASES_VIEW'])), isTrue);
      expect(find.byKey(const ValueKey('suppliers-table')), findsOneWidget);
      expect(find.byKey(const ValueKey('suppliers-add')), findsNothing, reason: 'reading is not managing');
    });
  });

  group('Transfers', () {
    testWidgets('a list with Complete on an open transfer', (tester) async {
      final b = await _pump(tester, 'transfer-orders');
      expect(_q(b, '/api/inventory/transfers'), {'allStores': true});
      await tester.tap(find.byKey(const ValueKey('transfer-complete-50')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('transfer-complete-confirm')));
      await tester.pumpAndSettle();
      expect(b.to('/api/inventory/transfers/50/complete'), hasLength(1));
    });

    testWidgets('a branch manager sends from their own store only, to a store of the destinations list', (tester) async {
      final b = await _pump(tester, NavRegistry.transferForm,
          permissions: [...ownerPermissions, 'INV_TRANSFERS_VIEW', 'INV_TRANSFERS_CREATE', 'CATALOG_ITEMS_VIEW'], allStoresAccess: false, myStores: [{'id': 1, 'name': 'Central'}]);
      expect(find.byKey(const ValueKey('transfer-from-locked')), findsOneWidget);
      expect(b.to('/api/stores/destinations'), isNotEmpty);
      await tester.enterText(find.byKey(const ValueKey('line-picker-field')), 'rice');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rice 5kg · SKU-1').last);
      await tester.pumpAndSettle();
      await pickOption(tester, find.byType(DropdownButtonFormField<int>).first, 'Riverside');
      expect(find.text('Central'), findsWidgets, reason: 'the locked source');
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      final body = lastBody(b, 'POST', '/api/inventory/transfers');
      expect((body['fromStoreId'], body['toStoreId']), (1, 2));
      expect(body['lines'], [{'productId': 1, 'quantity': 1.0}]);
    });
  });

  group('Stock counts', () {
    testWidgets('one store: top management on "All stores" are asked to pick one', (tester) async {
      final b = await _pump(tester, 'inventory-counts');
      expect(find.byKey(const ValueKey('count-needs-store')), findsOneWidget);
      expect(b.to('/api/inventory/counts'), isEmpty);
    });

    testWidgets('a branch manager counts their own store: enter a line, then post', (tester) async {
      final b = await _pump(tester, 'inventory-counts', allStoresAccess: false, myStores: [{'id': 1, 'name': 'Central'}]);
      expect(_q(b, '/api/inventory/counts')['storeId'], 1);
      expect(find.text('Store: Central'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('count-enter-1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('count-entry-field')), '2');
      await tester.tap(find.byKey(const ValueKey('count-entry-save')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'POST', '/api/inventory/counts/entry'), {'snapshotDate': _q(b, '/api/inventory/counts')['date'], 'storeId': 1, 'snapshotId': 81, 'countedQuantity': 2.0});

      await tester.tap(find.byKey(const ValueKey('count-post')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('count-post-confirm')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'POST', '/api/inventory/counts/post')['storeId'], 1);
    });

    testWidgets('a branch manager with several stores picks among theirs only', (tester) async {
      final b = await _pump(tester, 'inventory-counts', allStoresAccess: false, myStores: [{'id': 1, 'name': 'Central'}, {'id': 3, 'name': 'Airport'}]);
      expect(find.byKey(const ValueKey('count-needs-store')), findsOneWidget);
      await pickOption(tester, find.byKey(const ValueKey('inventory-own-store')), 'Airport');
      expect(_q(b, '/api/inventory/counts')['storeId'], 3);
      expect(find.text('Riverside'), findsNothing, reason: 'never a store that is not theirs');
    });
  });

  group('Categories and modifiers', () {
    testWidgets('categories: a table and a two-column dialog', (tester) async {
      final b = await _pump(tester, 'categories', extra: {'POST /api/categories': {'id': 3}});
      expect(find.byKey(const ValueKey('categories-table')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('categories-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('category-name-en')), 'Snacks');
      await tester.enterText(find.byKey(const ValueKey('category-name-km')), 'អាហារសម្រន់');
      await tester.tap(find.byKey(const ValueKey('category-save')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'POST', '/api/categories'), {'nameEn': 'Snacks', 'nameKm': 'អាហារសម្រន់', 'parentId': null, 'active': true});
    });

    testWidgets('modifiers: groups on the left, the selected group\'s options on the right; an option is added to its group', (tester) async {
      final b = await _pump(tester, 'modifiers');
      expect(find.byKey(const ValueKey('modifier-group-4')), findsOneWidget);
      expect(find.byKey(const ValueKey('modifier-options-table')), findsOneWidget);
      expect(find.text('Large'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Large')).dx, greaterThan(tester.getTopLeft(find.byKey(const ValueKey('modifier-group-4'))).dx + 300));
      await tester.tap(find.byKey(const ValueKey('modifier-add-option')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('option-name-en')), 'Small');
      await tester.enterText(find.byKey(const ValueKey('option-name-km')), 'តូច');
      await tester.enterText(find.byKey(const ValueKey('option-price')), '-0.25');
      await tester.tap(find.byKey(const ValueKey('option-save')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'POST', '/api/modifiers/groups/4/options'), {'nameEn': 'Small', 'nameKm': 'តូច', 'priceDelta': -0.25, 'active': true, 'displayOrder': 0});
    });
  });
}
