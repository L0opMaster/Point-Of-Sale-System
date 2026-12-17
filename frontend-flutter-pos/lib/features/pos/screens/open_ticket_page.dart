import 'package:flutter/material.dart';
import '../../inventory/widgets/current_store_line.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/services/approval_coordinator.dart';
import '../../../core/utils/dining_access.dart';
import '../../../core/utils/pos_access.dart';
import '../../../core/providers/company_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/cart_models.dart';
import '../models/dining_session_models.dart';
import '../providers/cart_provider.dart';
import '../providers/dining_session_provider.dart';
import '../providers/held_ticket_provider.dart';
import '../services/printing/receipt_view_model.dart';
import '../services/settings_service.dart';
import '../utils/held_order_totals.dart';
import '../utils/held_ticket_session_grouping.dart';
import '../widgets/bill_preview_screen.dart';
import '../widgets/customer_picker_dialog.dart';
import '../widgets/dining_session_ticket_card.dart';
import '../widgets/qr_order_badge.dart';
import '../widgets/void_reason_dialog.dart';
import 'combined_bill_customer_screen.dart';
import 'payment_screen.dart';
import '../../../core/navigation/register_navigation.dart';
import '../../../core/widgets/dialog_header.dart';

class OpenTicketPage extends ConsumerStatefulWidget {
  const OpenTicketPage({super.key});

  @override
  ConsumerState<OpenTicketPage> createState() => _OpenTicketPageState();
}

