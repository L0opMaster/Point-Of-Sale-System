import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_qr_menu/core/models/product.dart';
import 'package:frontend_flutter_qr_menu/core/utils/money_formatter.dart';
import 'package:frontend_flutter_qr_menu/features/menu/widgets/product_card.dart';
import 'package:frontend_flutter_qr_menu/l10n/generated/app_localizations.dart';

Product _product({
  bool trackInventory = false,
  double? availableSaleQty,
}) => Product(
  id: 1,
  categoryId: 1,
  nameEn: 'Iced Coffee',
  nameKm: 'កាហ្វេទឹកកក',
  description: null,
  imageUrl: null,
  price: 7000,
  modifierGroups: const [],
  trackInventory: trackInventory,
  availableSaleQty: availableSaleQty,
  outOfStock: trackInventory && (availableSaleQty ?? 0) <= 0,
  lowStock: false,
);

Future<void> _pumpCard(
  WidgetTester tester, {
  required Product product,
  required int cartQty,
  required VoidCallback onTap,
}) {
  const formatter = MoneyFormatter(currencyCode: 'KHR', currencySymbol: '៛');
  return tester.pumpWidget(
    MaterialApp(
      supportedLocales: const [Locale('en'), Locale('km')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(
        body: ProductCard(
          product: product,
          name: product.nameEn,
          formatter: formatter,
          cartQty: cartQty,
          onTap: onTap,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('an untracked product is always tappable, no badge shown', (
    tester,
  ) async {
    var tapped = false;
    await _pumpCard(
      tester,
      product: _product(),
      cartQty: 0,
      onTap: () => tapped = true,
    );

    expect(find.text('Out of Stock'), findsNothing);
    await tester.tap(find.byType(ProductCard));
    expect(tapped, isTrue);
  });

  testWidgets(
    'a tracked product with stock left is tappable and shows no badge',
    (tester) async {
      var tapped = false;
      await _pumpCard(
        tester,
        product: _product(trackInventory: true, availableSaleQty: 5),
        cartQty: 0,
        onTap: () => tapped = true,
      );

      expect(find.text('Out of Stock'), findsNothing);
      await tester.tap(find.byType(ProductCard));
      expect(tapped, isTrue);
    },
  );

  testWidgets(
    'a tracked product with zero remaining stock shows Out of Stock and blocks tap',
    (tester) async {
      var tapped = false;
      await _pumpCard(
        tester,
        product: _product(trackInventory: true, availableSaleQty: 3),
        cartQty: 3,
        onTap: () => tapped = true,
      );

      expect(find.text('Out of Stock'), findsOneWidget);
      await tester.tap(find.byType(ProductCard));
      expect(tapped, isFalse);
    },
  );

  testWidgets(
    'remaining stock live-subtracts cartQty without needing a fresh fetch',
    (tester) async {
      // availableSaleQty=2, but 2 are already in the cart -> 0 remaining,
      // purely from the cartQty param (no server round-trip involved).
      await _pumpCard(
        tester,
        product: _product(trackInventory: true, availableSaleQty: 2),
        cartQty: 2,
        onTap: () {},
      );

      expect(find.text('Out of Stock'), findsOneWidget);
    },
  );
}
