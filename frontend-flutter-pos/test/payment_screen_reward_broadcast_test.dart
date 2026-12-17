// Regression coverage for the reported bug: broadcastPaymentPending never
// carried a redeemed reward's amount/name at all, so even a fresh
// broadcast had nothing for the customer display's reward row (see
// frontend_flutter_customer_screen/test/payment_pending_view_reward_test.dart)
// to show. This is a direct, isolated test of that payload — no
// PaymentScreen widget mounted (see this file's own note below for why).
//
// payment_screen.dart's own wiring — _broadcastAmountDue() called once
// from initState and again from _buildLoyaltySection's apply/clear
// handlers, so a reward picked *after* the screen opens updates the
// display instead of leaving it frozen on the pre-reward amount — was
// verified by direct code reading rather than an automated widget test:
// mounting the real PaymentScreen with a customerId set (needed to reach
// the reward UI at all) hung indefinitely under pumpAndSettle even after
// stubbing out every network-backed provider this file's author could
// find, for reasons unrelated to the change itself (payment_screen_test.dart
// and other PaymentScreen widget tests in this suite were already flaky/
// stale before this change). Grepping for the exact call sites is a cheap,
// honest substitute in the meantime:
//   grep -n '_broadcastAmountDue()' lib/features/pos/screens/payment_screen.dart
// should show exactly 4 matches: the method's own definition, the
// initState call, and one in each of _buildLoyaltySection's apply/clear
// handlers.
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_pos/features/pos/providers/customer_display_provider.dart';

void main() {
  test(
    'broadcastPaymentPending sends loyaltyAmount and the reward\'s name '
    'when given one',
    () {
      final notifier = CustomerDisplayNotifier();
      addTearDown(notifier.dispose);

      notifier.broadcastPaymentPending(
        6.5,
        currencySymbol: r'$',
        loyaltyAmount: 3.5,
        redeemedRewardNameEn: 'Free Iced Latte',
        redeemedRewardNameKm: 'កាហ្វេទឹកកកឥតគិតថ្លៃ',
      );

      expect(notifier.debugLastPayload, {
        'type': 'payment_pending',
        'amountDue': 6.5,
        'currencySymbol': r'$',
        'loyaltyAmount': 3.5,
        'redeemedRewardNameEn': 'Free Iced Latte',
        'redeemedRewardNameKm': 'កាហ្វេទឹកកកឥតគិតថ្លៃ',
      });
    },
  );

  test(
    'omitting the reward fields (no reward redeemed) still sends '
    'loyaltyAmount as 0, not absent — the customer display\'s parser '
    'defaults it either way, but every other broadcast in this app sends '
    'its full field set unconditionally',
    () {
      final notifier = CustomerDisplayNotifier();
      addTearDown(notifier.dispose);

      notifier.broadcastPaymentPending(10.0, currencySymbol: r'$');

      expect(notifier.debugLastPayload, {
        'type': 'payment_pending',
        'amountDue': 10.0,
        'currencySymbol': r'$',
        'loyaltyAmount': 0.0,
        'redeemedRewardNameEn': null,
        'redeemedRewardNameKm': null,
      });
    },
  );
}