class _OpenTicketPageState extends ConsumerState<OpenTicketPage> {
  /// True while the user is picking which tables' open bills to settle
  /// together (see [_toggleCombineMode]) — toggled off after a successful
  /// combined payment, on cancel, or when leaving with fewer than 2 tables
  /// still selected.
  bool _combineMode = false;
  final Set<int> _selectedSessionIds = {};

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(heldTicketProvider.notifier).loadHeldTickets();
      // Table-associated tickets are grouped by their dining session below
      // (see groupHeldTicketsBySession) — walk-in tickets are unaffected.
      ref.read(diningSessionsProvider.notifier).loadOpenSessions();
    });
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

  /// Pushes [PaymentScreen] in combined-session mode
  /// ([PaymentScreen.sessionIds]) for every currently-selected table, total
  /// pre-summed from each session's own open bill — same "each table stays
  /// its own session/orders, this just settles several at once" contract
  /// `pay-combined` enforces server-side (see
  /// `DiningSessionService.payCombined`'s doc comment).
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
      // Whether the payment succeeded, was cancelled, or failed, leave
      // combine-mode — a stale selection referencing an already-closed
      // session would otherwise linger and confuse the next attempt.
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

  /// Builds this held ticket's pre-payment bill (`isBill: true`) so the
  /// customer can carry it to the cashier — no sale exists for a held
  /// ticket yet (see `held_ticket_provider.dart`'s `holdCurrentCart`), so
  /// this builds the receipt straight from the ticket's saved cart
  /// items/company profile instead of a backend `ReceiptResponse`.
  /// `paidAmount: 0` since nothing has been charged — [ReceiptViewModel
  /// .isBill] is what actually makes every renderer print "UNPAID" instead
  /// of "Paid: ៛0", not the zero amount itself. Mirrors
  /// `held_tickets_dialog.dart`'s `_buildBillReceipt` exactly, so the same
  /// ticket's bill looks identical whichever screen printed it from.
  Future<ReceiptViewModel?> _buildBillReceipt(HeldOrder ticket) async {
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

      final waitingNumber = await ref
          .read(waitingNumberServiceProvider)
          .getNumberForOrder(ticket.id);

      if (!mounted) return null;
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
        saleDate: formatReceiptDate(now),
        saleTime: formatReceiptTime(now),
        tableNumber: ticket.table?.displayText,
        isBill: true,
        isDineIn: ticket.table != null,
        // The minimal picking slip — table, ticket number, order status and
        // item/qtys only, with no prices. Kept identical to
        // `held_tickets_dialog.dart`'s `_buildBillReceipt`, so the same
        // ticket's print is the same document whichever screen printed it.
        isTicketSlip: true,
        // Real order type when the ticket carries one; otherwise a ticket
        // with a table is dine-in.
        orderMode: ticket.orderMode ??
            (ticket.table != null ? OrderMode.dineIn : null),
      );
    } catch (e) {
      debugPrint('Held ticket bill build failed: $e');
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.printerPrintFailed),
          backgroundColor: PosTheme.errorRed,
        ),
      );
      return null;
    }
  }

  /// "Print" action on a ticket card: builds the current-state bill and
  /// pushes [BillPreviewScreen] to preview/print it — same preview-before-
  /// print step `held_tickets_dialog.dart`'s "Print Bill" already uses.
  /// Deletes a held ticket. One that was sent to the kitchen or paid on asks why and needs a manager's approval (the server says
  /// which); an empty or never-sent ticket is deleted at once, as before. Either way the server keeps it as a voided record.
  Future<void> _deleteTicket(HeldOrder ticket) async {
    String? reason;
    if (ticket.voidNeedsApproval) {
      reason = await askVoidReason(
        context,
        title: context.l10n.voidTicketReasonTitle,
        message: context.l10n.voidTicketReasonHint,
      );
      if (reason == null) return;
    }
    final notifier = ref.read(heldTicketProvider.notifier);
    await notifier.deleteTicket(ticket, reason: reason);
    if (!mounted) return;
    final error = ref.read(heldTicketProvider).error;
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error == const ApprovalCancelled().toString() ? context.l10n.approvalCancelled : error),
          backgroundColor: PosTheme.errorRed,
        ),
      );
    } else if (ticket.voidNeedsApproval) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.voidTicketDone)),
      );
    }
  }

  Future<void> _openBillPreview(HeldOrder ticket) async {
    final receipt = await _buildBillReceipt(ticket);
    if (receipt == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            BillPreviewScreen(receipt: receipt, ticketId: ticket.id),
      ),
    );
  }

  /// Manager/admin recovery for a ticket stuck `in_progress` — see
  /// HeldTicketNotifier#releaseInProgressTicket. Confirms first (this
  /// forcibly takes the ticket away from whatever terminal last had it
  /// checked out, so it's not undo-able the way Restore-on-a-list-item is),
  /// then releases it back to HOLD and reports success/failure.
  Future<void> _confirmAndRelease(HeldOrder ticket) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => HeaderedAlertDialog(
        title: Text(context.l10n.openTicketPageReleaseDialogTitle),
        content: Text(context.l10n.openTicketPageReleaseDialogMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style:
                FilledButton.styleFrom(backgroundColor: PosTheme.primaryGreen),
            child: Text(context.l10n.openTicketPageReleaseAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final ok = await ref
        .read(heldTicketProvider.notifier)
        .releaseInProgressTicket(ticket);
    if (!mounted) return;
    if (ok) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.openTicketPageReleaseSuccess),
          backgroundColor: PosTheme.primaryGreen,
        ),
      );
    } else {
      final error = ref.read(heldTicketProvider).error ?? '';
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.openTicketPageReleaseFailed(error)),
          backgroundColor: PosTheme.errorRed,
        ),
      );
    }
  }

  /// Only holders of `DINING_TICKETS_RELEASE` (or the legacy `HELD_TICKET_RELEASE`) may force-release a stuck ticket - mirrors the backend's guard on
  /// `POST /api/pos/open-tickets/{id}/release`. An ordinary cashier simply never sees the stuck-tickets section at all.
  bool _canReleaseStuckTickets(WidgetRef ref) =>
      DiningAccess.canReleaseStuckTickets(ref.watch(currentUserProvider));

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(heldTicketProvider);
    // Table-associated tickets group into one card per open dining session
    // ("Table 1: #101/#102/#103" -> one card) — walk-in tickets (and any
    // table ticket whose session isn't loaded yet) render exactly as
    // before via `grouped.individual`.
    final sessionsState = ref.watch(diningSessionsProvider);
    final grouped =
        groupHeldTicketsBySession(state.tickets, sessionsState.sessions);
    final isEmpty = grouped.individual.isEmpty && grouped.sessions.isEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: PosTheme.primaryGreenLight,
                borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
              ),
              child:
                  Icon(Icons.history, color: PosTheme.primaryGreen, size: 18),
            ),
            const SizedBox(width: 12),
            Text(context.l10n.posOpenTickets),
            if (!state.loading && state.tickets.isNotEmpty) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: PosTheme.primaryGreenLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${state.tickets.length}',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: PosTheme.primaryGreen),
                ),
              ),
            ],
          ],
        ),
        actions: [
          if (grouped.sessions.length >= 2)
            _combineMode
                ? TextButton(
                    onPressed: _toggleCombineMode,
                    child: Text(context.l10n.commonCancel,
                        style: const TextStyle(color: Colors.white)),
                  )
                : IconButton(
                    tooltip: context.l10n.openTicketPageCombineTables,
                    icon: const Icon(Icons.call_merge),
                    onPressed: _toggleCombineMode,
                  ),
        ],
      ),
      bottomNavigationBar: _combineMode
          ? _CombinePaymentBar(
              selectedCount: _selectedSessionIds.length,
              total: grouped.sessions
                  .where((s) => _selectedSessionIds.contains(s.id))
                  .fold<double>(
                      0, (sum, s) => sum + (s.openBill?.grandTotal ?? 0)),
              onPay: () => _startCombinedPayment(grouped.sessions),
              onCredit: () => _startCombinedCredit(grouped.sessions),
            )
          : null,
      body: Column(children: [const CurrentStoreLine(), Expanded(child: Column(
        children: [
          if (_combineMode)
            Container(
              width: double.infinity,
              color: PosTheme.accentBlue.withOpacity(0.08),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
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
                          color: PosTheme.accentBlue),
                    ),
                  ),
                ],
              ),
            ),
          if (_canReleaseStuckTickets(ref) &&
              state.inProgressTickets.isNotEmpty)
            _StuckTicketsSection(
              tickets: state.inProgressTickets,
              onRelease: _confirmAndRelease,
            ),
          Expanded(
            child: state.loading
                ? const Center(child: CircularProgressIndicator())
                : isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.inbox_rounded,
                                size: 64, color: PosTheme.textHint),
                            const SizedBox(height: 16),
                            Text(context.l10n.openTicketPageEmptyTitle,
                                style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                    color: PosTheme.textSecondary)),
                            const SizedBox(height: 8),
                            Text(
                              context.l10n.openTicketPageEmptySubtitle,
                              style: const TextStyle(
                                  fontSize: 14, color: PosTheme.textHint),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount:
                            grouped.sessions.length + grouped.individual.length,
                        itemBuilder: (context, index) {
                          if (index < grouped.sessions.length) {
                            final session = grouped.sessions[index];
                            final card = DiningSessionTicketCard(
                              session: session,
                              tickets: state.tickets,
                              onOrderTap: (order) async {
                                final navigator = Navigator.of(context);
                                final notifier =
                                    ref.read(heldTicketProvider.notifier);
                                await notifier.restoreTicket(order);
                                RegisterNavigation.backToRegister(navigator);
                              },
                            );
                            if (!_combineMode) return card;
                            // Selection mode: the card's own Pay/Credit/order
                            // actions are covered by an opaque tap target
                            // that toggles selection instead — settling a
                            // table individually while also mid-selecting it
                            // for a combined payment would be confusing, so
                            // only one or the other is ever reachable at a
                            // time.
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
                                                borderRadius:
                                                    BorderRadius.circular(
                                                        PosTheme.radiusMedium),
                                                border: Border.all(
                                                    color:
                                                        PosTheme.primaryGreen,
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
                          final ticket = grouped
                              .individual[index - grouped.sessions.length];
                          return _TicketCard(
                            ticket: ticket,
                            onRestore: () async {
                              // Captured BEFORE the await, not checked via
                              // `context.mounted` after it: `context` here is
                              // this specific list item's BuildContext, and
                              // `restoreTicket` ends by calling
                              // `loadHeldTickets()`, which removes this now-
                              // in-progress ticket from the list and rebuilds
                              // it — disposing this exact item's context in the
                              // process. A `mounted` check after the await was
                              // therefore always false, so the pop below never
                              // ran (only the restore itself did). The
                              // NavigatorState captured here stays valid
                              // regardless, since it belongs to the ambient
                              // Navigator, not to this disposable list item.
                              final navigator = Navigator.of(context);
                              final notifier =
                                  ref.read(heldTicketProvider.notifier);
                              await notifier.restoreTicket(ticket);
                              // Pop back to the register so the resumed cart is
                              // immediately visible, no matter how many screens
                              // deep the drawer was opened from. It reveals the
                              // *existing* PosScreen (the first page, or the one
                              // a manager opened over the Dashboard) instead of
                              // tearing the stack down and building a new one;
                              // see RegisterNavigation.
                              RegisterNavigation.backToRegister(navigator);
                            },
                            onDelete: () => _deleteTicket(ticket),
                            onPrint: () => _openBillPreview(ticket),
                          );
                        },
                      ),
          ),
        ],
      ))]),
    );
  }
}

