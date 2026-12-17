import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/utils/bilingual.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/loyalty_models.dart';

/// "903/10000 Points" progress banner toward one [Reward] — a trophy, the
/// reward's name, the customer's balance against its cost, a progress bar,
/// and either how many points are still missing or that it's redeemable.
///
/// Painted in the POS main color (Settings > Main Color) so it follows
/// whatever the shop picked: a gradient from [PosTheme.primaryGreenDark]
/// to [PosTheme.primaryGreen], white text on top, like the app bar.
class LoyaltyRewardBanner extends ConsumerWidget {
  final RewardProgress progress;

  const LoyaltyRewardBanner({super.key, required this.progress});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final lang = ref.watch(appLanguageProvider);
    final currency = watchCurrency(ref);
    final reward = progress.reward;
    final name = reward.localizedName(lang);

    final discountValue = reward.discountType == 'PERCENT'
        ? '${reward.discountValue.toStringAsFixed(0)}%'
        : formatAmount(reward.discountValue, currency);
    final message = progress.isReady
        ? l10n.customerManagementLoyaltyRewardReady(name)
        : l10n.customerManagementLoyaltyRewardPointsMore(
            '${progress.remaining}',
            name,
          );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [PosTheme.primaryGreenDark, PosTheme.primaryGreen],
        ),
        borderRadius: BorderRadius.circular(PosTheme.radiusLarge),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Icon(
                Icons.emoji_events_rounded,
                size: 24,
                color: Colors.white,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${progress.points}',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextSpan(
                      text: l10n.customerManagementLoyaltyRewardProgressTotal(
                        '${reward.pointsCost}',
                      ),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
                style: const TextStyle(color: Colors.white),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(PosTheme.radiusPill),
            child: LinearProgressIndicator(
              value: progress.fraction,
              minHeight: 8,
              backgroundColor: Colors.white.withValues(alpha: 0.28),
              valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
              // The percentage itself is derived from [value] — a custom
              // semanticsValue must be numeric or the semantics tree asserts.
              semanticsLabel: message,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                l10n.customerManagementLoyaltyRewardDiscountOff(discountValue),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
