import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_displayscreen_kitchen/core/providers/language_provider.dart';
import 'package:frontend_flutter_displayscreen_kitchen/features/kitchen/models/kitchen_ticket.dart';
import 'package:frontend_flutter_displayscreen_kitchen/features/kitchen/widgets/kitchen_status_column.dart';
import 'package:frontend_flutter_displayscreen_kitchen/l10n/generated/app_localizations.dart';

/// Regression coverage for "RenderFlex overflowed by N pixels on the right" on
/// the kitchen board's ticket cards, in all three columns (Waiting / Cooking /
/// Finished). The board is three columns side by side, so on a narrow window
/// or a phone each card is only ~100px wide; the header row (table name +
/// ticket number) and the action-button row (Start Cooking / Finish + Print
/// Ticket) used to be laid out as fixed-width rows that could not shrink.
///
/// The widths below are the width of ONE column (the card sits inside it,
/// minus the list and card padding): 160 is a phone/narrow browser window.
/// The test font (Ahem) draws every glyph one em wide, wider than real text,
/// so passing here is stricter than passing on a device.
KitchenTicket _ticket({
  required final int id,
  required final String saleNumber,
  final String? tableNumber = 'A1',
}) =>
    KitchenTicket(
      id: id,
      saleNumber: saleNumber,
      tableNumber: tableNumber,
      orderSource: 'WAITER',
      status: 'COOKING',
      createdAt: '2026-09-25T11:06:00Z',
      lines: const [
        KitchenTicketLine(
          productNameEn: 'Cambodian Iced Coffee 20oz',
          productNameKm: 'កម្ពុជា កំ ស 20',
          quantity: 1,
          modifierSummary: 'Sugar 50%, Less ice, Extra shot',
          note: 'no straw please',
        ),
        KitchenTicketLine(
          productNameEn: 'Grilled Squid with Salt and Chili',
          productNameKm: 'កង្កែបអាំងអំបិលម្ទេស',
          quantity: 12,
          modifierSummary: null,
          note: null,
        ),
      ],
    );

class _ColumnCase {
  const _ColumnCase(this.name, this.buildAction, this.withPrint);
  final String name;
  final KitchenTicketAction? Function() buildAction;
  final bool withPrint;
}

