import '../../../core/widgets/dialog_header.dart';
import 'package:flutter/material.dart';
import 'package:pos_core_commons/pos_core_commons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/company_provider.dart';
import '../../../core/providers/currency_provider.dart';
import '../../../core/providers/khr_usd_exchange_rate_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/services/printing/print_typography.dart';
import '../../../core/utils/dining_access.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/pos_access.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../../core/widgets/hover_button_styles.dart';
import '../../../core/widgets/hover_card.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/cart_models.dart';
import '../models/dining_session_models.dart';
import '../models/table_models.dart';
import '../providers/cart_provider.dart';
import '../providers/dining_session_provider.dart';
import '../providers/held_ticket_provider.dart';
import '../providers/pos_ui_prefs_provider.dart';
import '../providers/table_selection_provider.dart';
import '../screens/payment_screen.dart';
import '../services/dining_session_service.dart';
import '../services/print_service.dart';
import '../services/settings_service.dart';
import '../services/printing/receipt_view_model.dart';
import '../services/table_service.dart';
import '../utils/held_ticket_session_grouping.dart';
import 'bill_preview_screen.dart';
import 'customer_picker_dialog.dart';
import '../../../core/navigation/register_navigation.dart';

/// One table's whole open dining session, rendered as a single combined
/// card — "Table 1: Order #101/#102/#103" — instead of one card per Sale.
/// Used by both `held_tickets_dialog.dart` and `open_ticket_page.dart` so
/// the two screens never grow independently-drifting copies of this.
///
/// Every action here settles the WHOLE session
/// (`POST /api/pos/dining-sessions/{id}/pay|credit`), never a single Sale —
/// see [PaymentScreen.sessionId]'s doc comment. The only action that
/// targets one specific Sale is tapping an individual order chip, which
/// defers entirely to [onOrderTap] so each host screen can keep its own
/// existing single-Sale resume/navigation behavior (`restoreTicket` +
/// however that host closes/pops afterward) unchanged.
class DiningSessionTicketCard extends ConsumerWidget {
  const DiningSessionTicketCard({
    super.key,
    required this.session,
    required this.tickets,
    required this.onOrderTap,
    this.onMoved,
  });

  /// The session to render — must have a non-null [DiningSession.openBill]
  /// in practice (every session returned by `GET .../open` does), but this
  /// widget degrades to an empty/zero bill rather than crashing if it ever
  /// doesn't.
  final DiningSession session;

  /// The full held-ticket list (`heldTicketProvider.tickets`) — used to
  /// look up each order's still-open [HeldOrder] (see [heldOrderForSale])
  /// so tapping it can resume it via the existing single-Sale flow.
  final List<HeldOrder> tickets;

  /// Called with the matching [HeldOrder] when an order chip that's still
  /// open is tapped. Never called for an order with no matching open
  /// ticket (already settled/void) — that chip renders as a plain,
  /// non-interactive row instead.
  final void Function(HeldOrder order) onOrderTap;

  /// Called after the whole tab was moved to another table, so a host that
  /// keeps this card on screen (e.g. the table picker's bottom sheet, which
  /// still holds the old table's session) can close/refresh itself. The
  /// open-sessions and held-tickets lists are already refreshed here.
  final VoidCallback? onMoved;

  DiningSessionOpenBill get _bill =>
      session.openBill ??
      const DiningSessionOpenBill(
        items: [],
        tickets: [],
        subtotal: 0,
        taxAmount: 0,
        grandTotal: 0,
        paidAmount: 0,
        balanceDue: 0,
      );

  /// Orders in this session with no kitchen ticket yet — see
  /// [DiningSessionOrderSummary.sentToKitchen]. Pressing "Send to Kitchen"
  /// sends exactly these, never the whole session. Excludes rejected
  /// orders — the backend's own `DiningSessionService#billableSales` never
  /// sends a REJECTED order to the kitchen either (see that method), so
  /// counting one here would show a number larger than what actually gets
  /// sent.
  int get _unsentCount => session.orders
      .where((order) => !order.sentToKitchen && !order.isRejected)
      .length;