/// Bottom action bar shown while [_OpenTicketPageState._combineMode] is
/// active — mirrors a standard multi-select "N selected" bar: running total
/// on the left, the combined-payment action on the right, disabled until at
/// least two tables are picked (a "combined" payment of one table is just a
/// normal single-session payment, already available from the card itself).
class _CombinePaymentBar extends ConsumerWidget {
  const _CombinePaymentBar({
    required this.selectedCount,
    required this.total,
    required this.onPay,
    required this.onCredit,
  });

  final int selectedCount;
  final double total;
  final VoidCallback onPay;
  final VoidCallback onCredit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = watchCurrency(ref);
    // Credit = Pay Later: hidden without POS_REGISTER_PAY_LATER, the server refuses it too
    final canPayLater = PosAccess.canPayLater(ref.watch(currentUserProvider));
    return Container(
      padding: EdgeInsets.fromLTRB(
          16, 10, 16, 10 + MediaQuery.of(context).padding.bottom),
      decoration: BoxDecoration(
        color: PosTheme.backgroundCardOf(context),
        border: Border(top: BorderSide(color: PosTheme.borderColorOf(context))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              formatAmount(total, currency),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ),
          if (canPayLater) ...[
          OutlinedButton.icon(
            key: const ValueKey('combined-credit-button'),
            onPressed: selectedCount >= 2 ? onCredit : null,
            style: OutlinedButton.styleFrom(
              foregroundColor: PosTheme.accentBlue,
              side: const BorderSide(color: PosTheme.accentBlue),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
            icon: const Icon(Icons.schedule),
            label: Text(
                context.l10n.openTicketPageCreditCombinedButton(selectedCount)),
          ),
          const SizedBox(width: 8),
          ],
          FilledButton.icon(
            onPressed: selectedCount >= 2 ? onPay : null,
            style: FilledButton.styleFrom(
              backgroundColor: PosTheme.primaryGreen,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            ),
            icon: const Icon(Icons.payments_outlined),
            label: Text(
                context.l10n.openTicketPagePayCombinedButton(selectedCount)),
          ),
        ],
      ),
    );
  }
}

