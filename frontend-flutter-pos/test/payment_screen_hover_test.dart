// Hover feedback on the checkout panel's controls — the USD/KHR cash-currency
// pills, the quick-cash amount chips, and "Pay Later / Credit" — must follow
// the app's configured MAIN color (PosTheme.primaryGreen), not a fixed one or
// Material's grey default. "Print Receipt" on the completed screen shares
// `_outlinedActionStyle` with "Pay Later / Credit", so it is covered by the
// same style (the completed screen itself needs a full sale round trip to
// reach).
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/widgets/hover_builder.dart';
import 'package:frontend_flutter_pos/features/pos/screens/payment_screen.dart';

import 'test_l10n_helper.dart';

const _orange = Color(0xFFFF9800);

Future<void> _pumpPaymentScreen(WidgetTester tester) async {
  // Two-column layout overflows the default test surface — same fix
  // payment_screen_session_items_test.dart uses.
  tester.view.physicalSize = const Size(1600, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currencyCodeProvider.overrideWith((ref) async => 'USD'),
        // "Pay Later" is only offered to a user who may sell on credit
        currentUserProvider.overrideWithValue(const User(
            id: 1, email: 'c@k', fullName: 'C', roles: ['CASHIER'], permissions: ['POS_REGISTER_PAY_LATER'])),
      ],
      child: MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: const PaymentScreen(total: 7, waitingNumber: 1),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// A mouse pointer that's cleaned up when the test ends.
Future<TestGesture> _mouse(WidgetTester tester) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  addTearDown(mouse.removePointer);
  return mouse;
}

/// The border color a button is actually being drawn with right now — read
/// off the Material the button builds, so it reflects the live hover state
/// rather than just what its style *would* resolve to.
Color _drawnBorderColor(WidgetTester tester, Finder button) {
  final material = tester.widget<Material>(
    find.descendant(of: button, matching: find.byType(Material)).first,
  );
  return (material.shape! as OutlinedBorder).side.color;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PosTheme.applyMainColor(_orange);
  });
  tearDown(() => PosTheme.applyMainColor(const Color(0xFF009688)));

  testWidgets(
      'USD/KHR pills: unselected tints + outlines in the main color on hover, '
      'selected darkens, and tapping still switches currency', (tester) async {
    await _pumpPaymentScreen(tester);

    BoxDecoration pill(String label) => tester
        .widget<AnimatedContainer>(find.descendant(
          of: find.ancestor(
              of: find.text(label), matching: find.byType(HoverBuilder)),
          matching: find.byType(AnimatedContainer),
        ))
        .decoration! as BoxDecoration;
    Color border(BoxDecoration d) => (d.border! as Border).top.color;

    const labels = [r'$ USD', '៛ KHR'];
    final selected = labels.firstWhere((l) => pill(l).color == _orange);
    final unselected = labels.firstWhere((l) => l != selected);
    final unselectedRest = pill(unselected);
    expect(border(unselectedRest), isNot(_orange));

    final mouse = await _mouse(tester);

    await mouse.moveTo(tester.getCenter(find.text(unselected)));
    await tester.pumpAndSettle();
    expect(border(pill(unselected)), _orange);
    expect(pill(unselected).color, isNot(unselectedRest.color));

    await mouse.moveTo(tester.getCenter(find.text(selected)));
    await tester.pumpAndSettle();
    expect(pill(selected).color, isNot(_orange));
    expect(pill(selected).color!.computeLuminance(),
        lessThan(_orange.computeLuminance()));
    // The pill we left is back to its resting look.
    expect(border(pill(unselected)), border(unselectedRest));
    expect(pill(unselected).color, unselectedRest.color);

    // Tapping still switches the cash currency.
    await tester.tap(find.text(unselected));
    await tester.pumpAndSettle();
    expect(pill(unselected).color, isNot(unselectedRest.color));
    expect(border(pill(unselected)), isNot(border(unselectedRest)));
  });

  testWidgets(
      'quick-cash amount chip: main-color border and tint on hover, grey '
      'default replaced', (tester) async {
    await _pumpPaymentScreen(tester);

    final chip = find
        .descendant(
          of: find.byWidgetPredicate(
              (w) => w is SizedBox && w.width == 82 && w.height == 44),
          matching: find.byType(ElevatedButton),
        )
        .first;

    expect(_drawnBorderColor(tester, chip), isNot(_orange));

    final mouse = await _mouse(tester);
    await mouse.moveTo(tester.getCenter(chip));
    await tester.pumpAndSettle();

    expect(_drawnBorderColor(tester, chip), _orange);
    final overlay = tester
        .widget<ElevatedButton>(chip)
        .style!
        .overlayColor!
        .resolve({WidgetState.hovered});
    expect(overlay, _orange.withValues(alpha: 0.10));

    await mouse.moveTo(const Offset(1, 1));
    await tester.pumpAndSettle();
    expect(_drawnBorderColor(tester, chip), isNot(_orange));
  });

  testWidgets(
      '"Pay Later / Credit": main-color border and tint on hover',
      (tester) async {
    await _pumpPaymentScreen(tester);

    // `OutlinedButton.icon` builds a private OutlinedButton subclass, which
    // `find.byType` (exact runtime type) can't match — hence the predicate.
    final button = find.ancestor(
      of: find.text('Pay Later / Credit'),
      matching: find.byWidgetPredicate((w) => w is OutlinedButton),
    );

    expect(_drawnBorderColor(tester, button), isNot(_orange));

    final mouse = await _mouse(tester);
    await mouse.moveTo(tester.getCenter(button));
    await tester.pumpAndSettle();

    expect(_drawnBorderColor(tester, button), _orange);
    final overlay = tester
        .widget<OutlinedButton>(button)
        .style!
        .overlayColor!
        .resolve({WidgetState.hovered});
    expect(overlay, _orange.withValues(alpha: 0.10));

    await mouse.moveTo(const Offset(1, 1));
    await tester.pumpAndSettle();
    expect(_drawnBorderColor(tester, button), isNot(_orange));
  });
}