  String get _tableLabel =>
      session.tableNumber ?? '#${session.tableId ?? session.id}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = watchCurrency(ref);
    final bill = _bill;
    final tableLabel = _tableLabel;
    final unsentCount = _unsentCount;
    // Settings → General's "send orders to kitchen" switch. When the store has
    // no kitchen display, the whole control is hidden rather than shown
    // disabled — see [kitchenSendEnabledProvider]. Read with `valueOrNull` so
    // the button doesn't flash in/out while the setting first loads. The
    // "NEW" order badge follows the same switch.
    final kitchenSendEnabled =
        ref.watch(kitchenSendEnabledProvider).valueOrNull ?? false;
    // Settings → POS Settings' "Show 'New order' button on table sessions"
    // switch (device-local, defaults off — see
    // [showTableSessionNewOrderProvider]'s doc comment).
    final showNewOrderButton = ref.watch(showTableSessionNewOrderProvider);
    // What this user may do with the bill (buttons without a manager-approval path are hidden without their permission; the server checks too):
    // Pay Later (POS_REGISTER_PAY_LATER), Move Table (DINING_TICKETS_MOVE), Send to Kitchen (DINING_KITCHEN_SEND).
    final user = ref.watch(currentUserProvider);
    final canPayLater = (user?.hasModule(ModuleKeys.customersLoyalty) ?? true) && PosAccess.canPayLater(user);
    final canMoveTable = DiningAccess.canMoveTicket(user);
    final canSendToKitchen = (user?.hasModule(ModuleKeys.kitchenDisplay) ?? true) && DiningAccess.canSendToKitchen(user);

