// The purchase-order form applies the product's stock-unit rule to each line's quantity (3 decimals for a fractional unit,
// whole numbers only otherwise) while typing and again on Save, and it refuses a stale value instead of dropping the line.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/inventory/models/inventory_models.dart';
import 'package:frontend_flutter_pos/features/inventory/providers/inventory_store_provider.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/create_purchase_order.dart';
import 'package:frontend_flutter_pos/features/inventory/services/inventory_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/product_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_l10n_helper.dart';

final _box = Product.sample().copyWith(id: 1, nameEn: 'Box of pens', purchasable: true, trackInventory: true, stockUnitAllowsFraction: false);
final _rice = Product.sample().copyWith(id: 2, nameEn: 'Rice', purchasable: true, trackInventory: true, stockUnitAllowsFraction: true);

class _FakeInventory implements InventoryService {
  final List<PurchaseOrder> created = [];

  @override
  Future<List<Supplier>> getSuppliers() async => [Supplier(id: 1, name: 'Acme Supplies')];

  @override
  Future<List<StoreLocation>> getLocations() async => [StoreLocation(id: 7, name: 'Store Seven')];

  @override
  Future<PurchaseOrder> createPurchaseOrder(PurchaseOrder order) async {
    created.add(order);
    return order;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName} is not used here');
}

class _FakeProducts extends ProductService {
  @override
  Future<List<Product>> getProducts({String? query, int? categoryId, int page = 0, int size = 100}) async => [_box, _rice];

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String _text(WidgetTester tester, Finder f) =>
    tester.widget<EditableText>(find.descendant(of: f, matching: find.byType(EditableText))).controller.text;

void main() {
  Future<_FakeInventory> open(WidgetTester tester, {InventoryStoreContext? store}) async {
    SharedPreferences.setMockInitialValues({'app_language': 'en'});
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = _FakeInventory();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        inventoryServiceProvider.overrideWithValue(service),
        productServiceProvider.overrideWithValue(_FakeProducts()),
        // this POS's store comes from its register; the order is delivered there
        inventoryStoreProvider.overrideWithValue(store ?? const InventoryStoreReady(storeId: 7, storeName: 'Store Seven')),
      ],
      child: MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: const CreatePurchaseOrder(),
      ),
    ));
    await tester.pumpAndSettle();
    if (store is InventoryStoreUnbound) return service; // the store gate shows its message instead of the form
    await tester.tap(find.widgetWithText(DropdownButtonFormField<int>, 'Supplier *'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Acme Supplies').last);
    await tester.pumpAndSettle();
    return service;
  }

  Future<void> pick(WidgetTester tester, String name) async {
    await tester.tap(find.byType(DropdownButtonFormField<Product>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(name).last);
    await tester.pumpAndSettle();
  }

  final qty = find.widgetWithText(TextFormField, 'Qty');

  testWidgets('a fractional product takes 1.125 (third decimal kept) and refuses a 4th decimal', (tester) async {
    final service = await open(tester);
    await pick(tester, 'Rice');
    await tester.enterText(qty, '1.2345');
    expect(_text(tester, qty), isNot('1.2345'));
    await tester.enterText(qty, '1.125');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(service.created.single.lines.single.quantity, 1.125);
    expect(service.created.single.storeId, 7, reason: "the order is sent for this device's store");
  });

  testWidgets('a whole-only product takes no decimal point', (tester) async {
    final service = await open(tester);
    await pick(tester, 'Box of pens');
    await tester.enterText(qty, '2.5');
    expect(_text(tester, qty), isNot('2.5'));
    await tester.enterText(qty, '12');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(service.created.single.lines.single.quantity, 12);
  });

  testWidgets('a typed 1.5 followed by a switch to a whole-only product is refused on Save, nothing is sent', (tester) async {
    final service = await open(tester);
    await pick(tester, 'Rice');
    await tester.enterText(qty, '1.5');
    await pick(tester, 'Box of pens');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(service.created, isEmpty);
    expect(find.textContaining('whole numbers only'), findsWidgets);
  });

  testWidgets('the form shows the store the order is delivered to, and offers no store picker', (tester) async {
    await open(tester);
    expect(find.byKey(const ValueKey('po-store')), findsOneWidget);
    expect(find.text('Store Seven'), findsWidgets);
    expect(find.byType(DropdownButtonFormField<int>), findsOneWidget, reason: 'only the supplier dropdown');
  });

  testWidgets('a device with no store sends nothing', (tester) async {
    final service = await open(tester, store: const InventoryStoreUnbound());
    expect(find.byKey(const ValueKey('po-store')), findsNothing);
    expect(find.byType(DropdownButtonFormField<int>), findsNothing);
    expect(service.created, isEmpty);
  });
}
