// The rest of Inventory & Catalog on the web: receiving goods against a purchase order, stock adjustments, productions, the inventory
// insights (history, valuation, daily purchases, summary) and the Units / Discounts setup - and the store each one reads or writes (top
// management: the App Bar's store or every store; a branch manager: their own).
import 'package:admin_panel_flutter_web/core/auth/auth_service.dart';
import 'package:admin_panel_flutter_web/core/auth/session_provider.dart';
import 'package:admin_panel_flutter_web/core/auth/session_store.dart';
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

const List<String> _inventory = ['INV_STOCK_LEVELS_VIEW', 'INV_PURCHASES_VIEW', 'INV_PURCHASES_RECEIVE', 'INV_ADJUSTMENTS_VIEW', 'INV_ADJUSTMENTS_CREATE',
  'INV_PRODUCTION_VIEW', 'INV_PRODUCTION_CREATE', 'INV_PRODUCTION_START', 'INV_PRODUCTION_COMPLETE', 'INV_PRODUCTION_CANCEL', 'INV_HISTORY_VIEW',
  'INV_VALUATION_VIEW', 'INV_DAILY_PURCHASE_VIEW', 'CATALOG_ITEMS_VIEW', 'CATALOG_UNITS_VIEW', 'CATALOG_UNITS_CREATE', 'CATALOG_UNITS_EDIT',
  'CATALOG_DISCOUNTS_VIEW', 'CATALOG_DISCOUNTS_CREATE', 'CATALOG_DISCOUNTS_EDIT', 'CATALOG_DISCOUNTS_DELETE', 'COST_VIEW'];
const List<String> _all = [...ownerPermissions, ..._inventory];

