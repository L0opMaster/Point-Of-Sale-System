// The waiter previews an order's tax from each product's own effective rate —
// the backend works that rate out from the Global Tax switch and the item's own
// switch, and prices the order itself when it is submitted. Different products
// carry different rates: every line is taxed at its own, never one rate across
// the whole order, and an untaxed order shows no tax.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_waiter_order/features/waiter/models/waiter_cart_item.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/models/waiter_product.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/providers/waiter_cart_provider.dart';

WaiterProduct _product(int id, {double price = 100, double taxRate = 0}) =>
    WaiterProduct(
      id: id,
      nameEn: 'Item $id',
      nameKm: null,
      price: price,
      categoryId: 1,
      categoryNameEn: null,
      categoryNameKm: null,
      modifierGroups: const [],
      effectiveTaxRate: taxRate,
    );

ProviderContainer _cartWith(List<WaiterProduct> products, {int quantity = 1}) {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  final notifier = container.read(waiterCartProvider.notifier);
  for (final product in products) {
    notifier.addItem(WaiterCartItem(
      lineId: notifier.nextLineId(),
      product: product,
      quantity: quantity,
    ));
  }
  return container;
}

void main() {
  test('every line is taxed at its own rate: 10% + untaxed + 5% + 15%', () {
    final c = _cartWith([
      _product(1, taxRate: 0.10), // coffee
      _product(2), // cake — Tax OFF
      _product(3, taxRate: 0.05), // beer
      _product(4, taxRate: 0.15), // pizza
    ]);

    expect(c.read(waiterCartSubtotalProvider), 400);
    expect(c.read(waiterCartTaxProvider), closeTo(30, 1e-9));
    expect(c.read(waiterCartTotalProvider), closeTo(430, 1e-9));
  });

  test('quantities multiply the line before it is taxed', () {
    final c = _cartWith([_product(1, price: 4.5, taxRate: 0.10)], quantity: 3);

    expect(c.read(waiterCartTaxProvider), closeTo(1.35, 1e-9));
  });

  test('no taxable product (or Global Tax off) means no tax at all', () {
    final c = _cartWith([_product(1), _product(2)]);

    expect(c.read(waiterCartTaxProvider), 0);
    expect(c.read(waiterCartTotalProvider), c.read(waiterCartSubtotalProvider));
  });

  test('WaiterProduct reads the effective rate the backend sends', () {
    final taxed = WaiterProduct.fromJson({'id': 1, 'price': 10, 'effectiveTaxRate': 0.1});
    final older = WaiterProduct.fromJson({'id': 2, 'price': 10});

    expect(taxed.effectiveTaxRate, 0.1);
    expect(older.effectiveTaxRate, 0, reason: 'an older backend never taxes on the waiter\'s preview');
  });
}
