import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_qr_menu/core/models/modifier_group.dart';
import 'package:frontend_flutter_qr_menu/core/models/modifier_option.dart';
import 'package:frontend_flutter_qr_menu/core/models/product.dart';
import 'package:frontend_flutter_qr_menu/core/providers/cart_provider.dart';
import 'package:frontend_flutter_qr_menu/core/utils/money_formatter.dart';
import 'package:frontend_flutter_qr_menu/features/product/widgets/product_detail_sheet.dart';
import 'package:frontend_flutter_qr_menu/l10n/generated/app_localizations.dart';

/// Sugar Level (required, single-select, price delta on 100%) + Toppings
/// (optional, multi-select, two priced options) — covers required groups,
/// multiple groups, single vs multi select, and price differences in one
/// product definition. Mirrors `frontend-flutter-pos`'s and
/// `frontend_flutter_waiter_order`'s equivalent fixtures for this feature.
Product icedLatte() => const Product(
  id: 42,
  categoryId: 1,
  nameEn: 'Iced Latte',
  nameKm: 'ខេមខាបូឈីណូទឹកកក',
  description: null,
  imageUrl: null,
  price: 3.00,
  modifierGroups: [
    ModifierGroup(
      id: 1,
      nameEn: 'Sugar Level',
      nameKm: 'កម្រិតស្ករ',
      required: true,
      multiSelect: false,
      options: [
        ModifierOption(id: 10, nameEn: '50%', nameKm: '50%', priceDelta: 0),
        ModifierOption(
          id: 11,
          nameEn: '100%',
          nameKm: '100%',
          priceDelta: 0.10,
        ),
      ],
    ),
    ModifierGroup(
      id: 2,
      nameEn: 'Toppings',
      nameKm: 'គ្រឿងបន្ថែម',
      required: false,
      multiSelect: true,
      options: [
        ModifierOption(
          id: 20,
          nameEn: 'Pearl',
          nameKm: 'គុជខ្យង',
          priceDelta: 0.25,
        ),
        ModifierOption(
          id: 21,
          nameEn: 'Jelly',
          nameKm: 'វុ្នដុំ',
          priceDelta: 0.15,
        ),
      ],
    ),
  ],
  trackInventory: false,
  availableSaleQty: null,
  outOfStock: false,
  lowStock: false,
);

/// Opens [product]'s detail sheet the same way the real menu screen does,
/// against a taller viewport than the default 800x600 test surface — once
/// the toggle, unit chips, and two modifier groups all render at once, the
/// "Add" button ends up laid out below the visible area otherwise.
Future<ProviderContainer> _openSheet(WidgetTester tester, Product product) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final container = ProviderContainer();
  addTearDown(container.dispose);
  const formatter = MoneyFormatter(currencyCode: 'KHR', currencySymbol: '៛');

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        supportedLocales: const [Locale('en'), Locale('km')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showProductDetailSheet(
                  context,
                  product: product,
                  formatter: formatter,
                ),
                child: const Text('open'),
              ),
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

