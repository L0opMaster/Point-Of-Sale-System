// The stock adjustment dialog applies the chosen product's stock-unit rule (signed: stock may go down).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/inventory/models/inventory_models.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/stock_adjustments_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/services/inventory_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/product_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inventory_store_support.dart';

class _FakeInventory implements InventoryService {
  final List<StockAdjustmentRequest> adjustments = [];

  @override
  Future<List<StockMovementEntry>> getMovements({int? productId, required int storeId}) async => [];

  @override
  Future<StockMovementEntry> createAdjustment(StockAdjustmentRequest request) async {
    adjustments.add(request);
    return StockMovementEntry.fromJson({'id': 1, 'productId': request.productId, 'quantity': request.quantity});
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName} is not used here');
}

class _FakeProducts extends ProductService {
  @override
  Future<List<Product>> getProducts({String? query, int? categoryId, int page = 0, int size = 100}) async => [
        Product.sample().copyWith(id: 1, nameEn: 'Box of pens', stockUnitAllowsFraction: false),
        Product.sample().copyWith(id: 2, nameEn: 'Rice', stockUnitAllowsFraction: true),
      ];

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String _text(WidgetTester tester, Finder f) =>
    tester.widget<EditableText>(find.descendant(of: f, matching: find.byType(EditableText))).controller.text;

void main() {
  Future<_FakeInventory> open(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'app_language': 'en'});
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = _FakeInventory();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        inventoryServiceProvider.overrideWithValue(service),
        productServiceProvider.overrideWithValue(_FakeProducts()),
        ...trustedStore(storeId: 2, storeName: 'Store Two'),
        currentUserProvider.overrideWith((ref) => testInventoryManager),
      ],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('en'),
        home: StockAdjustmentsScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('NEW ADJUSTMENT').first);
    await tester.pumpAndSettle();
    return service;
  }

  Future<void> pick(WidgetTester tester, String name) async {
    await tester.tap(find.byType(DropdownButtonFormField<Product>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(name).last);
    await tester.pumpAndSettle();
  }

  Finder qty() => find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(TextField, 'Quantity change *'));

  testWidgets('whole-only product: no decimal point, a minus sign is fine', (tester) async {
    final service = await open(tester);
    await pick(tester, 'Box of pens');
    await tester.enterText(qty(), '-2.5');
    expect(_text(tester, qty()), isNot('-2.5'));
    await tester.enterText(qty(), '-3');
    expect(_text(tester, qty()), '-3');
    await tester.tap(find.widgetWithText(ElevatedButton, 'SAVE'));
    await tester.pumpAndSettle();
    expect(service.adjustments.single.quantity, -3);
  });

  testWidgets('fractional product: 3 decimals, a 4th is refused, the value is sent exactly', (tester) async {
    final service = await open(tester);
    await pick(tester, 'Rice');
    await tester.enterText(qty(), '-1.2345');
    expect(_text(tester, qty()), isNot('-1.2345'));
    await tester.enterText(qty(), '-1.125');
    await tester.tap(find.widgetWithText(ElevatedButton, 'SAVE'));
    await tester.pumpAndSettle();
    expect(service.adjustments.single.quantity, -1.125);
  });

  testWidgets('a typed 1.5 followed by a switch to a whole-only product is refused on Save with a message', (tester) async {
    final service = await open(tester);
    await pick(tester, 'Rice');
    await tester.enterText(qty(), '1.5');
    await pick(tester, 'Box of pens');
    await tester.tap(find.widgetWithText(ElevatedButton, 'SAVE'));
    await tester.pumpAndSettle();
    expect(service.adjustments, isEmpty);
    expect(find.text('This unit allows whole numbers only'), findsOneWidget);
  });
}
