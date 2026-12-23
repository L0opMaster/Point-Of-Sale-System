import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/models/waiter_cart_item.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/models/waiter_product.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/providers/waiter_cart_provider.dart';

void main() {
  WaiterProduct trackedProduct({double available = 3, bool outOfStock = false}) {
    return WaiterProduct(
      id: 101,
      nameEn: 'Iced Coffee',
      nameKm: 'កាហ្វេទឹកកក',
      price: 2.5,
      categoryId: 1,
      categoryNameEn: 'Drinks',
      categoryNameKm: 'ភេសជ្ជៈ',
      modifierGroups: const [],
      trackInventory: true,
      availableSaleQty: available,
      outOfStock: outOfStock,
    );
  }

  group('WaiterCartNotifier stock caps and reconciliation', () {
    test('clamps addItem and updateQuantity to tracked availableSaleQty', () {
      final cart = WaiterCartNotifier();
      final p = trackedProduct(available: 2);

      expect(
        cart.addItem(WaiterCartItem(lineId: 'l1', product: p, quantity: 2)),
        isTrue,
      );
      expect(cart.qtyForProduct(101), 2);

      expect(
        cart.addItem(WaiterCartItem(lineId: 'l2', product: p, quantity: 1)),
        isFalse,
      );
      expect(cart.qtyForProduct(101), 2);

      expect(cart.updateQuantity('l1', 5), isFalse);
      expect(cart.qtyForProduct(101), 2);
    });

    test('reconcileProducts trims quantities when server stock drops', () {
      final cart = WaiterCartNotifier();
      final p = trackedProduct(available: 5);
      cart.addItem(WaiterCartItem(lineId: 'l1', product: p, quantity: 4));

      cart.reconcileProducts([trackedProduct(available: 2)]);
      expect(cart.qtyForProduct(101), 2);

      cart.reconcileProducts([trackedProduct(available: 0, outOfStock: true)]);
      expect(cart.state, isEmpty);
    });
  });
}
