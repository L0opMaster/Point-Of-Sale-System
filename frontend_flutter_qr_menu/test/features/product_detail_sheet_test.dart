import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_qr_menu/core/models/modifier_group.dart';
import 'package:frontend_flutter_qr_menu/core/models/modifier_option.dart';
import 'package:frontend_flutter_qr_menu/core/models/product.dart';
import 'package:frontend_flutter_qr_menu/core/providers/cart_provider.dart';
import 'package:frontend_flutter_qr_menu/core/utils/money_formatter.dart';
import 'package:frontend_flutter_qr_menu/features/product/widgets/product_detail_sheet.dart';
import 'package:frontend_flutter_qr_menu/l10n/generated/app_localizations.dart';

Product _productWithRequiredSize() => const Product(
  id: 7,
  categoryId: 1,
  nameEn: 'Iced Coffee',
  nameKm: 'កាហ្វេទឹកកក',
  description: null,
  imageUrl: null,
  price: 7000,
  modifierGroups: [
    ModifierGroup(
      id: 9,
      nameEn: 'Size',
      nameKm: 'ទំហំ',
      required: true,
      multiSelect: false,
      options: [
        ModifierOption(id: 90, nameEn: 'Small', nameKm: 'តូច', priceDelta: 0),
        ModifierOption(id: 91, nameEn: 'Large', nameKm: 'ធំ', priceDelta: 1000),
      ],
    ),
  ],
  trackInventory: false,
  availableSaleQty: null,
  outOfStock: false,
  lowStock: false,
);

/// Opens [product]'s detail sheet the same way the real menu screen does —
/// via [showProductDetailSheet]/`showModalBottomSheet` — so
/// `DraggableScrollableSheet` gets the bounded, animated host it expects.
Future<ProviderContainer> _openSheet(
  WidgetTester tester,
  Product product,
) async {
  // The default flutter_test surface is a short 800x600 window, which is
  // shorter than the sheet's own content — use a realistic phone viewport
  // instead (this app only ever runs at phone width/height in practice).
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final container = ProviderContainer();
  addTearDown(container.dispose);
  const formatter = MoneyFormatter(currencyCode: 'KHR', currencySymbol: '៛');

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        supportedLocales: const [Locale('en'), Locale('km')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showProductDetailSheet(
                  context,
                  product: product,
                  formatter: formatter,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return container;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'Add to Order is disabled until a required modifier group has a selection',
    (tester) async {
      await _openSheet(tester, _productWithRequiredSize());

      final addButton = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(
        addButton.onPressed,
        isNull,
        reason: 'required "Size" group has no selection yet',
      );
    },
  );

  testWidgets('selecting the required option enables Add to Order', (
    tester,
  ) async {
    await _openSheet(tester, _productWithRequiredSize());

    await tester.tap(find.text('Small'));
    await tester.pump();

    final addButton = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(addButton.onPressed, isNotNull);
  });

  testWidgets(
    'Add to Order adds exactly one cart line with the selected modifier',
    (tester) async {
      final container = await _openSheet(tester, _productWithRequiredSize());

      await tester.tap(find.text('Large'));
      await tester.pump();
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      final cart = container.read(cartProvider);
      expect(cart.items.length, 1);
      expect(cart.items.single.modifiers.single.option.id, 91);
      expect(cart.items.single.unitPrice, 8000.0);
    },
  );

  testWidgets('a product with no modifier groups can be added immediately', (
    tester,
  ) async {
    const product = Product(
      id: 1,
      categoryId: 1,
      nameEn: 'Water',
      nameKm: 'ទឹក',
      description: null,
      imageUrl: null,
      price: 1000,
      modifierGroups: [],
      trackInventory: false,
      availableSaleQty: null,
      outOfStock: false,
      lowStock: false,
    );
    await _openSheet(tester, product);

    final addButton = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(addButton.onPressed, isNotNull);
  });
}
