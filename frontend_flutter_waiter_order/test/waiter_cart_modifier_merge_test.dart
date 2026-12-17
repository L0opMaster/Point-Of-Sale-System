import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_waiter_order/features/waiter/models/waiter_cart_item.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/models/waiter_product.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/providers/waiter_cart_provider.dart';

/// Covers the cart/model merge logic for per-unit product modifiers: a
/// [WaiterCartItem.selectionKey] identifies a line by (product, modifier
/// combination, note), and [WaiterCartNotifier] merges any add that matches
/// an existing line's key instead of always appending — same concept as
/// `frontend-flutter-pos`'s `CartItem.selectionKey`/`CartNotifier`
/// (see that app's `cart_modifier_merge_test.dart`), reused here.
WaiterProduct icedLatte() => const WaiterProduct(
      id: 42,
      nameEn: 'Iced Latte',
      nameKm: 'ខេមខាបូឈីណូទឹកកក',
      price: 3.00,
      categoryId: 1,
      categoryNameEn: 'Drinks',
      categoryNameKm: null,
      modifierGroups: [],
    );

WaiterModifierSelection sugar(final String label, final int optionId) =>
    WaiterModifierSelection(
      groupId: 1,
      groupNameEn: 'Sugar Level',
      groupNameKm: null,
      option: WaiterModifierOption(
        id: optionId,
        nameEn: label,
        nameKm: null,
        priceDelta: 0,
      ),
    );

WaiterModifierSelection iceLevel(final String label, final int optionId) =>
    WaiterModifierSelection(
      groupId: 2,
      groupNameEn: 'Ice Level',
      groupNameKm: null,
      option: WaiterModifierOption(
        id: optionId,
        nameEn: label,
        nameKm: null,
        priceDelta: 0,
      ),
    );

