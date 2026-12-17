// The inventory count dialog applies the counted product's stock-unit rule while typing: whole numbers only for a
// whole-only unit, at most 3 decimals otherwise (the backend refuses anything else).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/inventory/models/inventory_models.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/inventory_counts_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/services/inventory_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/product_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/product_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inventory_store_support.dart';

class _FakeCountService implements InventoryService {
  final List<double> entries = [];

  @override
  Future<InventoryCount> getCount(String snapshotDate, {required int storeId}) async => InventoryCount(
        snapshotDate: snapshotDate,
        status: CountStatus.inProgress,
        items: [
          InventoryCountItem.fromJson(_line(1, 'Box of pens')),
          InventoryCountItem.fromJson(_line(2, 'Rice')),
        ],
      );

  @override
  Future<void> recordCountEntry({
    required String snapshotDate,
    required int storeId,
    required int snapshotId,
    required double countedQuantity,
    String? notes,
  }) async =>
      entries.add(countedQuantity);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName} is not used here');
}

Map<String, dynamic> _line(int id, String name) => {
      'snapshotId': id,
      'productId': id,
      'productNameEn': name,
      'expectedQuantity': 10,
      'countStatus': 'SNAPSHOT',
    };

class _NoProductService extends ProductService {
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A product list that is simply there (no network): id 1 is whole-only, id 2 takes fractions.
class _SeededProducts extends ProductNotifier {
  _SeededProducts() : super(_NoProductService()) {
    state = ProductState(products: [
      Product.sample().copyWith(id: 1, nameEn: 'Box of pens', stockUnitAllowsFraction: false),
      Product.sample().copyWith(id: 2, nameEn: 'Rice', stockUnitAllowsFraction: true),
    ]);
  }
}

String _text(WidgetTester tester, Finder f) =>
    tester.widget<EditableText>(find.descendant(of: f, matching: find.byType(EditableText))).controller.text;

void main() {
  Future<_FakeCountService> open(WidgetTester tester, String row) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = _FakeCountService();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        inventoryServiceProvider.overrideWithValue(service),
        productsProvider.overrideWith((ref) => _SeededProducts()),
        ...trustedStore(storeId: 2, storeName: 'Store Two'),
        currentUserProvider.overrideWith((ref) => testInventoryManager),
      ],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('en'),
        home: InventoryCountsScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.widgetWithText(ListTile, row), matching: find.byType(IconButton)));
    await tester.pumpAndSettle();
    return service;
  }

  Finder countField() => find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)).first;

  testWidgets('counting a whole-only product: no decimal point can be typed', (tester) async {
    await open(tester, 'Box of pens');
    await tester.enterText(countField(), '2.5');
    expect(_text(tester, countField()), isNot('2.5'));
    await tester.enterText(countField(), '7');
    expect(_text(tester, countField()), '7');
  });

  testWidgets('counting a fractional product: 3 decimals are fine, a 4th is refused, the value is sent exactly', (tester) async {
    final service = await open(tester, 'Rice');
    await tester.enterText(countField(), '4.5555');
    expect(_text(tester, countField()), isNot('4.5555'));
    await tester.enterText(countField(), '4.125');
    await tester.tap(find.widgetWithText(ElevatedButton, 'SAVE'));
    await tester.pumpAndSettle();
    expect(service.entries, [4.125]);
  });
}
