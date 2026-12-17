import 'package:flutter/material.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/providers/language_provider.dart';
import '../models/display_message.dart';

/// Warning/pending amber — matches frontend-flutter-pos's pre-payment
/// "Print Bill" design (`receipt_paper_view.dart`'s `_amber`), so a
/// customer sees the same "not paid yet" color language on this live
/// display as staff do on the printed bill.
const _amber = Color(0xFFB86A00);

/// Live mirror of the cart being rung up on the POS, item-by-item with a
/// totals footer — the core "customer sees what's being charged" view.
/// This is the pre-payment moment (before the cashier even opens Payment,
/// see `payment_pending_view.dart` for that next step), so it's framed the
/// same way frontend-flutter-pos's held-ticket "Print Bill" preview is: a
/// clear "not yet paid" banner top and bottom, never anything that could
/// read as a completed sale.
class CartView extends StatelessWidget {
  const CartView({
    super.key,
    required this.cart,
    this.language = AppLanguage.en,
  });

  final CartSnapshot cart;
  final AppLanguage language;

  String _money(double amount) => formatDisplayMoney(cart.currencySymbol, amount);

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = AppStrings(language);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color amberColor = isDark ? Colors.amber.shade300 : _amber;
    final String? rewardName = language.isKhmer
        ? (cart.redeemedRewardNameKm?.isNotEmpty == true
            ? cart.redeemedRewardNameKm
            : cart.redeemedRewardNameEn)
        : cart.redeemedRewardNameEn;

    return Container(
      color: isDark ? scheme.surfaceContainerLowest : const Color(0xFFF7F7F8),
      child: Column(
        children: [
          // ── Bill preview banner ──
          Container(
            width: double.infinity,
            color: scheme.surface,
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      strings.yourOrder,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2,
                        color: amberColor,
                      ),
                    ),
                    if (cart.showOrderMode) ...[
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: amberColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          strings.orderModeLabel(cart.orderMode).toUpperCase(),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: amberColor,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  strings.notYetPaid,
                  style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: cart.isEmpty
                ? Center(
                    child: Text(
                      strings.waitingForItems,
                      style: TextStyle(
                        fontSize: 16,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(24),
                    itemCount: cart.items.length,
                    separatorBuilder: (context, index) =>
                        const Divider(height: 24),
                    itemBuilder: (context, index) {
                      final CartItemSnapshot item = cart.items[index];
                      final String displayName =
                          language.isKhmer && item.nameKm.isNotEmpty
                              ? item.nameKm
                              : item.nameEn;
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            constraints: const BoxConstraints(
                              minWidth: 36,
                              minHeight: 36,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: scheme.primaryContainer,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${item.qty}',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: scheme.onPrimaryContainer,
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  displayName,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (item.modifiers != null &&
                                    item.modifiers!.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      item.modifiers!,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            _money(item.lineTotal),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
            decoration: BoxDecoration(
              color: scheme.surface,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 8,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Column(
              children: [
                _totalsRow(context, strings.subtotal, _money(cart.subtotal)),
                if (cart.discountAmount > 0)
                  _totalsRow(
                    context,
                    strings.discount,
                    '-${_money(cart.discountAmount)}',
                  ),
                if (cart.loyaltyAmount > 0)
                  _totalsRow(
                    context,
                    rewardName == null
                        ? strings.rewardApplied
                        : strings.rewardWithName(rewardName),
                    '-${_money(cart.loyaltyAmount)}',
                  ),
                // Only when tax is actually charged — never a useless "Tax 0" row.
                if (cart.taxAmount > 0)
                  _totalsRow(context, strings.tax, _money(cart.taxAmount)),
                const Divider(height: 24),
                _totalsRow(
                  context,
                  strings.total,
                  _money(cart.total),
                  emphasize: true,
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: amberColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: amberColor.withValues(alpha: 0.35)),
                  ),
                  child: Column(
                    children: [
                      Text(
                        strings.unpaid,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                          color: amberColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _totalsRow(
    BuildContext context,
    String label,
    String value, {
    bool emphasize = false,
  }) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextStyle style = TextStyle(
      fontSize: emphasize ? 26 : 16,
      fontWeight: emphasize ? FontWeight.w800 : FontWeight.w500,
      color: emphasize ? scheme.onSurface : scheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: style,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 12),
          Text(value, style: style),
        ],
      ),
    );
  }
}