/// Loyverse-style ticket card with rich info.
class _TicketCard extends ConsumerWidget {
  const _TicketCard({
    required this.ticket,
    required this.onRestore,
    required this.onDelete,
    required this.onPrint,
  });

  final HeldOrder ticket;
  final VoidCallback onRestore;
  final VoidCallback onDelete;
  final VoidCallback onPrint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemCount = ticket.cartItems?.length ?? 0;
    // The shared held-ticket total (discount and tax included), so this card
    // shows the same amount as the Held Tickets dialog and the cart it was
    // held from.
    final total = heldOrderTotal(ticket);
    final timeAgo = _timeAgo(context, ticket.createdAt);
    final cur = watchCurrency(ref);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        side: const BorderSide(color: PosTheme.borderColor),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: PosTheme.primaryGreenLight,
            borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
          ),
          child:
              Icon(Icons.receipt_long, color: PosTheme.primaryGreen, size: 22),
        ),
        title: Row(
          children: [
            FutureBuilder<int?>(
              // Prefer the stable local waiting number bound to this ticket
              // (survives resume/re-hold) over the backend row id, which
              // changes every time a ticket is resumed and held again.
              future: ref
                  .read(waitingNumberServiceProvider)
                  .getNumberForOrder(ticket.id),
              builder: (context, snapshot) {
                final label = snapshot.data != null
                    ? context.l10n.openTicketPageTicketNumber(
                        snapshot.data.toString().padLeft(3, '0'))
                    : context.l10n
                        .openTicketPageTicketNumber(ticket.id.toString());
                return Text(
                  label,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 15),
                );
              },
            ),
            if (ticket.table?.displayName != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: PosTheme.accentBlue.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  ticket.table!.displayName!,
                  style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: PosTheme.accentBlue),
                ),
              ),
            ],
            if (ticket.isQrSelfOrder) ...[
              const SizedBox(width: 8),
              const QrOrderBadge(),
            ],
            if (ticket.id < 0) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: PosTheme.warningAmber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Offline Local',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: PosTheme.warningAmber,
                  ),
                ),
              ),
            ],
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              if (itemCount > 0) ...[
                Text(context.l10n.openTicketPageItemCount(itemCount),
                    style: const TextStyle(fontSize: 12)),
                Container(
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    width: 3,
                    height: 3,
                    decoration: const BoxDecoration(
                        shape: BoxShape.circle, color: PosTheme.textHint)),
              ],
              Text(formatAmount(total, cur),
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600)),
              if (timeAgo != null) ...[
                Container(
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    width: 3,
                    height: 3,
                    decoration: const BoxDecoration(
                        shape: BoxShape.circle, color: PosTheme.textHint)),
                Text(timeAgo!,
                    style: TextStyle(fontSize: 12, color: PosTheme.textHint)),
              ],
            ],
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              decoration: BoxDecoration(
                color: PosTheme.primaryGreenLight,
                borderRadius: BorderRadius.circular(PosTheme.radiusSmall),
              ),
              child: IconButton(
                onPressed: onRestore,
                icon:
                    Icon(Icons.restore, size: 20, color: PosTheme.primaryGreen),
                tooltip: context.l10n.openTicketPageRestore,
              ),
            ),
            const SizedBox(width: 4),
            Container(
              decoration: BoxDecoration(
                color: PosTheme.accentBlue.withOpacity(0.1),
                borderRadius: BorderRadius.circular(PosTheme.radiusSmall),
              ),
              child: IconButton(
                onPressed: onPrint,
                icon: Icon(Icons.print_outlined,
                    size: 20, color: PosTheme.accentBlue),
                tooltip: context.l10n.heldTicketsPrintBill,
              ),
            ),
            const SizedBox(width: 4),
            Container(
              decoration: BoxDecoration(
                color: PosTheme.errorRed.withOpacity(0.1),
                borderRadius: BorderRadius.circular(PosTheme.radiusSmall),
              ),
              child: IconButton(
                onPressed: onDelete,
                icon: Icon(Icons.delete_outline,
                    size: 20, color: PosTheme.errorRed),
                tooltip: context.l10n.commonDelete,
              ),
            ),
          ],
        ),
        onTap: onRestore,
      ),
    );
  }

  String? _timeAgo(BuildContext context, String? dateStr) =>
      ticketTimeAgo(context, dateStr);
}

