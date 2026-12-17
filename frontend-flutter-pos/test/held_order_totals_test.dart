// The total on a held ticket's card must be the price AFTER the cart-level
// discount — the same total the cart showed when Hold was pressed.
//
// Reported bug: a cart of 80,000 with a 16,000 discount (total 64,000) was held
// and the ticket's card said 80,000. The discount itself was saved fine (and
// came back on Resume); `heldOrderTotal` just never subtracted it.
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/utils/held_order_totals.dart';

CartItem _line(int id, double price, int qty, {double taxRate = 0}) => CartItem(
      id: 'L$id',
      product:
          Product.sample().copyWith(id: id, price: price, taxRate: taxRate),
      qty: qty,
      addedAt: 0,
    );

HeldOrder _held(List<CartItem> items, {double? discount}) => HeldOrder(
      id: 1,
      status: 'open',
      cartItems: items,
      invoiceDiscount: discount,
    );

void main() {
  group('heldOrderTotal with a cart-level discount', () {
    test('the reported case: 80,000 less a 16,000 discount is 64,000', () {
      expect(
          heldOrderTotal(_held([_line(1, 80000, 1)], discount: 16000)), 64000);
    });

    test('no discount (or none saved) is still subtotal + tax', () {
      final items = [_line(1, 10, 2, taxRate: 0.10), _line(2, 5, 1)];
      expect(heldOrderTotal(_held(items)), closeTo(27.0, 1e-9));
      expect(heldOrderTotal(_held(items, discount: 0)), closeTo(27.0, 1e-9));
    });

    test('tax is charged on what is left after the discount', () {
      // 100 at 10% tax, 20 off: taxable 80 -> tax 8 -> total 88.
      expect(
          heldOrderTotal(
              _held([_line(1, 100, 1, taxRate: 0.10)], discount: 20)),
          closeTo(88.0, 1e-9));
    });

    test('the discount is prorated across lines taxed at different rates', () {
      // A 60 (no tax) + B 40 (10%), 10 off: B carries 4 of it -> taxable 36
      // -> tax 3.60 -> 100 - 10 + 3.60.
      final items = [_line(1, 60, 1), _line(2, 40, 1, taxRate: 0.10)];
      expect(heldOrderTotal(_held(items, discount: 10)), closeTo(93.6, 1e-9));
    });

    test('a discount can never take the total below zero', () {
      expect(
          heldOrderTotal(_held([_line(1, 20, 1, taxRate: 0.10)], discount: 30)),
          0);
    });
  });

  group('a held ticket\'s total equals the cart\'s own total', () {
    // The cart is the source of truth for what the cashier saw; a ticket held
    // from it must show the same number.
    void expectSameAsCart(
        List<CartItem> items, double discount, DiscountType type) {
      final cart = CartState.initial().copyWith(
        items: items,
        discount: discount,
        discountType: type,
      );
      final held = _held(items, discount: cart.discountAmount);
      expect(heldOrderTotal(held), closeTo(cart.finalTotal, 1e-6),
          reason: '${type.name} discount $discount');
    }

    test('fixed discount', () {
      expectSameAsCart([_line(1, 80000, 1)], 16000, DiscountType.fixed);
    });

    test('percent discount', () {
      expectSameAsCart([_line(1, 80000, 1)], 20, DiscountType.percent);
    });

    test('several lines, mixed tax rates, fixed and percent', () {
      final items = [
        _line(1, 12.5, 3, taxRate: 0.10),
        _line(2, 4, 2),
        _line(3, 30, 1, taxRate: 0.05),
      ];
      expectSameAsCart(items, 7.25, DiscountType.fixed);
      expectSameAsCart(items, 15, DiscountType.percent);
    });

    test('no discount', () {
      expectSameAsCart([_line(1, 12.5, 3, taxRate: 0.10), _line(2, 4, 2)], 0,
          DiscountType.fixed);
    });
  });
}
