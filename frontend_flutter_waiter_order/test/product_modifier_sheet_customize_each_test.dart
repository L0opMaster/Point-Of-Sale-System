import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_waiter_order/core/providers/currency_provider.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/models/waiter_product.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/providers/waiter_cart_provider.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/widgets/product_modifier_sheet.dart';
import 'package:frontend_flutter_waiter_order/l10n/generated/app_localizations.dart';

/// Covers the "Apply to all" / "Customize each" modifier-sheet UI: default
/// unchanged shared-modifier behavior, per-unit selection producing
/// separate/merged cart lines through the already-implemented
/// `WaiterCartNotifier.addItemsWithPerUnitModifiers`/`WaiterCartItem
/// .selectionKey`, independent per-unit required-group validation,
/// multiple modifier groups, modifier price deltas, cancel/scrim dismiss,
/// and reducing quantity back to 1. Mirrors
/// `frontend-flutter-pos`'s `product_modifier_sheet_customize_each_test.dart`,
/// adapted to this app's models/providers/l10n.
///
/// Sugar Level (required, single-select, price delta on 100%) + Toppings
/// (optional, multi-select, two priced options) — covers required groups,
/// multiple groups, single vs multi select, and price differences in one
/// product definition.
WaiterProduct icedLatte() => const WaiterProduct(
      id: 42,
      nameEn: 'Iced Latte',
      nameKm: 'ខេមខាបូឈីណូទឹកកក',
      price: 3.00,
      categoryId: 1,
      categoryNameEn: 'Drinks',
      categoryNameKm: null,
      modifierGroups: [
        WaiterModifierGroup(
          id: 1,
          nameEn: 'Sugar Level',
          nameKm: 'កម្រិតស្ករ',
          required: true,
          multiSelect: false,
          options: [
            WaiterModifierOption(
                id: 10, nameEn: '50%', nameKm: '50%', priceDelta: 0),
            WaiterModifierOption(
                id: 11, nameEn: '100%', nameKm: '100%', priceDelta: 0.10),
          ],
        ),
        WaiterModifierGroup(
          id: 2,
          nameEn: 'Toppings',
          nameKm: 'គ្រឿងបន្ថែម',
          required: false,
          multiSelect: true,
          options: [
            WaiterModifierOption(
                id: 20, nameEn: 'Pearl', nameKm: 'គុជខ្យង', priceDelta: 0.25),
            WaiterModifierOption(
                id: 21, nameEn: 'Jelly', nameKm: 'វុ្នដុំ', priceDelta: 0.15),
          ],
        ),
      ],
    );

