// Ported from cart_view_reward_test.dart's own coverage: a redeemed
// reward was already shown on the pre-payment cart view, but silently
// disappeared once the cashier opened Payment — PaymentPendingSnapshot
// never carried the reward fields at all, so the customer was left
// looking at a lower amountDue with no explanation why.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_customer_screen/features/display/models/display_message.dart';
import 'package:frontend_flutter_customer_screen/features/display/widgets/payment_pending_view.dart';

PaymentPendingSnapshot _snapshot({
  double amountDue = 7.0,
  double loyaltyAmount = 0,
  String? redeemedRewardNameEn,
}) => PaymentPendingSnapshot(
  amountDue: amountDue,
  currencySymbol: r'$',
  loyaltyAmount: loyaltyAmount,
  redeemedRewardNameEn: redeemedRewardNameEn,
);

Future<void> _pump(WidgetTester tester, PaymentPendingSnapshot pending) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: PaymentPendingView(pending: pending)),
    ),
  );
}

void main() {
  group('PaymentPendingSnapshot.fromJson', () {
    test('parses the loyalty amount and reward name the POS sends', () {
      final pending = PaymentPendingSnapshot.fromJson({
        'amountDue': 7.0,
        'currencySymbol': r'$',
        'loyaltyAmount': 3.0,
        'redeemedRewardNameEn': 'Free Iced Latte',
        'redeemedRewardNameKm': 'កាហ្វេទឹកកកឥតគិតថ្លៃ',
      });

      expect(pending.loyaltyAmount, 3.0);
      expect(pending.redeemedRewardNameEn, 'Free Iced Latte');
      expect(pending.redeemedRewardNameKm, 'កាហ្វេទឹកកកឥតគិតថ្លៃ');
    });

    test('an older POS build that never sends these fields at all parses as '
        '"no reward" rather than throwing', () {
      final pending = PaymentPendingSnapshot.fromJson({
        'amountDue': 11.0,
        'currencySymbol': r'$',
      });

      expect(pending.loyaltyAmount, 0);
      expect(pending.redeemedRewardNameEn, isNull);
    });
  });

  group('PaymentPendingView reward row', () {
    testWidgets('no reward redeemed → no reward row at all', (tester) async {
      await _pump(tester, _snapshot());

      expect(find.textContaining('Reward'), findsNothing);
    });

    testWidgets(
      'a redeemed reward shows its name and the amount taken off, next to '
      'the Amount Due figure',
      (tester) async {
        await _pump(
          tester,
          _snapshot(
            amountDue: 3.5,
            loyaltyAmount: 3.5,
            redeemedRewardNameEn: 'Free Iced Latte',
          ),
        );

        expect(find.text(r'$3.50'), findsOneWidget); // Amount Due itself
        expect(find.text(r'Reward: Free Iced Latte (-$3.50)'), findsOneWidget);
      },
    );

    testWidgets(
      'a reward with no name falls back to a generic label instead of '
      'showing blank',
      (tester) async {
        await _pump(tester, _snapshot(loyaltyAmount: 2.0));

        expect(find.text(r'Reward applied: -$2.00'), findsOneWidget);
      },
    );
  });
}
