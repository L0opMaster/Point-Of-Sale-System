// The purchase-order form applies the product's stock-unit rule to each line's quantity (3 decimals for a fractional unit,
// whole numbers only otherwise) while typing and again on Save, and it refuses a stale value instead of dropping the line.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/create_purchase_order.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/product_models.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/store_context_support.dart';

final _l10n = AppLocalizationsEn();

String _text(WidgetTester tester, Finder f) =>
    tester.widget<EditableText>(find.descendant(of: f, matching: find.byType(EditableText))).controller.text;

void main() {
  Future<ScriptedBackend> open(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = ScriptedBackend((call) {
      switch ('${call.method} ${call.path}') {
        case 'GET /api/users/me/stores':
          return (200, [
            {'id': 5, 'name': 'Store A', 'address': null},
          ]);
        case 'GET /api/suppliers':
          return (200, [
            {'id': 1, 'name': 'Acme Supplies', 'active': true},
          ]);
        case 'GET /api/products/pos-catalog':
          return (200, [
            {'id': 1, 'nameEn': 'Box of pens', 'nameKm': 'Box of pens', 'sku': 'B1', 'price': 1, 'active': true, 'purchasable': true, 'trackInventory': true, 'stockUnitAllowsFraction': false},
            {'id': 2, 'nameEn': 'Rice', 'nameKm': 'Rice', 'sku': 'R1', 'price': 1, 'active': true, 'purchasable': true, 'trackInventory': true, 'stockUnitAllowsFraction': true},
          ]);
        case 'POST /api/purchase-orders':
          return (200, {'id': 3, 'supplierId': 1, 'status': 'DRAFT', 'lines': <Object>[]});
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
        home: const CreatePurchaseOrder(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(DropdownButtonFormField<int>, _l10n.createPurchaseOrderSupplierLabel).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Acme Supplies').last);
    await tester.pumpAndSettle();
    return backend;
  }

  Future<void> pick(WidgetTester tester, String name) async {
    await tester.tap(find.byType(DropdownButtonFormField<Product>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(name).last);
    await tester.pumpAndSettle();
  }

  final qty = find.widgetWithText(TextFormField, _l10n.cartQty);

  Map<String, Object?> postedLine(ScriptedBackend backend) =>
      ((backend.where('POST', '/api/purchase-orders').single.body as Map)['lines'] as List).single as Map<String, Object?>;

  testWidgets('a fractional product takes 1.125 (third decimal kept) and refuses a 4th decimal', (tester) async {
    final backend = await open(tester);
    await pick(tester, 'Rice');
    await tester.enterText(qty, '1.2345');
    expect(_text(tester, qty), isNot('1.2345'));
    await tester.enterText(qty, '1.125');
    await tester.tap(find.text(_l10n.commonSave));
    await tester.pumpAndSettle();
    expect(postedLine(backend)['quantity'], 1.125);
  });

  testWidgets('a whole-only product takes no decimal point', (tester) async {
    final backend = await open(tester);
    await pick(tester, 'Box of pens');
    await tester.enterText(qty, '2.5');
    expect(_text(tester, qty), isNot('2.5'));
    await tester.enterText(qty, '12');
    await tester.tap(find.text(_l10n.commonSave));
    await tester.pumpAndSettle();
    expect(postedLine(backend)['quantity'], 12);
  });

  testWidgets('a typed 1.5 followed by a switch to a whole-only product is refused on Save, nothing is sent', (tester) async {
    final backend = await open(tester);
    await pick(tester, 'Rice');
    await tester.enterText(qty, '1.5');
    await pick(tester, 'Box of pens');
    await tester.tap(find.text(_l10n.commonSave));
    await tester.pumpAndSettle();
    expect(backend.where('POST', '/api/purchase-orders'), isEmpty);
    expect(find.textContaining('whole numbers only'), findsWidgets);
  });
}
