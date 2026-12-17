// HoverCard backs the held-ticket cards (held_tickets_dialog.dart and
// dining_session_ticket_card.dart): border, shadow and surface react to the
// mouse pointer, and it stays a normal, fully interactive Card underneath.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/widgets/hover_card.dart';

const _rest = Color(0xFFCCCCCC);
const _hover = Color(0xFF2E7D32);

Future<void> _pump(WidgetTester tester, {VoidCallback? onPressed}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: PosTheme.lightTheme,
      home: Scaffold(
        body: Center(
          child: HoverCard(
            borderColor: _rest,
            hoverBorderColor: _hover,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: TextButton(
                onPressed: onPressed ?? () {},
                child: const Text('Pay'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Card _card(WidgetTester tester) => tester.widget<Card>(find.byType(Card));

Color _borderColor(WidgetTester tester) =>
    ((_card(tester).shape! as RoundedRectangleBorder).side).color;

void main() {
  testWidgets('at rest: flat, with the resting border', (tester) async {
    await _pump(tester);

    expect(_card(tester).elevation, 0);
    expect(_borderColor(tester), _rest);
  });

  testWidgets(
      'hovering lifts the card and switches to the hover border; leaving '
      'restores it', (tester) async {
    await _pump(tester);
    final restColor = _card(tester).color;

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);

    await mouse.moveTo(tester.getCenter(find.byType(Card)));
    await tester.pumpAndSettle();

    expect(_card(tester).elevation, greaterThan(0));
    expect(_borderColor(tester), _hover);
    expect(_card(tester).color, isNot(restColor));

    await mouse.moveTo(const Offset(1, 1));
    await tester.pumpAndSettle();

    expect(_card(tester).elevation, 0);
    expect(_borderColor(tester), _rest);
    expect(_card(tester).color, restColor);
  });

  testWidgets('a button inside the card still receives taps while hovered',
      (tester) async {
    var taps = 0;
    await _pump(tester, onPressed: () => taps++);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('Pay')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pay'));
    expect(taps, 1);
  });
}
