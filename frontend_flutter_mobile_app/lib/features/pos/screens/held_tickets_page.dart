import 'package:flutter/material.dart';
import 'package:pos_core_commons/pos_core_commons.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/widgets/current_store_line.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/cart_models.dart';
import '../providers/cart_provider.dart';
import '../providers/dining_session_provider.dart';
import '../providers/held_ticket_provider.dart';
import '../providers/kitchen_ticket_status_provider.dart';
import '../services/print_actions.dart';
import '../services/sale_service.dart';
import '../services/settings_service.dart';
import '../utils/held_order_totals.dart';
import '../utils/held_ticket_session_grouping.dart';
import '../widgets/session_card.dart';
import '../widgets/void_reason_dialog.dart';

/// Phone "Tickets" tab: table sessions first (each with its orders), then
/// individual held tickets. Resume puts a ticket back into the cart; the
/// cart is on the Register tab, so [onResumed] switches to it.
///
/// Not ported yet: combined multi-table payment and the "stuck tickets"
/// release list.
class HeldTicketsPage extends ConsumerStatefulWidget {
  const HeldTicketsPage({super.key, this.onResumed});

  final VoidCallback? onResumed;

  @override
  ConsumerState<HeldTicketsPage> createState() => _HeldTicketsPageState();
}

class _HeldTicketsPageState extends ConsumerState<HeldTicketsPage> {
  final _searchCtl = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    Future.microtask(_refresh);
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await Future.wait([
      ref.read(heldTicketProvider.notifier).loadHeldTickets(),
      ref.read(diningSessionsProvider.notifier).loadOpenSessions(),
    ]);
  }

  /// A held ticket that has a table always belongs to a table session, so one
  /// showing up as a plain ticket means the session list is out of date (the
  /// ticket was held after it loaded). Reload the sessions once per such set
  /// of tickets instead of waiting for the cashier to pull to refresh.
  String _healKey = '';
  void _healMissingSessions(List<HeldOrder> individual, bool loadingSessions) {
    final orphanIds = [
      for (final t in individual)
        if (t.table != null) t.id,
    ]..sort();
    final key = orphanIds.join(',');
    if (key.isEmpty) {
      _healKey = '';
      return;
    }
    if (key == _healKey || loadingSessions) return;
    _healKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(diningSessionsProvider.notifier).loadOpenSessions();
      }
    });
  }

  bool _matches(HeldOrder t) {
    if (_query.isEmpty) return true;
    final q = _query.toLowerCase();
    return t.id.toString().contains(q) ||
        (t.table?.displayText.toLowerCase().contains(q) ?? false);
  }

  Future<void> _resume(HeldOrder ticket) async {
    await ref.read(heldTicketProvider.notifier).restoreTicket(ticket);
    if (mounted) widget.onResumed?.call();
  }

  Future<void> _delete(HeldOrder ticket) async {
    final l10n = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.heldTicketsCancelTitle),
        content: Text(l10n.heldTicketsCancelConfirm(ticket.id.toString())),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.heldTicketsKeep),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              l10n.heldTicketsCancelTicketButton,
              style: const TextStyle(color: PosTheme.errorRed),
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;
    // A ticket sent to the kitchen or paid on needs a reason and a manager's approval (the server says which).
    String? reason;
    if (ticket.voidNeedsApproval) {
      if (!mounted) return;
      reason = await askVoidReason(
        context,
        title: l10n.voidTicketReasonTitle,
        message: l10n.voidTicketReasonHint,
      );
      if (reason == null) return;
    }
    await ref.read(heldTicketProvider.notifier).deleteTicket(ticket, reason: reason);
    if (!mounted) return;
    final error = ref.read(heldTicketProvider).error;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          error != null
              ? l10n.heldTicketsCancelFailed(error)
              : l10n.heldTicketsCancelled(ticket.id.toString()),
        ),
        backgroundColor: error != null ? PosTheme.errorRed : null,
      ),
    );
  }

  Future<void> _sendToKitchen(HeldOrder ticket) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(saleServiceProvider).sendToKitchen(ticket.id);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.heldTicketsSendToKitchenSuccess(1))),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final held = ref.watch(heldTicketProvider);
    final sessionsState = ref.watch(diningSessionsProvider);
    final grouped = groupHeldTicketsBySession(
      held.tickets,
      sessionsState.sessions,
    );
    _healMissingSessions(grouped.individual, sessionsState.loading);
    final individual = grouped.individual.where(_matches).toList();
    final sessions = grouped.sessions.where((s) {
      if (_query.isEmpty) return true;
      return (s.tableNumber ?? '').toLowerCase().contains(_query.toLowerCase());
    }).toList();
    final loading =
        (held.loading || sessionsState.loading) &&
        held.tickets.isEmpty &&
        sessionsState.sessions.isEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.heldTicketsTitle),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: TextField(
              controller: _searchCtl,
              onChanged: (v) => setState(() => _query = v.trim()),
              decoration: InputDecoration(
                hintText: l10n.heldTicketsSearchHint,
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
        ),
      ),
      body: Column(children: [const CurrentStoreLine(), Expanded(child: loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _refresh,
              child: (individual.isEmpty && sessions.isEmpty)
                  ? ListView(
                      children: [
                        const SizedBox(height: 120),
                        Center(child: Text(l10n.heldTicketsEmpty)),
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Text(
                              l10n.heldTicketsEmptyHint,
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      ],
                    )
                  : ListView(
                      padding: const EdgeInsets.all(12),
                      children: [
                        // A failed session load used to be silent, leaving
                        // table tickets looking like plain ones.
                        if (sessionsState.error != null) ...[
                          Text(
                            sessionsState.error!,
                            style: const TextStyle(color: PosTheme.errorRed),
                          ),
                          const SizedBox(height: 10),
                        ],
                        for (final s in sessions) ...[
                          SessionCard(
                            session: s,
                            tickets: held.tickets,
                            onMoved: _refresh,
                            onOrderResumed: widget.onResumed,
                          ),
                          const SizedBox(height: 10),
                        ],
                        for (final t in individual) ...[
                          _TicketCard(
                            ticket: t,
                            onResume: () => _resume(t),
                            onDelete: () => _delete(t),
                            onSendToKitchen: () => _sendToKitchen(t),
                          ),
                          const SizedBox(height: 10),
                        ],
                      ],
                    ),
            ))]),
    );
  }
}

