// The quantity inputs of the purchasing / transfer forms apply the shared rule (see quantity_input_test.dart) to the
// product's stock unit: a unit that does not allow fractions takes whole numbers only, any other takes at most 3 decimals.
// The same rule is applied on submit, so a stale value (the product was switched after typing) is refused with a message
// instead of being sent to the server.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/inventory/models/daily_purchase_models.dart';
import 'package:frontend_flutter_pos/features/inventory/models/inventory_models.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/create_transfer_order.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/daily_purchase_dialog.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/receive_goods_dialog.dart';
import 'package:frontend_flutter_pos/features/inventory/services/inventory_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/product_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inventory_store_support.dart';
import 'test_l10n_helper.dart';

final _box = Product.sample().copyWith(id: 1, nameEn: 'Box of pens', stockUnitAllowsFraction: false);
final _rice = Product.sample().copyWith(id: 2, nameEn: 'Rice', stockUnitAllowsFraction: true);

class _FakeTransferService implements InventoryService {
  final List<TransferOrder> created = [];

  @override
  Future<List<StoreLocation>> getLocations() async => [
        StoreLocation(id: 7, name: 'Store Seven'),
        StoreLocation(id: 9, name: 'Branch Nine'),
      ];

  @override
  Future<TransferOrder> createTransferOrder(TransferOrder order) async {
    created.add(order);
    return order;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName} is not used here');
}

class _FakeProducts extends ProductService {
  @override
  Future<List<Product>> getProducts({String? query, int? categoryId, int page = 0, int size = 100}) async =>
      [_box, _rice];

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _bigScreen(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1000, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _pumpDialogHost(WidgetTester tester, Future<void> Function(BuildContext) open) async {
  SharedPreferences.setMockInitialValues({'app_language': 'en'});
  await _bigScreen(tester);
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: testLocalizationsDelegates,
    supportedLocales: testSupportedLocales,
    home: Builder(
      builder: (context) => Scaffold(body: Center(child: TextButton(onPressed: () => open(context), child: const Text('open')))),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

String _text(WidgetTester tester, Finder f) => tester.widget<EditableText>(find.descendant(of: f, matching: find.byType(EditableText))).controller.text;

void main() {
  group('Receive goods dialog', () {
    PurchaseOrder order() => PurchaseOrder(id: 5, supplierId: 1, lines: [
          PurchaseOrderLine(id: 11, productId: 1, productNameEn: 'Box of pens', quantity: 10, receivedQuantity: 0, unitCost: 1),
          PurchaseOrderLine(id: 12, productId: 2, productNameEn: 'Rice', quantity: 10, receivedQuantity: 0, unitCost: 1),
        ]);

    Future<void> open(WidgetTester tester, void Function(ReceiveGoodsResult?) done) => _pumpDialogHost(
          tester,
          (context) async => done(await showReceiveGoodsDialog(context, order(), wholeOnlyProductIds: {1})),
        );

    testWidgets('a whole-only line takes no decimal point; a fractional line stops at 3 decimals', (tester) async {
      await open(tester, (_) {});
      final boxField = find.byKey(const ValueKey('receive-qty-0'));
      final riceField = find.byKey(const ValueKey('receive-qty-1'));

      await tester.enterText(boxField, '2.5');
      expect(_text(tester, boxField), isNot('2.5'), reason: 'a fraction cannot be typed for a whole-only unit');
      await tester.enterText(boxField, '3');
      expect(_text(tester, boxField), '3');

      await tester.enterText(riceField, '1.2345');
      expect(_text(tester, riceField), isNot('1.2345'));
      await tester.enterText(riceField, '1.234');
      expect(_text(tester, riceField), '1.234');
    });

    testWidgets('receiving 1.125 of a fractional line is sent exactly', (tester) async {
      ReceiveGoodsResult? result;
      await open(tester, (r) => result = r);
      await tester.enterText(find.byKey(const ValueKey('receive-qty-0')), '0');
      await tester.enterText(find.byKey(const ValueKey('receive-qty-1')), '1.125');
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.lines.single.productId, 2);
      expect(result!.lines.single.quantity, 1.125);
    });
  });

  group('Daily purchase dialog', () {
    testWidgets('the quantity stops at 3 decimals (the column is DECIMAL(15,3))', (tester) async {
      await _pumpDialogHost(tester, (context) async => showDailyPurchaseDialog(context));
      final qty = find.byKey(const ValueKey('dp-qty'));
      await tester.enterText(qty, '2.5555');
      expect(tester.widget<TextField>(qty).controller!.text, isNot('2.5555'));
      await tester.enterText(qty, '2.555');
      expect(tester.widget<TextField>(qty).controller!.text, '2.555');
    });
  });

  group('Create transfer order', () {
    Future<_FakeTransferService> pump(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({'app_language': 'en'});
      await _bigScreen(tester);
      final service = _FakeTransferService();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ...trustedStore(storeId: 7, storeName: 'Store Seven'),
          inventoryServiceProvider.overrideWithValue(service),
          productServiceProvider.overrideWithValue(_FakeProducts()),
        ],
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: const CreateTransferOrder(),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(DropdownButtonFormField<int>, 'To Store *'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Branch Nine').last);
      await tester.pumpAndSettle();
      return service;
    }

    Future<void> pick(WidgetTester tester, String name) async {
      await tester.tap(find.byType(DropdownButtonFormField<Product>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
    }

    final qtyField = find.widgetWithText(TextFormField, 'Qty');

    testWidgets('a fractional product takes 1.125 and stops at 3 decimals', (tester) async {
      final service = await pump(tester);
      await pick(tester, 'Rice');
      await tester.enterText(qtyField, '1.2345');
      expect(_text(tester, qtyField), isNot('1.2345'));
      await tester.enterText(qtyField, '1.125');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(service.created.single.lines.single.quantity, 1.125);
    });

    testWidgets('a whole-only product takes no decimal point', (tester) async {
      final service = await pump(tester);
      await pick(tester, 'Box of pens');
      await tester.enterText(qtyField, '2.5');
      expect(_text(tester, qtyField), isNot('2.5'));
      await tester.enterText(qtyField, '4');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(service.created.single.lines.single.quantity, 4);
    });

    testWidgets('switching a typed 1.5 to a whole-only product is refused on Save, nothing is sent', (tester) async {
      final service = await pump(tester);
      await pick(tester, 'Rice');
      await tester.enterText(qtyField, '1.5');
      await pick(tester, 'Box of pens');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(service.created, isEmpty);
      expect(find.textContaining('whole numbers only'), findsWidgets);
    });
  });
}