Map<String, Object> _routes({required List<String> permissions, required bool allStoresAccess, List<Map<String, Object>>? myStores}) => {
      ...backendRoutes(permissions: permissions, allStoresAccess: allStoresAccess),
      '/api/users/me/stores': myStores ?? [{'id': 1, 'name': 'Central'}, {'id': 2, 'name': 'Riverside'}],
      'GET /api/products': {
        'content': [
          {'id': 1, 'sku': 'SKU-1', 'barcode': '111', 'nameEn': 'Rice 5kg', 'price': 10, 'cost': 6, 'trackInventory': true, 'purchasable': true, 'active': true},
          {'id': 2, 'sku': 'SKU-2', 'barcode': '222', 'nameEn': 'Coffee', 'price': 2.5, 'trackInventory': false, 'active': true},
        ],
        'last': true,
      },
      '/api/suppliers': <Object>[],
      '/api/inventory/stocks': <Object>[],
      'GET /api/purchase-orders': [
        {'id': 40, 'referenceNumber': 'PO-40', 'supplierName': 'Mekong Foods', 'storeId': 2, 'storeName': 'Riverside', 'status': 'APPROVED', 'lines': [
          {'id': 401, 'productId': 1, 'productNameEn': 'Rice 5kg', 'quantity': 10, 'receivedQuantity': 4, 'unitCost': 6},
          {'id': 402, 'productId': 3, 'productNameEn': 'Sugar', 'quantity': 2, 'receivedQuantity': 2, 'unitCost': 1},
        ]},
        {'id': 41, 'referenceNumber': 'PO-41', 'supplierName': 'Mekong Foods', 'storeId': 1, 'status': 'DRAFT', 'lines': <Object>[]},
      ],
      'POST /api/goods-receipts': {'id': 9, 'referenceNumber': 'GRN-9'},
      '/api/inventory/movements': [
        {'id': 1, 'productId': 1, 'productNameEn': 'Rice 5kg', 'storeId': 1, 'storeName': 'Central', 'movementType': 'SALE', 'quantity': -2, 'createdAt': '2026-10-28T10:00:00Z'},
        {'id': 2, 'productId': 1, 'productNameEn': 'Rice 5kg', 'storeId': 1, 'storeName': 'Central', 'movementType': 'ADJUSTMENT', 'quantity': 5, 'reason': 'Found', 'createdBy': 'owner', 'createdAt': '2026-10-28T11:00:00Z'},
        {'id': 3, 'productId': 3, 'productNameEn': 'Sugar', 'storeId': 2, 'storeName': 'Riverside', 'movementType': 'STOCK_IN', 'quantity': 3, 'createdAt': '2026-10-27T09:00:00Z'},
      ],
      'POST /api/inventory/stocks/adjust': {'productId': 1},
      'GET /api/production/orders': [
        {'id': 60, 'orderNumber': 'PR-60', 'recipeName': 'Bread', 'storeId': 1, 'storeName': 'Central', 'status': 'DRAFT', 'plannedQuantity': 10},
        {'id': 61, 'orderNumber': 'PR-61', 'recipeName': 'Bread', 'storeId': 2, 'storeName': 'Riverside', 'status': 'IN_PROGRESS', 'plannedQuantity': 5},
      ],
      '/api/production/recipes': [
        {'id': 5, 'name': 'Bread', 'outputProductNameEn': 'Bread loaf', 'outputQuantity': 10, 'active': true,
          'lines': [{'componentProductId': 1, 'componentProductNameEn': 'Flour', 'componentQuantity': 2, 'componentStockUnitCode': 'KG'}]},
      ],
      'POST /api/production/orders': {'id': 62},
      '/api/production/orders/check-availability': {'available': false, 'components': [{'productNameEn': 'Flour', 'required': 6, 'onHand': 4, 'sufficient': false}]},
      '/api/production/orders/60/start': {'id': 60},
      '/api/production/orders/61/complete': {'id': 61},
      '/api/inventory/valuation': {'totalValue': 18, 'items': [
        {'productId': 1, 'productNameEn': 'Rice 5kg', 'productCode': 'SKU-1', 'quantity': 3, 'unitCost': 6, 'totalValue': 18, 'storeId': 1, 'storeName': 'Central'},
      ]},
      '/api/daily-purchases': [
        {'id': 70, 'purchaseDate': '2026-10-28', 'itemName': 'Ice', 'quantity': 2, 'unit': 'bag', 'unitPrice': 1.5, 'totalPrice': 3, 'storeName': 'Central'},
        {'id': 71, 'purchaseDate': '2026-10-27', 'itemName': 'Gas', 'quantity': 1, 'unitPrice': 20, 'totalPrice': 20, 'companyWide': true},
      ],
      '/api/reports/purchase-summary': {
        'totals': {'purchaseOrders': 3, 'goodsReceipts': 2, 'orderedValue': 120, 'receivedValue': 80},
        'rows': [{'date': '2026-10-28', 'purchaseOrders': 3, 'goodsReceipts': 2, 'orderedValue': 120, 'receivedValue': 80}],
      },
      '/api/reports/stock-movements': [
        {'productId': 1, 'movementType': 'SALE', 'quantity': -2},
        {'productId': 1, 'movementType': 'GRN', 'quantity': 10},
      ],
      'GET /api/units': {'content': [
        {'id': 1, 'code': 'BAG', 'nameEn': 'Bag', 'nameKm': 'បាវ', 'symbol': 'bag', 'baseUnitGroup': 'COUNT', 'baseUnit': true, 'active': true, 'usageCount': 3},
      ], 'last': true},
      'POST /api/units': {'id': 2},
      '/api/units/1/status': {'id': 1},
      'GET /api/discounts': [
        {'id': 1, 'nameEn': 'Staff', 'discountType': 'PERCENT', 'discountValue': 10, 'active': true},
        {'id': 2, 'nameEn': 'Voucher', 'discountType': 'FIXED', 'discountValue': 5, 'active': true},
      ],
      'POST /api/discounts': {'id': 3},
      'DELETE /api/discounts/2': <String, Object>{},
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

String? _text(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key))).data;

Future<void> _addRice(WidgetTester tester) async {
  await tester.enterText(find.byKey(const ValueKey('line-picker-field')), 'rice');
  await tester.pumpAndSettle();
  await tester.tap(find.text('Rice 5kg · SKU-1').last);
  await tester.pumpAndSettle();
}

