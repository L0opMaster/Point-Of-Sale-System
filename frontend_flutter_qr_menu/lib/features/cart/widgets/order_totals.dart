import 'package:flutter/material.dart';

import '../../../core/utils/money_formatter.dart';
import '../../../l10n/generated/app_localizations.dart';

/// The order's totals as the customer will be charged them: Subtotal, Tax and
/// Total — with the Subtotal and Tax rows only when some tax is actually
/// charged (no "Tax 0" row for an untaxed order or when the shop has Global Tax
/// switched off). Tax is a preview from each product's own effective rate; the
/// backend prices the order and its total is what the confirmation shows.
class OrderTotals extends StatelessWidget {
  const OrderTotals({
    super.key,
    required this.subtotal,
    required this.tax,
    required this.total,
    required this.totalLabel,
    required this.formatter,
  });

  final double subtotal;
  final double tax;
  final double total;
  final String totalLabel;
  final MoneyFormatter formatter;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    Widget row(String label, String value, {bool emphasize = false}) => Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: emphasize
              ? theme.textTheme.titleMedium
              : theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
        ),
        Text(
          value,
          style: emphasize
              ? theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                )
              : theme.textTheme.bodyMedium,
        ),
      ],
    );

    return Column(
      children: [
        if (tax > 0) ...[
          row(l10n.cartSubtotal, formatter.format(subtotal)),
          const SizedBox(height: 4),
          row(l10n.cartTax, formatter.format(tax)),
          const SizedBox(height: 8),
        ],
        row(totalLabel, formatter.format(total), emphasize: true),
      ],
    );
  }
}
