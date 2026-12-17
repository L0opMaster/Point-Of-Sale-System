import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/modifier_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/product_modifier_sheet.dart';

import 'test_l10n_helper.dart';

/// Covers wiring the existing modifier-selection sheet to the per-unit cart
/// logic (`CartNotifier.addItemsWithPerUnitModifiers`, `CartItem.selectionKey`)
/// added earlier: "Apply to all" (unchanged default) vs "Customize each"
/// (new), including validation, multiple modifier groups, price deltas, and
/// cancel/back never mutating the cart.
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

/// Sugar Level (required, single-select, price delta on 100%) + Toppings
/// (optional, multi-select, two priced options) — covers required groups,
/// multiple groups, single vs multi select, and price differences in one
/// product definition.
Product icedLatte() => Product(
      id: 42,
      sku: 'LATTE',
      barcode: 'LATTE-BC',
      nameEn: 'Iced Latte',
      nameKm: 'ខេមខាបូឈីណូទឹកកក',
      price: 3.00,
      cost: 1.00,
      taxRate: 0,
      active: true,
      categoryId: 1,
      modifierGroups: const [
        ModifierGroupResponse(
          id: 1,
          nameEn: 'Sugar Level',
          nameKm: 'កម្រិតស្ករ',
          isRequired: true,
          multiSelect: false,
          active: true,
          displayOrder: 0,
          options: [
            ModifierOptionResponse(
                id: 10, nameEn: '50%', nameKm: '50%', priceDelta: 0, active: true, displayOrder: 0),
            ModifierOptionResponse(
                id: 11, nameEn: '100%', nameKm: '100%', priceDelta: 0.10, active: true, displayOrder: 1),
          ],
        ),
        ModifierGroupResponse(
          id: 2,
          nameEn: 'Toppings',
          nameKm: 'គ្រឿងបន្ថែម',
          isRequired: false,
          multiSelect: true,
          active: true,
          displayOrder: 1,
          options: [
            ModifierOptionResponse(
                id: 20, nameEn: 'Pearl', nameKm: 'គុជខ្យង', priceDelta: 0.25, active: true, displayOrder: 0),
            ModifierOptionResponse(
                id: 21, nameEn: 'Jelly', nameKm: 'វុ្នដុំ', priceDelta: 0.15, active: true, displayOrder: 1),
          ],
        ),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    // English pinned: Khmer is the app default, and these tests find English text.
    SharedPreferences.setMockInitialValues(<String, Object>{'app_language': 'en'});
  });

  /// Pumps the sheet inside a host `MaterialApp`+`Scaffold` with a button
  /// that opens it via `showModalBottomSheet`, exactly like `pos_screen.dart`
  /// does, wired to a real `ProviderContainer` so cart state can be read
  /// back after interacting with the sheet.
  Future<ProviderContainer> pumpSheet(WidgetTester tester, Product product) async {
    // The default 800x600 test surface is too short once the toggle + unit
    // chips + two modifier groups all render at once — the "Add" button
    // ends up laid out below the visible area. A taller surface (rather
    // than scrolling to each target individually) keeps every interaction
    // below straightforward.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = ProviderContainer(
      overrides: <Override>[
        cartServiceProvider.overrideWithValue(_NoopCartService()),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  final result = await showModalBottomSheet<CartItem>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => ProductModifierSheet(product: product),
                  );
                  if (result != null) {
                    container.read(cartProvider.notifier).addItem(result);
                  }
                },
                child: const Text('open'),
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

  Future<void> setQty(WidgetTester tester, int target) async {
    while (target > 1) {
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      target--;
    }
  }

  /// The sheet's own "Add {qty}" button, specifically — `find.textContaining
  /// ('Add')` also matches the unrelated "Add a note..." field hint, so this
  /// matches only the exact "Add <digits>" button label.
  Finder addButtonFinder() => find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            widget.data != null &&
            RegExp(r'^Add \d+$').hasMatch(widget.data!),
      );

  testWidgets('1. Ice Latte x2 + Sugar 50% for both stays one line, qty 2',
      (tester) async {
    final container = await pumpSheet(tester, icedLatte());
    await setQty(tester, 2);

    // Default "Apply to all" mode — no per-unit UI shown at all.
    expect(find.text('Customize each'), findsOneWidget); // toggle option exists...
    expect(find.byType(ChoiceChip), findsNothing); // ...but no unit chips yet (not selected)

    await tester.tap(find.text('50%'));
    await tester.pumpAndSettle();
    await tester.tap(addButtonFinder());
    await tester.pumpAndSettle();

    final items = container.read(cartProvider).items;
    expect(items.length, 1, reason: 'shared modifier default must stay one line');
    expect(items.single.qty, 2);
    expect(items.single.selectedModifiers.single.optionName, '50%');
  });

  testWidgets(
      '2. Ice Latte x2, Customize each: Cup 1 = Sugar 50%, Cup 2 = Sugar 100% '
      '-> two separate lines', (tester) async {
    final container = await pumpSheet(tester, icedLatte());
    await setQty(tester, 2);

    await tester.tap(find.text('Customize each'));
    await tester.pumpAndSettle();

    // Unit 1 is active by default — pick 50%.
    expect(find.textContaining('Unit 1'), findsOneWidget);
    expect(find.textContaining('Unit 2'), findsOneWidget);
    await tester.tap(find.text('50%'));
    await tester.pumpAndSettle();

    // Switch to unit 2 and pick 100%.
    await tester.tap(find.textContaining('Unit 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('100%'));
    await tester.pumpAndSettle();

    await tester.tap(addButtonFinder());
    await tester.pumpAndSettle();

    final items = container.read(cartProvider).items;
    expect(items.length, 2, reason: 'different per-unit modifiers must stay separate lines');
    final byOption = {for (final i in items) i.selectedModifiers.single.optionName: i.qty};
    expect(byOption['50%'], 1);
    expect(byOption['100%'], 1);
  });

  testWidgets(
      '3. Ice Latte x3, Customize each: 50%, 50%, 100% -> qty-2 "50%" + '
      'qty-1 "100%"', (tester) async {
    final container = await pumpSheet(tester, icedLatte());
    await setQty(tester, 3);

    await tester.tap(find.text('Customize each'));
    await tester.pumpAndSettle();

    // Unit 1 -> 50%
    await tester.tap(find.text('50%'));
    await tester.pumpAndSettle();
    // Unit 2 -> 50%
    await tester.tap(find.textContaining('Unit 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('50%'));
    await tester.pumpAndSettle();
    // Unit 3 -> 100%
    await tester.tap(find.textContaining('Unit 3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('100%'));
    await tester.pumpAndSettle();

    await tester.tap(addButtonFinder());
    await tester.pumpAndSettle();

    final items = container.read(cartProvider).items;
    expect(items.length, 2);
    final byOption = {for (final i in items) i.selectedModifiers.single.optionName: i.qty};
    expect(byOption['50%'], 2);
    expect(byOption['100%'], 1);
  });

  testWidgets('4. Required modifiers: Add is blocked until every unit has a selection',
      (tester) async {
    final container = await pumpSheet(tester, icedLatte());
    await setQty(tester, 2);
    await tester.tap(find.text('Customize each'));
    await tester.pumpAndSettle();

    // Only unit 1 gets a selection; unit 2's required "Sugar Level" is left empty.
    await tester.tap(find.text('50%'));
    await tester.pumpAndSettle();

    await tester.tap(addButtonFinder());
    await tester.pumpAndSettle();

    // Blocked — validation message shown, nothing added to the cart.
    expect(
      find.text('Please select an option for all required modifiers.'),
      findsOneWidget,
    );
    expect(container.read(cartProvider).items, isEmpty);

    // Completing unit 2's required selection unblocks it.
    await tester.tap(find.textContaining('Unit 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('100%'));
    await tester.pumpAndSettle();
    await tester.tap(addButtonFinder());
    await tester.pumpAndSettle();

    expect(container.read(cartProvider).items.length, 2);
  });

  testWidgets('5. Multiple modifier groups: required single-select + optional multi-select '
      'both resolve correctly per unit', (tester) async {
    final container = await pumpSheet(tester, icedLatte());
    await setQty(tester, 2);
    await tester.tap(find.text('Customize each'));
    await tester.pumpAndSettle();

    // Unit 1: Sugar 50% + Pearl topping.
    await tester.tap(find.text('50%'));
    await tester.tap(find.text('Pearl'));
    await tester.pumpAndSettle();

    // Unit 2: Sugar 100% + Jelly topping.
    await tester.tap(find.textContaining('Unit 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('100%'));
    await tester.tap(find.text('Jelly'));
    await tester.pumpAndSettle();

    await tester.tap(addButtonFinder());
    await tester.pumpAndSettle();

    final items = container.read(cartProvider).items;
    expect(items.length, 2);
    final unit1 = items.firstWhere((i) => i.selectedModifiers.any((m) => m.optionName == '50%'));
    final unit2 = items.firstWhere((i) => i.selectedModifiers.any((m) => m.optionName == '100%'));
    expect(unit1.selectedModifiers.map((m) => m.optionName), containsAll(['50%', 'Pearl']));
    expect(unit2.selectedModifiers.map((m) => m.optionName), containsAll(['100%', 'Jelly']));
  });

  testWidgets('6. Modifier price differences are reflected in each line and the totals',
      (tester) async {
    final container = await pumpSheet(tester, icedLatte());
    await setQty(tester, 2);
    await tester.tap(find.text('Customize each'));
    await tester.pumpAndSettle();

    // Unit 1: 50% (delta 0) -> unit price 3.00
    await tester.tap(find.text('50%'));
    await tester.pumpAndSettle();
    // Unit 2: 100% (delta +0.10) -> unit price 3.10
    await tester.tap(find.textContaining('Unit 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('100%'));
    await tester.pumpAndSettle();

    // The preview total itself isn't asserted on here: with no backend
    // reachable in this test, the currency provider falls back to KHR
    // (zero-decimal display), which would round both the correct 6.10 and
    // an incorrect flat (price * qty) = 6.00 down to the same displayed
    // "6" — the real assertion is on each line's own unitPrice below,
    // which is exact regardless of display currency.
    await tester.tap(addButtonFinder());
    await tester.pumpAndSettle();

    final items = container.read(cartProvider).items;
    final line50 = items.firstWhere((i) => i.selectedModifiers.single.optionName == '50%');
    final line100 = items.firstWhere((i) => i.selectedModifiers.single.optionName == '100%');
    expect(line50.unitPrice, 3.00);
    expect(line100.unitPrice, 3.10);
  });

  testWidgets('7a. Cancel (X button) does not modify the cart', (tester) async {
    final container = await pumpSheet(tester, icedLatte());
    await setQty(tester, 2);
    await tester.tap(find.text('Customize each'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('50%'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expect(container.read(cartProvider).items, isEmpty);
  });

  testWidgets('7b. Dismissing the sheet (back/scrim) does not modify the cart',
      (tester) async {
    final container = await pumpSheet(tester, icedLatte());
    await setQty(tester, 2);
    await tester.tap(find.text('Customize each'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('50%'));
    await tester.pumpAndSettle();

    // Tap the scrim above the sheet to dismiss it without confirming.
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    expect(find.byType(ProductModifierSheet), findsNothing);
    expect(container.read(cartProvider).items, isEmpty);
  });

  testWidgets(
      'reducing quantity back to 1 hides "Customize each" and reverts to the '
      'shared-modifier default without crashing', (tester) async {
    final container = await pumpSheet(tester, icedLatte());
    await setQty(tester, 2);
    await tester.tap(find.text('Customize each'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('50%'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.remove));
    await tester.pumpAndSettle();

    // Toggle/unit UI gone at qty 1; the sheet still works as a normal single
    // shared-modifier add.
    expect(find.text('Customize each'), findsNothing);
    expect(find.textContaining('Unit 1'), findsNothing);

    await tester.tap(addButtonFinder());
    await tester.pumpAndSettle();

    final items = container.read(cartProvider).items;
    expect(items.length, 1);
    expect(items.single.qty, 1);
  });

  testWidgets(
      '8. Editing an existing qty-2 shared-modifier line: switching to '
      'Customize each replaces it with separate per-unit lines',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final product = icedLatte();
    final container = ProviderContainer(
      overrides: <Override>[
        cartServiceProvider.overrideWithValue(_NoopCartService()),
      ],
    );
    addTearDown(container.dispose);

    // Seed the cart with an existing "2x Iced Latte, Sugar 50%" line —
    // the same shape as tapping a product tile with qty 2 and Sugar 50%
    // for both, i.e. the pre-existing line this bug report started from.
    final existing = CartItem(
      id: 'existing-line',
      product: product,
      qty: 2,
      addedAt: 0,
      selectedModifiers: const [
        SelectedModifier(
            groupId: 1, groupName: 'Sugar Level', optionId: 10, optionName: '50%', priceDelta: 0),
      ],
    );
    await container.read(cartProvider.notifier).addItem(existing);
    expect(container.read(cartProvider).items, hasLength(1));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  // Mirrors cart_items_list.dart's real `_editModifiers`:
                  // apply a non-null result onto the same line; a null
                  // result (the per-unit path) is a no-op here too, since
                  // that path already mutated the cart itself.
                  final result = await showModalBottomSheet<CartItem>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => ProductModifierSheet(
                      product: product,
                      initialItem: existing,
                    ),
                  );
                  if (result != null) {
                    container.read(cartProvider.notifier).setItemModifiers(
                          existing.id,
                          selectedModifiers: result.selectedModifiers,
                          qty: result.qty,
                          note: result.note,
                        );
                  }
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // The toggle is now available while editing, unlike before this fix.
    expect(find.text('Customize each'), findsOneWidget);
    await tester.tap(find.text('Customize each'));
    await tester.pumpAndSettle();

    // Unit 1 keeps 50% (pre-filled from the existing line); switch unit 2 to 100%.
    await tester.tap(find.textContaining('Unit 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('100%'));
    await tester.pumpAndSettle();

    // Editing shows "Update", not "Add 2" — same finder logic as
    // addButtonFinder() above, generalized to either label.
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();

    final items = container.read(cartProvider).items;
    expect(items.length, 2,
        reason: 'the original shared line must be replaced by two distinct per-unit lines');
    expect(items.any((i) => i.id == 'existing-line'), isFalse,
        reason: 'the original line must be removed, not left behind alongside the new ones');
    final byOption = {for (final i in items) i.selectedModifiers.single.optionName: i.qty};
    expect(byOption['50%'], 1);
    expect(byOption['100%'], 1);
  });
}
