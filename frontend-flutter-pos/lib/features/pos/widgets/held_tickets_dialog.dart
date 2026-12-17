import '../../../core/widgets/dialog_header.dart';
import 'package:flutter/material.dart';
import '../../inventory/widgets/current_store_line.dart';
import 'void_reason_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/company_provider.dart';
import '../../../core/providers/currency_provider.dart';
import '../../../core/providers/khr_usd_exchange_rate_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/utils/dining_access.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/pos_access.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../../core/widgets/admin_list_skeleton.dart';
import '../../../core/widgets/hover_card.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/cart_models.dart';
import '../models/dining_session_models.dart';
import '../providers/bill_print_status_provider.dart';
import '../providers/cart_provider.dart';
import '../providers/dining_session_provider.dart';
import '../providers/held_ticket_provider.dart';
import '../providers/kitchen_ticket_status_provider.dart';
import '../screens/combined_bill_customer_screen.dart';
import '../screens/payment_screen.dart';
import '../services/printing/receipt_view_model.dart';
import '../services/sale_service.dart';
import '../services/settings_service.dart';
import '../utils/held_order_totals.dart';
import '../utils/held_ticket_session_grouping.dart';
import 'bill_preview_screen.dart';
import 'customer_picker_dialog.dart';
import 'dining_session_ticket_card.dart';
import 'qr_order_badge.dart';

/// Loyverse-inspired dialog for viewing and restoring held/saved tickets.
class HeldTicketsDialog extends ConsumerStatefulWidget {
  const HeldTicketsDialog({super.key});

  @override
  ConsumerState<HeldTicketsDialog> createState() => _HeldTicketsDialogState();
}

class _HeldTicketsDialogState extends ConsumerState<HeldTicketsDialog> {
  String _search = '';
  final TextEditingController _searchCtl = TextEditingController();

  /// True while the user is picking which tables' open bills to settle
  /// together — same "combine mode" as `open_ticket_page.dart`'s, ported
  /// here so the same multi-table combined payment (`PaymentScreen
  /// .sessionIds` -> `POST /api/pos/dining-sessions/pay-combined`) is
  /// reachable from this dialog too, not just the full Open Tickets page.
  bool _combineMode = false;
  final Set<int> _selectedSessionIds = {};

