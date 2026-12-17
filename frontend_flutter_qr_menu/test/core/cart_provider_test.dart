import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_qr_menu/core/models/modifier_option.dart';
import 'package:frontend_flutter_qr_menu/core/models/product.dart';
import 'package:frontend_flutter_qr_menu/core/models/selected_modifier.dart';
import 'package:frontend_flutter_qr_menu/core/providers/cart_provider.dart';

Product _product({
  double price = 5.0,
  bool trackInventory = false,
  double? availableSaleQty,
}) => Product(
  id: 1,
  categoryId: 1,
  nameEn: 'Iced Coffee',
  nameKm: 'កាហ្វេទឹកកក',
  description: null,
  imageUrl: null,
  price: price,
  modifierGroups: const [],
  trackInventory: trackInventory,
  availableSaleQty: availableSaleQty,
  outOfStock: trackInventory && (availableSaleQty ?? 0) <= 0,
  lowStock: false,
);

SelectedModifier _sizeModifier({
  required int optionId,
  double priceDelta = 0,
}) => SelectedModifier(
  groupId: 9,
  groupNameEn: 'Size',
  groupNameKm: 'ទំហំ',
  option: ModifierOption(
    id: optionId,
    nameEn: optionId == 90 ? 'Small' : 'Large',
    nameKm: optionId == 90 ? 'តូច' : 'ធំ',
    priceDelta: priceDelta,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('CartNotifier', () {
    test('starts empty', () {
      final notifier = CartNotifier();
      expect(notifier.state.isEmpty, isTrue);
      expect(notifier.state.itemCount, 0);
      expect(notifier.state.subtotal, 0.0);
    });

    test('addItem adds a new line and computes totals', () {
      final notifier = CartNotifier();
      notifier.addItem(
        product: _product(price: 7000),
        quantity: 2,
        modifiers: const [],
      );

      expect(notifier.state.items.length, 1);
      expect(notifier.state.itemCount, 2);
      expect(notifier.state.subtotal, 14000.0);
    });

    test('addItem includes modifier price deltas in the line total', () {
      final notifier = CartNotifier();
      notifier.addItem(
        product: _product(price: 7000),
        quantity: 1,
        modifiers: [_sizeModifier(optionId: 91, priceDelta: 1000)],
      );

      expect(notifier.state.items.single.unitPrice, 8000.0);
      expect(notifier.state.subtotal, 8000.0);
    });

    test('adding the same product + same modifiers merges into one line', () {
      final notifier = CartNotifier();
      final product = _product(price: 7000);
      notifier.addItem(
        product: product,
        quantity: 1,
        modifiers: [_sizeModifier(optionId: 91, priceDelta: 1000)],
      );
      notifier.addItem(
        product: product,
        quantity: 2,
        modifiers: [_sizeModifier(optionId: 91, priceDelta: 1000)],
      );

      expect(notifier.state.items.length, 1);
      expect(notifier.state.items.single.quantity, 3);
      expect(notifier.state.subtotal, 24000.0);
    });

    test(
      'adding the same product with different modifiers creates a separate line',
      () {
        final notifier = CartNotifier();
        final product = _product(price: 7000);
        notifier.addItem(
          product: product,
          quantity: 1,
          modifiers: [_sizeModifier(optionId: 90)],
        );
        notifier.addItem(
          product: product,
          quantity: 1,
          modifiers: [_sizeModifier(optionId: 91, priceDelta: 1000)],
        );

        expect(notifier.state.items.length, 2);
        expect(notifier.state.itemCount, 2);
      },
    );

    test('updateQuantity changes the line quantity', () {
      final notifier = CartNotifier();
      notifier.addItem(
        product: _product(price: 5),
        quantity: 1,
        modifiers: const [],
      );
      final lineId = notifier.state.items.single.lineId;

      notifier.updateQuantity(lineId, 4);

      expect(notifier.state.items.single.quantity, 4);
      expect(notifier.state.subtotal, 20.0);
    });

    test('updateQuantity to zero removes the line', () {
      final notifier = CartNotifier();
      notifier.addItem(
        product: _product(price: 5),
        quantity: 1,
        modifiers: const [],
      );
      final lineId = notifier.state.items.single.lineId;

      notifier.updateQuantity(lineId, 0);

      expect(notifier.state.isEmpty, isTrue);
    });

    test('removeItem removes only the targeted line', () {
      final notifier = CartNotifier();
      notifier.addItem(
        product: _product(price: 5),
        quantity: 1,
        modifiers: const [],
      );
      notifier.addItem(
        product: _product(price: 9),
        quantity: 1,
        modifiers: [_sizeModifier(optionId: 91, priceDelta: 1)],
      );
      final keepId = notifier.state.items.first.lineId;
      final removeId = notifier.state.items.last.lineId;

      notifier.removeItem(removeId);

      expect(notifier.state.items.length, 1);
      expect(notifier.state.items.single.lineId, keepId);
    });

    test('clear empties the cart', () {
      final notifier = CartNotifier();
      notifier.addItem(product: _product(), quantity: 3, modifiers: const []);

      notifier.clear();

      expect(notifier.state.isEmpty, isTrue);
      expect(notifier.state.itemCount, 0);
    });

    test(
      'bindTable restores a previously persisted cart for that table token',
      () async {
        final first = CartNotifier();
        await first.bindTable('table-token-1');
        first.addItem(
          product: _product(price: 5000),
          quantity: 2,
          modifiers: const [],
        );
        // Allow the fire-and-forget persist() to complete.
        await Future<void>.delayed(Duration.zero);

        final second = CartNotifier();
        await second.bindTable('table-token-1');

        expect(second.state.itemCount, 2);
        expect(second.state.subtotal, 10000.0);
      },
    );

    test('addItem is blocked once a tracked product hits its stock cap', () {
      final notifier = CartNotifier();
      final result = notifier.addItem(
        product: _product(trackInventory: true, availableSaleQty: 2),
        quantity: 3,
        modifiers: const [],
      );

      expect(result.ok, isFalse);
      expect(result.stockCapAvailableQty, 2);
      expect(notifier.state.isEmpty, isTrue);
    });

    test('addItem across two calls is capped by total cart quantity', () {
      final notifier = CartNotifier();
      final product = _product(trackInventory: true, availableSaleQty: 2);
      final first = notifier.addItem(
        product: product,
        quantity: 2,
        modifiers: const [],
      );
      final second = notifier.addItem(
        product: product,
        quantity: 1,
        modifiers: const [],
      );

      expect(first.ok, isTrue);
      expect(second.ok, isFalse);
      expect(second.stockCapAvailableQty, 2);
      expect(notifier.state.items.single.quantity, 2);
    });

    test('addItem never blocks an untracked product', () {
      final notifier = CartNotifier();
      final result = notifier.addItem(
        product: _product(trackInventory: false),
        quantity: 999,
        modifiers: const [],
      );

      expect(result.ok, isTrue);
      expect(notifier.state.items.single.quantity, 999);
    });

    test('updateQuantity is blocked past the stock cap', () {
      final notifier = CartNotifier();
      notifier.addItem(
        product: _product(trackInventory: true, availableSaleQty: 5),
        quantity: 2,
        modifiers: const [],
      );
      final lineId = notifier.state.items.single.lineId;

      final result = notifier.updateQuantity(lineId, 6);

      expect(result.ok, isFalse);
      expect(result.stockCapAvailableQty, 5);
      // Line stays at its last valid quantity — the blocked update never applied.
      expect(notifier.state.items.single.quantity, 2);
    });

    test(
      'updateQuantity excludes the line\'s own current quantity from the cap check',
      () {
        final notifier = CartNotifier();
        notifier.addItem(
          product: _product(trackInventory: true, availableSaleQty: 5),
          quantity: 2,
          modifiers: const [],
        );
        final lineId = notifier.state.items.single.lineId;

        // Raising this same line from 2 -> 5 only requires 5 units total,
        // not 2 (existing) + 5 (new) = 7 — the line isn't double-counted.
        final result = notifier.updateQuantity(lineId, 5);

        expect(result.ok, isTrue);
        expect(notifier.state.items.single.quantity, 5);
      },
    );

    test(
      'addItemsWithPerUnitModifiers creates a separate line per distinct combination',
      () {
        final notifier = CartNotifier();
        final product = _product(price: 2000);

        notifier.addItemsWithPerUnitModifiers(
          product: product,
          perUnitModifiers: [
            [_sizeModifier(optionId: 90)],
            [_sizeModifier(optionId: 91, priceDelta: 500)],
          ],
        );

        expect(notifier.state.items.length, 2);
        expect(notifier.state.itemCount, 2);
        expect(
          notifier.state.items.map((i) => i.quantity).toSet(),
          {1},
        );
      },
    );

    test(
      'addItemsWithPerUnitModifiers merges identical combinations via selectionKey',
      () {
        final notifier = CartNotifier();
        final product = _product(price: 2000);

        // 3 units: 50%, 50%, 100% -> qty-2 line + qty-1 line.
        notifier.addItemsWithPerUnitModifiers(
          product: product,
          perUnitModifiers: [
            [_sizeModifier(optionId: 90)],
            [_sizeModifier(optionId: 90)],
            [_sizeModifier(optionId: 91, priceDelta: 500)],
          ],
        );

        expect(notifier.state.items.length, 2);
        expect(notifier.state.itemCount, 3);
        final quantities = notifier.state.items
            .map((i) => i.quantity)
            .toList()
          ..sort();
        expect(quantities, [1, 2]);
      },
    );

    test(
      'addItemsWithPerUnitModifiers merges into an already-existing line',
      () {
        final notifier = CartNotifier();
        final product = _product(price: 2000);
        notifier.addItem(
          product: product,
          quantity: 1,
          modifiers: [_sizeModifier(optionId: 90)],
        );

        notifier.addItemsWithPerUnitModifiers(
          product: product,
          perUnitModifiers: [
            [_sizeModifier(optionId: 90)],
          ],
        );

        expect(notifier.state.items.length, 1);
        expect(notifier.state.items.single.quantity, 2);
      },
    );

    test('addItemsWithPerUnitModifiers is a no-op for an empty list', () {
      final notifier = CartNotifier();
      final result = notifier.addItemsWithPerUnitModifiers(
        product: _product(),
        perUnitModifiers: const [],
      );

      expect(result.ok, isTrue);
      expect(notifier.state.isEmpty, isTrue);
    });

    test(
      'addItemsWithPerUnitModifiers is blocked once a tracked product hits its stock cap',
      () {
        final notifier = CartNotifier();
        final product = _product(trackInventory: true, availableSaleQty: 1);

        final result = notifier.addItemsWithPerUnitModifiers(
          product: product,
          perUnitModifiers: [
            [_sizeModifier(optionId: 90)],
            [_sizeModifier(optionId: 91, priceDelta: 500)],
          ],
        );

        expect(result.ok, isFalse);
        expect(result.stockCapAvailableQty, 1);
        expect(notifier.state.isEmpty, isTrue);
      },
    );

    test('bindTable for a different token starts with an empty cart', () async {
      final first = CartNotifier();
      await first.bindTable('table-token-a');
      first.addItem(
        product: _product(price: 5000),
        quantity: 1,
        modifiers: const [],
      );
      await Future<void>.delayed(Duration.zero);

      final second = CartNotifier();
      await second.bindTable('table-token-b');

      expect(second.state.isEmpty, isTrue);
    });
  });

  test('cartProvider exposes a CartNotifier via Riverpod', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(cartProvider), isA<CartState>());
  });
}