    return HoverCard(
      margin: const EdgeInsets.only(bottom: 10),
      borderColor: PosTheme.accentBlue.withOpacity(0.4),
      hoverBorderColor: PosTheme.primaryGreen,
      borderWidth: 1.2,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Table / session header ──
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: PosTheme.accentBlue.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(PosTheme.radiusSmall),
                  ),
                  child: Icon(Icons.table_restaurant,
                      color: PosTheme.accentBlue, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.heldTicketsSessionTitle(tableLabel),
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        context.l10n.heldTicketsSessionOrdersCount(
                            session.orders.length.toString()),
                        style: TextStyle(
                            fontSize: 12,
                            color: PosTheme.textSecondaryOf(context)),
                      ),
                      if (bill.customerName != null) ...[
                        const SizedBox(height: 2),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.person_outline,
                                size: 13, color: PosTheme.accentBlue),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                bill.customerName!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: PosTheme.accentBlue),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                if (session.tableId != null && showNewOrderButton) ...[
                  IconButton(
                    tooltip: context.l10n.heldTicketsSessionNewOrderTooltip,
                    icon: Icon(Icons.add_circle_outline,
                        color: PosTheme.primaryGreen),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _startNewOrder(context, ref),
                  ),
                  const SizedBox(width: 4),
                ],
                _SessionBadge(label: context.l10n.heldTicketsSessionBadge),
              ],
            ),
            const SizedBox(height: 10),

            // ── Individual order chips — "where the combined bill came
            // from" — each tappable to resume it individually when still
            // open, and each carrying its OWN print button so a single
            // order can be billed without printing the whole table's. ──
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: session.orders.map((order) {
                final match = heldOrderForSale(tickets, order.saleId);
                final label = '#${order.saleNumber ?? order.saleId}';
                // The billable slice for this order, matched by Sale id — the
                // session's `tickets` are the authoritative per-order items,
                // and an order that isn't billable there simply has no print
                // button. Matched by id rather than by position because
                // `session.orders` (UI order, includes rejected orders) and
                // `bill.tickets` (billable orders only) are different lists.
                final billable = bill.tickets
                    .where((t) => t.saleId == order.saleId)
                    .firstOrNull;
                return _OrderChip(
                  label: label,
                  status: order.status,
                  enabled: match != null,
                  unsent: kitchenSendEnabled &&
                      !order.sentToKitchen &&
                      !order.isRejected,
                  rejected: order.isRejected,
                  onTap: match == null ? null : () => onOrderTap(match),
                  onPrint: billable == null
                      ? null
                      : () => _printSingleTicketBill(
                            context,
                            ref,
                            billable,
                            displayLabel: label,
                          ),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),

            // ── Send to Kitchen — only the orders with no kitchen ticket
            // yet (see _unsentCount); never resends the whole session.
            //
            // Hidden entirely when Settings → General's "send orders to
            // kitchen" switch is off: there is no kitchen display to send to,
            // and a button that silently does nothing is worse than none. ──
            if (kitchenSendEnabled && canSendToKitchen && unsentCount > 0) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => _sendToKitchen(context, ref),
                  style: FilledButton.styleFrom(
                    backgroundColor: PosTheme.accentBlue,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  icon: const Icon(Icons.soup_kitchen_outlined, size: 18),
                  label: Text(
                    '${context.l10n.heldTicketsSendToKitchenButton} ($unsentCount)',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],

            // ── Combined total ──
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(context.l10n.receiptTotal,
                    style: TextStyle(
                        fontSize: 12,
                        color: PosTheme.textSecondaryOf(context))),
                Text(
                  formatAmount(bill.grandTotal, currency),
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // ── Actions: Pay / Credit / Print Bill — every one settles or
            // previews the WHOLE session, never a single order. ──
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _openSessionPayment(context),
                    style: FilledButton.styleFrom(
                      backgroundColor: PosTheme.primaryGreen,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    icon: const Icon(Icons.payments_outlined, size: 18),
                    label: Text(context.l10n.heldTicketsSessionPayButton,
                        style: const TextStyle(fontSize: 13)),
                  ),
                ),
                if (canPayLater) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('session-credit-button'),
                    onPressed: () => _openSessionCredit(context, ref),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: PosTheme.textPrimaryOf(context),
                      side: BorderSide(color: PosTheme.borderColorOf(context)),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    icon: const Icon(Icons.schedule, size: 18),
                    label: Text(context.l10n.heldTicketsSessionCreditButton,
                        style: const TextStyle(fontSize: 13)),
                  ),
                ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _openSessionBillPreview(context, ref),
                style: OutlinedButton.styleFrom(
                  foregroundColor: PosTheme.accentBlue,
                  side: const BorderSide(color: PosTheme.accentBlue),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
                icon: const Icon(Icons.print_outlined, size: 18),
                label: Text(context.l10n.heldTicketsPrintBill,
                    style: const TextStyle(fontSize: 13)),
              ),
            ),

            // ── Move the whole tab to another (free) table ──
            if (canMoveTable) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const ValueKey('session-move-table-button'),
                onPressed: () => _moveTable(context, ref),
                style: OutlinedButton.styleFrom(
                  foregroundColor: PosTheme.textPrimaryOf(context),
                  side: BorderSide(color: PosTheme.borderColorOf(context)),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
                icon: const Icon(Icons.swap_horiz, size: 18),
                label: Text(context.l10n.heldTicketsMoveTableButton,
                    style: const TextStyle(fontSize: 13)),
              ),
            ),
            ],

            // ── Print one bill PER TICKET ──
            // Only meaningful when the session actually holds more than one
            // order: with a single ticket this would print the same bill the
            // button above already prints, so it is hidden rather than
            // duplicating the action.
            if (bill.tickets.length > 1) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => _printEachTicketBill(context, ref),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: PosTheme.textPrimaryOf(context),
                    side: BorderSide(color: PosTheme.borderColorOf(context)),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  icon: const Icon(Icons.receipt_long_outlined, size: 18),
                  label: Text(context.l10n.heldTicketsPrintEachButton,
                      style: const TextStyle(fontSize: 13)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Pushes [PaymentScreen] in session mode — settles the WHOLE combined
  /// bill via `POST /api/pos/dining-sessions/{id}/pay` on submit, never the
  /// per-Sale create -> pay -> release-held-ticket flow. `waitingNumber`/
  /// `heldTicketId` are left null — see [PaymentScreen.sessionId]'s doc
  /// comment for why neither applies to a session settlement.
  void _openSessionPayment(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PaymentScreen(
        total: _bill.grandTotal,
        tableId: session.tableId,
        sessionId: session.id,
        waitingNumber: 0,
        sessionItems: _bill.items,
        sessionSubtotal: _bill.subtotal,
        // Whichever customer is already on one of this table's orders, if
        // any — lets PaymentScreen show/redeem loyalty for this bill the
        // same way it does for a single-ticket sale (see
        // PaymentScreen._buildLoyaltySection's `widget.customerId != null` gate).
        customerId: _bill.customerId,
      ),
    ));
  }

  /// Picks a customer (via the same [CustomerPickerDialog] the walk-in
  /// cart's customer chip uses — see `cart_panel.dart`) then pushes
  /// [PaymentScreen] in session mode with that customer attached, so
  /// [PaymentScreen]'s own existing "customer required" credit validation
  /// and due-date/notes dialog are reused unchanged. Does nothing if the
  /// picker is cancelled or explicitly cleared to "no customer" — credit
  /// always needs someone to owe the balance to.
  Future<void> _openSessionCredit(BuildContext context, WidgetRef ref) async {
    final result = await showCustomerPickerDialog(context, ref);
    if (result == null || result.cleared || result.customerId == null) return;
    if (!context.mounted) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PaymentScreen(
        total: _bill.grandTotal,
        tableId: session.tableId,
        sessionId: session.id,
        customerId: result.customerId,
        // Who owes the bill was just picked above — not changeable here.
        customerLocked: true,
        waitingNumber: 0,
        sessionItems: _bill.items,
        sessionSubtotal: _bill.subtotal,
      ),
    ));
  }

  /// Starts a brand-new order for this table: attaches [session]'s table to
  /// the cart and leaves every screen/dialog above the POS grid so the
  /// cashier lands straight on it, ready to add items. There was previously
  /// no way to do this at all from POS — an occupied table's session only
  /// ever offered resuming an *existing* order, paying, crediting, or
  /// printing the bill; adding a genuinely new one required the waiter app.
  /// The new order becomes just another Sale on this same open session once
  /// held (same `getOrOpenActiveSession` reuse every other order-submission
  /// path already relies on), so it shows up as another chip here and is
  /// picked up by the existing "Send to Kitchen" button once held.
  ///
  /// If the cart already has unrelated items (e.g. mid-way through a
  /// walk-in sale), confirms before discarding them — this action can only
  /// start from an empty cart, since it's about to attach a different
  /// table/session to whatever's in it.
  Future<void> _startNewOrder(BuildContext context, WidgetRef ref) async {
    final tableId = session.tableId;
    if (tableId == null) return;

    if (ref.read(cartProvider).items.isNotEmpty) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => HeaderedAlertDialog(
          title:
              Text(dialogContext.l10n.heldTicketsSessionNewOrderConfirmTitle),
          content: Text(dialogContext.l10n
              .heldTicketsSessionNewOrderConfirmBody(_tableLabel)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(dialogContext.l10n.commonCancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(dialogContext.l10n.commonConfirm),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      if (!context.mounted) return;
      await ref.read(cartProvider.notifier).clear();
    }

    if (!context.mounted) return;
    try {
      final page = await ref
          .read(tableServiceProvider)
          .searchTables(search: session.tableNumber);
      final table = page.content.where((t) => t.id == tableId).firstOrNull;
      if (table == null) {
        throw StateError('Table $tableId not found');
      }
      ref.read(tableSelectionProvider.notifier).select(table);
      ref.read(cartProvider.notifier).setTable(table.id);
      // Carry over whichever customer is already attached to this table's
      // session (from an earlier ticket) — otherwise a second ticket on the
      // same table starts as a walk-in even though the table's bill will
      // ultimately be paid together with the first, under one customer.
      final sessionCustomerId = session.openBill?.customerId;
      if (sessionCustomerId != null) {
        ref.read(cartProvider.notifier).setCustomer(sessionCustomerId);
      }
      if (!context.mounted) return;
      RegisterNavigation.backToRegister(Navigator.of(context));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text(context.l10n.heldTicketsSessionNewOrderFailed(e.toString())),
        ),
      );
    }
  }

  /// Lets the cashier pick a free table and moves this session's whole tab
  /// there (`DiningSessionService.moveTable`). The server is the judge of
  /// whether the move is allowed; its message is shown as-is when it refuses.
  Future<void> _moveTable(BuildContext context, WidgetRef ref) async {
    final RestaurantTable? target = await showDialog<RestaurantTable>(
      context: context,
      builder: (_) => _MoveTableDialog(
        fromLabel: _tableLabel,
        currentTableId: session.tableId,
      ),
    );
    if (target == null || !context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    try {
      await ref
          .read(diningSessionServiceProvider)
          .moveTable(session.id, target.id);
      await ref.read(diningSessionsProvider.notifier).loadOpenSessions();
      await ref.read(heldTicketProvider.notifier).loadHeldTickets();
      messenger.showSnackBar(SnackBar(
        content: Text(l10n.moveTableSuccess(_tableLabel, target.displayText)),
      ));
      onMoved?.call();
    } catch (e) {
      messenger.showSnackBar(SnackBar(
        content: Text(e.toString()),
        backgroundColor: PosTheme.errorRed,
      ));
    }
  }

  /// Sends every order in [session] that has no kitchen ticket yet — see
  /// [_unsentCount]. The backend (`DiningSessionService#sendUnsentOrdersToKitchen`)
  /// is the source of truth for which orders qualify; this just triggers it
  /// and refreshes [diningSessionsProvider] afterward so the badge/button
  /// disappear once the orders are actually sent. Safe to press repeatedly:
  /// a call with nothing left unsent is a no-op both here and on the
  /// backend.
  Future<void> _sendToKitchen(BuildContext context, WidgetRef ref) async {
    final DiningSessionService service = ref.read(diningSessionServiceProvider);
    try {
      final sentCount = await service.sendToKitchen(session.id);
      await ref.read(diningSessionsProvider.notifier).loadOpenSessions();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text(context.l10n.heldTicketsSendToKitchenSuccess(sentCount)),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  /// Builds the pre-payment "Bill Before Payment" preview straight from
  /// [session]'s own combined `openBill` — every billable item from every
  /// order in the session, never just the first one — and pushes it
  /// through the existing [BillPreviewScreen], same as an individual
  /// ticket's "Print Bill" action. `ticketId: -session.id` is a negative
  /// sentinel so [BillPreviewScreen]'s bill-printed-badge tracking
  /// (`billPrintStatusProvider`, keyed by positive Sale ids) can never
  /// collide with a real Sale id.
  ///
  /// This is the COMBINED bill — one document for the whole table session.
  /// For a session holding several tickets, [_printEachTicketBill] prints one
  /// separate bill per ticket instead.
  Future<void> _openSessionBillPreview(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final bill = _bill;
    final ctx = await _billContext(ref);
    if (!context.mounted) return;
    final l10n = AppLocalizations.of(context);
    final now = DateTime.now();

    final receipt = ReceiptViewModel.fromSessionBill(
      language: ref.read(appLanguageProvider),
      l10n: l10n,
      items: bill.items,
      tickets: bill.tickets,
      total: bill.grandTotal,
      subtotal: bill.subtotal,
      discountAmount: bill.discountAmount,
      taxAmount: bill.taxAmount,
      paidAmount: 0,
      invoiceNumber: 'Session #${session.id}',
      cashierName: ref.read(currentUserProvider)?.fullName ?? '',
      businessName: ctx.company?['businessName'] as String?,
      businessAddress: ctx.company?['address'] as String?,
      businessTaxIdLine: ctx.company?['taxIdLine'] as String?,
      businessPhone: ctx.company?['phone'] as String?,
      website: ctx.company?['website'] as String?,
      currency: bill.currency ?? readCurrency(ref),
      saleDate: formatReceiptDate(now),
      saleTime: formatReceiptTime(now),
      tableNumber: _tableLabel,
      // A table-session bill is always a dine-in order.
      orderMode: OrderMode.dineIn,
      exchangeRateKhr: ctx.exchangeRateKhr,
      localKhrUsdRate: ref.read(khrUsdExchangeRateProvider),
      isBill: true,
      isDineIn: true,
      // The minimal picking slip — table, session/ticket number, order status
      // and item/qtys only, with no prices. A session slip labels each ticket
      // it holds (see `_ticketSlip`), so a multi-order table still reads as
      // separate orders rather than one merged list of items.
      isTicketSlip: true,
      customerName: bill.customerName,
    );

    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            BillPreviewScreen(receipt: receipt, ticketId: -session.id),
      ),
    );
  }

  /// Company profile + today's KHR rate, shared by every bill this card
  /// builds so the combined bill and the per-ticket bills can never disagree
  /// about the business name, address, or exchange rate.
  ///
  /// Both lookups are best-effort: a missing company profile falls back to the
  /// app name (and omits address/phone/website), and a failed rate fetch omits
  /// the riel line rather than showing a stale or wrong rate. Neither failure
  /// should stop a bill from printing.
  Future<_BillContext> _billContext(WidgetRef ref) async {
    Map<String, dynamic>? company;
    try {
      company = await ref.read(companyProfileProvider.future);
    } catch (_) {
      // See above — omitted rather than failing the print.
    }
    double? exchangeRateKhr;
    try {
      final rates = await ref.read(tenderCurrenciesProvider.future);
      exchangeRateKhr = rates['KHR']?.ratePerUsd;
    } catch (_) {
      // See above.
    }
    return _BillContext(company: company, exchangeRateKhr: exchangeRateKhr);
  }

  /// Builds one **compact pre-payment ticket slip** for a single [ticket] of
  /// this session — the table, the ticket's own number, the order status, and
  /// that ticket's item/qty lines. Nothing else.
  ///
  /// `isTicketSlip: true` is what selects the minimal layout
  /// (see [ReceiptViewModel.isTicketSlip]): no business name/address/phone, no
  /// date/time/cashier, no unit prices, no line totals, no subtotal/total, no
  /// "UNPAID" notice, no banner, no disclaimer, no exchange rate, no footer.
  ///
  /// Deliberately does NOT pass `tickets: [ticket]`: a one-ticket group would
  /// draw a bold ticket-number banner *and* repeat the same number in the info
  /// block, and neither belongs on a slip whose whole point is minimalism.
  ///
  /// The price/total fields below are still populated because
  /// [ReceiptViewModel] requires them — the slip layout simply never renders
  /// them. Leaving them out would mean a second, near-identical factory just
  /// to hold zeros.
  ReceiptViewModel _ticketBillReceipt(
    WidgetRef ref,
    AppLocalizations l10n,
    _BillContext ctx,
    BillTicketSummary ticket,
    DateTime now,
  ) {
    final bill = _bill;
    return ReceiptViewModel.fromSessionBill(
      language: ref.read(appLanguageProvider),
      l10n: l10n,
      // The ticket's OWN items, never the session's — this is what keeps one
      // ticket's bill free of every other ticket's lines.
      items: ticket.items,
      subtotal: ticket.subtotal,
      total: ticket.grandTotal,
      discountAmount: ticket.discountAmount,
      taxAmount: ticket.taxAmount,
      paidAmount: 0,
      // The order's own invoice number (e.g. "TKT-2026-00038"), falling back
      // to its Sale id so the document is never unlabelled.
      invoiceNumber: ticket.saleNumber ??
          (ticket.saleId != null
              ? '#${ticket.saleId}'
              : 'Session #${session.id}'),
      cashierName: ref.read(currentUserProvider)?.fullName ?? '',
      businessName: ctx.company?['businessName'] as String?,
      businessAddress: ctx.company?['address'] as String?,
      businessTaxIdLine: ctx.company?['taxIdLine'] as String?,
      businessPhone: ctx.company?['phone'] as String?,
      website: ctx.company?['website'] as String?,
      currency: bill.currency ?? readCurrency(ref),
      saleDate: formatReceiptDate(now),
      saleTime: formatReceiptTime(now),
      tableNumber: _tableLabel,
      orderMode: OrderMode.dineIn,
      exchangeRateKhr: ctx.exchangeRateKhr,
      localKhrUsdRate: ref.read(khrUsdExchangeRateProvider),
      isBill: true,
      isDineIn: true,
      // The minimal layout — see this method's doc comment.
      isTicketSlip: true,
      customerName: bill.customerName,
    );
  }

  /// Prints ONE ticket's bill — the action behind each order chip's print
  /// button.
  ///
  /// Orders arrive one at a time, so a table session accumulates tickets over
  /// an evening. By the time there are three, the cashier usually wants to bill
  /// a *particular* order (the one whose diner is leaving) rather than all of
  /// them — printing all three would hand out bills for food that has only just
  /// been ordered.
  ///
  /// [invoiceNumber] is accepted so the printed bill matches the chip the
  /// cashier tapped, rather than being renumbered by display order; the
  /// fallback keeps a ticket with no sale number printable.
  Future<void> _printSingleTicketBill(
    BuildContext context,
    WidgetRef ref,
    BillTicketSummary ticket, {
    required String displayLabel,
  }) async {
    final ctx = await _billContext(ref);
    if (!context.mounted) return;
    final l10n = AppLocalizations.of(context);

    final receipt = _ticketBillReceipt(ref, l10n, ctx, ticket, DateTime.now());
    final result = await ref.read(printServiceProvider).printReceiptViewModel(
          context,
          receipt,
          jobName: 'bill_session${session.id}_$displayLabel',
          scaleOffset: ref.read(printFontScaleOffsetProvider),
        );
    if (!context.mounted) return;
    final ok = result.success;

    ScaffoldMessenger.of(context).showSnackBar(
      ok
          ? SnackBar(
              content: Text(l10n.heldTicketsPrintOneSuccess(displayLabel)))
          : SnackBar(
              content: Text(result.failureText(l10n, l10n.printerPrintFailed)),
              backgroundColor: PosTheme.errorRed,
            ),
    );
  }

  /// "Print Each Ticket": prints one bill per ticket in this session, one
  /// after another.
  ///
  /// A session can hold several orders (the card shows "N orders"), and the
  /// combined bill puts them all on one document. Sometimes every order needs
  /// its own piece of paper, each showing only the table session, that
  /// ticket's number, and its own items/qtys. This is that action.
  ///
  /// For billing ONE specific order, each order chip has its own print button
  /// (see [_printSingleTicketBill]) — use that when only one diner is leaving,
  /// rather than this all-tickets run.
  ///
  /// Prints directly rather than through [BillPreviewScreen], which previews a
  /// *single* document; previewing N bills would mean N preview screens. Each
  /// job still goes through the same printer pipeline as any other bill.
  ///
  /// **Sequential, never parallel.** Two concurrent jobs on one thermal
  /// printer interleave their ESC/POS bytes into a single unreadable stream —
  /// one printer means one job at a time. It stops at the first failure and
  /// reports how far it got, so a paper-out or jam mid-run leaves the cashier
  /// knowing exactly which ticket still needs reprinting, instead of silently
  /// dropping the remainder.
  Future<void> _printEachTicketBill(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final tickets = _bill.tickets;
    if (tickets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.heldTicketsNoTicketsToPrint)),
      );
      return;
    }

    final ctx = await _billContext(ref);
    if (!context.mounted) return;
    final l10n = AppLocalizations.of(context);
    final printer = ref.read(printServiceProvider);
    final scaleOffset = ref.read(printFontScaleOffsetProvider);
    final now = DateTime.now();

    var printed = 0;
    for (var i = 0; i < tickets.length; i++) {
      if (!context.mounted) return;
      final ticket = tickets[i];
      final receipt = _ticketBillReceipt(ref, l10n, ctx, ticket, now);
      final label = ticket.saleNumber ?? '#${ticket.saleId ?? i + 1}';

      // The job name carries the ticket number, so a spooler holding several
      // queued bills stays readable and the failing ticket is identifiable
      // from the print queue alone.
      final result = await printer.printReceiptViewModel(
        context,
        receipt,
        jobName: 'bill_session${session.id}_$label',
        scaleOffset: scaleOffset,
      );
      if (!result.success || !context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.failureText(
                l10n,
                l10n.heldTicketsPrintEachFailed(
                    printed, tickets.length, label))),
            backgroundColor: PosTheme.errorRed,
            duration: const Duration(seconds: 6),
          ),
        );
        return;
      }
      printed++;
    }

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.heldTicketsPrintEachSuccess(printed))),
    );
  }
}

