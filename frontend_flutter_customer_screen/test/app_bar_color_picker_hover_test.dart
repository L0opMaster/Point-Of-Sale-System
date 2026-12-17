// The color-picker dialog (AppBar > palette icon) used to have no hover
// feedback at all (a bare GestureDetector), and marked the current color
// with a fixed black ring instead of the live main color.
//
// A first fix here (InkWell.overlayColor) looked right by every static
// check but would never actually have painted anything: the swatch's own
// opaque circle sits as InkWell's *child*, in front of the ink layer —
// same failure mode `report_filter_bar.dart` hit earlier in the POS app.
// So this test simulates a real mouse pointer and checks the swatch's own
// rendered decoration actually changes, not just that some hover-related
// property is set.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_customer_screen/core/providers/main_color_provider.dart';
import 'package:frontend_flutter_customer_screen/main.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Finder swatchFinder(int index) => find
      .byWidgetPredicate(
        (w) =>
            w is AnimatedContainer &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).shape == BoxShape.circle,
      )
      .at(index);

  BoxDecoration decorationOf(WidgetTester tester, Finder finder) =>
      tester.widget<AnimatedContainer>(finder).decoration as BoxDecoration;

  testWidgets('the current color is ringed in the live main color (not a fixed '
      'black), and a real mouse hover over a different swatch actually '
      'repaints it — not just a property set on a widget that never '
      'renders it', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: CustomerDisplayApp()));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.palette_outlined));
    await tester.pumpAndSettle();

    // Default main color is kMainColorOptions.first (green) — its
    // swatch (index 0) is "selected".
    final selectedDecoration = decorationOf(tester, swatchFinder(0));
    expect(selectedDecoration.border!.top.color, kMainColorOptions.first);

    // The second swatch (blue) starts with no ring/shadow at all.
    final restDecoration = decorationOf(tester, swatchFinder(1));
    expect(restDecoration.border, isNull);

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(gesture.removePointer);
    await gesture.addPointer(location: Offset.zero);
    await tester.pump();
    await gesture.moveTo(tester.getCenter(swatchFinder(1)));
    await tester.pumpAndSettle();

    final hoveredDecoration = decorationOf(tester, swatchFinder(1));
    expect(
      hoveredDecoration.border,
      isNotNull,
      reason: 'hovering must visibly repaint the swatch',
    );
    expect(hoveredDecoration.boxShadow, isNotNull);

    await gesture.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(
      decorationOf(tester, swatchFinder(1)).border,
      isNull,
      reason: 'moving away clears the hover state',
    );
  });
}