/// Shared by [_TicketCard] and [_StuckTicketsSection] — relative time label
/// ("Just now", "5m ago", ...) for a ticket's `createdAt`/last-touched
/// timestamp.
String? ticketTimeAgo(BuildContext context, String? dateStr) {
  if (dateStr == null) return null;
  try {
    final dt = DateTime.parse(dateStr);
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return context.l10n.openTicketPageJustNow;
    if (diff.inMinutes < 60) {
      return context.l10n.openTicketPageMinutesAgo(diff.inMinutes);
    }
    if (diff.inHours < 24) {
      return context.l10n.openTicketPageHoursAgo(diff.inHours);
    }
    return context.l10n.openTicketPageDaysAgo(diff.inDays);
  } catch (_) {
    return null;
  }
}

/// Manager/admin-only section listing tickets stuck `in_progress` (see
/// [HeldTicketState.inProgressTickets]) with a Release action for each —
/// the recovery path for a ticket whose terminal disappeared mid-resume.
/// Only ever built when the current user's role passes
/// `_OpenTicketPageState._canReleaseStuckTickets`, so an ordinary cashier
/// never sees this section at all.
class _StuckTicketsSection extends StatelessWidget {
  const _StuckTicketsSection({required this.tickets, required this.onRelease});

  final List<HeldOrder> tickets;
  final void Function(HeldOrder ticket) onRelease;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: PosTheme.warningAmber.withOpacity(0.08),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        border: Border.all(color: PosTheme.warningAmber.withOpacity(0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.warning_amber_rounded,
                  size: 18, color: PosTheme.warningAmber),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.l10n.openTicketPageStuckTicketsSectionTitle,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            context.l10n.openTicketPageStuckTicketsSectionSubtitle,
            style: TextStyle(fontSize: 12, color: PosTheme.textHint),
          ),
          const SizedBox(height: 8),
          ...tickets.map((ticket) => _StuckTicketTile(
                ticket: ticket,
                onRelease: () => onRelease(ticket),
              )),
        ],
      ),
    );
  }
}

class _StuckTicketTile extends StatelessWidget {
  const _StuckTicketTile({required this.ticket, required this.onRelease});

  final HeldOrder ticket;
  final VoidCallback onRelease;

  @override
  Widget build(BuildContext context) {
    final itemCount = ticket.cartItems?.length ?? 0;
    final timeAgo = ticketTimeAgo(context, ticket.createdAt);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: context.l10n
                        .openTicketPageTicketNumber(ticket.id.toString()),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (ticket.table?.displayName != null)
                    TextSpan(text: '  ·  ${ticket.table!.displayName}'),
                  if (itemCount > 0)
                    TextSpan(
                        text:
                            '  ·  ${context.l10n.openTicketPageItemCount(itemCount)}'),
                  if (timeAgo != null) TextSpan(text: '  ·  $timeAgo'),
                ],
              ),
              style: const TextStyle(fontSize: 13),
            ),
          ),
          OutlinedButton(
            onPressed: onRelease,
            style: OutlinedButton.styleFrom(
              foregroundColor: PosTheme.primaryGreen,
              side: BorderSide(color: PosTheme.primaryGreen),
            ),
            child: Text(context.l10n.openTicketPageReleaseAction),
          ),
        ],
      ),
    );
  }
}
