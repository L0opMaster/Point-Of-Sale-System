import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/config/pos_theme.dart';
import 'package:frontend_flutter_mobile_app/core/widgets/dialog_header.dart';
import 'package:frontend_flutter_mobile_app/core/widgets/pos_filter_chip.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/models/daily_purchase_models.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/daily_purchase_dialog.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/daily_purchases_screen.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/services/daily_purchase_service.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// In-memory stand-in for `/api/daily-purchases`.
class _MemoryService implements DailyPurchaseService {
  final List<DailyPurchase> rows = [];
  final List<String> listedRanges = [];
  int _nextId = 1;

  @override
  Future<List<DailyPurchase>> list({
    required String from,
    required String to,
  }) async {
    listedRanges.add('$from..$to');
    return rows
        .where(
          (r) =>
              r.purchaseDate.compareTo(from) >= 0 &&
              r.purchaseDate.compareTo(to) <= 0,
        )
        .toList();
  }

  @override
  Future<DailyPurchase> create(DailyPurchase p) async {
    final saved = DailyPurchase(
      id: _nextId++,
      purchaseDate: p.purchaseDate,
      itemName: p.itemName,
      quantity: p.quantity,
      unit: p.unit,
      unitPrice: p.unitPrice,
      totalPrice: p.totalPrice,
      note: p.note,
    );
    rows.add(saved);
    return saved;
  }

  @override
  Future<DailyPurchase> update(DailyPurchase p) async {
    final i = rows.indexWhere((r) => r.id == p.id);
    rows[i] = p;
    return p;
  }

  @override
  Future<void> delete(int id) async => rows.removeWhere((r) => r.id == id);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

String _today() {
  final d = DateTime.now();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

Widget _app(Widget home, {List<Override> overrides = const []}) =>
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    );

TextField _field(WidgetTester t, String key) =>
    t.widget<TextField>(find.byKey(ValueKey(key)));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('DailyPurchase', () {
    test('reads the backend response', () {
      final p = DailyPurchase.fromJson({
        'id': 4,
        'purchaseDate': '2026-10-06',
        'itemName': 'Pork',
        'quantity': 2.5,
        'unit': 'kg',
        'unitPrice': 18000,
        'totalPrice': 45000,
        'note': null,
      });
      expect(
        [p.id, p.itemName, p.quantity, p.unit, p.unitPrice, p.totalPrice],
        [4, 'Pork', 2.5, 'kg', 18000.0, 45000.0],
      );
    });

    test('the request carries name, qty, unit, price and total', () {
      const p = DailyPurchase(
        purchaseDate: '2026-10-06',
        itemName: 'Pork',
        quantity: 2.5,
        unit: 'kg',
        unitPrice: 18000,
        totalPrice: 45000,
      );
      expect(p.toJson(), {
        'purchaseDate': '2026-10-06',
        'itemName': 'Pork',
        'quantity': 2.5,
        'unit': 'kg',
        'unitPrice': 18000.0,
        'totalPrice': 45000.0,
      });
    });
  });

