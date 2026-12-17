import '../../../core/providers/store_context_provider.dart';
import '../../../core/providers/terminal_store_guard_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';
import '../../../core/providers/auth_provider.dart';
import '../providers/cart_provider.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/config/currency_utils.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/cart_models.dart';
import '../providers/held_ticket_provider.dart';
import '../screens/payment_screen.dart';
import '../services/settings_service.dart';
import '../providers/waiting_ticket_provider.dart' as waiting;
import 'discount_catalog_picker_dialog.dart';
import '../../../core/widgets/dialog_header.dart';

/// Loyverse-inspired cart totals panel.
///
/// Shows:
/// - Subtotal, tax, discount (if any)
/// - Total with large prominent amount
/// - Hold / Clear action buttons
/// - Prominent green "Charge $X.XX" button (always visible)
class CartTotals extends ConsumerWidget {
  const CartTotals({
    required this.cart,
    required this.notifier,
    final Key? key,
  }) : super(key: key);

  final CartState cart;
  final dynamic notifier;

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final cur = watchCurrency(ref);
    final subtotal = cart.total;
    final hasItemDiscounts = cart.items.any((i) => (i.discountAmount ?? 0) > 0);
    final tax = cart.taxAmount;
    final discount = cart.discount;
    final finalTotal = cart.finalTotal;