void main() {
  ProviderContainer buildContainer() => ProviderContainer();

  test(
      'shared modifiers: one call for quantity 2 with the same modifiers '
      'stays one line', () {
    final container = buildContainer();
    addTearDown(container.dispose);
    final notifier = container.read(waiterCartProvider.notifier);

    notifier.addItem(WaiterCartItem(
      lineId: notifier.nextLineId(),
      product: icedLatte(),
      quantity: 2,
      selections: [sugar('50%', 1)],
    ));

    final items = container.read(waiterCartProvider);
    expect(items.length, 1,
        reason: 'shared-modifier default must stay one line');
    expect(items.single.quantity, 2);
    expect(items.single.selections.single.option.nameEn, '50%');
  });

  test(
      're-adding the same product with the same modifiers merges into the '
      'existing line (same modifiers merge)', () {
    final container = buildContainer();
    addTearDown(container.dispose);
    final notifier = container.read(waiterCartProvider.notifier);

    notifier.addItem(WaiterCartItem(
      lineId: notifier.nextLineId(),
      product: icedLatte(),
      quantity: 1,
      selections: [sugar('50%', 1)],
    ));
    // Re-add the exact same product+modifier combination, as if the
    // waiter opened the modifier sheet again and picked the same option.
    notifier.addItem(WaiterCartItem(
      lineId: notifier.nextLineId(),
      product: icedLatte(),
      quantity: 1,
      selections: [sugar('50%', 1)],
    ));

    final items = container.read(waiterCartProvider);
    expect(items.length, 1,
        reason: 'identical combination must merge, not duplicate');
    expect(items.single.quantity, 2);
  });

  test(
      're-adding the same product with different modifiers stays a separate '
      'line (different modifiers remain separate)', () {
    final container = buildContainer();
    addTearDown(container.dispose);
    final notifier = container.read(waiterCartProvider.notifier);

    notifier.addItem(WaiterCartItem(
      lineId: notifier.nextLineId(),
      product: icedLatte(),
      quantity: 1,
      selections: [sugar('50%', 1)],
    ));
    notifier.addItem(WaiterCartItem(
      lineId: notifier.nextLineId(),
      product: icedLatte(),
      quantity: 1,
      selections: [sugar('100%', 2)],
    ));

    final items = container.read(waiterCartProvider);
    expect(items.length, 2, reason: 'different combinations must never merge');
    final byOption = {
      for (final i in items) i.selections.single.option.nameEn: i.quantity,
    };
    expect(byOption['50%'], 1);
    expect(byOption['100%'], 1);
  });

  test(
      'different modifiers for the same quantity: "Customize each" produces '
      'one line per distinct combination', () {
    final container = buildContainer();
    addTearDown(container.dispose);
    final notifier = container.read(waiterCartProvider.notifier);

    notifier.addItemsWithPerUnitModifiers(
      product: icedLatte(),
      perUnitModifiers: [
        [sugar('50%', 1)],
        [sugar('100%', 2)],
      ],
    );

    final items = container.read(waiterCartProvider);
    expect(items.length, 2,
        reason: 'two different per-unit combinations must stay separate lines');
    final byOption = {
      for (final i in items) i.selections.single.option.nameEn: i.quantity,
    };
    expect(byOption['50%'], 1);
    expect(byOption['100%'], 1);
  });

  test(
      'Ice Latte x 3, two units share a modifier: [50%, 50%, 100%] '
      'collapses to quantity-2 "50%" + quantity-1 "100%"', () {
    final container = buildContainer();
    addTearDown(container.dispose);
    final notifier = container.read(waiterCartProvider.notifier);

    notifier.addItemsWithPerUnitModifiers(
      product: icedLatte(),
      perUnitModifiers: [
        [sugar('50%', 1)],
        [sugar('50%', 1)],
        [sugar('100%', 2)],
      ],
    );

    final items = container.read(waiterCartProvider);
    expect(items.length, 2);
    final byOption = {
      for (final i in items) i.selections.single.option.nameEn: i.quantity,
    };
    expect(byOption['50%'], 2);
    expect(byOption['100%'], 1);
  });

  test(
      'selectionKey ignores modifier list order (same options, different '
      'order, still merges — modifier order does not affect merging)', () {
    final container = buildContainer();
    addTearDown(container.dispose);
    final notifier = container.read(waiterCartProvider.notifier);

    final sugar50 = sugar('50%', 1);
    final lessIce = iceLevel('Less Ice', 10);

    notifier.addItem(WaiterCartItem(
      lineId: notifier.nextLineId(),
      product: icedLatte(),
      quantity: 1,
      selections: [sugar50, lessIce],
    ));
    notifier.addItem(WaiterCartItem(
      lineId: notifier.nextLineId(),
      product: icedLatte(),
      quantity: 1,
      selections: [lessIce, sugar50], // same two selections, reversed order
    ));

    final items = container.read(waiterCartProvider);
    expect(items.length, 1);
    expect(items.single.quantity, 2);
  });

  test(
      'notes are respected when merging: same modifiers + same note merge, '
      'same modifiers + different note stay separate', () {
    final container = buildContainer();
    addTearDown(container.dispose);
    final notifier = container.read(waiterCartProvider.notifier);

    notifier.addItem(WaiterCartItem(
      lineId: notifier.nextLineId(),
      product: icedLatte(),
      quantity: 1,
      note: 'No sugar please',
      selections: [sugar('50%', 1)],
    ));
    // Same modifiers, same note -> must merge.
    notifier.addItem(WaiterCartItem(
      lineId: notifier.nextLineId(),
      product: icedLatte(),
      quantity: 1,
      note: 'No sugar please',
      selections: [sugar('50%', 1)],
    ));
    // Same modifiers, different note -> must stay a separate line.
    notifier.addItem(WaiterCartItem(
      lineId: notifier.nextLineId(),
      product: icedLatte(),
      quantity: 1,
      note: 'Extra hot',
      selections: [sugar('50%', 1)],
    ));

    final items = container.read(waiterCartProvider);
    expect(items.length, 2,
        reason: 'note is part of the merge identity, same as POS');
    final byNote = {for (final i in items) i.note: i.quantity};
    expect(byNote['No sugar please'], 2);
    expect(byNote['Extra hot'], 1);
  });

  test('a note vs. no note never silently merge', () {
    final container = buildContainer();
    addTearDown(container.dispose);
    final notifier = container.read(waiterCartProvider.notifier);

    notifier.addItem(WaiterCartItem(
      lineId: notifier.nextLineId(),
      product: icedLatte(),
      quantity: 1,
      selections: [sugar('50%', 1)],
    ));
    notifier.addItem(WaiterCartItem(
      lineId: notifier.nextLineId(),
      product: icedLatte(),
      quantity: 1,
      note: 'No sugar please',
      selections: [sugar('50%', 1)],
    ));

    final items = container.read(waiterCartProvider);
    expect(items.length, 2);
  });

  test(
      'toRequestJson format is unchanged after a per-unit-modifiers add '
      '(productId/quantity/modifierSelections shape preserved)', () {
    final container = buildContainer();
    addTearDown(container.dispose);
    final notifier = container.read(waiterCartProvider.notifier);

    notifier.addItemsWithPerUnitModifiers(
      product: icedLatte(),
      perUnitModifiers: [
        [sugar('50%', 1)],
      ],
      note: 'Test note',
    );

    final json = container.read(waiterCartProvider).single.toRequestJson();
    expect(json['productId'], 42);
    expect(json['quantity'], 1);
    expect(json['note'], 'Test note');
    expect(json['modifierSelections'], [
      {'groupId': 1, 'optionId': 1},
    ]);
  });
}