void main() {
  group('Receiving goods', () {
    testWidgets('Receive on an approved order: what is still open, posted against the order line, into the order\'s store', (tester) async {
      final b = await _pump(tester, 'purchase-orders');
      expect(find.byKey(const ValueKey('po-receive-40')), findsOneWidget);
      expect(find.byKey(const ValueKey('po-receive-41')), findsNothing, reason: 'a draft has nothing to receive yet');

      await tester.tap(find.byKey(const ValueKey('po-receive-40')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('receive-table')), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const ValueKey('receive-qty-401'))).controller!.text, '6', reason: '10 ordered, 4 received');
      expect(tester.widget<TextField>(find.byKey(const ValueKey('receive-qty-402'))).enabled, isFalse, reason: 'fully received');

      await tester.enterText(find.byKey(const ValueKey('receive-qty-401')), '7');
      await tester.tap(find.byKey(const ValueKey('receive-post')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('receive-error')), findsOneWidget, reason: 'more than is still open');
      expect(b.to('/api/goods-receipts'), isEmpty);

      await tester.enterText(find.byKey(const ValueKey('receive-qty-401')), '3');
      await tester.enterText(find.byKey(const ValueKey('receive-notes')), 'truck 2');
      await tester.tap(find.byKey(const ValueKey('receive-post')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'POST', '/api/goods-receipts'), {
        'purchaseOrderId': 40,
        'notes': 'truck 2',
        'lines': [{'purchaseOrderLineId': 401, 'productId': 1, 'quantity': 3.0, 'unitCost': 6.0}],
      }, reason: 'no storeId: the receipt goes to the order\'s store');
      expect(find.byKey(const ValueKey('receive-dialog')), findsNothing);
      expect(find.textContaining('GRN-9'), findsOneWidget);
    });

    testWidgets('without INV_PURCHASES_RECEIVE there is no Receive', (tester) async {
      await _pump(tester, 'purchase-orders', permissions: [...ownerPermissions, 'INV_PURCHASES_VIEW']);
      expect(find.byKey(const ValueKey('po-receive-40')), findsNothing);
    });
  });

  group('Stock adjustments', () {
    testWidgets('lists only the changes made by hand, scoped like the stock', (tester) async {
      var b = await _pump(tester, 'stock-adjustments');
      expect(_q(b, '/api/inventory/movements'), {'allStores': true});
      expect(_text(tester, 'movements-count'), '2 of 2 adjustments', reason: 'the SALE is not an adjustment');
      expect(find.text('Store'), findsOneWidget);
      expect(_text(tester, 'movement-qty-2'), '+5');

      b = await _pump(tester, 'stock-adjustments', store: 2);
      expect(_q(b, '/api/inventory/movements'), {'storeId': 2});
      expect(find.text('Store'), findsNothing);

      b = await _pump(tester, 'stock-adjustments', permissions: [...ownerPermissions, 'INV_ADJUSTMENTS_VIEW'], allStoresAccess: false, myStores: [{'id': 1, 'name': 'Central'}]);
      expect(_q(b, '/api/inventory/movements'), isEmpty);
      expect(find.byKey(const ValueKey('adjustment-new')), findsNothing, reason: 'viewing is not adjusting');
    });

    testWidgets('a new adjustment removes stock from the picked store with a reason', (tester) async {
      final b = await _pump(tester, 'stock-adjustments', store: 2);
      await tester.tap(find.byKey(const ValueKey('adjustment-new')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const ValueKey('form-title'))).data, 'New stock adjustment');
      expect(find.text('Store: Riverside'), findsOneWidget);
      await _addRice(tester);
      expect(find.text('Coffee · SKU-2'), findsNothing, reason: 'stock is not tracked');
      await tester.enterText(find.byKey(const ValueKey('line-qty-1')), '2');
      await tester.tap(find.text('Remove from stock'));
      await pickOption(tester, find.byKey(const ValueKey('adjustment-reason')), 'Damaged');
      await tester.enterText(find.byKey(const ValueKey('adjustment-note')), 'dropped');
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'POST', '/api/inventory/stocks/adjust'), {'storeId': 2, 'productId': 1, 'quantity': -2.0, 'reason': 'Damaged: dropped'});
      expect(find.byKey(const ValueKey('movements-table')), findsOneWidget, reason: 'back on the list');
    });

    testWidgets('on "All stores" it asks for a store; a refused line stays in the form with the reason', (tester) async {
      var b = await _pump(tester, NavRegistry.adjustmentForm);
      expect(find.byKey(const ValueKey('inventory-pick-store')), findsOneWidget);
      await _addRice(tester);
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('form-error')), findsOneWidget);
      expect(b.to('/api/inventory/stocks/adjust'), isEmpty, reason: 'never a guessed store');

      b = await _pump(tester, NavRegistry.adjustmentForm, store: 1, extra: {'POST /api/inventory/stocks/adjust': const FakeReply(400, {'message': 'Negative stock not allowed'})});
      await _addRice(tester);
      await tester.tap(find.text('Remove from stock'));
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Negative stock not allowed'), findsOneWidget);
      expect(find.byKey(const ValueKey('line-qty-1')), findsOneWidget, reason: 'the line was not posted');
    });
  });

  group('Productions', () {
    testWidgets('orders scoped like the stock, each action behind its own right', (tester) async {
      var b = await _pump(tester, 'productions', permissions: [...ownerPermissions, 'INV_PRODUCTION_VIEW', 'INV_PRODUCTION_START']);
      expect(_q(b, '/api/production/orders'), {'allStores': true});
      expect(find.byKey(const ValueKey('production-start-60')), findsOneWidget);
      expect(find.byKey(const ValueKey('production-cancel-60')), findsNothing);
      expect(find.byKey(const ValueKey('production-complete-61')), findsNothing);
      expect(find.byKey(const ValueKey('production-new')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('production-start-60')));
      await tester.pumpAndSettle();
      expect(b.to('/api/production/orders/60/start'), hasLength(1));

      b = await _pump(tester, 'productions', store: 2);
      expect(_q(b, '/api/production/orders'), {'storeId': 2});
      await tester.tap(find.byKey(const ValueKey('production-complete-61')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(const ValueKey('production-produced'))).controller!.text, '5');
      await tester.enterText(find.byKey(const ValueKey('production-produced')), '4');
      await tester.enterText(find.byKey(const ValueKey('production-waste')), '1');
      await tester.tap(find.byKey(const ValueKey('production-complete-confirm')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'POST', '/api/production/orders/61/complete'), {'producedQuantity': 4.0, 'wasteQuantity': 1.0});

      await tester.tap(find.text('Recipes'));
      await tester.pumpAndSettle();
      expect(find.text('2 KG Flour'), findsOneWidget);
    });

    testWidgets('a new order for the picked store, with the component check', (tester) async {
      final b = await _pump(tester, NavRegistry.productionForm, store: 1);
      await pickOption(tester, find.byType(DropdownButtonFormField<int>).first, 'Bread');
      await tester.enterText(find.byKey(const ValueKey('production-planned')), '3');
      await tester.tap(find.byKey(const ValueKey('production-check')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'POST', '/api/production/orders/check-availability'), {'recipeId': 5, 'storeId': 1, 'producedQuantity': 3.0});
      expect(_text(tester, 'production-check-result'), startsWith('Some components are short'));
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'POST', '/api/production/orders'), {'recipeId': 5, 'storeId': 1, 'plannedQuantity': 3.0});
    });
  });

  group('Inventory insights', () {
    testWidgets('history: every movement, filtered by direction; the store follows the App Bar', (tester) async {
      var b = await _pump(tester, 'inventory-history');
      expect(_q(b, '/api/inventory/movements'), {'allStores': true});
      expect(_text(tester, 'movements-count'), '3 of 3 movements');
      expect(_text(tester, 'movement-qty-1'), '−2');
      await tester.tap(find.text('Out'));
      await tester.pumpAndSettle();
      expect(_text(tester, 'movements-count'), '1 of 3 movements');

      b = await _pump(tester, 'inventory-history', store: 2);
      expect(_q(b, '/api/inventory/movements'), {'storeId': 2});

      b = await _pump(tester, 'inventory-history', allStoresAccess: false, myStores: [{'id': 1, 'name': 'Central'}]);
      expect(_q(b, '/api/inventory/movements'), isEmpty, reason: 'a branch manager reads their own store');
    });

    testWidgets('valuation: the total over a wide table, for the picked store', (tester) async {
      var b = await _pump(tester, 'inventory-valuation');
      expect(_q(b, '/api/inventory/valuation'), {'allStores': true});
      expect(_text(tester, 'valuation-total'), startsWith(r'Total $18.00'));
      expect(_text(tester, 'valuation-value-1-1'), r'$18.00');

      b = await _pump(tester, 'inventory-valuation', store: 1);
      expect(_q(b, '/api/inventory/valuation'), {'storeId': 1});
    });

    testWidgets('daily purchases: a period and the store; every store names none', (tester) async {
      var b = await _pump(tester, 'daily-purchases');
      final Map<String, dynamic> q = _q(b, '/api/daily-purchases');
      expect(q.keys.toSet(), {'from', 'to'}, reason: 'no store on "All stores": the server answers with every one');
      expect(_text(tester, 'daily-total'), r'2 purchases · total $23.00');
      expect(find.text('Company-wide'), findsOneWidget);

      b = await _pump(tester, 'daily-purchases', store: 2);
      expect(_q(b, '/api/daily-purchases')['storeId'], 2);
      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      final Map<String, dynamic> today = _q(b, '/api/daily-purchases');
      expect(today['from'], today['to']);
    });

    testWidgets('summary: purchases and stock in / out for the period, both reads for the same store', (tester) async {
      var b = await _pump(tester, 'inventory-summary', store: 2);
      expect(_q(b, '/api/reports/purchase-summary')['storeId'], 2);
      expect(_q(b, '/api/reports/stock-movements')['storeId'], 2);
      expect(_text(tester, 'summary-orders'), '3');
      expect(_text(tester, 'summary-received'), r'$80.00');
      expect((_text(tester, 'summary-in'), _text(tester, 'summary-out'), _text(tester, 'summary-net')), ('+10', '−2', '+8'));
      expect(_text(tester, 'summary-type-GRN'), '+10');

      b = await _pump(tester, 'inventory-summary');
      expect(_q(b, '/api/reports/stock-movements').containsKey('storeId'), isFalse);
    });
  });

  group('Units and discounts', () {
    testWidgets('units: a table, a new unit (Khmer name falls back to English) and the active switch', (tester) async {
      final b = await _pump(tester, 'units');
      expect(find.byKey(const ValueKey('units-table')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('units-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('unit-code')), 'KG');
      await tester.enterText(find.byKey(const ValueKey('unit-symbol')), 'kg');
      await tester.enterText(find.byKey(const ValueKey('unit-name-en')), 'Kilogram');
      await tester.enterText(find.byKey(const ValueKey('unit-group')), 'WEIGHT');
      await tester.tap(find.byKey(const ValueKey('unit-save')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'POST', '/api/units'), {
        'code': 'KG', 'name': 'Kilogram', 'nameEn': 'Kilogram', 'nameKm': 'Kilogram', 'symbol': 'kg', 'baseUnitGroup': 'WEIGHT',
        'baseUnit': true, 'baseUnitId': null, 'conversionFactor': 1, 'allowsFraction': true, 'active': true,
      });

      await tester.tap(find.byKey(const ValueKey('unit-active-1')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'PATCH', '/api/units/1/status'), {'active': false});
      // the list re-reads in the background (the table stays up meanwhile): let that read finish
      await tester.pump(const Duration(milliseconds: 10));
      await tester.pumpAndSettle();
      expect(b.to('/api/units').where((r) => r.method == 'GET'), hasLength(greaterThan(1)));
    });

    testWidgets('a unit that is not a base needs the unit it converts to', (tester) async {
      final b = await _pump(tester, 'units');
      await tester.tap(find.byKey(const ValueKey('units-add')));
      await tester.pumpAndSettle();
      for (final (k, v) in [('unit-code', 'BOX'), ('unit-symbol', 'box'), ('unit-name-en', 'Box'), ('unit-group', 'COUNT')]) {
        await tester.enterText(find.byKey(ValueKey(k)), v);
      }
      await tester.tap(find.byKey(const ValueKey('unit-base')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('unit-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('unit-error')), findsOneWidget);
      await pickOption(tester, find.byKey(const ValueKey('unit-base-id-COUNT')), 'BAG · Bag');
      await tester.enterText(find.byKey(const ValueKey('unit-factor')), '12');
      await tester.tap(find.byKey(const ValueKey('unit-save')));
      await tester.pumpAndSettle();
      final body = lastBody(b, 'POST', '/api/units');
      expect((body['baseUnit'], body['baseUnitId'], body['conversionFactor']), (false, 1, 12.0));
    });

    testWidgets('units read with the view (and the retired PRODUCT_MANAGE): no add, no switch', (tester) async {
      await _pump(tester, 'units', permissions: [...ownerPermissions, 'CATALOG_UNITS_VIEW', 'PRODUCT_MANAGE']);
      expect(find.byKey(const ValueKey('units-table')), findsOneWidget);
      expect(find.byKey(const ValueKey('units-add')), findsNothing);
      expect(tester.widget<Switch>(find.byKey(const ValueKey('unit-active-1'))).onChanged, isNull);
    });

    testWidgets('discounts: percent and fixed values, a new one with CREATE, a delete after confirming', (tester) async {
      var b = await _pump(tester, 'discounts',
          permissions: [...ownerPermissions, 'CATALOG_DISCOUNTS_VIEW', 'CATALOG_DISCOUNTS_CREATE', 'CATALOG_DISCOUNTS_DELETE']);
      expect(_text(tester, 'discount-value-1'), '10%');
      expect(_text(tester, 'discount-value-2'), r'$5.00');
      await tester.tap(find.byKey(const ValueKey('discounts-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('discount-name-en')), 'Happy hour');
      await tester.enterText(find.byKey(const ValueKey('discount-value')), '150');
      await tester.tap(find.byKey(const ValueKey('discount-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('discount-error')), findsOneWidget, reason: 'a percentage above 100');
      await tester.enterText(find.byKey(const ValueKey('discount-value')), '15');
      await tester.tap(find.byKey(const ValueKey('discount-save')));
      await tester.pumpAndSettle();
      expect(lastBody(b, 'POST', '/api/discounts'), {'nameEn': 'Happy hour', 'nameKm': '', 'discountType': 'PERCENT', 'discountValue': 15.0, 'active': true});

      await tester.tap(find.byKey(const ValueKey('discount-delete-2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('discount-delete-confirm')));
      await tester.pumpAndSettle();
      expect(b.requests.where((r) => r.method == 'DELETE' && r.path == '/api/discounts/2'), hasLength(1));

      b = await _pump(tester, 'discounts', permissions: [...ownerPermissions, 'CATALOG_DISCOUNTS_VIEW', 'DISCOUNT_MANAGE']);
      expect(find.byKey(const ValueKey('discounts-table')), findsOneWidget);
      expect(find.byKey(const ValueKey('discounts-add')), findsNothing);
      expect(find.byKey(const ValueKey('discount-delete-2')), findsNothing);
    });
  });

  test('the new forms highlight their list and open only with their create right', () {
    expect(NavRegistry.menuRouteOf(NavRegistry.adjustmentForm), 'stock-adjustments');
    expect(NavRegistry.menuRouteOf(NavRegistry.productionForm), 'productions');
    final adjuster = AdminUser(id: 1, email: 'u@k', fullName: 'U', roles: const [], permissions: const ['INV_ADJUSTMENTS_CREATE']);
    expect(NavRegistry.entryOf(NavRegistry.adjustmentForm)!.visibleTo(adjuster), isTrue);
    expect(NavRegistry.entryOf(NavRegistry.productionForm)!.visibleTo(adjuster), isFalse);
    final retired = AdminUser(id: 1, email: 'u@k', fullName: 'U', roles: const [], permissions: const ['INVENTORY_ADJUST']);
    expect(NavRegistry.entryOf(NavRegistry.adjustmentForm)!.visibleTo(retired), isFalse, reason: 'retired (V206)');
  });
}