/// Company profile + today's KHR rate, shared by every bill
/// [DiningSessionTicketCard] builds, so the combined bill and the per-ticket
/// bills can never disagree about the business name, address, or exchange
/// rate.
class _BillContext {
  const _BillContext({required this.company, required this.exchangeRateKhr});

  final Map<String, dynamic>? company;
  final double? exchangeRateKhr;
}

class _SessionBadge extends StatelessWidget {
  const _SessionBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: PosTheme.accentBlue.withOpacity(0.12),
        borderRadius: BorderRadius.circular(PosTheme.radiusPill),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: PosTheme.accentBlue,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

/// One order's compact "#101 · HOLD" chip inside a session card. Disabled
/// (no tap target) once the underlying Sale is no longer open — see
/// [DiningSessionTicketCard.onOrderTap]'s doc comment.
class _OrderChip extends StatelessWidget {
  const _OrderChip({
    required this.label,
    required this.status,
    required this.enabled,
    required this.onTap,
    this.onPrint,
    this.unsent = false,
    this.rejected = false,
  });

  final String label;
  final String status;
  final bool enabled;
  final VoidCallback? onTap;

  /// Prints THIS order's bill on its own. Null when the order has nothing
  /// billable (e.g. it was rejected, so the backend's own `billableSales`
  /// excluded it) — the print affordance is then omitted rather than shown
  /// dead.
  ///
  /// A separate control from [onTap] on purpose: tapping the chip *resumes*
  /// the order for editing, which is destructive to the cashier's current
  /// cart, while printing is a read-only action they may want repeatedly.
  final VoidCallback? onPrint;

