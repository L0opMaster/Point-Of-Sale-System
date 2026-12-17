import '../../../core/widgets/dialog_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/loyalty_models.dart';
import '../providers/customer_provider.dart';
import '../services/loyalty_service.dart';

/// Shows the redeemable-rewards list for [customerId] (whose current
/// [customerByIdProvider]-resolved balance gates which rows are tappable)
/// against a cart of [subtotal], and returns the picked [Reward] (with its
/// discount already resolved to a currency amount for this subtotal) or
/// `null` on cancel. Mirrors [showCustomerPickerDialog]'s
/// dialog-returns-a-result-only, caller-applies-it convention — this widget
/// never touches the cart itself.
Future<({Reward reward, double discountAmount})?> showRewardPickerDialog(
  BuildContext context, {
  required int customerId,
  required double subtotal,
}) {
  return showDialog<({Reward reward, double discountAmount})>(
    context: context,
    builder: (_) =>
        RewardPickerDialog(customerId: customerId, subtotal: subtotal),
  );
}

class RewardPickerDialog extends ConsumerWidget {
  const RewardPickerDialog({
    super.key,
    required this.customerId,
    required this.subtotal,
  });

  final int customerId;
  final double subtotal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rewardsAsync = ref.watch(rewardsProvider);
    final customerAsync = ref.watch(customerByIdProvider(customerId));
    final pointsBalance = customerAsync.valueOrNull?.loyaltyPoints ?? 0;
    final currency = watchCurrency(ref);

    return AlertDialog(
      clipBehavior: Clip.antiAlias,
      titlePadding: EdgeInsets.zero,
      title: DialogHeader(
        icon: Icons.card_giftcard_outlined,
        title: context.l10n.loyaltyRedeemRewardTitle,
        onClose: () => Navigator.of(context).pop(),
      ),
      contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      content: SizedBox(
        width: 360,
        height: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.l10n.loyaltyPointsBalance('$pointsBalance')),
            const SizedBox(height: 8),
            const Divider(height: 1),
            Expanded(
              child: rewardsAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => Center(
                    child:
                        Text(context.l10n.loyaltyLoadRewardsFailed('$error'))),
                data: (rewards) {
                  if (rewards.isEmpty) {
                    return Center(
                        child: Text(context.l10n.loyaltyNoRewardsAvailable));
                  }
                  return ListView.separated(
                    itemCount: rewards.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final reward = rewards[index];
                      final hasEnoughPoints =
                          pointsBalance >= reward.pointsCost;
                      final hasEnoughOrderTotal = !reward.minOrderRequired ||
                          subtotal >= reward.minOrderAmount;
                      final eligible = hasEnoughPoints && hasEnoughOrderTotal;
                      final discountAmount = reward.discountAmountFor(subtotal);
                      final subtitleText = reward.minOrderRequired
                          ? '${context.l10n.loyaltyRewardCost('${reward.pointsCost}')} · '
                              '${context.l10n.loyaltyRewardMinOrderRequirement(formatAmount(reward.minOrderAmount, currency))}'
                          : context.l10n
                              .loyaltyRewardCost('${reward.pointsCost}');
                      return ListTile(
                        enabled: eligible,
                        title: Text(reward.nameEn),
                        subtitle: Text(
                          subtitleText,
                          style: !hasEnoughOrderTotal && hasEnoughPoints
                              ? TextStyle(
                                  color: Theme.of(context).colorScheme.error)
                              : null,
                        ),
                        trailing: Text(
                          '-${formatAmount(discountAmount, currency)}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        onTap: eligible
                            ? () => Navigator.of(context).pop((
                                  reward: reward,
                                  discountAmount: discountAmount,
                                ))
                            : null,
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
      ],
    );
  }
}