class _TicketCard extends ConsumerWidget {
  const _TicketCard({
    required this.ticket,
    required this.onResume,
    required this.onDelete,
    required this.onSendToKitchen,
  });

  final HeldOrder ticket;
  final VoidCallback onResume;
  final VoidCallback onDelete;
  final VoidCallback onSendToKitchen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final currency = watchCurrency(ref);
    final kitchenEnabled =
        (ref.watch(currentUserProvider)?.hasModule(ModuleKeys.kitchenDisplay) ?? true) &&
        (ref.watch(kitchenSendEnabledProvider).valueOrNull ?? false);
    final kitchenStatus = ref.watch(kitchenTicketStatusProvider)[ticket.id];

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.receipt_long_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FutureBuilder<int?>(
                        // The stable local waiting number survives resume and
                        // re-hold; the backend row id changes each time.
                        future: ref
                            .read(waitingNumberServiceProvider)
                            .getNumberForOrder(ticket.id),
                        builder: (context, snap) => Text(
                          l10n.heldTicketsTicketLabel(
                            snap.data != null
                                ? snap.data.toString().padLeft(3, '0')
                                : ticket.id.toString(),
                          ),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      Text(
                        [
                          l10n.heldTicketsItemsCount(
                            heldOrderItemCount(ticket),
                          ),
                          if (ticket.table != null) ticket.table!.displayText,
                        ].join(' · '),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: l10n.heldTicketsCancelTicketButton,
                  icon: const Icon(
                    Icons.delete_outline,
                    color: PosTheme.errorRed,
                  ),
                  onPressed: onDelete,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Wrap(
                  spacing: 6,
                  children: [
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(l10n.heldTicketsUnpaidBadge),
                    ),
                    if (ticket.localOnly || ticket.id < 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: PosTheme.warningAmber.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          l10n.offlineLocalBadge,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: PosTheme.warningTextOf(context),
                          ),
                        ),
                      ),
                    if (kitchenStatus != null)
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(kitchenStatus),
                      ),
                  ],
                ),
                Text(
                  formatAmount(heldOrderTotal(ticket), currency),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onResume,
                    icon: const Icon(Icons.history, size: 18),
                    label: Text(l10n.heldTicketsResumeOrder),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final result = await ref
                          .read(printActionsProvider)
                          .printHeldTicketBill(context, ticket);
                      if (context.mounted) showPrintResult(context, result);
                    },
                    icon: const Icon(Icons.print_outlined, size: 18),
                    label: Text(l10n.heldTicketsPrintBill),
                  ),
                ),
              ],
            ),
            if (kitchenEnabled &&
                kitchenStatus == null &&
                !ticket.localOnly &&
                ticket.id > 0) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: onSendToKitchen,
                icon: const Icon(Icons.soup_kitchen_outlined, size: 18),
                label: Text(l10n.heldTicketsSendToKitchenButton),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