  /// True when this order has no kitchen ticket yet — renders a small
  /// "NEW" badge so the operator can see at a glance which order(s) the
  /// Send to Kitchen button will act on. See
  /// [DiningSessionOrderSummary.sentToKitchen]. Never true together with
  /// [rejected] — a rejected order is excluded from "unsent" (see
  /// [DiningSessionTicketCard._unsentCount]).
  final bool unsent;

  /// True when a cashier declined this customer/waiter-submitted order —
  /// see [DiningSessionOrderSummary.isRejected]. Renders a red "REJECTED"
  /// badge instead of the blue "NEW" one, and tints the whole chip red, so
  /// it's visually distinct from a normal held order even though its
  /// underlying `status` (e.g. HOLD) never changes.
  final bool rejected;

  @override
  Widget build(BuildContext context) {
    final color = rejected
        ? PosTheme.errorRed
        : enabled
            ? PosTheme.primaryGreen
            : PosTheme.textHintOf(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(PosTheme.radiusPill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(PosTheme.radiusPill),
          border: Border.all(color: color.withOpacity(0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$label · $status',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
            if (unsent) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: PosTheme.accentBlue,
                  borderRadius: BorderRadius.circular(PosTheme.radiusPill),
                ),
                child: Text(
                  context.l10n.heldTicketsUnsentOrderBadge,
                  style: const TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ],
            if (rejected) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: PosTheme.errorRed,
                  borderRadius: BorderRadius.circular(PosTheme.radiusPill),
                ),
                child: Text(
                  context.l10n.heldTicketsRejectedOrderBadge,
                  style: const TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ],

            // ── Print just THIS order's bill. ──
            // Sits inside the chip so the ticket it prints is unambiguous:
            // the button is physically attached to the order it bills. The
            // tooltip names the ticket for the same reason.
            if (onPrint != null) ...[
              const SizedBox(width: 4),
              Tooltip(
                message: context.l10n.heldTicketsPrintOneTooltip(label),
                child: InkWell(
                  onTap: onPrint,
                  borderRadius: BorderRadius.circular(PosTheme.radiusPill),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      Icons.print_outlined,
                      size: 14,
                      color: PosTheme.textSecondaryOf(context),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Pops with the chosen free [RestaurantTable] (or null on cancel).
///
/// Loads the table list itself rather than reading the shared `tableProvider`,
/// which the table picker screen owns and re-searches. Only active tables that
/// are AVAILABLE are offered — the same condition the backend enforces.
class _MoveTableDialog extends ConsumerStatefulWidget {
  const _MoveTableDialog(
      {required this.fromLabel, required this.currentTableId});

  final String fromLabel;
  final int? currentTableId;

  @override
  ConsumerState<_MoveTableDialog> createState() => _MoveTableDialogState();
}

class _MoveTableDialogState extends ConsumerState<_MoveTableDialog> {
  late final Future<List<RestaurantTable>> _tables = _load();

  Future<List<RestaurantTable>> _load() async {
    final page = await ref
        .read(tableServiceProvider)
        .searchTables(isActive: true, size: 1000);
    return page.content
        .where((t) =>
            t.status == 'AVAILABLE' &&
            t.isActive &&
            t.id != widget.currentTableId)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      clipBehavior: Clip.antiAlias,
      titlePadding: EdgeInsets.zero,
      contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      title: DialogHeader(
        icon: Icons.swap_horiz,
        title: l10n.moveTableDialogTitle(widget.fromLabel),
        onClose: () => Navigator.of(context).pop(),
      ),
      content: SizedBox(
        width: 420,
        child: FutureBuilder<List<RestaurantTable>>(
          future: _tables,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const SizedBox(
                  height: 80,
                  child: Center(child: CircularProgressIndicator()));
            }
            if (snapshot.hasError) {
              return Text(snapshot.error.toString());
            }
            final tables = snapshot.data ?? const <RestaurantTable>[];
            if (tables.isEmpty) {
              return Text(l10n.moveTableNoFreeTables);
            }
            return SingleChildScrollView(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in tables)
                    // Text and icon are 4 px larger than the default (14 to 18,
                    // 18 to 22) so a table is easier to hit.
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).pop(t),
                      style: OutlinedButton.styleFrom(
                        textStyle: const TextStyle(fontSize: 18),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                      ).copyWith(
                        // Hover/press/focus: green tint, green border and
                        // green text, like the other POS buttons.
                        overlayColor: mainColorOverlay(PosTheme.primaryGreen),
                        side: mainColorHoverSide(PosTheme.borderColor),
                        foregroundColor:
                            WidgetStateProperty.resolveWith((states) {
                          return states.contains(WidgetState.hovered) ||
                                  states.contains(WidgetState.pressed) ||
                                  states.contains(WidgetState.focused)
                              ? PosTheme.primaryGreen
                              : null;
                        }),
                      ),
                      icon: const Icon(Icons.table_restaurant, size: 22),
                      label: Text(t.displayText),
                    ),
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
      ],
    );
  }
}