    return Container(
      decoration: BoxDecoration(
        color: PosTheme.backgroundCardOf(context),
        border: Border(
          top: BorderSide(color: PosTheme.dividerColorOf(context)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 4,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── Subtotal ──
            _buildRow(context, context.l10n.cartSubtotal, formatAmount(subtotal, cur)),
            // ── Item-level discounts (if any) ──
            if (hasItemDiscounts) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  Text(
                    context.l10n.cartTotalsItemDiscounts,
                    style: TextStyle(
                      fontSize: 13,
                      color: PosTheme.warningTextOf(context),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '-${formatAmount(cart.items.fold<double>(0, (s, i) => s + (i.discountAmount ?? 0) * i.qty), cur)}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: PosTheme.warningTextOf(context),
                    ),
                  ),
                ],
              ),
            ],
            // ── Cart-level discount (if any) ──
            if (discount > 0) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  Text(
                    context.l10n.cartDiscount,
                    style: const TextStyle(
                      fontSize: 13,
                      color: PosTheme.accentBlue,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    cart.discountType == DiscountType.percent
                        ? '-${discount.toStringAsFixed(0)}%'
                        : '-${formatAmount(cart.discountAmount, cur)}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: PosTheme.accentBlue,
                    ),
                  ),
                ],
              ),
            ],
            // ── Redeemed loyalty reward (if any) ──
            if (cart.loyalty > 0) ...[
              const SizedBox(height: 4),
              _buildRow(context, context.l10n.loyaltyRewardDiscountLabel,
                  '-${formatAmount(cart.loyalty, cur)}'),
            ],
            // ── Tax — only when some is actually charged ──
            // No "Tax 0" row for an untaxed cart, and no "(X%)": lines can
            // each carry a different rate, so there is no single rate to print.
            if (tax > 0) ...[
              const SizedBox(height: 4),
              _buildRow(context, context.l10n.cartTax, formatAmount(tax, cur)),
            ],
            const SizedBox(height: 4),
            // ── Divider ──
            Divider(height: 1, color: PosTheme.dividerColorOf(context)),
            const SizedBox(height: 8),
            // ── Total ──
            Row(
              children: [
                Text(
                  context.l10n.cartTotal,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: PosTheme.textSecondaryOf(context),
                  ),
                ),
                const Spacer(),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      formatAmount(finalTotal, cur),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 24,
                        color: PosTheme.textPrimaryOf(context),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // ── Action buttons row ──
            Row(
              children: [
                if ((ref.watch(currentUserProvider)?.hasModule(ModuleKeys.diningWaiter) ?? true) &&
                    ref.watch(activeStoreFeaturesProvider).openTickets) ...[
                Expanded(
                  child: SizedBox(
                    height: 40,
                    child: OutlinedButton(
                      onPressed: cart.items.isNotEmpty
                          ? () async {
                              final List<CartItem> itemsSnapshot =
                                  List<CartItem>.from(cart.items);

                              final OrderMode orderModeSnapshot =
                                  cart.orderMode;

                              final double totalSnapshot = cart.finalTotal;

                              try {
                                final bool useWaitingNumber = ref
                                    .read(activeStoreFeaturesProvider)
                                    .waitingNumber;
                                final int? waitingNumber = useWaitingNumber
                                    ? await notifier.ensureWaitingNumber()
                                    : null;

                                final int? heldTicketId = await ref
                                    .read(heldTicketProvider.notifier)
                                    .holdCurrentCart(
                                      itemsSnapshot,
                                      ticketId: cart.heldTicketId,
                                    );

                                if (heldTicketId == null) {
                                  // holdCurrentCart() swallows its own errors
                                  // into heldTicketProvider's state and
                                  // returns null on failure (e.g. the
                                  // selected table is already in use) —
                                  // surface that here instead of silently
                                  // reporting success and wiping the cart.
                                  throw Exception(
                                    ref.read(heldTicketProvider).error ??
                                        'Failed to hold ticket',
                                  );
                                }

                                if (useWaitingNumber && waitingNumber != null) {
                                  await ref
                                      .read(
                                        waiting.waitingNumberServiceProvider,
                                      )
                                      .saveWaitingTicket(
                                        waitingNumber: waitingNumber,
                                        items: itemsSnapshot,
                                        orderMode: orderModeSnapshot,
                                        status: WaitingTicketStatus.held,
                                        total: totalSnapshot,
                                        orderId: heldTicketId,
                                      );

                                  ref.invalidate(
                                    waiting.waitingTicketsProvider,
                                  );
                                }

                                // Clear the current cart, but do not release
                                // the held customer's waiting number.
                                await notifier.clear(
                                  releaseWaitingNumber: false,
                                );

                                if (!context.mounted) {
                                  return;
                                }

                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      waitingNumber != null
                                          ? context.l10n.cartTotalsTicketHeld(
                                              waitingNumber
                                                  .toString()
                                                  .padLeft(3, '0'),
                                            )
                                          : 'Ticket held (${heldTicketId < 0 ? "Local #${heldTicketId.abs()}" : "#$heldTicketId"})',
                                    ),
                                  ),
                                );
                              } catch (error) {
                                if (!context.mounted) {
                                  return;
                                }

                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      context.l10n.cartTotalsHoldFailed(
                                        error.toString(),
                                      ),
                                    ),
                                  ),
                                );
                              }
                            }
                          : null,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: PosTheme.textSecondaryOf(context),
                        side:
                            BorderSide(color: PosTheme.borderColorOf(context)),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(PosTheme.radiusMedium),
                        ),
                        padding: EdgeInsets.zero,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.pause, size: 16),
                          const SizedBox(width: 4),
                          Text(context.l10n.cartTotalsHold,
                              style: const TextStyle(fontSize: 13)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ],
                Expanded(
                  child: SizedBox(
                    height: 40,
                    child: OutlinedButton(
                      onPressed: cart.items.isNotEmpty
                          ? () => ref
                              .read(heldTicketProvider.notifier)
                              .cancelResume()
                          : null,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: PosTheme.textSecondaryOf(context),
                        side:
                            BorderSide(color: PosTheme.borderColorOf(context)),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(PosTheme.radiusMedium),
                        ),
                        padding: EdgeInsets.zero,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            cart.heldTicketId != null
                                ? Icons.pause_circle_outline
                                : Icons.delete_sweep,
                            size: 16,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            cart.heldTicketId != null ? 'Return to Hold' : context.l10n.cartClear,
                            style: const TextStyle(fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            // ── Discount row (Loyverse-style) ──
            if (cart.items.isNotEmpty) ...[
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                height: 36,
                child: OutlinedButton.icon(
                  icon: Icon(
                    cart.discount > 0
                        ? Icons.discount
                        : Icons.discount_outlined,
                    size: 16,
                    color: cart.discount > 0
                        ? PosTheme.accentBlue
                        : PosTheme.textSecondaryOf(context),
                  ),
                  label: Text(
                    cart.discount > 0
                        ? '${context.l10n.cartDiscount} ${cart.discountType == DiscountType.fixed ? '${formatAmount(cart.discount, cur)}' : '${cart.discount.toStringAsFixed(0)}%'}'
                        : context.l10n.cartTotalsAddDiscount,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight:
                          cart.discount > 0 ? FontWeight.w600 : FontWeight.w400,
                      color: cart.discount > 0
                          ? PosTheme.accentBlue
                          : PosTheme.textSecondaryOf(context),
                    ),
                  ),
                  onPressed: () =>
                      _showDiscountDialog(context, ref, notifier, cart),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: PosTheme.textSecondaryOf(context),
                    side: BorderSide(
                      color: cart.discount > 0
                          ? PosTheme.accentBlue.withOpacity(0.3)
                          : PosTheme.borderColorOf(context),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(PosTheme.radiusSmall),
                    ),
                    padding: EdgeInsets.zero,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            // ── Quick discount preset row (Loyverse style) ──
            if (cart.items.isNotEmpty && discount <= 0) ...[
              SizedBox(
                height: 34,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    _presetChip(
                        '10%',
                        () => notifier.applyDiscount(10.0,
                            type: DiscountType.percent)),
                    const SizedBox(width: 6),
                    _presetChip(
                        '15%',
                        () => notifier.applyDiscount(15.0,
                            type: DiscountType.percent)),
                    const SizedBox(width: 6),
                    _presetChip(
                        '20%',
                        () => notifier.applyDiscount(20.0,
                            type: DiscountType.percent)),
                    const SizedBox(width: 6),
                    _presetChip(
                        formatAmount(1, cur),
                        () => notifier.applyDiscount(1.0,
                            type: DiscountType.fixed)),
                    const SizedBox(width: 6),
                    _presetChip(
                        formatAmount(5, cur),
                        () => notifier.applyDiscount(5.0,
                            type: DiscountType.fixed)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            // ── Prominent Charge button (Loyverse style) ──
            SizedBox(
              height: 50,
              child: ElevatedButton(
                // Blocked while this terminal's store differs from the selected one (TerminalStoreBanner explains why).
                // Allows $0.00 checkout when items are 100% discounted or fully covered by loyalty rewards.
                onPressed: cart.items.isNotEmpty && ref.watch(terminalStoreMismatchProvider) == null
                    ? () async {
                        final int waitingNumber = ref
                                .read(activeStoreFeaturesProvider)
                                .waitingNumber
                            ? await notifier.ensureWaitingNumber()
                            : 0;
                        // Build sale lines from cart items for backend integration
                        final saleLines = cart.items.map((item) {
                          return <String, dynamic>{
                            'productId': item.product.id,
                            'quantity': item.qty,
                            // Send the price the cashier was actually shown.
                            //
                            // Omitting it let the backend fall back to the
                            // product's own base price and reject a legitimate
                            // $0 item with "No price configured for product"
                            // (the cart displays $0 for e.g. a free Paper Cup,
                            // but the sale then refused to complete). The cart's
                            // price already includes every modifier surcharge,
                            // so this is the same figure the totals are built
                            // from — sending it keeps the charged amount and the
                            // displayed amount identical by construction.
                            'unitPrice': item.unitPrice,
                            if (item.note != null) 'note': item.note,
                            if (item.discountAmount != null &&
                                item.discountAmount! > 0)
                              'lineDiscount': item.discountAmount! * item.qty,
                            if (item.selectedModifiers.isNotEmpty) ...{
                              'modifierSummary': item.modifierSummaryText,
                              'modifierData': item.modifierDataJson,
                            },
                          };
                        }).toList();
                        Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => PaymentScreen(
                            total: finalTotal,
                            saleLines: saleLines,
                            customerId: cart.customerId,
                            tableId: cart.tableId,
                            waitingNumber: waitingNumber,
                            heldTicketId: cart.heldTicketId,
                          ),
                        ));
                      }
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: PosTheme.primaryGreen,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  disabledBackgroundColor: PosTheme.dividerColorOf(context),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.payment, size: 22),
                    const SizedBox(width: 8),
                    Text(
                      'Charge  ${formatAmount(finalTotal, cur)}',
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRow(BuildContext context, String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: PosTheme.textSecondaryOf(context),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: PosTheme.textPrimaryOf(context),
          ),
        ),
      ],
    );
  }
}

/// Shows a Loyverse-style discount dialog (amount or percent) with presets from settings.
/// Fallback quick-select discount presets, used both as the dialog's
/// initial content (before the backend fetch below resolves) and if that
/// fetch fails outright.
List<Map<String, dynamic>> _fallbackDiscountPresets() => [
      {'label': '10% Off', 'percent': 10, 'amount': 0},
      {'label': '15% Off', 'percent': 15, 'amount': 0},
      {'label': '20% Off', 'percent': 20, 'amount': 0},
    ];

/// A preset's display label — falls back to building one from its
/// percent/amount when the backend row didn't provide one, so a preset
/// never renders as a blank chip.
String _presetLabel(Map<String, dynamic> preset, String currency) {
  final label = preset['label'] as String?;
  if (label != null && label.isNotEmpty) return label;
  final pct = (preset['percent'] as num?)?.toDouble() ?? 0;
  final amt = (preset['amount'] as num?)?.toDouble() ?? 0;
  if (pct > 0) return '${pct.toStringAsFixed(0)}% Off';
  if (amt > 0) return '${formatAmount(amt, currency)} Off';
  return '';
}

void _showDiscountDialog(
  BuildContext context,
  WidgetRef ref,
  dynamic notifier,
  CartState cart,
) {
  final amountCtl = TextEditingController(
    text: cart.discount > 0 ? cart.discount.toStringAsFixed(2) : '',
  );
  DiscountType type = cart.discountType;
  bool hasDiscount = cart.discount > 0;
  // The picked catalog Discount's name, if the current amount came from
  // showDiscountCatalogPickerDialog — cleared by a preset/percent-quick-pick
  // tap (those are unrelated to the catalog) and sent to
  // CartNotifier.applyDiscount so the backend's SaleDiscount audit row (and
  // reports) can show which discount was actually used.
  String? pickedReason = cart.discountReason;
  final cur = readCurrency(ref);
  List<Map<String, dynamic>> presets = _fallbackDiscountPresets();
  bool presetsFetchStarted = false;

  showDialog<void>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
          // Kicked off on the first build (guarded by the flag so it
          // doesn't re-fire on every setDialogState from typing/tapping),
          // and applied via setDialogState once it resolves — the previous
          // version fired this same fetch but only ever wrote into a plain
          // closure variable, which the already-built Wrap below never
          // re-read, so a slow/successful fetch never actually reached the
          // screen.
          if (!presetsFetchStarted) {
            presetsFetchStarted = true;
            ref.read(settingsServiceProvider).getDiscountPresets().then((resp) {
              final fetched = resp['presets'];
              if (fetched is List && fetched.isNotEmpty && ctx.mounted) {
                setDialogState(
                    () => presets = List<Map<String, dynamic>>.from(fetched));
              }
            }).catchError((_) {
              // Keep the fallback presets already showing.
            });
          }

          return HeaderedAlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(PosTheme.radiusLarge),
            ),
            icon: Icons.discount,
            title: Text(ctx.l10n.cartDiscount),
            content: SizedBox(
              width: 300,
              // Scrollable so a full preset row (or the keyboard) never
              // overflows the dialog instead of clipping under a "BOTTOM
              // OVERFLOWED" banner.
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Type toggle
                    Row(
                      children: [
                        _typeChip(
                            ctx.l10n.cartTotalsFixedAmount(currencySymbol(cur)),
                            DiscountType.fixed,
                            type,
                            (t) => setDialogState(() => type = t)),
                        const SizedBox(width: 8),
                        _typeChip(
                            ctx.l10n.cartTotalsPercentAmount,
                            DiscountType.percent,
                            type,
                            (t) => setDialogState(() => type = t)),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: amountCtl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: type == DiscountType.fixed
                            ? ctx.l10n
                                .cartTotalsAmountLabel(currencySymbol(cur))
                            : ctx.l10n.cartTotalsPercentLabel,
                        prefixIcon: type == DiscountType.fixed
                            ? SizedBox(
                                width: 20,
                                child: Center(
                                  child: Text(
                                    currencySymbol(cur),
                                    style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600),
                                  ),
                                ),
                              )
                            : const Icon(Icons.percent, size: 20),
                        border: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(PosTheme.radiusMedium),
                        ),
                        filled: true,
                        fillColor: PosTheme.backgroundPageOf(ctx),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final picked =
                            await showDiscountCatalogPickerDialog(ctx);
                        if (picked == null) return;
                        type = picked.discountType == 'PERCENT'
                            ? DiscountType.percent
                            : DiscountType.fixed;
                        amountCtl.text = picked.discountType == 'PERCENT'
                            ? picked.discountValue.toStringAsFixed(0)
                            : picked.discountValue.toStringAsFixed(2);
                        setDialogState(() => pickedReason = picked.nameEn);
                      },
                      icon: const Icon(Icons.local_offer_outlined, size: 18),
                      label: Text(ctx.l10n.cartTotalsPickFromCatalog),
                    ),
                    if (pickedReason != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          ctx.l10n.cartTotalsDiscountApplied(pickedReason!),
                          style: TextStyle(
                              fontSize: 12,
                              color: PosTheme.textSecondaryOf(ctx)),
                        ),
                      ),
                    const SizedBox(height: 12),
                    // Quick presets row
                    Text(ctx.l10n.cartTotalsQuickSelect,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: PosTheme.textSecondaryOf(ctx))),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: presets.map((preset) {
                        final pct =
                            (preset['percent'] as num?)?.toDouble() ?? 0;
                        final amt = (preset['amount'] as num?)?.toDouble() ?? 0;
                        final label = _presetLabel(preset, cur);
                        return ActionChip(
                          label: Text(label,
                              style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: PosTheme.accentBlue)),
                          // Explicit background/border — this dialog's chips
                          // previously relied entirely on the ambient chip
                          // theme, which rendered the label text unreadably
                          // low-contrast against its own background.
                          backgroundColor:
                              PosTheme.accentBlue.withOpacity(0.08),
                          side: BorderSide(
                              color: PosTheme.accentBlue.withOpacity(0.35)),
                          onPressed: () {
                            if (pct > 0) {
                              type = DiscountType.percent;
                              amountCtl.text = pct.toStringAsFixed(0);
                            } else if (amt > 0) {
                              type = DiscountType.fixed;
                              amountCtl.text = amt.toStringAsFixed(2);
                            }
                            setDialogState(() => pickedReason = null);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),
                    // Percent quick picks
                    if (type == DiscountType.percent)
                      Wrap(
                        spacing: 6,
                        children: [5, 10, 15, 20, 25, 50].map((pct) {
                          final selected = amountCtl.text == pct.toString();
                          return ChoiceChip(
                            label: Text('$pct%',
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: selected
                                        ? Colors.white
                                        : PosTheme.textPrimaryOf(ctx))),
                            selected: selected,
                            backgroundColor: PosTheme.backgroundPageOf(ctx),
                            selectedColor: PosTheme.accentBlue,
                            onSelected: (_) => setDialogState(() {
                              amountCtl.text = pct.toString();
                              pickedReason = null;
                            }),
                          );
                        }).toList(),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              if (hasDiscount)
                TextButton(
                  onPressed: () {
                    notifier.clearDiscount();
                    Navigator.of(ctx).pop();
                  },
                  child: Text(ctx.l10n.cartTotalsRemoveDiscount,
                      style: const TextStyle(color: PosTheme.errorRed)),
                ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(ctx.l10n.commonCancel),
              ),
              ElevatedButton(
                onPressed: () {
                  final parsed = double.tryParse(amountCtl.text);
                  if (parsed != null && parsed > 0) {
                    notifier.applyDiscount(parsed,
                        type: type, reason: pickedReason);
                  }
                  Navigator.of(ctx).pop();
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: PosTheme.accentBlue,
                  foregroundColor: Colors.white,
                ),
                child: Text(ctx.l10n.commonApply),
              ),
            ],
          );
        },
      );
    },
  );
}

Widget _typeChip(
  String label,
  DiscountType value,
  DiscountType current,
  void Function(DiscountType) onSelected,
) {
  final selected = value == current;
  return Expanded(
    child: Builder(
      builder: (context) => InkWell(
        onTap: () => onSelected(value),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? PosTheme.accentBlue
                : PosTheme.backgroundCardOf(context),
            borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
            border: Border.all(
              color: selected
                  ? PosTheme.accentBlue
                  : PosTheme.borderColorOf(context),
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color:
                  selected ? Colors.white : PosTheme.textSecondaryOf(context),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Quick-apply discount preset chip shown in the cart totals bar.
Widget _presetChip(String label, VoidCallback onPressed) {
  return SizedBox(
    height: 34,
    child: OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: PosTheme.accentBlue,
        side: BorderSide(color: PosTheme.accentBlue.withOpacity(0.3)),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PosTheme.radiusPill),
        ),
        visualDensity: VisualDensity.compact,
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
      child: Text(label),
    ),
  );
}
