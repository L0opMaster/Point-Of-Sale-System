// ReportFilterBar's three popover menus (date preset, hour range, cashier)
// used to have no hover feedback at all (a bare InkWell/RadioListTile falls
// back to Flutter's plain default, not this app's main color) and marked
// the active entry with only text color + a checkmark, no background —
// unlike every other "selected" indicator in the app (filter chips, the
// table picker's selected tile), which always pairs the marking with a
// persistent tint.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/features/reports/models/report_models.dart';
import 'package:frontend_flutter_pos/features/reports/widgets/report_filter_bar.dart';

import 'test_l10n_helper.dart';

void main() {
  Widget buildBar(ReportFilterState value) => MaterialApp(
        theme: PosTheme.lightTheme,
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: Scaffold(
          body: ReportFilterBar(
            value: value,
            onChanged: (_) {},
            employees: [FilterOption(value: '1', label: 'Ann')],
          ),
        ),
      );

  testWidgets(
      'the active date preset gets a main-color background tint, not just '
      'text/check — and the inactive ones stay transparent', (tester) async {
    final value = ReportFilterState.resolvePeriod(
      ReportFilterState.initial(),
      ReportPeriod.thisWeek,
    );
    await tester.pumpWidget(buildBar(value));

    await tester.tap(find.byIcon(Icons.calendar_today_outlined));
    await tester.pump();

    final activeContainer = tester.widget<Container>(
      find
          .ancestor(
            of: find.text('This week'),
            matching: find.byType(Container),
          )
          .first,
    );
    expect((activeContainer.color!.a - 0.08).abs() < 0.01, isTrue);
    expect(activeContainer.color!.r, PosTheme.primaryGreen.r);

    final inactiveContainer = tester.widget<Container>(
      find
          .ancestor(
            of: find.text('Today'),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(inactiveContainer.color, Colors.transparent);
  });

  testWidgets(
      'moving a real mouse pointer over a (non-selected) popover row '
      "actually repaints its background with the main color — not just a "
      "property that's set but never rendered", (tester) async {
    final value =
        ReportFilterState.initial(); // "Today" selected, not "Yesterday"
    await tester.pumpWidget(buildBar(value));

    await tester.tap(find.byIcon(Icons.calendar_today_outlined));
    await tester.pump();

    final finder = find
        .ancestor(
          of: find.text('Yesterday'),
          matching: find.byType(Container),
        )
        .first;
    Color colorOf() => tester.widget<Container>(finder).color!;

    expect(colorOf(), Colors.transparent, reason: 'no hover yet');

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(gesture.removePointer);
    await gesture.addPointer(location: Offset.zero);
    await tester.pump();
    await gesture.moveTo(tester.getCenter(find.text('Yesterday')));
    await tester.pump();

    final hoveredColor = colorOf();
    expect(hoveredColor, isNot(Colors.transparent),
        reason: 'a real mouse hover must visibly repaint this row');
    expect(hoveredColor.r, PosTheme.primaryGreen.r);
    expect(hoveredColor.g, PosTheme.primaryGreen.g);
    expect(hoveredColor.b, PosTheme.primaryGreen.b);

    await gesture.moveTo(Offset.zero);
    await tester.pump();
    expect(colorOf(), Colors.transparent, reason: 'moving away clears it');
  });

  testWidgets(
      'the hour-range menu marks the active radio row (selected background '
      '+ bold tinted text), same treatment as the other two menus',
      (tester) async {
    final value = ReportFilterState.initial().copyWith(customHours: true);
    await tester.pumpWidget(buildBar(value));

    await tester.tap(find.byIcon(Icons.schedule));
    await tester.pump();

    final activeTile = tester.widget<RadioListTile<bool>>(
      find.widgetWithText(RadioListTile<bool>, 'Custom period'),
    );
    expect(activeTile.selected, isTrue);
    expect(activeTile.selectedTileColor, isNotNull);
    expect((activeTile.selectedTileColor!.a - 0.08).abs() < 0.01, isTrue);
    expect(activeTile.hoverColor, isNotNull);

    final inactiveTile = tester.widget<RadioListTile<bool>>(
      find.widgetWithText(RadioListTile<bool>, 'All day'),
    );
    expect(inactiveTile.selected, isFalse);
  });
}
