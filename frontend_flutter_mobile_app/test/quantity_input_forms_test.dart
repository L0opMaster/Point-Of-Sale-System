// The quantity inputs of the purchasing / transfer forms apply the shared rule (see quantity_input_test.dart) to the
// product's stock unit: a unit that does not allow fractions takes whole numbers only, any other takes at most 3 decimals.
// The same rule is applied on submit, so a stale value (the product was switched after typing) is refused with a message
// instead of being sent to the server.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/models/inventory_models.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/create_transfer_order.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/daily_purchase_dialog.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/receive_goods_dialog.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/product_models.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/store_context_support.dart';

final _l10n = AppLocalizationsEn();

String _text(WidgetTester tester, Finder f) =>
    tester.widget<EditableText>(find.descendant(of: f, matching: find.byType(EditableText))).controller.text;

Future<void> _phone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(412, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _pumpDialogHost(WidgetTester tester, Future<void> Function(BuildContext) open) async {
  SharedPreferences.setMockInitialValues({});
  await _phone(tester);
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: Builder(
      builder: (context) => Scaffold(body: Center(child: TextButton(onPressed: () => open(context), child: const Text('open')))),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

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
    Future<ScriptedBackend> pump(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      await _phone(tester);
      final backend = ScriptedBackend((call) {
        switch ('${call.method} ${call.path}') {
          case 'GET /api/users/me/stores':
            return (200, [
              {'id': 5, 'name': 'Store A', 'address': null},
            ]);
          case 'GET /api/stores/destinations':
            return (200, [
              {'id': 5, 'name': 'Store A'},
              {'id': 12, 'name': 'Warehouse Z'},
            ]);
          case 'GET /api/products/pos-catalog':
            return (200, [
              {'id': 1, 'nameEn': 'Box of pens', 'nameKm': 'Box of pens', 'sku': 'B1', 'price': 1, 'active': true, 'stockUnitAllowsFraction': false},
              {'id': 2, 'nameEn': 'Rice', 'nameKm': 'Rice', 'sku': 'R1', 'price': 1, 'active': true, 'stockUnitAllowsFraction': true},
            ]);
          case 'POST /api/inventory/transfers':
            return (200, {'id': 3, 'status': 'DRAFT', 'lines': <Object>[]});
          default:
            return (200, <Object>[]);
        }
      })..install();
      await tester.pumpWidget(ProviderScope(
        overrides: [signedInAs(testUser)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: const CreateTransferOrder(),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(DropdownButtonFormField<int>, _l10n.createTransferOrderFromStore).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Store A').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(DropdownButtonFormField<int>, _l10n.createTransferOrderToStore).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Warehouse Z'));
      await tester.pumpAndSettle();
      return backend;
    }

    Future<void> pick(WidgetTester tester, String name) async {
      await tester.tap(find.byType(DropdownButtonFormField<Product>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
    }

    final qtyField = find.widgetWithText(TextFormField, _l10n.cartQty);

    Map<String, Object?> posted(ScriptedBackend backend) =>
        ((backend.where('POST', '/api/inventory/transfers').single.body as Map)['lines'] as List).single as Map<String, Object?>;

    testWidgets('a fractional product takes 1.125 and stops at 3 decimals', (tester) async {
      final backend = await pump(tester);
      await pick(tester, 'Rice');
      await tester.enterText(qtyField, '1.2345');
      expect(_text(tester, qtyField), isNot('1.2345'));
      await tester.enterText(qtyField, '1.125');
      await tester.tap(find.text(_l10n.commonSave));
      await tester.pumpAndSettle();
      expect(posted(backend)['quantity'], 1.125);
    });

    testWidgets('a whole-only product takes no decimal point', (tester) async {
      final backend = await pump(tester);
      await pick(tester, 'Box of pens');
      await tester.enterText(qtyField, '2.5');
      expect(_text(tester, qtyField), isNot('2.5'));
      await tester.enterText(qtyField, '4');
      await tester.tap(find.text(_l10n.commonSave));
      await tester.pumpAndSettle();
      expect(posted(backend)['quantity'], 4);
    });

    testWidgets('switching a typed 1.5 to a whole-only product is refused on Save, nothing is sent', (tester) async {
      final backend = await pump(tester);
      await pick(tester, 'Rice');
      await tester.enterText(qtyField, '1.5');
      await pick(tester, 'Box of pens');
      await tester.tap(find.text(_l10n.commonSave));
      await tester.pumpAndSettle();
      expect(backend.where('POST', '/api/inventory/transfers'), isEmpty);
      expect(find.textContaining('whole numbers only'), findsWidgets);
    });
  });
}
