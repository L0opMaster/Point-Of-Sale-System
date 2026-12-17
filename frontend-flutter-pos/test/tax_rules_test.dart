// The POS previews tax from the same rules the backend charges by
// (`TaxCalculator.java`): each item's own effective rate, the cart discount
// AND any redeemed reward taken off BEFORE tax, each line's tax rounded to the
// cent and then summed. The backend decides which rate an item has — Global
// Tax OFF or the item's own Tax OFF both arrive as an effective rate of 0 — so
// these tests cover the arithmetic and the "row appears only when tax exists"
// rule, not the switches themselves (those are tested on the backend).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_pos/core/utils/tax_calculator.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/customer_display_provider.dart';
import 'package:frontend_flutter_pos/features/pos/utils/held_order_totals.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/cart_totals.dart';

import 'test_l10n_helper.dart';

/// A product priced [price], taxed at [rate] (0 = untaxed).
Product _product(int id, {double price = 100, double rate = 0}) =>
    Product.sample().copyWith(
      id: id,
      price: price,
      taxRate: rate,
      taxEnabled: rate > 0,
    );

CartItem _line(int id, {double price = 100, int qty = 1, double rate = 0, double? itemDiscount}) =>
    CartItem(
      id: 'L$id',
      product: _product(id, price: price, rate: rate),
      qty: qty,
      addedAt: 0,
      discountAmount: itemDiscount,
    );

CartState _cart(List<CartItem> items, {double discount = 0, double loyalty = 0}) =>
    CartState(items: items, discount: discount, loyalty: loyalty);