  /// True while a ticket is being checked out into the cart (see
  /// [_resume]) — the dialog stays open and further taps are ignored until
  /// that's done, instead of closing straight away on a cart that isn't
  /// populated yet.
  bool _restoring = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(heldTicketProvider.notifier).loadHeldTickets();
      // Table-associated tickets are grouped by their dining session below
      // (see groupHeldTicketsBySession) — walk-in tickets are unaffected
      // and keep rendering exactly as before.
      ref.read(diningSessionsProvider.notifier).loadOpenSessions();
    });
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  /// Resumes [ticket] into the cart, then closes the dialog. Waits for the
  /// restore to finish first (like `open_ticket_page.dart` does) so the
  /// cashier can't press Hold on a half-restored cart.
  Future<void> _resume(HeldOrder ticket) async {
    if (_restoring) return;
    setState(() => _restoring = true);
    final navigator = Navigator.of(context);
    try {
      await ref.read(heldTicketProvider.notifier).restoreTicket(ticket);
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
    // The dialog may have been dismissed (tap outside / Close) while this
    // was running — popping again would close the screen underneath it.
    if (!mounted) return;
    navigator.pop();
  }

  /// Cancels (voids) a held ticket before it's ever paid — frees its table
  /// (see HeldTicketService.softDelete on the backend) and removes it from
  /// the list. This does not touch payment/sales records since the ticket
  /// was never converted into a completed sale.
  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    HeldOrder ticket,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => HeaderedAlertDialog(
        title: Text(dialogContext.l10n.heldTicketsCancelTitle),
        content: Text(
          dialogContext.l10n.heldTicketsCancelConfirm(ticket.id.toString()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.l10n.heldTicketsKeep),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(dialogContext.l10n.heldTicketsCancelTicketButton,
                style: const TextStyle(color: PosTheme.errorRed)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    // A ticket sent to the kitchen or paid on needs a reason and a manager's approval (the server says which).
    String? reason;
    if (ticket.voidNeedsApproval) {
      if (!context.mounted) return;
      reason = await askVoidReason(
        context,
        title: context.l10n.voidTicketReasonTitle,
        message: context.l10n.voidTicketReasonHint,
      );
      if (reason == null) return;
    }
    await ref.read(heldTicketProvider.notifier).deleteTicket(ticket, reason: reason);

    if (!context.mounted) return;

    final error = ref.read(heldTicketProvider).error;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error != null
            ? context.l10n.heldTicketsCancelFailed(error)
            : context.l10n.heldTicketsCancelled(ticket.id.toString())),
        backgroundColor: error != null ? PosTheme.errorRed : null,
      ),
    );
  }

  /// Builds this held ticket's pre-payment bill (`isBill: true`) so the
  /// customer can carry it to the cashier — no sale exists for a held
  /// ticket yet (see `held_ticket_provider.dart`'s `holdCurrentCart`), so
  /// this builds the receipt straight from the ticket's saved cart
  /// items/company profile instead of a backend `ReceiptResponse`.
  /// `paidAmount: 0` since nothing has been charged — [ReceiptViewModel
  /// .isBill] is what actually makes every renderer print "UNPAID" instead
  /// of "Paid: ₀", not the zero amount itself. Returns null (after
  /// showing an error snackbar) if the company profile / waiting-number
  /// lookups fail unexpectedly.
  Future<ReceiptViewModel?> _buildBillReceipt(
    BuildContext context,
    WidgetRef ref,
    HeldOrder ticket,
  ) async {
    final items = ticket.cartItems ?? const <CartItem>[];
    try {
      // The ticket's own priced breakdown — the backend's stored figures, else
      // the same calculation the cart uses — never tax re-derived here from the
      // products (a resumed ticket's lines are priced as they were saved, and the
      // cart-level discount comes off before tax).
      final totals = heldOrderTotals(ticket);

      Map<String, dynamic>? company;
      try {
        company = await ref.read(companyProfileProvider.future);
      } catch (_) {
        // No company profile yet — fromCart falls back to the app name and
        // omits address/phone/website.
      }

      // Live Settings rate — a held ticket has no finalized sale to freeze a
      // rate onto yet (unlike ReceiptResponse.exchangeRateKhr for a paid
      // receipt), so the pre-payment bill always shows today's rate. Same
      // source payment_screen.dart uses for the equivalent paid-receipt
      // fallback.
      double? exchangeRateKhr;
      try {
        final rates = await ref.read(tenderCurrenciesProvider.future);
        exchangeRateKhr = rates['KHR']?.ratePerUsd;
      } catch (_) {
        // Falls back to null — ReceiptViewModel.showExchangeRate simply
        // omits the block rather than showing a stale/wrong rate.
      }

      final waitingNumber = await ref
          .read(waitingNumberServiceProvider)
          .getNumberForOrder(ticket.id);

      if (!context.mounted) return null;
      final language = ref.read(appLanguageProvider);
      final l10n = AppLocalizations.of(context);
      final cashierName = ref.read(currentUserProvider)?.fullName ?? '';
      final now = DateTime.now();

      return ReceiptViewModel.fromCart(
        language: language,
        l10n: l10n,
        total: totals.total,
        subtotal: totals.subtotal + totals.itemDiscounts,
        discountAmount: totals.itemDiscounts + totals.discount,
        taxAmount: totals.tax,
        items: items,
        paidAmount: 0,
        invoiceNumber:
            '#${(waitingNumber ?? ticket.id).toString().padLeft(3, '0')}',
        cashierName: cashierName,
        businessName: company?['businessName'] as String?,
        businessAddress: company?['address'] as String?,
        businessTaxIdLine: company?['taxIdLine'] as String?,
        businessPhone: company?['phone'] as String?,
        website: company?['website'] as String?,
        currency: readCurrency(ref),
        exchangeRateKhr: exchangeRateKhr,
        localKhrUsdRate: ref.read(khrUsdExchangeRateProvider),
        saleDate: formatReceiptDate(now),
        saleTime: formatReceiptTime(now),
        tableNumber: ticket.table?.displayText,
        isBill: true,
        isDineIn: ticket.table != null,
        // The minimal picking slip — table, ticket number, order status and
        // item/qtys only, with no prices. This is the "Print Bill" action on
        // a held ticket, so every pre-payment ticket print is one consistent
        // document rather than one having prices and another not.
        isTicketSlip: true,
        // Real order type when the ticket carries one; otherwise a ticket
        // with a table is dine-in and one without is takeaway.
        orderMode: ticket.orderMode ??
            (ticket.table != null ? OrderMode.dineIn : null),
      );
    } catch (e) {
      debugPrint('Held ticket bill build failed: $e');
      if (!context.mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.printerPrintFailed),
          backgroundColor: PosTheme.errorRed,
        ),
      );
      return null;
    }
  }

  /// "Print Bill" action: builds the current-state bill (always recomputed
  /// from `ticket.cartItems`/`.table`, never a stale cached total — see
  /// req. "order changed after bill printed") and pushes [BillPreviewScreen]
  /// to preview/print it, mirroring the paid-receipt flow's existing
  /// preview-before-print step ([ReceiptPreviewScreen]).
  Future<void> _openBillPreview(
    BuildContext context,
    WidgetRef ref,
    HeldOrder ticket,
  ) async {
    final receipt = await _buildBillReceipt(context, ref, ticket);
    if (receipt == null || !context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            BillPreviewScreen(receipt: receipt, ticketId: ticket.id),
      ),
    );
  }

  /// Sends a single individual (no-table) held ticket to the kitchen —
  /// `POST /api/pos/sales/{id}/kitchen-ticket`, the single-sale counterpart
  /// to [DiningSessionTicketCard._sendToKitchen]'s whole-session call. The
  /// live `/ws/qr-orders` `KITCHEN_TICKET_CREATED` event this triggers
  /// updates [kitchenTicketStatusProvider] for this sale automatically
  /// (this POS terminal is already subscribed to that same broadcast), so
  /// there's nothing to refresh manually here beyond the success message.
  Future<void> _sendToKitchen(
    BuildContext context,
    WidgetRef ref,
    HeldOrder ticket,
  ) async {
    try {
      await ref.read(saleServiceProvider).sendToKitchen(ticket.id);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.heldTicketsSendToKitchenSuccess(1)),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  void _toggleCombineMode() {
    setState(() {
      _combineMode = !_combineMode;
      _selectedSessionIds.clear();
    });
  }

  void _toggleSessionSelected(int sessionId) {
    setState(() {
      if (!_selectedSessionIds.remove(sessionId)) {
        _selectedSessionIds.add(sessionId);
      }
    });
  }

  double _combinedSelectedTotal(List<DiningSession> sessions) => sessions
      .where((s) => _selectedSessionIds.contains(s.id))
      .fold<double>(0, (sum, s) => sum + (s.openBill?.grandTotal ?? 0));

  /// Pushes [PaymentScreen] in combined-session mode
  /// ([PaymentScreen.sessionIds]) for every currently-selected table, total
  /// pre-summed from each session's own open bill — mirrors
  /// `open_ticket_page.dart`'s `_startCombinedPayment` exactly (same
  /// backend endpoint, same "each table stays its own session/orders, this
  /// just settles several at once" contract).
  ///
  /// Customer resolution (BusinessSettings#loyaltyCombinedRedeemEnabled):
  /// off skips loyalty entirely (no picker, no customer, matching
  /// SaleService#payCombinedDiningSessionBills' own gate). On, and every
  /// selected table already agrees on the same customer (including all
  /// walk-in) — proceeds straight through with that. Otherwise opens
  /// [showCombinedBillCustomerScreen] so staff pick who this combined bill
  /// is actually charged to; backing out of that screen aborts the whole
  /// attempt, while explicitly choosing "walk-in" there still proceeds
  /// (picking a customer is optional, never required).
  Future<void> _startCombinedPayment(List<DiningSession> sessions) async {
    final selected =
        sessions.where((s) => _selectedSessionIds.contains(s.id)).toList();
    if (selected.length < 2) return;
    final total = selected.fold<double>(
        0, (sum, s) => sum + (s.openBill?.grandTotal ?? 0));

    final posSettings = await ref.read(posSettingsProvider.future);
    final combinedLoyaltyEnabled =
        posSettings['loyaltyCombinedRedeemEnabled'] as bool? ?? true;

    int? resolvedCustomerId;
    if (combinedLoyaltyEnabled) {
      final agreedCustomerIds =
          selected.map((s) => s.openBill?.customerId).toSet();
      if (agreedCustomerIds.length == 1) {
        resolvedCustomerId = agreedCustomerIds.first;
      } else {
        if (!mounted) return;
        final selection = await showCombinedBillCustomerScreen(context, ref);
        if (selection == null) return;
        resolvedCustomerId = selection.customerId;
      }
    }

    if (!mounted) return;
    Navigator.of(context)
        .push(MaterialPageRoute<void>(
      builder: (_) => PaymentScreen(
        total: total,
        sessionIds: selected.map((s) => s.id).toList(),
        waitingNumber: 0,
        sessionItems: selected
            .expand((s) => s.openBill?.items ?? const <DiningSessionBillItem>[])
            .toList(),
        sessionSubtotal: selected.fold<double>(
            0, (sum, s) => sum + (s.openBill?.subtotal ?? 0)),
        customerId: resolvedCustomerId,
      ),
    ))
        .then((_) {
      if (mounted) {
        setState(() {
          _combineMode = false;
          _selectedSessionIds.clear();
        });
      }
    });
  }

  /// Pushes [PaymentScreen] in combined-session mode with a customer
  /// already attached, so its existing "Pay Later" action (see
  /// `payment_screen.dart`'s `_startCreditSale`/`_submitCombinedCredit`)
  /// converts every selected table's bill to that customer's combined
  /// credit. Unlike [_startCombinedPayment], a customer is always prompted
  /// for here — regardless of `loyaltyCombinedRedeemEnabled` — since credit
  /// must always be owed by someone; that setting only governs whether
  /// repaying this debt later earns points.
  Future<void> _startCombinedCredit(List<DiningSession> sessions) async {
    final selected =
        sessions.where((s) => _selectedSessionIds.contains(s.id)).toList();
    if (selected.length < 2) return;
    final total = selected.fold<double>(
        0, (sum, s) => sum + (s.openBill?.grandTotal ?? 0));

    final result = await showCustomerPickerDialog(context, ref);
    if (result == null || result.cleared || result.customerId == null) return;

    if (!mounted) return;
    Navigator.of(context)
        .push(MaterialPageRoute<void>(
      builder: (_) => PaymentScreen(
        total: total,
        sessionIds: selected.map((s) => s.id).toList(),
        waitingNumber: 0,
        sessionItems: selected
            .expand((s) => s.openBill?.items ?? const <DiningSessionBillItem>[])
            .toList(),
        sessionSubtotal: selected.fold<double>(
            0, (sum, s) => sum + (s.openBill?.subtotal ?? 0)),
        customerId: result.customerId,
      ),
    ))
        .then((_) {
      if (mounted) {
        setState(() {
          _combineMode = false;
          _selectedSessionIds.clear();
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(heldTicketProvider);
    final printedIds = ref.watch(billPrintStatusProvider);
    final kitchenStatuses = ref.watch(kitchenTicketStatusProvider);
    // Settings → General's "send orders to kitchen" switch. When the store has
    // no kitchen display, the Send to Kitchen buttons are hidden rather than
    // left visible-but-inert — see [kitchenSendEnabledProvider]. `valueOrNull`
    // keeps the button from flashing while the setting first loads, and the
    // provider's own default of `true` means an unreadable setting keeps the
    // control rather than hiding one the store relies on.
    final kitchenSendEnabled =
        ref.watch(kitchenSendEnabledProvider).valueOrNull ?? false;
    // Buttons without a manager-approval path are hidden without their permission (the server checks too): Send to Kitchen
    // (DINING_KITCHEN_SEND) and the combined Credit = Pay Later (POS_REGISTER_PAY_LATER).
    final user = ref.watch(currentUserProvider);
    final canSendToKitchen = DiningAccess.canSendToKitchen(user);
    final canPayLater = PosAccess.canPayLater(user);
    final currency = readCurrency(ref);
    // Table-associated tickets group into one card per open dining session
    // ("Table 1: #101/#102/#103" -> one card) — walk-in tickets (and any
    // table ticket whose session isn't in `sessionsState.sessions` yet)
    // fall through to `grouped.individual` and render exactly as before.
    final sessionsState = ref.watch(diningSessionsProvider);
    final grouped =
        groupHeldTicketsBySession(state.tickets, sessionsState.sessions);
    final tickets = grouped.individual.where((t) {
      if (_search.isEmpty) return true;
      final lower = _search.toLowerCase();
      if (t.id.toString().contains(_search)) return true;
      if (t.status.toLowerCase().contains(lower)) return true;
      return false;
    }).toList();
    final sessions = grouped.sessions.where((s) {
      if (_search.isEmpty) return true;
      final lower = _search.toLowerCase();
      if ((s.tableNumber ?? '').toLowerCase().contains(lower)) return true;
      return s.orders.any((o) =>
          o.saleId.toString().contains(_search) ||
          (o.saleNumber ?? '').toLowerCase().contains(lower));
    }).toList();

    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PosTheme.radiusLarge),
      ),
      clipBehavior: Clip.antiAlias,
      titlePadding: EdgeInsets.zero,
      contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      title: Column(mainAxisSize: MainAxisSize.min, children: [
        DialogHeader(
        icon: Icons.history,
        title: context.l10n.heldTicketsTitle,
        onClose: () => Navigator.of(context).pop(),
        actions: [
          if (!_combineMode && grouped.sessions.length >= 2)
            IconButton(
              tooltip: context.l10n.openTicketPageCombineTables,
              icon: const Icon(Icons.call_merge),
              visualDensity: VisualDensity.compact,
              onPressed: _toggleCombineMode,
            ),
        ],
      ),
        const CurrentStoreLine(),
      ]),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 8,
              child: _restoring ? const LinearProgressIndicator() : null,
            ),
            TextField(
              controller: _searchCtl,
              decoration: InputDecoration(
                hintText: context.l10n.heldTicketsSearchHint,
                prefixIcon: const Icon(Icons.search, size: 20),
                filled: true,
                fillColor: PosTheme.backgroundPageOf(context),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 0),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _search = v),
            ),
            const SizedBox(height: 16),
            if (_combineMode)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 12),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: PosTheme.accentBlue.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline,
                        size: 16, color: PosTheme.accentBlue),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        context.l10n.openTicketPageCombineTablesHint,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: PosTheme.accentBlue,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (state.loading)
              const AdminListSkeleton(rowCount: 3)
            else if (tickets.isEmpty && sessions.isEmpty)
              Container(
                padding: const EdgeInsets.all(32),
                decoration: BoxDecoration(
                  color: PosTheme.backgroundPageOf(context),
                  borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
                ),
                child: Column(
                  children: [
                    Icon(Icons.inbox_rounded,
                        size: 48, color: PosTheme.textHintOf(context)),
                    const SizedBox(height: 12),
                    Text(
                      context.l10n.heldTicketsEmpty,
                      style: TextStyle(
                        color: PosTheme.textSecondaryOf(context),
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      context.l10n.heldTicketsEmptyHint,
                      style: TextStyle(
                        color: PosTheme.textHintOf(context),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              )
            else
              Flexible(
                child: SizedBox(
                  width: double.maxFinite,
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: sessions.length + tickets.length,
                    itemBuilder: (ctx, i) {
                      if (i < sessions.length) {
                        final session = sessions[i];
                        final card = DiningSessionTicketCard(
                          session: session,
                          tickets: state.tickets,
                          onOrderTap: _resume,
                        );
                        if (!_combineMode) return card;
                        // Selection mode: the card's own Pay/Credit/order
                        // actions are covered by an opaque tap target that
                        // toggles selection instead — same pattern
                        // `open_ticket_page.dart` uses, so settling a table
                        // individually while also mid-selecting it for a
                        // combined payment is never possible.
                        final selected =
                            _selectedSessionIds.contains(session.id);
                        return Stack(
                          children: [
                            Opacity(opacity: 0.5, child: card),
                            Positioned.fill(
                              child: Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(
                                      PosTheme.radiusMedium),
                                  onTap: () =>
                                      _toggleSessionSelected(session.id),
                                  child: selected
                                      ? Container(
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(
                                                PosTheme.radiusMedium),
                                            border: Border.all(
                                                color: PosTheme.primaryGreen,
                                                width: 2),
                                          ),
                                        )
                                      : null,
                                ),
                              ),
                            ),
                            Positioned(
                              top: 10,
                              right: 10,
                              child: Icon(
                                selected
                                    ? Icons.check_circle
                                    : Icons.radio_button_unchecked,
                                color: selected
                                    ? PosTheme.primaryGreen
                                    : PosTheme.textHint,
                                size: 26,
                              ),
                            ),
                          ],
                        );
                      }
                      final ticket = tickets[i - sessions.length];
                      final billPrinted = printedIds.contains(ticket.id);
                      final kitchenStatus = kitchenStatuses[ticket.id];
                      // Bootstraps this ticket's kitchen status from the
                      // backend if it wasn't already known from a live
                      // /ws/qr-orders event (e.g. this dialog was opened
                      // after the ticket's kitchen status was last set,
                      // before this POS session connected). No-ops after the
                      // first successful/failed check — see
                      // KitchenTicketStatusNotifier.ensureLoaded.
                      ref
                          .read(kitchenTicketStatusProvider.notifier)
                          .ensureLoaded(ticket.id);
                      return HoverCard(
                        margin: const EdgeInsets.only(bottom: 10),
                        borderColor: PosTheme.borderColorOf(ctx),
                        hoverBorderColor: PosTheme.primaryGreen,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // ── Ticket # / table / item count ──
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: PosTheme.backgroundPageOf(ctx),
                                      borderRadius: BorderRadius.circular(
                                          PosTheme.radiusSmall),
                                    ),
                                    child: Icon(Icons.receipt_long,
                                        color: PosTheme.primaryGreen, size: 20),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        FutureBuilder<int?>(
                                          // Prefer the stable local waiting
                                          // number bound to this ticket
                                          // (survives resume/re-hold) over the
                                          // backend row id, which changes
                                          // every time a ticket is resumed and
                                          // held again.
                                          future: ref
                                              .read(
                                                  waitingNumberServiceProvider)
                                              .getNumberForOrder(ticket.id),
                                          builder: (context, snapshot) {
                                            final label = snapshot.data != null
                                                ? context.l10n
                                                    .heldTicketsTicketLabel(
                                                        snapshot.data
                                                            .toString()
                                                            .padLeft(3, '0'))
                                                : context.l10n
                                                    .heldTicketsTicketLabel(
                                                        ticket.id.toString());
                                            return Text(label,
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 15));
                                          },
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          [
                                            if (ticket.table != null)
                                              ticket.table!.displayText,
                                            context.l10n.heldTicketsItemsCount(
                                                heldOrderItemCount(ticket)
                                                    .toString()),
                                          ].join(' • '),
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: PosTheme.textSecondaryOf(
                                                  ctx)),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: ctx.l10n.heldTicketsCancelTitle,
                                    icon: const Icon(Icons.delete_outline,
                                        size: 20, color: PosTheme.errorRed),
                                    onPressed: () =>
                                        _confirmDelete(context, ref, ticket),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),

                              // ── Total ──
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(context.l10n.receiptTotal,
                                      style: TextStyle(
                                          fontSize: 12,
                                          color:
                                              PosTheme.textSecondaryOf(ctx))),
                                  Text(
                                    formatAmount(
                                        heldOrderTotal(ticket), currency),
                                    style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),

                              // ── Status badges — a bill printed once is
                              // still fully unpaid; never imply otherwise. ──
                              Row(
                                children: [
                                  _StatusChip(
                                    label: context.l10n.heldTicketsUnpaidBadge,
                                    color: PosTheme.warningAmber,
                                  ),
                                  if (billPrinted) ...[
                                    const SizedBox(width: 6),
                                    _StatusChip(
                                      label: context
                                          .l10n.heldTicketsBillPrintedBadge,
                                      color: Colors.amber.shade700,
                                    ),
                                  ],
                                  if (ticket.isQrSelfOrder) ...[
                                    const SizedBox(width: 6),
                                    const QrOrderBadge(),
                                  ],
                                  if (ticket.isRejected) ...[
                                    const SizedBox(width: 6),
                                    _StatusChip(
                                      label: context
                                          .l10n.heldTicketsRejectedOrderBadge,
                                      color: PosTheme.errorRed,
                                    ),
                                  ],
                                  if (kitchenStatus != null) ...[
                                    const SizedBox(width: 6),
                                    _StatusChip(
                                      label: kitchenStatus,
                                      color: _kitchenStatusColor(kitchenStatus),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 12),

                              // ── Send to Kitchen — only for a ticket that
                              // isn't part of a table's dining session (see
                              // DiningSessionTicketCard for that case), has
                              // no kitchen ticket yet, and isn't still
                              // awaiting accept/reject or already rejected —
                              // same eligibility the backend itself enforces
                              // (KitchenTicketService#create). A ticket held
                              // without a table selected always lands here,
                              // since it never joins a session.
                              //
                              // Also hidden when Settings → General's "send
                              // orders to kitchen" switch is off — no kitchen
                              // display means no use for the button.
                              if (kitchenSendEnabled &&
                                  canSendToKitchen &&
                                  kitchenStatus == null &&
                                  !ticket.isRejected &&
                                  ticket.acceptanceStatus != 'SUBMITTED') ...[
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton.icon(
                                    onPressed: () =>
                                        _sendToKitchen(context, ref, ticket),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: PosTheme.accentBlue,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 10),
                                    ),
                                    icon: const Icon(
                                        Icons.soup_kitchen_outlined,
                                        size: 18),
                                    label: Text(
                                      context
                                          .l10n.heldTicketsSendToKitchenButton,
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                              ],

                              // ── Actions ──
                              Row(
                                children: [
                                  Expanded(
                                    child: FilledButton.icon(
                                      onPressed: _restoring
                                          ? null
                                          : () => _resume(ticket),
                                      style: FilledButton.styleFrom(
                                        backgroundColor: PosTheme.primaryGreen,
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 10),
                                      ),
                                      icon: const Icon(Icons.restore, size: 18),
                                      label: Text(
                                          context.l10n.heldTicketsResumeOrder,
                                          style: const TextStyle(fontSize: 13)),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: () => _openBillPreview(
                                          context, ref, ticket),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: PosTheme.accentBlue,
                                        side: const BorderSide(
                                            color: PosTheme.accentBlue),
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 10),
                                      ),
                                      icon: const Icon(Icons.print_outlined,
                                          size: 18),
                                      label: Text(
                                          billPrinted
                                              ? context.l10n
                                                  .heldTicketsPrintBillAgain
                                              : context
                                                  .l10n.heldTicketsPrintBill,
                                          style: const TextStyle(fontSize: 13)),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: _combineMode
          ? [
              TextButton(
                onPressed: _toggleCombineMode,
                style: TextButton.styleFrom(
                  foregroundColor: PosTheme.textSecondaryOf(context),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
                  ),
                ),
                child: Text(context.l10n.commonCancel),
              ),
              if (canPayLater)
              OutlinedButton.icon(
                key: const ValueKey('combined-credit-button'),
                onPressed: _selectedSessionIds.length >= 2
                    ? () => _startCombinedCredit(sessions)
                    : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: PosTheme.accentBlue,
                  side: const BorderSide(color: PosTheme.accentBlue),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
                icon: const Icon(Icons.schedule, size: 18),
                label: Text(context.l10n.openTicketPageCreditCombinedButton(
                    _selectedSessionIds.length)),
              ),
              FilledButton.icon(
                onPressed: _selectedSessionIds.length >= 2
                    ? () => _startCombinedPayment(sessions)
                    : null,
                style: FilledButton.styleFrom(
                  backgroundColor: PosTheme.primaryGreen,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                ),
                icon: const Icon(Icons.payments_outlined, size: 18),
                label: Text(
                  '${context.l10n.openTicketPagePayCombinedButton(_selectedSessionIds.length)} '
                  '· ${formatAmount(_combinedSelectedTotal(sessions), currency)}',
                ),
              ),
            ]
          : [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                style: TextButton.styleFrom(
                  foregroundColor: PosTheme.textSecondaryOf(context),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
                  ),
                ),
                child: Text(context.l10n.commonClose),
              ),
            ],
    );
  }
}

/// Color for a kitchen-ticket status chip — same statuses the Kitchen
/// Display app renders (WAITING/COOKING/FINISHED), plus CANCELLED. Colors
/// only; the label itself is the backend's own status string, unmodified.
Color _kitchenStatusColor(String status) {
  switch (status) {
    case 'WAITING':
      return Colors.orange;
    case 'COOKING':
      return PosTheme.accentBlue;
    case 'FINISHED':
      return PosTheme.successGreen;
    case 'CANCELLED':
    default:
      return Colors.grey;
  }
}

/// Small pill used for a ticket card's status row — e.g. "UNPAID" or "BILL
/// PRINTED" (see [_HeldTicketsDialogState.build]). Deliberately never
/// implies payment: printing a bill only ever adds a second chip alongside
/// UNPAID, it never replaces it.
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(PosTheme.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: color,
              letterSpacing: 0.3,
            ),
          ),
        ],
      ),
    );
  }
}