Future<void> _setQty(WidgetTester tester, int target) async {
  while (target > 1) {
    await tester.tap(find.byIcon(Icons.add));
    await tester.pump();
    target--;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Apply to all (default): Ice Latte x2 + Sugar 50% for both stays one line, qty 2', (
    tester,
  ) async {
    final container = await _openSheet(tester, icedLatte());
    await _setQty(tester, 2);

    // Default "Apply to all" mode — the toggle option exists but no unit
    // chips are shown until "Customize each" is actually selected.
    expect(find.text('Customize each'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);

    await tester.tap(find.text('50%'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    final items = container.read(cartProvider).items;
    expect(items.length, 1, reason: 'shared modifier default must stay one line');
    expect(items.single.quantity, 2);
    expect(items.single.modifiers.single.option.id, 10);
  });

  testWidgets(
    'Customize each: Cup 1 = Sugar 50%, Cup 2 = Sugar 100% -> two separate lines',
    (tester) async {
      final container = await _openSheet(tester, icedLatte());
      await _setQty(tester, 2);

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

      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      final items = container.read(cartProvider).items;
      expect(
        items.length,
        2,
        reason: 'different per-unit modifiers must stay separate lines',
      );
      final byOptionId = {
        for (final i in items) i.modifiers.single.option.id: i.quantity,
      };
      expect(byOptionId[10], 1);
      expect(byOptionId[11], 1);
    },
  );

  testWidgets(
    'Customize each x3: 50%, 50%, 100% -> qty-2 "50%" + qty-1 "100%"',
    (tester) async {
      final container = await _openSheet(tester, icedLatte());
      await _setQty(tester, 3);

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

      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      final items = container.read(cartProvider).items;
      expect(items.length, 2);
      final byOptionId = {
        for (final i in items) i.modifiers.single.option.id: i.quantity,
      };
      expect(byOptionId[10], 2);
      expect(byOptionId[11], 1);
    },
  );

  testWidgets(
    'Required modifiers: Add is disabled until every unit has a selection',
    (tester) async {
      await _openSheet(tester, icedLatte());
      await _setQty(tester, 2);
      await tester.tap(find.text('Customize each'));
      await tester.pumpAndSettle();

      // Only unit 1 gets a selection; unit 2's required "Sugar Level" is
      // left empty.
      await tester.tap(find.text('50%'));
      await tester.pumpAndSettle();

      var addButton = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(
        addButton.onPressed,
        isNull,
        reason: 'unit 2 is still missing a required Sugar Level selection',
      );

      // Completing unit 2's required selection unblocks it.
      await tester.tap(find.textContaining('Unit 2'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('100%'));
      await tester.pumpAndSettle();

      addButton = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(addButton.onPressed, isNotNull);
    },
  );

  testWidgets(
    'Multiple modifier groups: required single-select + optional multi-select resolve per unit',
    (tester) async {
      final container = await _openSheet(tester, icedLatte());
      await _setQty(tester, 2);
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

      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      final items = container.read(cartProvider).items;
      expect(items.length, 2);
      final unit1 = items.firstWhere(
        (i) => i.modifiers.any((m) => m.option.id == 10),
      );
      final unit2 = items.firstWhere(
        (i) => i.modifiers.any((m) => m.option.id == 11),
      );
      expect(unit1.modifiers.map((m) => m.option.id), containsAll([10, 20]));
      expect(unit2.modifiers.map((m) => m.option.id), containsAll([11, 21]));
    },
  );

  testWidgets(
    'Modifier price differences are reflected in each line',
    (tester) async {
      final container = await _openSheet(tester, icedLatte());
      await _setQty(tester, 2);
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

      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      final items = container.read(cartProvider).items;
      final line50 = items.firstWhere((i) => i.modifiers.single.option.id == 10);
      final line100 = items.firstWhere((i) => i.modifiers.single.option.id == 11);
      expect(line50.unitPrice, 3.00);
      expect(line100.unitPrice, 3.10);
    },
  );

  testWidgets(
    'Dismissing the sheet (scrim tap) does not modify the cart',
    (tester) async {
      final container = await _openSheet(tester, icedLatte());
      await _setQty(tester, 2);
      await tester.tap(find.text('Customize each'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('50%'));
      await tester.pumpAndSettle();

      // Tap the scrim above the sheet to dismiss it without confirming.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      expect(find.byType(ProductDetailSheet), findsNothing);
      expect(container.read(cartProvider).items, isEmpty);
    },
  );

  testWidgets(
    'reducing quantity back to 1 hides "Customize each" and reverts to the shared-modifier default',
    (tester) async {
      final container = await _openSheet(tester, icedLatte());
      await _setQty(tester, 2);
      await tester.tap(find.text('Customize each'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('50%'));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.remove));
      await tester.pumpAndSettle();

      // Toggle/unit UI gone at quantity 1; the sheet still works as a
      // normal single shared-modifier add, carrying over unit 1's pick.
      expect(find.text('Customize each'), findsNothing);
      expect(find.textContaining('Unit 1'), findsNothing);

      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      final items = container.read(cartProvider).items;
      expect(items.length, 1);
      expect(items.single.quantity, 1);
      expect(items.single.modifiers.single.option.id, 10);
    },
  );
}
