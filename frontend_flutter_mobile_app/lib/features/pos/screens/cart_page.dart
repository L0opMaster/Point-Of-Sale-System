import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/connectivity_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/utils/bilingual.dart';
import '../../../core/utils/customers_access.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/permissions.dart';
import '../../../core/utils/pos_access.dart';
import '../models/cart_models.dart';
import '../providers/cart_provider.dart';
import '../providers/held_ticket_provider.dart';
import '../providers/table_selection_provider.dart';
import '../services/print_actions.dart';
import '../providers/customer_provider.dart';
import '../widgets/customer_picker_dialog.dart';
import '../widgets/discount_sheet.dart';
import '../widgets/reward_picker_dialog.dart';
import 'payment_page.dart';
import 'table_picker_page.dart';
import '../widgets/product_modifier_sheet.dart';

/// Phone cart: one card per line (+/-, remove, note, modifiers), totals, and
/// Hold, Charge and a per-line "fire this item" print.
class CartPage extends ConsumerWidget {
  const CartPage({super.key});

  Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.cartClear),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.cartClear),
          ),
        ],
      ),
    );
    if (ok == true) {
      if (ref.read(cartProvider).heldTicketId != null) {
        await ref.read(heldTicketProvider.notifier).cancelResume();
      } else {
        await ref.read(cartProvider.notifier).clear();
      }
      if (context.mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final cart = ref.watch(cartProvider);
    final features = ref.watch(selectedStoreFeaturesProvider);
    final bool diningEnabled =
        ref.watch(currentUserProvider)?.hasModule(ModuleKeys.diningWaiter) ?? true;
    final currency = watchCurrency(ref);
    String money(double v) => formatAmount(v, currency);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.posCart),
        actions: [
          if (diningEnabled && features.diningTables) _TableButton(),
          if (cart.items.isNotEmpty)
            IconButton(
              tooltip: l10n.cartClear,
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () => _confirmClear(context, ref),
            ),
        ],
      ),
      body: cart.items.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.add_shopping_cart,
                    size: 56,
                    color: PosTheme.textHintOf(context),
                  ),
                  const SizedBox(height: 8),
                  Text(l10n.posEmptyCart),
                  Text(
                    l10n.cartItemsListTapToAdd,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: cart.items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) =>
                  _CartLine(item: cart.items[i], money: money),
            ),
      bottomNavigationBar: cart.items.isEmpty
          ? null
          : SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  border: Border(
                    top: BorderSide(color: PosTheme.borderColorOf(context)),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _CustomerAndDiscountRow(cart: cart),
                    const SizedBox(height: 4),
                    _row(context, l10n.cartSubtotal, money(cart.total)),
                    if (cart.discountAmount > 0)
                      _row(
                        context,
                        l10n.cartDiscount,
                        '-${money(cart.discountAmount)}',
                      ),
                    if (cart.taxAmount > 0)
                      _row(context, l10n.cartTax, money(cart.taxAmount)),
                    const SizedBox(height: 4),
                    _row(
                      context,
                      l10n.cartTotal,
                      money(cart.finalTotal),
                      big: true,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        if (diningEnabled && features.openTickets) ...[
                          Expanded(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(50),
                              ),
                              onPressed: () => _hold(context, ref),
                              child: Text(l10n.cartTotalsHold),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          flex: 2,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(50),
                              backgroundColor: PosTheme.primaryGreen,
                            ),
                            onPressed: cart.items.isNotEmpty && cart.finalTotal >= 0
                                ? () => _charge(context, ref)
                                : null,
                            child: Text(
                              '${l10n.cartPanelFooterCharge} ${money(cart.finalTotal)}',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  /// Opens payment with the sale lines built from the cart. The unit price is
  /// sent as shown (it already includes modifier surcharges), so a legitimate
  /// zero-priced item is not rejected for "no price configured".
  Future<void> _charge(BuildContext context, WidgetRef ref) async {
    final cart = ref.read(cartProvider);
    final features = ref.read(selectedStoreFeaturesProvider);
    final waitingNumber = features.waitingNumber
        ? await ref.read(cartProvider.notifier).ensureWaitingNumber()
        : 0;
    final lines = cart.items
        .map(
          (item) => <String, dynamic>{
            'productId': item.product.id,
            'quantity': item.qty,
            'unitPrice': item.unitPrice,
            if (item.note != null) 'note': item.note,
            if (item.discountAmount != null && item.discountAmount! > 0)
              'lineDiscount': item.discountAmount! * item.qty,
            if (item.selectedModifiers.isNotEmpty) ...{
              'modifierSummary': item.modifierSummaryText,
              'modifierData': item.modifierDataJson,
            },
          },
        )
        .toList();
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PaymentPage(
          total: cart.finalTotal,
          saleLines: lines,
          customerId: cart.customerId,
          tableId: cart.tableId,
          waitingNumber: waitingNumber,
          heldTicketId: cart.heldTicketId,
        ),
      ),
    );
  }

  /// Saves the cart as a held ticket and empties the cart. Same steps as the
  /// desktop Hold button: take a waiting number, hold on the backend, remember
  /// the number against the ticket, then clear the cart without releasing it.
  Future<void> _hold(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final cart = ref.read(cartProvider);
    final notifier = ref.read(cartProvider.notifier);
    final items = List<CartItem>.from(cart.items);
    final orderMode = cart.orderMode;
    final total = cart.finalTotal;
    final features = ref.read(selectedStoreFeaturesProvider);
    try {
      final waitingNumber = features.waitingNumber
          ? await notifier.ensureWaitingNumber()
          : 0;
      final heldId = await ref
          .read(heldTicketProvider.notifier)
          .holdCurrentCart(items, ticketId: cart.heldTicketId);
      if (heldId == null) {
        // holdCurrentCart swallows its error into the provider state (e.g.
        // the selected table is already in use).
        throw Exception(
          ref.read(heldTicketProvider).error ?? 'Failed to hold ticket',
        );
      }
      if (features.waitingNumber && waitingNumber > 0) {
        await ref
            .read(waitingNumberServiceProvider)
            .saveWaitingTicket(
              waitingNumber: waitingNumber,
              items: items,
              orderMode: orderMode,
              status: WaitingTicketStatus.held,
              total: total,
              orderId: heldId,
            );
        ref.invalidate(waitingTicketsProvider);
      }
      await notifier.clear(releaseWaitingNumber: false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            features.waitingNumber && waitingNumber > 0
                ? l10n.cartTotalsTicketHeld(waitingNumber.toString().padLeft(3, '0'))
                : l10n.cartTotalsHold,
          ),
        ),
      );
      navigator.pop();
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.cartTotalsHoldFailed(error.toString()))),
      );
    }
  }

  Widget _row(
    BuildContext context,
    String label,
    String value, {
    bool big = false,
  }) {
    final style = big
        ? Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)
        : Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          Text(value, style: style),
        ],
      ),
    );
  }
}

