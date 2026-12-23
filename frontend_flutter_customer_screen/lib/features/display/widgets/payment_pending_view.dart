import 'package:flutter/material.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/providers/language_provider.dart';
import '../models/display_message.dart';

/// Shown once the cashier opens the payment screen: a big "amount due"
/// figure, plus a running split-payment breakdown if the sale is being
/// paid across multiple methods.
class PaymentPendingView extends StatelessWidget {
  const PaymentPendingView({
    super.key,
    required this.pending,
    this.splitUpdate,
    this.language = AppLanguage.en,
  });

  final PaymentPendingSnapshot pending;
  final PaymentSplitUpdateSnapshot? splitUpdate;
  final AppLanguage language;

  String _money(String symbol, double amount) => formatDisplayMoney(symbol, amount);

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = AppStrings(language);
    final PaymentSplitUpdateSnapshot? splits = splitUpdate;
    final String? rewardName = language.isKhmer
        ? (pending.redeemedRewardNameKm?.isNotEmpty == true
            ? pending.redeemedRewardNameKm
            : pending.redeemedRewardNameEn)
        : pending.redeemedRewardNameEn;

    return Container(
      color: const Color(0xFF102A1F),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  strings.amountDue,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _money(pending.currencySymbol, pending.amountDue),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 64,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (pending.loyaltyAmount > 0) ...[
                  const SizedBox(height: 10),
                  Text(
                    rewardName == null
                        ? '${strings.rewardAppliedInline}: -${_money(pending.currencySymbol, pending.loyaltyAmount)}'
                        : '${strings.rewardWithName(rewardName)} '
                            '(-${_money(pending.currencySymbol, pending.loyaltyAmount)})',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
                if (splits != null && splits.splits.isNotEmpty) ...[
                  const SizedBox(height: 32),
                  ...splits.splits.map(
                    (split) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        '${strings.paymentMethodLabel(split.method)}: ${_money(splits.currencySymbol, split.amount)}',
                        style: const TextStyle(color: Colors.white70, fontSize: 18),
                      ),
                    ),
                  ),
                  if (isPositiveDisplayAmount(splits.currencySymbol, splits.remaining))
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '${strings.remaining}: ${_money(splits.currencySymbol, splits.remaining)}',
                        style: const TextStyle(
                          color: Colors.orangeAccent,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
