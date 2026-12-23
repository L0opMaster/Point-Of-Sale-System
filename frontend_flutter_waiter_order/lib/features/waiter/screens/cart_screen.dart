import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/waiter_theme.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/utils/bilingual.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/waiter_cart_item.dart';
import '../models/waiter_table.dart';
import '../providers/waiter_cart_provider.dart';
import '../services/waiter_order_service.dart';
import 'order_status_screen.dart';

/// Step 3 of the ordering flow: review the cart for [table] and submit it.
///
/// Submitting calls `WaiterOrderService.submitOrder` — `orderSource` is
/// always `WAITER` and the order always starts `SUBMITTED` on the backend
/// (this app sends neither; the backend sets both, see
/// `WaiterOrderService#submitOrder`). This screen has no accept/reject
/// action — only POS can move a submitted order forward. After
/// confirmation, hands off to `OrderStatusScreen` to watch the order's
/// kitchen status live.
class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key, required this.table});

  final WaiterTable table;

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  bool _isSubmitting = false;
  final String _roundId = 'waiter-${TerminalIdStore.uuidV4()}';

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context);
    setState(() => _isSubmitting = true);
    try {
      final items = ref.read(waiterCartProvider);
      final result = await ref.read(waiterOrderServiceProvider).submitOrder(
            tableId: widget.table.id,
            roundId: _roundId,
            items: items,
          );
      if (!mounted) return;
      ref.read(waiterCartProvider.notifier).clear();
      await showDialog<void>(
        context: context,
        builder: (final context) => AlertDialog(
          title: Text(l10n.cartOrderSubmittedTitle),
          content: Text(l10n.cartOrderSubmittedMessage(result.saleNumber)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.commonOk),
            ),
          ],
        ),
      );
      if (!mounted) return;
      // Replace this screen with Order Status — Product Selection stays
      // mounted one level below it (see that screen's "Back to Table
      // Selection" button, which pops both).
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (final _) => OrderStatusScreen(result: result),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$error')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(final BuildContext context) {
    final items = ref.watch(waiterCartProvider);
    final subtotal = ref.watch(waiterCartSubtotalProvider);
    final tax = ref.watch(waiterCartTaxProvider);
    final total = ref.watch(waiterCartTotalProvider);
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(title: Text('${l10n.cartTitle} — ${widget.table.label}')),
      body: items.isEmpty
          ? Center(child: Text(l10n.cartEmpty))
          : ListView.separated(
              padding: const EdgeInsets.all(WaiterTheme.spacingLg),
              itemCount: items.length,
              separatorBuilder: (final _, final _) => const Divider(),
              itemBuilder: (final context, final index) =>
                  _CartItemRow(item: items[index]),
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(WaiterTheme.spacingLg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Subtotal and Tax only when some tax is actually charged — never a
              // "Tax 0" row (untaxed order, or the shop has Global Tax off).
              if (tax > 0) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(l10n.cartSubtotal),
                    Text(formatAmount(subtotal, watchCurrency(ref))),
                  ],
                ),
                const SizedBox(height: WaiterTheme.spacingXs),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(l10n.cartTax),
                    Text(formatAmount(tax, watchCurrency(ref))),
                  ],
                ),
                const SizedBox(height: WaiterTheme.spacingSm),
              ],
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(l10n.cartTotal, style: const TextStyle(fontSize: 16)),
                  Text(
                    formatAmount(total, watchCurrency(ref)),
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: WaiterTheme.spacingMd),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  onPressed: items.isEmpty || _isSubmitting ? null : _submit,
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(l10n.cartSubmitOrder),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CartItemRow extends ConsumerWidget {
  const _CartItemRow({required this.item});

  final WaiterCartItem item;

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final language = ref.watch(appLanguageProvider);
    final l10n = AppLocalizations.of(context);
    final modifierSummary = item.modifierSummary(language);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.product.localizedName(language),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              if (modifierSummary.isNotEmpty)
                Text(
                  modifierSummary,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              if (item.note != null && item.note!.isNotEmpty)
                Text(
                  '${l10n.commonNote}: ${item.note}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              const SizedBox(height: WaiterTheme.spacingXs),
              Row(
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: () => ref
                        .read(waiterCartProvider.notifier)
                        .updateQuantity(item.lineId, item.quantity - 1),
                  ),
                  Text('${item.quantity}'),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: () {
                      final added = ref
                          .read(waiterCartProvider.notifier)
                          .updateQuantity(item.lineId, item.quantity + 1);
                      if (!added) {
                        final cap =
                            WaiterCartNotifier.stockLimitFor(item.product);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              l10n.productStockLimitReached('${cap ?? 0}'),
                            ),
                          ),
                        );
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              formatAmount(item.lineTotal, watchCurrency(ref)),
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.delete_outline),
              onPressed: () =>
                  ref.read(waiterCartProvider.notifier).removeItem(item.lineId),
            ),
          ],
        ),
      ],
    );
  }
}
