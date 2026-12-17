import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/cart_service.dart';

/// Covers the cart/model merge logic for per-unit product modifiers: a
/// [CartItem.selectionKey] identifies a line by (product, modifier
/// combination, note, discount), and [CartNotifier] merges any add that
/// matches an existing line's key instead of always appending — the same
/// concept `frontend_flutter_qr_menu`'s cart already uses, now reused here.
class _NoopCartService extends CartService {
  @override
  Future<void> clearCart() async {}
  @override
  Future<List<CartItem>> getCartItems() async => const [];
  @override
  Future<void> removeCartItem(String id) async {}
  @override
  Future<void> saveCartItems(List<CartItem> items) async {}
}

Product icedLatte() => Product(
      id: 42,
      sku: 'LATTE',
      barcode: 'LATTE-BC',
      nameEn: 'Iced Latte',
      nameKm: 'ខេមខាបូឈីណូទឹកកក',
      price: 3.00,
      cost: 1.00,
      taxRate: 0,
      stock: 100,
      active: true,
      trackInventory: false,
      imageUrl: null,
      categoryId: 1,
    );

SelectedModifier sugar(String label, int optionId) => SelectedModifier(
      groupId: 1,
      groupName: 'Sugar Level',
      optionId: optionId,
      optionName: label,
      priceDelta: 0,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  ProviderContainer buildContainer() {
    final container = ProviderContainer(
      overrides: <Override>[
        cartServiceProvider.overrideWithValue(_NoopCartService()),
      ],
    );
    return container;
  }

  test('shared modifiers: one call for qty 2 with the same modifiers stays one line',
      () async {
    final container = buildContainer();
    addTearDown(container.dispose);
    final notifier = container.read(cartProvider.notifier);

    await notifier.addItem(CartItem(
      id: 'line-1',
      product: icedLatte(),
      qty: 2,
      addedAt: 0,
      selectedModifiers: [sugar('50%', 1)],
    ));

    final items = container.read(cartProvider).items;
    expect(items.length, 1, reason: 'shared-modifier default must stay one line');
    expect(items.single.qty, 2);
    expect(items.single.selectedModifiers.single.optionName, '50%');
  });

  test(
      'different modifiers for the same quantity: "Customize each" produces one '
      'line per distinct combination', () async {
    final container = buildContainer();
    addTearDown(container.dispose);
    final notifier = container.read(cartProvider.notifier);

    await notifier.addItemsWithPerUnitModifiers(
      product: icedLatte(),
      perUnitModifiers: [
        [sugar('50%', 1)],
        [sugar('100%', 2)],
      ],
    );

    final items = container.read(cartProvider).items;
    expect(items.length, 2, reason: 'two different per-unit combinations must stay separate lines');
    final byOption = {for (final i in items) i.selectedModifiers.single.optionName: i.qty};
    expect(byOption['50%'], 1);
    expect(byOption['100%'], 1);
  });

  test(
      '3 units, two share a modifier: [50%, 50%, 100%] collapses to qty-2 '
      '"50%" + qty-1 "100%"', () async {
    final container = buildContainer();
    addTearDown(container.dispose);
    final notifier = container.read(cartProvider.notifier);

    await notifier.addItemsWithPerUnitModifiers(
      product: icedLatte(),
      perUnitModifiers: [
        [sugar('50%', 1)],
        [sugar('50%', 1)],
        [sugar('100%', 2)],
      ],
    );

    final items = container.read(cartProvider).items;
    expect(items.length, 2);
    final byOption = {for (final i in items) i.selectedModifiers.single.optionName: i.qty};
    expect(byOption['50%'], 2);
    expect(byOption['100%'], 1);
  });

  test('re-adding the same product with the same modifiers merges into the existing line',
      () async {
    final container = buildContainer();
    addTearDown(container.dispose);
    final notifier = container.read(cartProvider.notifier);

    // First add — mirrors ProductModifierSheet's "Add" -> addItem(result).
    await notifier.addItem(CartItem(
      id: 'line-1',
      product: icedLatte(),
      qty: 1,
      addedAt: 0,
      selectedModifiers: [sugar('50%', 1)],
    ));
    // Re-add the exact same product+modifier combination, as if the
    // cashier opened the modifier sheet again and picked the same option.
    await notifier.addItem(CartItem(
      id: 'line-2',
      product: icedLatte(),
      qty: 1,
      addedAt: 1,
      selectedModifiers: [sugar('50%', 1)],
    ));

    final items = container.read(cartProvider).items;
    expect(items.length, 1, reason: 'identical combination must merge, not duplicate');
    expect(items.single.qty, 2);
  });

  test('re-adding the same product with different modifiers stays a separate line',
      () async {
    final container = buildContainer();
    addTearDown(container.dispose);
    final notifier = container.read(cartProvider.notifier);

    await notifier.addItem(CartItem(
      id: 'line-1',
      product: icedLatte(),
      qty: 1,
      addedAt: 0,
      selectedModifiers: [sugar('50%', 1)],
    ));
    await notifier.addItem(CartItem(
      id: 'line-2',
      product: icedLatte(),
      qty: 1,
      addedAt: 1,
      selectedModifiers: [sugar('100%', 2)],
    ));

    final items = container.read(cartProvider).items;
    expect(items.length, 2, reason: 'different combinations must never merge');
    final byOption = {for (final i in items) i.selectedModifiers.single.optionName: i.qty};
    expect(byOption['50%'], 1);
    expect(byOption['100%'], 1);
  });

  test('selectionKey ignores modifier list order (same options, different order, still merges)',
      () async {
    final container = buildContainer();
    addTearDown(container.dispose);
    final notifier = container.read(cartProvider.notifier);

    final ice = SelectedModifier(
        groupId: 2, groupName: 'Ice Level', optionId: 10, optionName: 'Less Ice', priceDelta: 0);
    final sugar50 = sugar('50%', 1);

    await notifier.addItem(CartItem(
      id: 'line-1',
      product: icedLatte(),
      qty: 1,
      addedAt: 0,
      selectedModifiers: [sugar50, ice],
    ));
    await notifier.addItem(CartItem(
      id: 'line-2',
      product: icedLatte(),
      qty: 1,
      addedAt: 1,
      selectedModifiers: [ice, sugar50], // same two selections, reversed order
    ));

    final items = container.read(cartProvider).items;
    expect(items.length, 1);
    expect(items.single.qty, 2);
  });
}