void main() {
  /// Pumps the sheet inside a host `MaterialApp`+`Scaffold` with a button
  /// that opens it, exactly like `product_selection_screen.dart` does,
  /// wired to a real `ProviderContainer` so cart state can be read back
  /// after interacting with the sheet.
  Future<ProviderContainer> pumpSheet(
    final WidgetTester tester,
    final WaiterProduct product,
  ) async {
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
      overrides: [
        // Deterministic currency for price-text assertions below — this
        // test has no real backend to answer /api/settings/general, and
        // the un-overridden fallback (KHR) rounds to whole numbers,
        // which would hide the very cent-level deltas test 6 checks for.
        currencyCodeProvider.overrideWith((final ref) async => 'USD'),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: const [Locale('en'), Locale('km')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (final context) => ElevatedButton(
                onPressed: () async {
                  final result = await showProductModifierSheet(
                    context,
                    product: product,
                    lineId: container
                        .read(waiterCartProvider.notifier)
                        .nextLineId(),
                  );
                  if (result != null) {
                    container.read(waiterCartProvider.notifier).addItem(result);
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

  Future<void> setQty(final WidgetTester tester, final int target) async {
    var remaining = target;
    while (remaining > 1) {
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      remaining--;
    }
  }

  Finder addButtonFinder() => find.widgetWithText(FilledButton, 'Add to Cart');

  testWidgets('1. shared modifiers: Ice Latte x2 + Sugar 50% for both stays one line, qty 2',
      (final tester) async {
    final container = await pumpSheet(tester, icedLatte());
    await setQty(tester, 2);

    // Default "Apply to all" mode — no per-unit UI shown at all.
    expect(find.text('Customize each'), findsOneWidget); // toggle exists...
    expect(find.byType(ChoiceChip), findsNothing); // ...but no unit chips yet (not selected)

    await tester.tap(find.text('50%'));
    await tester.pumpAndSettle();
    await tester.tap(addButtonFinder());
    await tester.pumpAndSettle();

    final items = container.read(waiterCartProvider);
    expect(items.length, 1, reason: 'shared modifier default must stay one line');
    expect(items.single.quantity, 2);
    expect(items.single.selections.single.option.nameEn, '50%');
  });

  testWidgets(
      '2. different modifiers per unit: Ice Latte x2, Customize each: Cup 1 = '
      'Sugar 50%, Cup 2 = Sugar 100% -> two separate lines', (final tester) async {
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

    final items = container.read(waiterCartProvider);
    expect(items.length, 2, reason: 'different per-unit modifiers must stay separate lines');
    final byOption = {
      for (final i in items) i.selections.single.option.nameEn: i.quantity,
    };
    expect(byOption['50%'], 1);
    expect(byOption['100%'], 1);
  });

  testWidgets(
      '3. 50%, 50%, 100%: Ice Latte x3, Customize each -> qty-2 "50%" + qty-1 '
      '"100%"', (final tester) async {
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

    final items = container.read(waiterCartProvider);
    expect(items.length, 2);
    final byOption = {
      for (final i in items) i.selections.single.option.nameEn: i.quantity,
    };
    expect(byOption['50%'], 2);
    expect(byOption['100%'], 1);
  });

  testWidgets(
      '4. required modifiers: Add stays disabled until every unit has a '
      'selection, and enables once complete', (final tester) async {
    final container = await pumpSheet(tester, icedLatte());
    await setQty(tester, 2);
    await tester.tap(find.text('Customize each'));
    await tester.pumpAndSettle();

    // Only unit 1 gets a selection; unit 2's required "Sugar Level" is left empty.
    await tester.tap(find.text('50%'));
    await tester.pumpAndSettle();

    FilledButton addButton() => tester.widget<FilledButton>(addButtonFinder());
    expect(addButton().onPressed, isNull,
        reason: 'unit 2 is missing its required Sugar Level selection');
    expect(container.read(waiterCartProvider), isEmpty);

    // Completing unit 2's required selection unblocks it.
    await tester.tap(find.textContaining('Unit 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('100%'));
    await tester.pumpAndSettle();
    expect(addButton().onPressed, isNotNull);

    await tester.tap(addButtonFinder());
    await tester.pumpAndSettle();
    expect(container.read(waiterCartProvider).length, 2);
  });

  testWidgets(
      '5. multiple modifier groups: required single-select + optional '
      'multi-select both resolve correctly per unit', (final tester) async {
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

    final items = container.read(waiterCartProvider);
    expect(items.length, 2);
    final unit1 = items
        .firstWhere((final i) => i.selections.any((final m) => m.option.nameEn == '50%'));
    final unit2 = items
        .firstWhere((final i) => i.selections.any((final m) => m.option.nameEn == '100%'));
    expect(unit1.selections.map((final m) => m.option.nameEn),
        containsAll(['50%', 'Pearl']));
    expect(unit2.selections.map((final m) => m.option.nameEn),
        containsAll(['100%', 'Jelly']));
  });

  testWidgets('6. modifier prices: price differences are reflected in each line',
      (final tester) async {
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

    // The live line-total preview reflects the sum of each unit's own
    // price (3.00 + 3.10 = 6.10), not a flat price*qty (which would be
    // 6.00) — confirms the per-unit total path, not just the final
    // per-line prices asserted below.
    expect(find.text('\$6.10'), findsOneWidget);

    await tester.tap(addButtonFinder());
    await tester.pumpAndSettle();

    final items = container.read(waiterCartProvider);
    final line50 =
        items.firstWhere((final i) => i.selections.single.option.nameEn == '50%');
    final line100 =
        items.firstWhere((final i) => i.selections.single.option.nameEn == '100%');
    expect(line50.unitPrice, 3.00);
    expect(line100.unitPrice, 3.10);
  });

  testWidgets('7a. cancel (X button) does not modify the cart', (final tester) async {
    final container = await pumpSheet(tester, icedLatte());
    await setQty(tester, 2);
    await tester.tap(find.text('Customize each'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('50%'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expect(container.read(waiterCartProvider), isEmpty);
  });

  testWidgets('7b. dismissing the sheet (scrim tap) does not modify the cart',
      (final tester) async {
    final container = await pumpSheet(tester, icedLatte());
    await setQty(tester, 2);
    await tester.tap(find.text('Customize each'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('50%'));
    await tester.pumpAndSettle();

    // Tap the scrim above the sheet to dismiss it without confirming.
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    expect(find.text('Customize each'), findsNothing);
    expect(container.read(waiterCartProvider), isEmpty);
  });

  testWidgets(
      '8. reducing quantity back to 1 hides "Customize each" and reverts to '
      'the shared-modifier default without crashing', (final tester) async {
    final container = await pumpSheet(tester, icedLatte());
    await setQty(tester, 2);
    await tester.tap(find.text('Customize each'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('50%'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.remove));
    await tester.pumpAndSettle();

    // Toggle/unit UI gone at quantity 1; the sheet still works as a normal
    // single shared-modifier add.
    expect(find.text('Customize each'), findsNothing);
    expect(find.textContaining('Unit 1'), findsNothing);

    await tester.tap(addButtonFinder());
    await tester.pumpAndSettle();

    final items = container.read(waiterCartProvider);
    expect(items.length, 1);
    expect(items.single.quantity, 1);
    // Unit 1's selection (50%) was carried over into the shared map rather
    // than silently discarded.
    expect(items.single.selections.single.option.nameEn, '50%');
  });
}
