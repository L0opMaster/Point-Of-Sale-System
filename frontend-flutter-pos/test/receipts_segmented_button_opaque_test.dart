// The two SegmentedButtons on the Receipts screen (Ticket/Bill/CBill, and
// Shift/All) must mark their ACTIVE segment with a SOLID (opaque) main-color
// background — SegmentedButton's own M3 default instead uses
// `colorScheme.secondaryContainer`, which this app never sets, so it falls
// back to `colorScheme.secondary` (accentBlue): a color unrelated to the
// app's chosen main color. Same "persistent selection, not hover" reasoning
// as the language menu (see pos_screen.dart's `_languageMenuItem`).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/screens/receipts_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/sale_service.dart';

import 'test_l10n_helper.dart';

class _FakeSaleService extends SaleService {
  _FakeSaleService() : super(ApiService());

  @override
  Future<List<SaleResponse>> getActiveShiftSales({
    String status = 'PAID',
    int? page,
    int? size,
  }) async =>
      const [];

  @override
  Future<List<SaleResponse>> listSales({String? query, String? status, DateTime? dateFrom, DateTime? dateTo}) async =>
      const [];

  @override
  Future<Map<String, dynamic>> getReceipt(int saleId) async => {};
}

Future<void> _pump(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [saleServiceProvider.overrideWithValue(_FakeSaleService())],
      child: MaterialApp(
        theme: PosTheme.lightTheme,
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: const ReceiptsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

  // `find.byType` needs an exact runtime type, and this screen's two
  // SegmentedButtons are `<bool>` and `<ReceiptViewMode>` — two different
  // types neither of which is `SegmentedButton<Object?>`. `is SegmentedButton`
  // (type args omitted) matches SegmentedButton<T> for ANY T; `.style` isn't
  // itself parameterized by T, so it's still a plain `ButtonStyle?` once found.
  Iterable<ButtonStyle> segmentedButtonStyles(WidgetTester tester) {
    return find
        .byWidgetPredicate((widget) => widget is SegmentedButton)
        .evaluate()
        .map((element) => (element.widget as dynamic).style as ButtonStyle);
  }

  testWidgets(
      'both segmented buttons (Ticket/Bill/CBill and Shift/All) mark their '
      'selected segment with a SOLID main-color background and white text',
      (tester) async {
    await _pump(tester);

    final styles = segmentedButtonStyles(tester).toList();
    expect(styles, hasLength(2),
        reason: 'the view-mode toggle and the shift/all toggle');

    for (final style in styles) {
      final selectedBg = style.backgroundColor?.resolve({WidgetState.selected});
      final selectedFg = style.foregroundColor?.resolve({WidgetState.selected});

      expect(selectedBg, PosTheme.primaryGreen);
      expect((selectedBg as Color).a, 1.0, reason: 'fully opaque');
      expect(selectedFg, Colors.white);
    }
  });

  testWidgets(
      'the UNSELECTED segment keeps the normal (unbranded) look — '
      'only the active one is marked', (tester) async {
    await _pump(tester);

    for (final style in segmentedButtonStyles(tester)) {
      final unselectedBg = style.backgroundColor?.resolve({});
      final unselectedFg = style.foregroundColor?.resolve({});

      expect(unselectedBg, isNot(PosTheme.primaryGreen));
      expect(unselectedFg, isNot(Colors.white));
    }
  });

  testWidgets(
      'the solid selected background follows the CURRENT main '
      'color', (tester) async {
    const purple = Color(0xFF9C27B0);
    PosTheme.applyMainColor(purple);
    await _pump(tester);

    for (final style in segmentedButtonStyles(tester)) {
      expect(style.backgroundColor?.resolve({WidgetState.selected}), purple);
    }
  });

  testWidgets(
      'tapping "All" actually switches to the all-sales view (the '
      'style change is not just cosmetic)', (tester) async {
    await _pump(tester);

    expect(find.text('Shift'), findsOneWidget);
    await tester.tap(find.text('All').first);
    await tester.pumpAndSettle();

    // The status filter chips only appear once "Show All Sales" is active
    // (see receipts_screen.dart) — a concrete, functional signal the
    // toggle actually switched, not just the label matching.
    expect(find.text('Paid'), findsOneWidget);
  });

  group('hover/press overlay (not SegmentedButton\'s own M3 default)', () {
    // Reproduces the exact bug: hovering/pressing the SELECTED segment
    // used to paint `colorScheme.onSecondaryContainer` (blue/gray-ish,
    // unrelated to the main color) on top of the solid green background,
    // visibly washing it out — see receipts_screen.dart's
    // `_segmentedButtonStyle` doc comment.
    testWidgets(
        'hovering/pressing the SELECTED segment tints it dark, not '
        'some unrelated M3 default color', (tester) async {
      await _pump(tester);

      for (final style in segmentedButtonStyles(tester)) {
        const selected = {WidgetState.selected, WidgetState.hovered};
        const selectedPressed = {WidgetState.selected, WidgetState.pressed};
        expect(style.overlayColor?.resolve(selected),
            Colors.black.withValues(alpha: 0.08));
        expect(style.overlayColor?.resolve(selectedPressed),
            Colors.black.withValues(alpha: 0.12));
      }
    });

    testWidgets(
        'hovering/pressing an UNSELECTED segment tints it with the main '
        'color, same as everywhere else in the app', (tester) async {
      await _pump(tester);

      for (final style in segmentedButtonStyles(tester)) {
        expect(style.overlayColor?.resolve({WidgetState.hovered}),
            PosTheme.primaryGreen.withValues(alpha: 0.08));
        expect(style.overlayColor?.resolve({WidgetState.pressed}),
            PosTheme.primaryGreen.withValues(alpha: 0.12));
      }
    });

    testWidgets('with no interaction at all, there is no overlay',
        (tester) async {
      await _pump(tester);

      for (final style in segmentedButtonStyles(tester)) {
        expect(style.overlayColor?.resolve({}), isNull);
        expect(style.overlayColor?.resolve({WidgetState.selected}), isNull);
      }
    });

    testWidgets(
        'the unselected segment\'s hover tint follows the CURRENT '
        'main color too', (tester) async {
      const orange = Color(0xFFFF9800);
      PosTheme.applyMainColor(orange);
      await _pump(tester);

      for (final style in segmentedButtonStyles(tester)) {
        expect(style.overlayColor?.resolve({WidgetState.hovered}),
            orange.withValues(alpha: 0.08));
      }
    });
  });
}