/// "Walk-in / customer name" and "Add discount" buttons, side by side.
class _CustomerAndDiscountRow extends ConsumerWidget {
  const _CustomerAndDiscountRow({required this.cart});

  final CartState cart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final lang = ref.watch(appLanguageProvider);
    final user = ref.watch(currentUserProvider);
    final bool customersEnabled =
        (user?.hasModule(ModuleKeys.customersLoyalty) ?? true) &&
        (user == null ||
            CustomersAccess.canOpenList(user) ||
            Permissions.hasAny(user, PosAccess.register));
    final customerId = customersEnabled ? cart.customerId : null;
    final name = customerId == null
        ? l10n.cartPanelWalkIn
        : ref
              .watch(customerByIdProvider(customerId))
              .maybeWhen(
                data: (c) =>
                    c?.localizedName(lang) ??
                    l10n.cartPanelCustomerFallback('$customerId'),
                orElse: () => l10n.cartPanelCustomerFallback('$customerId'),
              );
    final points = customerId == null
        ? null
        : ref
              .watch(customerByIdProvider(customerId))
              .valueOrNull
              ?.loyaltyPoints;
    return Column(
      children: [
        Row(
          children: [
            if (customersEnabled)
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final result = await showCustomerPickerDialog(context, ref);
                    if (result == null) return; // cancelled: keep the selection
                    final notifier = ref.read(cartProvider.notifier);
                    result.cleared
                        ? notifier.clearCustomer()
                        : notifier.setCustomer(result.customerId!);
                  },
                  icon: const Icon(Icons.person_outline, size: 18),
                  label: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => showDiscountSheet(context),
                icon: const Icon(Icons.discount_outlined, size: 18),
                label: Text(
                  cart.discount > 0
                      ? l10n.cartDiscount
                      : l10n.cartTotalsAddDiscount,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
        if (customerId != null)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (points != null)
                Expanded(
                  child: Text(
                    l10n.loyaltyPointsBalance('$points'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              if (cart.redeemedRewardId != null)
                TextButton(
                  onPressed: () =>
                      ref.read(cartProvider.notifier).clearReward(),
                  child: Text(l10n.loyaltyClearRewardButton),
                )
              else
                TextButton(
                  onPressed: ref.watch(connectivityStatusProvider).online
                      ? () async {
                          final result = await showRewardPickerDialog(
                            context,
                            customerId: customerId,
                            subtotal: cart.total,
                          );
                          if (result != null) {
                            ref
                                .read(cartProvider.notifier)
                                .applyReward(
                                  result.reward,
                                  result.discountAmount,
                                );
                          }
                        }
                      : null,
                  child: Text(l10n.loyaltyRedeemRewardButton),
                ),
            ],
          ),
      ],
    );
  }
}

/// App-bar chip showing the selected table (or "Walk-in"); opens the picker.
class _TableButton extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final table = ref.watch(tableSelectionProvider);
    final online = kIsWeb || ref.watch(connectivityStatusProvider).online;
    final btn = TextButton.icon(
      onPressed: online
          ? () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const TablePickerPage()),
              )
          : null,
      icon: const Icon(Icons.table_restaurant_outlined, size: 18),
      label: Text(table?.displayText ?? context.l10n.cartPanelWalkIn),
    );
    if (online) return btn;
    return Tooltip(
      message: context.l10n.offlineTableSelectionBlocked,
      child: btn,
    );
  }
}