  group('form', () {
    Future<DailyPurchase? Function()> open(
      WidgetTester tester, {
      DailyPurchase? existing,
    }) async {
      DailyPurchase? result;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showDailyPurchaseDialog(
                context,
                existing: existing,
                initialDate: '2026-10-06',
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return () => result;
    }

    testWidgets('the total fills itself from qty x price', (tester) async {
      await open(tester);
      await tester.enterText(find.byKey(const ValueKey('dp-qty')), '2.5');
      await tester.enterText(find.byKey(const ValueKey('dp-price')), '18000');
      expect(_field(tester, 'dp-total').controller!.text, '45000');

      // Change the price: the total follows.
      await tester.enterText(find.byKey(const ValueKey('dp-price')), '17000');
      expect(_field(tester, 'dp-total').controller!.text, '42500');
    });

    testWidgets(
      'the header is a main-colour bar with white title text and a close button',
      (tester) async {
        final result = await open(tester);

        final bar = tester.widget<Container>(
          find
              .descendant(
                of: find.byType(DialogHeader),
                matching: find.byType(Container),
              )
              .first,
        );
        expect(bar.color, PosTheme.primaryGreen);
        expect(
          tester.widget<Text>(find.text('Add Purchase')).style?.color,
          Colors.white,
        );

        // The X closes it without saving.
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
        expect(find.byType(DailyPurchaseDialog), findsNothing);
        expect(result(), isNull);
      },
    );

    testWidgets('unit buttons: dark text on a light tint of the main colour', (
      tester,
    ) async {
      await open(tester);
      final chip = tester.widget<ActionChip>(
        find.widgetWithText(ActionChip, 'kg'),
      );
      final label = chip.label as Text;

      // Text is dark (not the washed-out default) ...
      expect(label.style!.color, PosTheme.textPrimary);
      // ... on the app's main colour, lightened, with a main-colour border.
      expect(
        chip.backgroundColor,
        PosTheme.primaryGreen.withValues(alpha: 0.15),
      );
      expect(chip.side!.color, PosTheme.primaryGreen);
    });

    testWidgets('typing a total works out the price', (tester) async {
      await open(tester);
      await tester.enterText(find.byKey(const ValueKey('dp-qty')), '4');
      await tester.enterText(find.byKey(const ValueKey('dp-total')), '10000');
      expect(_field(tester, 'dp-price').controller!.text, '2500');
    });

    testWidgets('saves the item with its unit and a unit chip fills the unit', (
      tester,
    ) async {
      final result = await open(tester);
      await tester.enterText(find.byKey(const ValueKey('dp-name')), 'Pork');
      await tester.enterText(find.byKey(const ValueKey('dp-qty')), '2.5');
      await tester.tap(find.widgetWithText(ActionChip, 'kg'));
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('dp-price')), '18000');
      await tester.enterText(find.byKey(const ValueKey('dp-note')), 'market');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(result()!.toJson(), {
        'purchaseDate': '2026-10-06',
        'itemName': 'Pork',
        'quantity': 2.5,
        'unit': 'kg',
        'unitPrice': 18000.0,
        'totalPrice': 45000.0,
        'note': 'market',
      });
    });

    testWidgets('a typed total that differs from qty x price is kept', (
      tester,
    ) async {
      final result = await open(tester);
      await tester.enterText(find.byKey(const ValueKey('dp-name')), 'Rice bag');
      await tester.enterText(find.byKey(const ValueKey('dp-qty')), '3');
      await tester.enterText(find.byKey(const ValueKey('dp-price')), '4000');
      // The seller gave a discount: 11,500 instead of 12,000.
      await tester.enterText(find.byKey(const ValueKey('dp-total')), '11500');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(result()!.totalPrice, 11500);
    });

    testWidgets('refuses a missing name, a zero qty and a missing price', (
      tester,
    ) async {
      final result = await open(tester);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(DailyPurchaseDialog)),
      );

      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(find.text(l10n.dailyPurchasesNameRequired), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('dp-name')), 'Ice');
      await tester.enterText(find.byKey(const ValueKey('dp-qty')), '0');
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(find.text(l10n.dailyPurchasesQtyInvalid), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('dp-qty')), '2');
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(find.text(l10n.dailyPurchasesPriceInvalid), findsOneWidget);

      expect(result(), isNull);
      expect(find.byType(DailyPurchaseDialog), findsOneWidget);
    });

    testWidgets('editing shows the saved values and keeps the id', (
      tester,
    ) async {
      final result = await open(
        tester,
        existing: const DailyPurchase(
          id: 9,
          purchaseDate: '2026-10-05',
          itemName: 'Eggs',
          quantity: 30,
          unit: 'pcs',
          unitPrice: 400,
          totalPrice: 12000,
        ),
      );
      expect(_field(tester, 'dp-name').controller!.text, 'Eggs');
      expect(_field(tester, 'dp-qty').controller!.text, '30');
      expect(_field(tester, 'dp-unit').controller!.text, 'pcs');
      expect(_field(tester, 'dp-price').controller!.text, '400');
      expect(_field(tester, 'dp-total').controller!.text, '12000');

      await tester.enterText(find.byKey(const ValueKey('dp-qty')), '60');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final saved = result()!;
      expect(
        [saved.id, saved.purchaseDate, saved.quantity, saved.totalPrice],
        [9, '2026-10-05', 60.0, 24000.0],
      );
    });
  });

  group('screen', () {
    Future<_MemoryService> pump(
      WidgetTester tester, {
      List<DailyPurchase> rows = const [],
    }) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final service = _MemoryService()..rows.addAll(rows);
      await tester.pumpWidget(
        _app(
          const DailyPurchasesScreen(),
          overrides: [dailyPurchaseServiceProvider.overrideWithValue(service)],
        ),
      );
      await tester.pumpAndSettle();
      return service;
    }

    testWidgets('lists today\'s purchases with the total spent', (
      tester,
    ) async {
      await pump(
        tester,
        rows: [
          DailyPurchase(
            id: 1,
            purchaseDate: _today(),
            itemName: 'Pork',
            quantity: 2.5,
            unit: 'kg',
            unitPrice: 18000,
            totalPrice: 45000,
          ),
          DailyPurchase(
            id: 2,
            purchaseDate: _today(),
            itemName: 'Rice bag',
            quantity: 3,
            unit: 'bag',
            unitPrice: 4000,
            totalPrice: 11500,
          ),
          const DailyPurchase(
            id: 3,
            purchaseDate: '2020-01-01',
            itemName: 'Old thing',
            quantity: 1,
            unitPrice: 1,
            totalPrice: 1,
          ),
        ],
      );

      expect(find.text('Pork'), findsOneWidget);
      expect(find.text('Rice bag'), findsOneWidget);
      expect(find.text('Old thing'), findsNothing); // not in today's period
      expect(find.textContaining('2.5 kg ×'), findsOneWidget);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(DailyPurchasesScreen)),
      );
      expect(find.text(l10n.dailyPurchasesCount(2)), findsOneWidget);
      // 45,000 + 11,500
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('dp-total-spent'))).data,
        contains('56,500'),
      );
    });

    testWidgets(
      'Show all lists every purchase, and tapping it again goes back to today',
      (tester) async {
        final service = await pump(
          tester,
          rows: [
            DailyPurchase(
              id: 1,
              purchaseDate: _today(),
              itemName: 'Pork',
              quantity: 1,
              unitPrice: 100,
              totalPrice: 100,
            ),
            const DailyPurchase(
              id: 2,
              purchaseDate: '2020-01-01',
              itemName: 'Old thing',
              quantity: 1,
              unitPrice: 50,
              totalPrice: 50,
            ),
            const DailyPurchase(
              id: 3,
              purchaseDate: '2024-06-15',
              itemName: 'Last year thing',
              quantity: 1,
              unitPrice: 25,
              totalPrice: 25,
            ),
          ],
        );
        expect(find.text('Old thing'), findsNothing); // today only

        await tester.tap(find.byKey(const ValueKey('dp-show-all')));
        await tester.pumpAndSettle();

        // Everything since the beginning, up to tomorrow.
        final range = service.listedRanges.last.split('..');
        expect(range[0], '2000-01-01');
        expect(DateTime.parse(range[1]).isAfter(DateTime.now()), isTrue);
        expect(find.text('Pork'), findsOneWidget);
        expect(find.text('Old thing'), findsOneWidget);
        expect(find.text('Last year thing'), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('dp-total-spent')))
              .data,
          contains('175'),
        );
        expect(
          tester
              .widget<PosFilterChip>(find.byKey(const ValueKey('dp-show-all')))
              .selected,
          isTrue,
        );

        // Tap again: back to today only.
        await tester.tap(find.byKey(const ValueKey('dp-show-all')));
        await tester.pumpAndSettle();
        expect(service.listedRanges.last.split('..')[0], _today());
        expect(find.text('Old thing'), findsNothing);
        expect(find.text('Pork'), findsOneWidget);
        expect(
          tester
              .widget<PosFilterChip>(find.byKey(const ValueKey('dp-show-all')))
              .selected,
          isFalse,
        );
      },
    );

    testWidgets(
      'Show all: white text on the main colour when on, outline when off',
      (tester) async {
        await pump(tester);
        Text label() => tester.widget<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('dp-show-all')),
            matching: find.byType(Text),
          ),
        );
        BoxDecoration pill() =>
            tester
                    .widget<AnimatedContainer>(
                      find.descendant(
                        of: find.byKey(const ValueKey('dp-show-all')),
                        matching: find.byType(AnimatedContainer),
                      ),
                    )
                    .decoration!
                as BoxDecoration;

        // Off: not the solid main colour.
        expect(pill().color, isNot(PosTheme.primaryGreen));
        expect(label().style!.color, isNot(Colors.white));

        await tester.tap(find.byKey(const ValueKey('dp-show-all')));
        await tester.pumpAndSettle();

        // On: solid main colour, white text.
        expect(pill().color, PosTheme.primaryGreen);
        expect(label().style!.color, Colors.white);
      },
    );

    testWidgets('a purchase dated tomorrow is not hidden by Show all', (
      tester,
    ) async {
      final t = DateTime.now().add(const Duration(days: 1));
      final tomorrow =
          '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
      await pump(
        tester,
        rows: [
          DailyPurchase(
            id: 1,
            purchaseDate: tomorrow,
            itemName: 'Pre-bought ice',
            quantity: 1,
            unitPrice: 100,
            totalPrice: 100,
          ),
        ],
      );
      expect(find.text('Pre-bought ice'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('dp-show-all')));
      await tester.pumpAndSettle();
      expect(find.text('Pre-bought ice'), findsOneWidget);
    });

    IconButton exportButton(WidgetTester tester, String key) =>
        tester.widget<IconButton>(find.byKey(ValueKey(key)));

    testWidgets('Print and Save PDF are off when there is nothing to print', (
      tester,
    ) async {
      await pump(tester);
      expect(exportButton(tester, 'export-print').onPressed, isNull);
      expect(exportButton(tester, 'export-pdf').onPressed, isNull);
    });

    testWidgets('Print and Save PDF are on when the period has purchases', (
      tester,
    ) async {
      await pump(
        tester,
        rows: [
          DailyPurchase(
            id: 1,
            purchaseDate: _today(),
            itemName: 'Pork',
            quantity: 1,
            unitPrice: 100,
            totalPrice: 100,
          ),
        ],
      );
      expect(exportButton(tester, 'export-print').onPressed, isNotNull);
      expect(exportButton(tester, 'export-pdf').onPressed, isNotNull);
    });

    testWidgets('add: fill the form, save, and it appears with the new total', (
      tester,
    ) async {
      final service = await pump(tester);

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('dp-name')), 'Ice');
      await tester.enterText(find.byKey(const ValueKey('dp-qty')), '5');
      await tester.enterText(find.byKey(const ValueKey('dp-unit')), 'bag');
      await tester.enterText(find.byKey(const ValueKey('dp-price')), '1500');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(service.rows.single.itemName, 'Ice');
      expect(service.rows.single.totalPrice, 7500);
      expect(find.text('Ice'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('dp-total-spent'))).data,
        contains('7,500'),
      );
    });

    testWidgets(
      'delete asks first, then removes it from the list and the total',
      (tester) async {
        final service = await pump(
          tester,
          rows: [
            DailyPurchase(
              id: 1,
              purchaseDate: _today(),
              itemName: 'Pork',
              quantity: 1,
              unitPrice: 100,
              totalPrice: 100,
            ),
          ],
        );

        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete').last);
        await tester.pumpAndSettle();
        // Cancel keeps it.
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(service.rows, hasLength(1));

        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete').last);
        await tester.pumpAndSettle();

        expect(service.rows, isEmpty);
        expect(find.text('Pork'), findsNothing);
      },
    );
  });
}
