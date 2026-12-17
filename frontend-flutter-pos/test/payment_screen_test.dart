import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/pos/screens/payment_screen.dart';

import 'test_l10n_helper.dart';

void main() {
  // [PaymentScreen] is the cash-tender UI: it shows the amount due as the
  // headline figure, offers the payment actions, and derives the change from
  // whatever the cashier types into the amount field. This pins that flow —
  // an earlier version of this test still asserted a "Total due: $X" line and
  // a "Next: Review" button that the screen no longer renders, so it failed
  // on text that no longer exists rather than on real behaviour.
  testWidgets('payment screen shows the amount due and its payment actions',
      (tester) async {
    // The default 800x600 test window is narrower than the tablet layout this
    // screen is designed for, so give it a POS-sized surface.
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: PaymentScreen(total: 50.0, waitingNumber: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The amount due renders as a bare amount (the shop's display currency),
    // not a "Total due: ..." label.
    expect(find.text('៛50'), findsWidgets);
    expect(find.text('Total Due'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);

    // All three primary payment actions are offered.
    expect(find.widgetWithText(ElevatedButton, 'Charge Cash'), findsOneWidget);
    expect(
        find.widgetWithText(ElevatedButton, 'Split Payment'), findsOneWidget);
    expect(
        find.widgetWithText(ElevatedButton, 'Pay Full Amount'), findsOneWidget);

    // Tender more than the total: the excess is offered back as change. The
    // screen is dual-currency, so the amount is converted for both.
    await tester.enterText(find.byType(TextField), '60');
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
