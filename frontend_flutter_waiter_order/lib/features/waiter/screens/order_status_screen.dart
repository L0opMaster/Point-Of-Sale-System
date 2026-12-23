import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/config/waiter_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../providers/order_kitchen_status_provider.dart';
import '../services/waiter_order_service.dart';
import '../services/waiter_ticket_service.dart';

/// Shows the live kitchen status for one order this waiter submitted.
///
/// The status shown here is always the backend's own KitchenTicket status
/// (WAITING/COOKING/FINISHED/CUSTOMER_RECEIVED/CANCELLED, via
/// `orderKitchenStatusProvider`) — this screen defines no status of its
/// own, with one synthetic exception: REJECTED (see that provider's doc
/// comment), for the case where POS declines the order before it ever
/// becomes a kitchen ticket. Before POS accepts/rejects the order there is
/// no kitchen ticket yet, so nothing to show but the submission itself; the
/// moment POS accepts, a `KITCHEN_TICKET_CREATED` event arrives over the
/// already-open `/ws/qr-orders` connection and this screen updates to
/// WAITING with no action from the waiter — and again automatically for
/// COOKING and FINISHED as the Kitchen Display app (or another POS
/// terminal) moves the ticket along; if POS rejects instead, an
/// `ORDER_REJECTED` event arrives on the same connection and this screen
/// shows REJECTED with a "please try again" hint instead.
///
/// The one action this screen exposes is "Customer Received" once
/// FINISHED — see `KitchenTicketService#markCustomerReceived` on the
/// backend. Pressing it calls that endpoint directly; the resulting
/// CUSTOMER_RECEIVED status then arrives back over the same live
/// `KITCHEN_STATUS_CHANGED` broadcast, so this screen never sets its own
/// status locally — it only ever reflects what the backend already
/// recorded.
class OrderStatusScreen extends ConsumerStatefulWidget {
  const OrderStatusScreen({
    super.key,
    required this.result,
  });

  final WaiterOrderResult result;

  @override
  ConsumerState<OrderStatusScreen> createState() => _OrderStatusScreenState();
}

class _OrderStatusScreenState extends ConsumerState<OrderStatusScreen> {
  int? _kitchenTicketId;
  bool _fetchingTicketId = false;
  bool _marking = false;

  @override
  void initState() {
    super.initState();
    // Covers the (unlikely but possible) case where POS already accepted
    // the order and a kitchen ticket already exists by the time this
    // screen opens, so the live WAITING event was missed.
    Future.microtask(() async {
      await ref
          .read(orderKitchenStatusProvider.notifier)
          .ensureLoaded(widget.result.saleId);
      if (mounted &&
          ref.read(orderKitchenStatusProvider)[widget.result.saleId] ==
              'FINISHED') {
        await _ensureTicketId();
      }
    });
  }

  Future<void> _ensureTicketId() async {
    if (_kitchenTicketId != null || _fetchingTicketId) return;
    _fetchingTicketId = true;
    try {
      final id = await ref
          .read(waiterOrderServiceProvider)
          .getKitchenTicketId(widget.result.saleId);
      if (mounted && id != null) setState(() => _kitchenTicketId = id);
    } catch (_) {
      // Best-effort prefetch; _markCustomerReceived retries on tap.
    } finally {
      _fetchingTicketId = false;
    }
  }

