// ScrollToTopButton: hidden until the list has scrolled past
// `showAfterViewports` screenfuls, then a tap scrolls smoothly back to the top.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/widgets/scroll_to_top_button.dart';

import 'test_l10n_helper.dart';

/// A list of 100 rows of 100px in a 600px-tall test screen — so the default
/// threshold (2 screenfuls) is 1200px.
Future<ScrollController> _pump(
  WidgetTester tester, {
  double showAfterViewports = 2,
  VoidCallback? onRowTap,
}) async {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: testLocalizationsDelegates,
    supportedLocales: testSupportedLocales,
    home: Scaffold(
      body: ListView.builder(
        controller: controller,
        itemCount: 100,
        itemExtent: 100,
        itemBuilder: (_, i) => GestureDetector(
          onTap: i == 11 ? onRowTap : null,
          child: Text('Row $i'),
        ),
      ),
      floatingActionButton: ScrollToTopButton(
        controller: controller,
        showAfterViewports: showAfterViewports,
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return controller;
}

double _opacity(WidgetTester tester) =>
    tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity).last).opacity;

bool _ignoring(WidgetTester tester) => tester
    .widget<IgnorePointer>(find
        .descendant(
          of: find.byType(ScrollToTopButton),
          matching: find.byType(IgnorePointer),
        )
        .first)
    .ignoring;

void main() {
  tearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

  testWidgets('is hidden at the top of the list', (tester) async {
    await _pump(tester);

    expect(_opacity(tester), 0);
    expect(_ignoring(tester), isTrue);
  });

  testWidgets(
      'stays hidden until the list is scrolled past two screenfuls, then '
      'appears', (tester) async {
    final controller = await _pump(tester); // 600px screen → threshold 1200px

    controller.jumpTo(1000); // under 2 × 600
    await tester.pumpAndSettle();
    expect(_opacity(tester), 0);

    controller.jumpTo(1300); // past it
    await tester.pumpAndSettle();
    expect(_opacity(tester), 1);
    expect(_ignoring(tester), isFalse);
  });

  testWidgets('hides again once scrolled back above the threshold',
      (tester) async {
    final controller = await _pump(tester);

    controller.jumpTo(2000);
    await tester.pumpAndSettle();
    expect(_opacity(tester), 1);

    controller.jumpTo(400);
    await tester.pumpAndSettle();
    expect(_opacity(tester), 0);
    expect(_ignoring(tester), isTrue);
  });

  testWidgets('tapping it scrolls smoothly back to the top, then it hides',
      (tester) async {
    final controller = await _pump(tester);
    controller.jumpTo(3000);
    await tester.pumpAndSettle();

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pump(); // the animation starts on this first frame
    await tester.pump(const Duration(milliseconds: 200));
    // Mid-animation: on its way, not teleported.
    expect(controller.offset, inExclusiveRange(0, 3000));

    await tester.pumpAndSettle();
    expect(controller.offset, 0);
    expect(_opacity(tester), 0);
  });

  testWidgets('the threshold is configurable', (tester) async {
    final controller = await _pump(tester, showAfterViewports: 0.5); // 300px

    controller.jumpTo(250);
    await tester.pumpAndSettle();
    expect(_opacity(tester), 0);

    controller.jumpTo(350);
    await tester.pumpAndSettle();
    expect(_opacity(tester), 1);
  });

  testWidgets('while hidden it never blocks taps on the content beneath it',
      (tester) async {
    var taps = 0;
    // The FAB slot is bottom-right of the 800x600 screen; put a tappable
    // row under it by scrolling so row 11 sits there.
    final controller = await _pump(tester, onRowTap: () => taps++);
    controller.jumpTo(520); // row 11 spans 1100..1200 → screen y 580..680
    await tester.pumpAndSettle();
    expect(_opacity(tester), 0);

    await tester.tapAt(const Offset(780, 585));
    expect(taps, 1);
  });

  testWidgets('follows the configured main color', (tester) async {
    const orange = Color(0xFFFF9800);
    PosTheme.applyMainColor(orange);
    final controller = await _pump(tester);
    controller.jumpTo(3000);
    await tester.pumpAndSettle();

    expect(tester.widget<FloatingActionButton>(find.byType(FloatingActionButton)).backgroundColor,
        orange);
  });
}
