import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/providers/auth_provider.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/cart_models.dart';
import '../models/dining_session_models.dart';
import '../models/table_models.dart';
import '../providers/dining_session_provider.dart';
import '../providers/held_ticket_provider.dart';
import '../services/dining_session_service.dart';
import '../services/settings_service.dart';
import '../services/table_service.dart';
import '../screens/payment_page.dart';
import '../services/print_actions.dart';
import '../utils/held_ticket_session_grouping.dart';

/// A table's open dining session on a phone: its orders as chips (tap to
/// resume one into the cart), the combined total, and the session actions.
///
/// Pay Bill opens [PaymentPage] in session mode. Print Bill prints the whole
/// session slip, and each order chip has a print icon for that order alone.
/// Credit is a stub until it is ported. Move
/// Table and Send to Kitchen work now. The kitchen button and the NEW badge
/// follow Settings → POS Settings → "Send order to kitchen" (default off).
class SessionCard extends ConsumerWidget {
  const SessionCard({
    super.key,
    required this.session,
    required this.tickets,
    this.onMoved,
    this.onOrderResumed,
  });

  final DiningSession session;

  /// Held tickets, used to find the cart items of an order that is tapped.
  final List<HeldOrder> tickets;

  /// Called after the session moved to another table.
  final VoidCallback? onMoved;

  /// Called after an order was resumed into the cart.
  final VoidCallback? onOrderResumed;

  String get _tableLabel => session.tableNumber ?? '#${session.id}';

  int get _unsentCount =>
      session.orders.where((o) => !o.sentToKitchen && !o.isRejected).length;

  void _soon(BuildContext context) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(context.l10n.mobileComingSoon)));

  Future<void> _printBill(
    BuildContext context,
    WidgetRef ref, {
    BillTicketSummary? only,
  }) async {
    final result = await ref
        .read(printActionsProvider)
        .printSessionBill(context, session, only: only);
    if (context.mounted) showPrintResult(context, result);
  }

  /// Pays the session's whole combined bill (all orders together).
  void _pay(BuildContext context) {
    final bill = session.openBill;
    if (bill == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PaymentPage(
          total: bill.grandTotal,
          tableId: session.tableId,
          sessionId: session.id,
          // Whichever customer is already on one of this table's orders.
          customerId: bill.customerId,
        ),
      ),
    );
  }

  Future<void> _resume(
    BuildContext context,
    WidgetRef ref,
    DiningSessionOrderSummary o,
  ) async {
    final ticket = heldOrderForSale(tickets, o.saleId);
    if (ticket == null) return;
    await ref.read(heldTicketProvider.notifier).restoreTicket(ticket);
    if (context.mounted) onOrderResumed?.call();
  }

  Future<void> _moveTable(BuildContext context, WidgetRef ref) async {
    final target = await showDialog<RestaurantTable>(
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
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.moveTableSuccess(_tableLabel, target.displayText)),
        ),
      );
      onMoved?.call();
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: PosTheme.errorRed,
        ),
      );
    }
  }

  Future<void> _sendToKitchen(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    try {
      final sent = await ref
          .read(diningSessionServiceProvider)
          .sendToKitchen(session.id);
      await ref.read(diningSessionsProvider.notifier).loadOpenSessions();
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.heldTicketsSendToKitchenSuccess(sent))),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final currency = watchCurrency(ref);
    // Off by default: with no kitchen display there is nothing to send to, so
    // the button and the NEW badge are hidden together.
    final kitchenEnabled =
        (ref.watch(currentUserProvider)?.hasModule(ModuleKeys.kitchenDisplay) ?? true) &&
        (ref.watch(kitchenSendEnabledProvider).valueOrNull ?? false);
    final total = session.openBill?.grandTotal;

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        side: BorderSide(color: PosTheme.primaryGreen.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.table_restaurant),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.heldTicketsSessionTitle(_tableLabel),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      Text(
                        l10n.heldTicketsSessionOrdersCount(
                          session.orders.length,
                        ),
                      ),
                    ],
                  ),
                ),
                _Badge(l10n.heldTicketsSessionBadge, PosTheme.primaryGreen),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final o in session.orders)
                  ActionChip(
                    onPressed: heldOrderForSale(tickets, o.saleId) == null
                        ? null
                        : () => _resume(context, ref, o),
                    backgroundColor: o.isRejected
                        ? PosTheme.errorRed.withValues(alpha: 0.1)
                        : null,
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${o.saleNumber ?? '#${o.saleId}'} · ${o.status}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        if (kitchenEnabled &&
                            !o.sentToKitchen &&
                            !o.isRejected) ...[
                          const SizedBox(width: 4),
                          _Badge(
                            l10n.heldTicketsUnsentOrderBadge,
                            PosTheme.accentBlue,
                          ),
                        ],
                        if (o.isRejected) ...[
                          const SizedBox(width: 4),
                          _Badge(
                            l10n.heldTicketsRejectedOrderBadge,
                            PosTheme.errorRed,
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
            if (total != null) ...[
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(l10n.cartTotal),
                  Text(
                    formatAmount(total, currency),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: session.openBill == null
                        ? null
                        : () => _pay(context),
                    child: Text(l10n.heldTicketsSessionPayButton),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _soon(context),
                    child: Text(l10n.heldTicketsSessionCreditButton),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _printBill(context, ref),
              icon: const Icon(Icons.print_outlined, size: 18),
              label: Text(l10n.heldTicketsPrintBill),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _moveTable(context, ref),
              icon: const Icon(Icons.swap_horiz, size: 18),
              label: Text(l10n.heldTicketsMoveTableButton),
            ),
            if (kitchenEnabled && _unsentCount > 0) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _sendToKitchen(context, ref),
                icon: const Icon(Icons.soup_kitchen_outlined, size: 18),
                label: Text(
                  '${l10n.heldTicketsSendToKitchenButton} ($_unsentCount)',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, this.color);

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(PosTheme.radiusPill),
    ),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w800,
        color: Colors.white,
      ),
    ),
  );
}

class _MoveTableDialog extends ConsumerStatefulWidget {
  const _MoveTableDialog({
    required this.fromLabel,
    required this.currentTableId,
  });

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
        .where(
          (t) =>
              t.status == 'AVAILABLE' &&
              t.isActive &&
              t.id != widget.currentTableId,
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.moveTableDialogTitle(widget.fromLabel)),
      content: SizedBox(
        width: double.maxFinite,
        child: FutureBuilder<List<RestaurantTable>>(
          future: _tables,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox(
                height: 80,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final tables = snap.data ?? const [];
            if (tables.isEmpty) return Text(l10n.tableSelectorEmpty);
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in tables)
                  ActionChip(
                    label: Text(t.displayText),
                    onPressed: () => Navigator.of(context).pop(t),
                  ),
              ],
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
