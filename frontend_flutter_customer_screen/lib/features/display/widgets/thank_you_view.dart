import 'package:flutter/material.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/providers/language_provider.dart';
import '../models/display_message.dart';

/// Shown right after a sale completes. Reverts to idle automatically after
/// a few seconds — timer lives in `DisplayNotifier`, not here.
class ThankYouView extends StatelessWidget {
  const ThankYouView({
    super.key,
    required this.receipt,
    this.language = AppLanguage.en,
  });

  final PaymentCompletedSnapshot receipt;
  final AppLanguage language;

  String _money(double amount) =>
      formatDisplayMoney(receipt.currencySymbol, amount);

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = AppStrings(language);
    return Container(
      color: const Color(0xFF0B3D1E),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.check_circle, color: Colors.greenAccent, size: 88),
                const SizedBox(height: 16),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    strings.thankYou,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 44,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  '${strings.total}: ${_money(receipt.total)}',
                  style: const TextStyle(color: Colors.white, fontSize: 20),
                ),
                if (isPositiveDisplayAmount(receipt.currencySymbol, receipt.change)) ...[
                  const SizedBox(height: 8),
                  Text(
                    '${strings.change}: ${_money(receipt.change)}',
                    style: const TextStyle(
                      color: Colors.greenAccent,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                if (receipt.receiptNumber.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    strings.receiptLabel(receipt.receiptNumber),
                    style: const TextStyle(color: Colors.white54, fontSize: 14),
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