  Future<void> _markCustomerReceived() async {
    await _ensureTicketId();
    if (!mounted) return;
    final id = _kitchenTicketId;
    if (id == null) return;
    setState(() => _marking = true);
    try {
      await ref.read(waiterTicketServiceProvider).markCustomerReceived(id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).customerReceivedConfirmed)),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _marking = false);
    }
  }

  Color _statusColor(final String status) {
    switch (status) {
      case 'ACCEPTED':
        return WaiterTheme.statusAccepted;
      case 'WAITING':
        return WaiterTheme.statusWaiting;
      case 'COOKING':
        return WaiterTheme.statusCooking;
      case 'FINISHED':
        return WaiterTheme.statusFinished;
      case 'CUSTOMER_RECEIVED':
        return WaiterTheme.statusCustomerReceived;
      case 'CANCELLED':
      case 'REJECTED':
        return WaiterTheme.statusCancelled;
      default:
        return WaiterTheme.textHint;
    }
  }

  String _statusLabel(final AppLocalizations l10n, final String status) {
    switch (status) {
      case 'ACCEPTED':
        return l10n.statusAccepted;
      case 'WAITING':
        return l10n.statusWaiting;
      case 'COOKING':
        return l10n.statusCooking;
      case 'FINISHED':
        return l10n.statusFinished;
      case 'CUSTOMER_RECEIVED':
        return l10n.statusCustomerReceived;
      case 'CANCELLED':
        return l10n.statusCancelled;
      case 'REJECTED':
        return l10n.statusRejected;
      default:
        return l10n.statusUnknown;
    }
  }

  @override
  Widget build(final BuildContext context) {
    ref.listen<Map<int, String>>(orderKitchenStatusProvider, (prev, next) {
      if (next[widget.result.saleId] == 'FINISHED' &&
          prev?[widget.result.saleId] != 'FINISHED') {
        _ensureTicketId();
      }
    });

    final kitchenStatuses = ref.watch(orderKitchenStatusProvider);
    final kitchenStatus = kitchenStatuses[widget.result.saleId];
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.orderStatusTitle)),
      body: Padding(
        padding: const EdgeInsets.all(WaiterTheme.spacingXl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.ticketOrderNumber(widget.result.saleNumber),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: WaiterTheme.spacingXs),
            Text(
              widget.result.tableNumber != null
                  ? l10n.ticketTable(widget.result.tableNumber!)
                  : l10n.ticketNoTable,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: WaiterTheme.spacingXxl),
            Center(
              child: kitchenStatus == null
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: WaiterTheme.spacingLg),
                        Text(
                          l10n.orderStatusWaitingForAcceptance,
                          style: Theme.of(context).textTheme.bodyLarge,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: WaiterTheme.spacingXl,
                            vertical: WaiterTheme.spacingMd,
                          ),
                          decoration: BoxDecoration(
                            color: _statusColor(kitchenStatus)
                                .withValues(alpha: 0.15),
                            borderRadius:
                                BorderRadius.circular(WaiterTheme.radiusPill),
                            border: Border.all(
                              color: _statusColor(kitchenStatus),
                            ),
                          ),
                          child: Text(
                            _statusLabel(l10n, kitchenStatus),
                            style: TextStyle(
                              color: _statusColor(kitchenStatus),
                              fontWeight: FontWeight.bold,
                              fontSize: WaiterTheme.fontSizeXl,
                              letterSpacing: 1,
                            ),
                          ),
                        ),
                        if (kitchenStatus == 'REJECTED') ...[
                          const SizedBox(height: WaiterTheme.spacingLg),
                          Text(
                            l10n.orderStatusRejectedHint,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                        if (kitchenStatus == 'FINISHED' &&
                            PermissionNames.holds(
                              ref.watch(currentUserProvider)?.permissions,
                              PermissionNames.diningKitchenDeliver,
                            )) ...[
                          const SizedBox(height: WaiterTheme.spacingXl),
                          FilledButton.icon(
                            onPressed: _marking ? null : _markCustomerReceived,
                            icon: _marking
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.delivery_dining),
                            label: Text(l10n.customerReceivedButton),
                            style: FilledButton.styleFrom(
                              backgroundColor: WaiterTheme.statusCustomerReceived,
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
            const Spacer(),
            OutlinedButton(
              // This screen replaced Cart (see cart_screen.dart's
              // pushReplacement), so the stack below it is still
              // [..., Table Selection, Product Selection] — pop both to
              // land back on Table Selection.
              onPressed: () => Navigator.of(context)
                ..pop()
                ..pop(),
              child: Text(l10n.orderStatusBackToTables),
            ),
          ],
        ),
      ),
    );
  }
}