Future<void> _pumpColumn(
  final WidgetTester tester, {
  required final double width,
  required final Locale locale,
  required final KitchenTicketAction? action,
  required final bool withPrint,
  final List<KitchenTicket>? tickets,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('km')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            height: 900,
            child: KitchenStatusColumn(
              title: 'Column',
              color: Colors.blue,
              tickets: tickets ??
                  [
                    _ticket(id: 1, saleNumber: 'TKT-2026-00204'),
                    _ticket(id: 2, saleNumber: 'TKT-2026-00205'),
                  ],
              language:
                  locale.languageCode == 'km' ? AppLanguage.km : AppLanguage.en,
              action: action,
              onPrint: withPrint ? (final _) async {} : null,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  // The three real columns of the board: WAITING has a "Start Cooking"
  // action, COOKING a "Finish" action, FINISHED none — all three print.
  final columns = <_ColumnCase>[
    _ColumnCase(
      'Waiting',
      () => KitchenTicketAction(
        label: 'Start Cooking',
        icon: Icons.local_fire_department,
        onPressed: (final _) async {},
      ),
      true,
    ),
    _ColumnCase(
      'Cooking',
      () => KitchenTicketAction(
        label: 'Finish',
        icon: Icons.check_circle,
        onPressed: (final _) async {},
      ),
      true,
    ),
    _ColumnCase('Finished', () => null, true),
  ];
  const widths = <double>[140, 160, 200, 260, 320, 420, 600, 1000];

  for (final column in columns) {
    for (final locale in const [Locale('en'), Locale('km')]) {
      for (final width in widths) {
        testWidgets(
            '${column.name} column, ${locale.languageCode}, ${width.toInt()}px '
            'wide: no overflow', (final tester) async {
          await _pumpColumn(
            tester,
            width: width,
            locale: locale,
            action: column.buildAction(),
            withPrint: column.withPrint,
          );

          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  group('layout', () {
    Finder finishButton() => find.byType(FilledButton).first;
    Finder printButton() => find.byType(OutlinedButton).first;

    testWidgets('on a wide card the action and Print buttons share one row',
        (final tester) async {
      await _pumpColumn(
        tester,
        width: 1000,
        locale: const Locale('en'),
        action: KitchenTicketAction(
          label: 'Finish',
          icon: Icons.check_circle,
          onPressed: (final _) async {},
        ),
        withPrint: true,
        tickets: [_ticket(id: 1, saleNumber: 'TKT-2026-00204')],
      );

      expect(tester.getCenter(finishButton()).dy,
          moreOrLessEquals(tester.getCenter(printButton()).dy, epsilon: 1));
      expect(tester.getTopLeft(printButton()).dx,
          greaterThan(tester.getTopRight(finishButton()).dx));
    });

    testWidgets('on a narrow card the buttons stack, and stay inside the card',
        (final tester) async {
      await _pumpColumn(
        tester,
        width: 200,
        locale: const Locale('en'),
        action: KitchenTicketAction(
          label: 'Finish',
          icon: Icons.check_circle,
          onPressed: (final _) async {},
        ),
        withPrint: true,
        tickets: [_ticket(id: 1, saleNumber: 'TKT-2026-00204')],
      );

      final card = tester.getRect(find.byType(Card));
      final finish = tester.getRect(finishButton());
      final print = tester.getRect(printButton());
      expect(print.top, greaterThan(finish.bottom - 1),
          reason: 'Print Ticket sits below the action button');
      for (final button in [finish, print]) {
        expect(button.left, greaterThanOrEqualTo(card.left));
        expect(button.right, lessThanOrEqualTo(card.right));
        // A readable, tappable button — not squeezed to a sliver.
        expect(button.width, greaterThan(80));
        expect(button.height, 52);
      }
    });

    testWidgets('a very narrow card uses icon-only buttons that still work',
        (final tester) async {
      var finished = 0;
      var printed = 0;
      tester.view.physicalSize = const Size(140, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: const [Locale('en'), Locale('km')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 140,
                height: 900,
                child: KitchenStatusColumn(
                  title: 'Cooking',
                  color: Colors.blue,
                  tickets: [_ticket(id: 1, saleNumber: 'TKT-2026-00204')],
                  language: AppLanguage.en,
                  action: KitchenTicketAction(
                    label: 'Finish',
                    icon: Icons.check_circle,
                    onPressed: (final _) async => finished++,
                  ),
                  onPrint: (final _) async => printed++,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // No room for a label: it is the tooltip instead.
      expect(find.text('Finish'), findsNothing);
      expect(find.byTooltip('Finish'), findsOneWidget);
      expect(find.byTooltip('Print Ticket'), findsOneWidget);

      // The card is taller than this tiny window, so scroll each button in.
      await tester.ensureVisible(find.byTooltip('Finish'));
      await tester.pump();
      await tester.tap(find.byTooltip('Finish'));
      await tester.pump();
      await tester.ensureVisible(find.byTooltip('Print Ticket'));
      await tester.pump();
      await tester.tap(find.byTooltip('Print Ticket'));
      await tester.pump();
      expect(finished, 1);
      expect(printed, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a wide card keeps the full labels', (final tester) async {
      await _pumpColumn(
        tester,
        width: 1000,
        locale: const Locale('en'),
        action: KitchenTicketAction(
          label: 'Finish',
          icon: Icons.check_circle,
          onPressed: (final _) async {},
        ),
        withPrint: true,
        tickets: [_ticket(id: 1, saleNumber: 'TKT-2026-00204')],
      );

      expect(find.text('Finish'), findsOneWidget);
      expect(find.text('Print Ticket'), findsOneWidget);
    });

    testWidgets(
        'the table name keeps its own line instead of breaking letter by letter',
        (final tester) async {
      await _pumpColumn(
        tester,
        // The width of the first screenshot: ~100px of card content.
        width: 170,
        locale: const Locale('en'),
        action: null,
        withPrint: false,
        tickets: [_ticket(id: 1, saleNumber: 'TKT-2026-00204')],
      );

      final tableName = tester.getSize(find.text('Table A1'));
      // "Table A1" at 20px is two words: at worst it wraps into 2 lines, never
      // 8 single-letter lines (which would be ~8 x 20px tall).
      expect(tableName.height, lessThan(20 * 1.5 * 3));
    });
  });
}