void main() {
  group('TaxCalculator', () {
    int tax(List<TaxLine> lines, {int discount = 0}) =>
        TaxCalculator.compute(lines, discountMinor: discount).taxMinor;

    test('each line uses its own rate — never one rate for the whole order', () {
      // Coffee 100 @10%, Cake 100 untaxed, Beer 100 @5%, Pizza 100 @15%.
      final lines = [
        const TaxLine(netMinor: 10000, rate: 0.10),
        const TaxLine(netMinor: 10000, rate: 0),
        const TaxLine(netMinor: 10000, rate: 0.05),
        const TaxLine(netMinor: 10000, rate: 0.15),
      ];
      final result = TaxCalculator.compute(lines);

      expect(result.lines.map((l) => l.taxMinor), [1000, 0, 500, 1500]);
      expect(result.taxMinor, 3000);
    });

    test('a discount comes off before tax and is spread over every line', () {
      // 40 off 400: 10 off each line -> 90@10% + 90 untaxed + 90@5% + 90@15%.
      final lines = [
        const TaxLine(netMinor: 10000, rate: 0.10),
        const TaxLine(netMinor: 10000, rate: 0),
        const TaxLine(netMinor: 10000, rate: 0.05),
        const TaxLine(netMinor: 10000, rate: 0.15),
      ];

      expect(tax(lines, discount: 4000), 900 + 0 + 450 + 1350);
    });

    test('100 at 10% less a 20 discount or reward is 80 taxable, 8 tax', () {
      final result = TaxCalculator.compute(
        const [TaxLine(netMinor: 10000, rate: 0.10)],
        discountMinor: 2000,
      );

      expect(result.lines.single.taxableMinor, 8000);
      expect(result.taxMinor, 800);
    });

    test('each line is rounded half-up to the cent, then summed', () {
      // 0.05 x 10% = 0.005 -> 0.01 per line, so three lines are 0.03 (rounding
      // the total once would give 0.02).
      final lines = List.filled(3, const TaxLine(netMinor: 5, rate: 0.10));

      expect(tax(lines), 3);
    });

    test('the discount shares add up to exactly the discount', () {
      final lines = List.filled(3, const TaxLine(netMinor: 1000, rate: 0.10));

      final result = TaxCalculator.compute(lines, discountMinor: 1000);

      expect(result.lines.fold<int>(0, (s, l) => s + l.taxableMinor), 2000);
    });

    test('a discount over the subtotal is clamped: never negative tax', () {
      expect(tax(const [TaxLine(netMinor: 1000, rate: 0.10)], discount: 5000), 0);
    });
  });

  group('CartState tax', () {
    test('mixed rates in one cart: 10% + untaxed + 5% + 15% = 30 tax, 430 total', () {
      final cart = _cart([
        _line(1, rate: 0.10),
        _line(2),
        _line(3, rate: 0.05),
        _line(4, rate: 0.15),
      ]);

      expect(cart.taxAmount, closeTo(30, 1e-9));
      expect(cart.finalTotal, closeTo(430, 1e-9));
    });

    test('a redeemed loyalty reward comes off before tax (100, 10%, reward 20 -> 88)', () {
      final cart = _cart([_line(1, rate: 0.10)], loyalty: 20);

      expect(cart.taxAmount, closeTo(8, 1e-9),
          reason: 'taxable is 80, not 100');
      expect(cart.finalTotal, closeTo(88, 1e-9));
    });

    test('a cart discount plus a reward are both taken off before tax', () {
      // 200 -> 20 discount + 20 reward off = 160 taxable at 10% -> 16.
      final cart = _cart([_line(1, price: 200, rate: 0.10)], discount: 20, loyalty: 20);

      expect(cart.taxAmount, closeTo(16, 1e-9));
      expect(cart.finalTotal, closeTo(176, 1e-9));
    });

    test('a per-item discount is off before tax too, across quantities', () {
      // 3 x 10.00 with 1.00 off each = 27 taxable at 10% = 2.70.
      final cart = _cart([_line(1, price: 10, qty: 3, rate: 0.10, itemDiscount: 1)]);

      expect(cart.taxAmount, closeTo(2.7, 1e-9));
    });

    test('an item with Tax OFF is untaxed even though a rate is on file', () {
      final off = Product.sample().copyWith(price: 100, taxRate: 0.10, taxEnabled: false);
      final cart = _cart([CartItem(id: 'a', product: off, qty: 1, addedAt: 0)]);

      expect(cart.taxAmount, 0);
    });

    test('an effective rate from the backend wins (Global Tax OFF arrives as 0)', () {
      // The item is Taxable at 10%, but the backend says the shop's Global Tax
      // switch is off, so what is charged is 0.
      final product = Product.sample().copyWith(
        price: 100,
        taxRate: 0.10,
        taxEnabled: true,
        effectiveTaxRate: 0,
      );
      final cart = _cart([CartItem(id: 'a', product: product, qty: 1, addedAt: 0)]);

      expect(cart.taxAmount, 0);
      expect(cart.finalTotal, 100);
    });
  });

  group('Product tax fields', () {
    test('reads taxEnabled and the backend\'s effectiveTaxRate', () {
      final p = Product.fromJson({
        'id': 1, 'price': 10, 'taxRate': 0.10, 'taxEnabled': true, 'effectiveTaxRate': 0.0,
      });

      expect(p.taxRate, 0.10);
      expect(p.taxEnabled, isTrue);
      expect(p.effectiveTaxRate, 0);
    });

    test('an older backend that sends only a rate: >0 means taxable', () {
      final taxed = Product.fromJson({'id': 1, 'price': 10, 'taxRate': 0.05});
      final untaxed = Product.fromJson({'id': 2, 'price': 10, 'taxRate': 0});

      expect(taxed.taxEnabled, isTrue);
      expect(taxed.effectiveTaxRate, 0.05);
      expect(untaxed.taxEnabled, isFalse);
      expect(untaxed.effectiveTaxRate, 0);
    });

    test('changing the rate or the switch drops a stale effective rate', () {
      final p = Product.sample().copyWith(taxRate: 0.10, taxEnabled: true, effectiveTaxRate: 0);

      expect(p.copyWith(taxRate: 0.15).effectiveTaxRate, 0.15);
      expect(p.copyWith(taxEnabled: false).effectiveTaxRate, 0);
      expect(p.copyWith(price: 5).effectiveTaxRate, 0, reason: 'unrelated edits keep it');
    });
  });

  group('held ticket totals', () {
    HeldOrder held(List<CartItem> items, {double? discount, double? total, double? tax, double? subtotal}) =>
        HeldOrder(
          id: 1,
          status: 'open',
          cartItems: items,
          invoiceDiscount: discount,
          serverTotal: total,
          serverTaxAmount: tax,
          serverSubtotal: subtotal,
        );

    test('the bill before payment: subtotal - discount + tax = total', () {
      final totals = heldOrderTotals(held(
        [_line(1, rate: 0.10), _line(2, rate: 0.05)],
        discount: 20,
      ));

      // 200 - 20 = 180; 10 off each line: 90@10% + 90@5% = 9 + 4.5.
      expect(totals.subtotal, 200);
      expect(totals.discount, 20);
      expect(totals.tax, closeTo(13.5, 1e-9));
      expect(totals.total, closeTo(193.5, 1e-9));
    });

    test('a ticket from the backend uses the backend\'s own figures, not a client guess', () {
      // The items carry no rate here (a client can't know each line's frozen
      // rate) — the ticket's stored figures are what get shown.
      final totals = heldOrderTotals(held(
        [_line(1)],
        discount: 20,
        subtotal: 100,
        tax: 8,
        total: 88,
      ));

      expect(totals.tax, 8);
      expect(totals.total, 88);
    });

    test('per-item discounts show up in the bill\'s discount, so its rows add up', () {
      final totals = heldOrderTotals(held([_line(1, price: 10, qty: 2, itemDiscount: 1)]));

      expect(totals.subtotal, 18, reason: 'net of the item discount');
      expect(totals.itemDiscounts, 2);
    });
  });

  group('customer display', () {
    test('mirrors the cart\'s own tax and total — it never works tax out itself', () {
      // 100 at 10% with a 20 reward: tax 8, total 88 — the same numbers the
      // cashier sees, so the customer display can't disagree with them.
      final cart = _cart([_line(1, rate: 0.10)], loyalty: 20);
      final notifier = CustomerDisplayNotifier();
      addTearDown(notifier.dispose);

      notifier.broadcastCartState(cart, currencySymbol: r'$');

      expect(notifier.debugLastPayload!['subtotal'], 100);
      expect(notifier.debugLastPayload!['taxAmount'], closeTo(8, 1e-9));
      expect(notifier.debugLastPayload!['loyaltyAmount'], 20);
      expect(notifier.debugLastPayload!['total'], closeTo(88, 1e-9));
    });

    test('an untaxed cart broadcasts a tax of 0, which the display hides', () {
      final notifier = CustomerDisplayNotifier();
      addTearDown(notifier.dispose);

      notifier.broadcastCartState(_cart([_line(1)]), currencySymbol: r'$');

      expect(notifier.debugLastPayload!['taxAmount'], 0);
    });
  });

  group('CartTotals rows', () {
    Future<void> pump(WidgetTester tester, CartState cart) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: testLocalizationsDelegates,
            supportedLocales: testSupportedLocales,
            home: Scaffold(
              body: SizedBox(
                width: 500,
                height: 700,
                child: CartTotals(cart: cart, notifier: null),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('no Tax row, and no "Tax (0%)", when no tax is charged', (tester) async {
      await pump(tester, _cart([_line(1), _line(2)]));

      expect(find.text('Subtotal'), findsOneWidget);
      expect(find.textContaining('Tax'), findsNothing);
    });

    testWidgets('a Tax row appears — as plain "Tax", no blended percentage — when tax exists', (tester) async {
      await pump(tester, _cart([_line(1, rate: 0.10), _line(2, rate: 0.05)]));

      expect(find.text('Tax'), findsOneWidget);
      expect(find.textContaining('%)'), findsNothing);
    });

    testWidgets('a redeemed reward is listed, so Subtotal - Reward + Tax = Total', (tester) async {
      await pump(tester, _cart([_line(1, rate: 0.10)], loyalty: 20));

      expect(find.text('Reward'), findsOneWidget);
      expect(find.text('Tax'), findsOneWidget);
    });
  });
}
