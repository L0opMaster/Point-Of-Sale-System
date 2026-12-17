import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/loyalty_models.dart';
import '../screens/customer_loyalty_history_screen.dart';
import '../services/loyalty_service.dart';
import 'loyalty_reward_banner.dart';

/// Loyalty points balance + how close the customer is to their next reward,
/// with a button that opens the full points history.
///
/// Always shown on the customer detail screen (unlike the credit card,
/// which only appears once a credit ledger exists) since every customer has
/// a points balance, even if it's zero — and the only other places a
/// balance is visible are the checkout redeem section and printed receipts.
class CustomerLoyaltyCard extends ConsumerWidget {
  final String customerName;
  final int points;

  /// The customer's points ledger, newest first — handed straight to the
  /// history screen so opening it costs no extra request. With a
  /// [customerId] this is just the first page and the history screen fetches
  /// the rest as it's scrolled; without one it is the whole ledger.
  final List<PointsTransaction> history;

  /// Lets the history screen page through the rest of the ledger.
  final int? customerId;

  const CustomerLoyaltyCard({
    super.key,
    required this.customerName,
    required this.points,
    required this.history,
    this.customerId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // No banner while the catalog loads or if it can't be fetched — the
    // balance and history button don't depend on it.
    final rewards = ref
        .watch(rewardsProvider)
        .maybeWhen(data: (rewards) => rewards, orElse: () => const <Reward>[]);
    final progress = nextRewardProgress(rewards, points);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        side: BorderSide(color: PosTheme.borderColorOf(context)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.stars_rounded,
                  size: 20,
                  color: PosTheme.primaryGreen,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.customerManagementLoyaltyTitle,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => CustomerLoyaltyHistoryScreen(
                        customerName: customerName,
                        points: points,
                        history: history,
                        customerId: customerId,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.history, size: 18),
                  label: Text(l10n.customerManagementLoyaltyViewHistory),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  l10n.customerManagementLoyaltyBalanceLabel,
                  style: TextStyle(
                    fontSize: 13,
                    color: PosTheme.textSecondaryOf(context),
                  ),
                ),
                Text(
                  '$points',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                    color: PosTheme.primaryGreenDark,
                  ),
                ),
              ],
            ),
            if (progress != null) ...[
              const SizedBox(height: 14),
              LoyaltyRewardBanner(progress: progress),
            ],
          ],
        ),
      ),
    );
  }
}
