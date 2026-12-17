import 'package:flutter/material.dart';

import '../../../core/utils/money_formatter.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Persistent bottom bar showing item count + running total + "View Cart" —
/// only rendered once the cart has at least one item.
class CartBottomBar extends StatelessWidget {
  const CartBottomBar({
    super.key,
    required this.itemCount,
    required this.total,
    required this.formatter,
    required this.onViewCart,
  });

  final int itemCount;
  final double total;
  final MoneyFormatter formatter;
  final VoidCallback onViewCart;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(14),
        color: theme.colorScheme.primary,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onViewCart,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.onPrimary.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '$itemCount',
                    style: TextStyle(
                      color: theme.colorScheme.onPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    l10n.menuViewCart,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.onPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  formatter.format(total),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.onPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
