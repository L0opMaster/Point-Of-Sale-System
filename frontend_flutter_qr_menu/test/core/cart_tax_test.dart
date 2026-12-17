// The QR menu previews the order's tax from each product's own effective rate
// (the backend works that rate out from the Global Tax switch and the item's
// own switch, and prices the order itself). Different products carry
// different rates; the cart must tax each line at its own — never one rate
// across the whole order — and show no tax at all when nothing is taxed.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_qr_menu/core/models/product.dart';
import 'package:frontend_flutter_qr_menu/core/providers/cart_provider.dart';
import 'package:frontend_flutter_qr_menu/core/utils/money_formatter.dart';
import 'package:frontend_flutter_qr_menu/features/cart/widgets/order_totals.dart';
import 'package:frontend_flutter_qr_menu/l10n/generated/app_localizations.dart';

Product _product(int id, {double price = 100, double taxRate = 0}) => Product(
  id: id,
  categoryId: 1,
  nameEn: 'Item $id',
  nameKm: 'Item $id',
  description: null,
  imageUrl: null,
  price: price,
  modifierGroups: const [],
  trackInventory: false,
  availableSaleQty: null,
  outOfStock: false,
  lowStock: false,
  effectiveTaxRate: taxRate,
);

CartNotifier _cartWith(List<Product> products, {int quantity = 1}) {
  final notifier = CartNotifier();
  for (final product in products) {
    notifier.addItem(product: product, quantity: quantity, modifiers: const []);
  }
  return notifier;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('CartState tax preview', () {
    test('every line is taxed at its own rate: 10% + untaxed + 5% + 15%', () {
      final cart = _cartWith([
        _product(1, taxRate: 0.10), // coffee
        _product(2), // cake — Tax OFF
        _product(3, taxRate: 0.05), // beer
        _product(4, taxRate: 0.15), // pizza
      ]).state;

      expect(cart.subtotal, 400);
      expect(cart.taxAmount, closeTo(30, 1e-9));
      expect(cart.total, closeTo(430, 1e-9));
    });

    test('quantities multiply the line before it is taxed', () {
      final cart = _cartWith([_product(1, price: 4.5, taxRate: 0.10)], quantity: 3)
          .state;

      expect(cart.taxAmount, closeTo(1.35, 1e-9));
    });

    test('no taxable product (or Global Tax off) means no tax at all', () {
      final cart = _cartWith([_product(1), _product(2)]).state;

      expect(cart.taxAmount, 0);
      expect(cart.total, cart.subtotal);
    });

    test('a product\'s stored rate survives the draft cart being saved and restored', () {
      final json = _cartWith([_product(1, taxRate: 0.10)]).state.items.first.toStorageJson();

      expect(json['effectiveTaxRate'], 0.10);
    });

    test('a product from an older backend (no rate sent) is untaxed', () {
      final product = Product.fromJson({'id': 1, 'price': 10, 'nameEn': 'X'});

      expect(product.effectiveTaxRate, 0);
    });
  });

  group('OrderTotals', () {
    Future<void> pump(WidgetTester tester, {required double tax}) {
      const subtotal = 100.0;
      return tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: OrderTotals(
              subtotal: subtotal,
              tax: tax,
              total: subtotal + tax,
              totalLabel: 'Total',
              formatter: const MoneyFormatter(currencyCode: 'USD', currencySymbol: r'$'),
            ),
          ),
        ),
      );
    }

    testWidgets('lists Subtotal, Tax and Total when tax is charged', (tester) async {
      await pump(tester, tax: 10);

      expect(find.text('Subtotal'), findsOneWidget);
      expect(find.text('Tax'), findsOneWidget);
      expect(find.text('Total'), findsOneWidget);
      expect(find.text(r'$110.00'), findsOneWidget);
    });

    testWidgets('shows only the Total when no tax is charged', (tester) async {
      await pump(tester, tax: 0);

      expect(find.text('Tax'), findsNothing);
      expect(find.text('Subtotal'), findsNothing);
      expect(find.text('Total'), findsOneWidget);
      expect(find.text(r'$100.00'), findsOneWidget);
    });
  });
}