class _CartLine extends ConsumerWidget {
  const _CartLine({required this.item, required this.money});

  final CartItem item;
  final String Function(double) money;

  void _blocked(BuildContext context, CartMutationResult r) {
    if (r.ok) return;
    final text = r.stockCapAvailableQty != null
        ? context.l10n.cartOnlyStockAvailable(r.stockCapAvailableQty!)
        : (r.message ?? '');
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _editNote(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final note = await showDialog<String>(
      context: context,
      builder: (_) => _NoteDialog(
        title: l10n.cartItemsListNoteLabel,
        initial: item.note ?? '',
      ),
    );
    if (note == null) return;
    await ref
        .read(cartProvider.notifier)
        .setItemNote(item.id, note.isEmpty ? null : note);
  }

  Future<void> _editModifiers(BuildContext context, WidgetRef ref) async {
    final result = await showModalBottomSheet<CartItem>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(PosTheme.radiusLarge),
        ),
      ),
      builder: (_) =>
          ProductModifierSheet(product: item.product, initialItem: item),
    );
    if (result == null) return;
    await ref
        .read(cartProvider.notifier)
        .setItemModifiers(
          item.id,
          selectedModifiers: result.selectedModifiers,
          qty: result.qty,
          note: result.note,
        );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(appLanguageProvider);
    final notifier = ref.read(cartProvider.notifier);
    final summary = item.modifierSummaryText;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    item.product.localizedName(lang),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  money(item.lineTotal),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            if (summary.isNotEmpty)
              Text(summary, style: Theme.of(context).textTheme.bodySmall),
            if (item.note != null && item.note!.isNotEmpty)
              Text(
                item.note!,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic),
              ),
            Text(
              '${money(item.unitPrice)} × ${item.qty}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                IconButton.outlined(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.remove),
                  onPressed: () => notifier.decrementItem(item.id),
                ),
                SizedBox(
                  width: 30,
                  child: Text(
                    '${item.qty}',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton.outlined(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.add),
                  onPressed: () async {
                    final result = await notifier.incrementItem(item.id);
                    if (!context.mounted) return;
                    _blocked(context, result);
                  },
                ),
                const Spacer(),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: context.l10n.cartItemsListNoteLabel,
                  icon: const Icon(Icons.edit_note),
                  onPressed: () => _editNote(context, ref),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: context.l10n.cartItemsListEditItemTitle(
                    item.product.localizedName(lang),
                  ),
                  icon: const Icon(Icons.tune),
                  onPressed: () => _editModifiers(context, ref),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: context.l10n.cartItemsListPrintItemTooltip,
                  icon: const Icon(Icons.print_outlined),
                  onPressed: () async {
                    final result = await ref
                        .read(printActionsProvider)
                        .printItemSlip(context, item);
                    if (context.mounted) {
                      showPrintResult(
                        context,
                        result,
                        successMessage: context.l10n
                            .cartItemsListPrintItemSuccess(
                              item.product.localizedName(lang),
                            ),
                      );
                    }
                  },
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: context.l10n.commonDelete,
                  icon: Icon(Icons.delete_outline, color: PosTheme.errorRed),
                  onPressed: () => notifier.removeItem(item.id),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The item-note dialog. Owns its [TextEditingController] so it is disposed
/// only when the dialog is really gone — disposing it right after
/// `showDialog` returns crashed, because the closing animation was still
/// drawing the TextField.
class _NoteDialog extends StatefulWidget {
  const _NoteDialog({required this.title, required this.initial});

  final String title;
  final String initial;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final TextEditingController _ctl = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(controller: _ctl, autofocus: true, maxLines: 3),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctl.text.trim()),
          child: Text(l10n.commonSave),
        ),
      ],
    );
  }
}
