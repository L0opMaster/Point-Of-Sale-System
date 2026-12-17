import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/providers/auth_provider.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/permissions.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/qr_order_event.dart';
import '../providers/order_notifications_provider.dart';
import '../services/sale_service.dart';
import '../../../core/widgets/dialog_header.dart';

/// Register-screen AppBar icon for new customer/waiter orders — replaces
/// the old "Notifications coming soon" stub with a real unread badge (see
/// [orderNotificationsProvider]) and, on tap, a dialog listing recent
/// arrivals (table, order number, source, item count, total), each with
/// Accept/Reject actions (`SaleController`'s `/accept`/`/reject`
/// endpoints, via [SaleService.acceptOrder]/[SaleService.rejectOrder]) —
/// see [_NotificationTile].
class OrderNotificationsButton extends ConsumerWidget {
  const OrderNotificationsButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final bool moduleAllowed = (user?.hasModule(ModuleKeys.diningWaiter) ?? true) ||
        (user?.hasModule(ModuleKeys.qrMenu) ?? true);
    if (!moduleAllowed) return const SizedBox.shrink();
    final features = ref.watch(activeStoreFeaturesProvider);
    if (!features.qrMenu && !features.waiterApp) return const SizedBox.shrink();
    final state = ref.watch(orderNotificationsProvider);
    final l10n = context.l10n;

    final icon = IconButton(
      key: const Key('order_notifications_button'),
      tooltip: l10n.posNotifications,
      icon: const Icon(Icons.notifications_none, color: Colors.white),
      onPressed: () => _openList(context, ref),
    );

    if (state.unreadCount == 0) return icon;
    return Badge(
      label: Text(
        state.unreadCount > 99 ? '99+' : '${state.unreadCount}',
      ),
      backgroundColor: Colors.redAccent,
      child: icon,
    );
  }

  Future<void> _openList(BuildContext context, WidgetRef ref) async {
    // Badge clears the instant the cashier opens the list — the list
    // itself keeps every entry (up to the notifier's cap) so they can
    // still scroll back through recent orders.
    ref.read(orderNotificationsProvider.notifier).markAllRead();
    final l10n = context.l10n;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => HeaderedAlertDialog(
        icon: Icons.notifications_none,
        title: Text(l10n.posNotifications),
        headerActions: const [_RefreshButton()],
        content: SizedBox(
          width: 440,
          child: Consumer(
            builder: (context, ref, _) {
              final notifications =
                  ref.watch(orderNotificationsProvider).notifications;
              if (notifications.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: Text(l10n.orderNotificationsEmpty)),
                );
              }
              return ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 440),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: notifications.length,
                  separatorBuilder: (context, index) =>
                      const Divider(height: 1),
                  itemBuilder: (context, index) =>
                      _NotificationTile(event: notifications[index]),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.orderNotificationsClose),
          ),
        ],
      ),
    );
  }
}

/// Manual retry for the live `/ws/qr-orders` socket — covers the case where
/// it was silently dropped while the app was backgrounded or the network
/// blipped (see [QrOrderEventsNotifier.reconnectIfNeeded]) and hasn't come
/// back on its own yet, without making the cashier log out and back in.
class _RefreshButton extends ConsumerStatefulWidget {
  const _RefreshButton();

  @override
  ConsumerState<_RefreshButton> createState() => _RefreshButtonState();
}

class _RefreshButtonState extends ConsumerState<_RefreshButton> {
  bool _refreshing = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (_refreshing) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: SizedBox(
          width: 20,
          height: 20,
          // it sits on the dialog's header: the default colour is the header's own
          child: CircularProgressIndicator(strokeWidth: 2, color: Theme.of(context).colorScheme.onPrimary),
        ),
      );
    }
    return IconButton(
      tooltip: l10n.commonRefresh,
      icon: const Icon(Icons.refresh),
      onPressed: () async {
        setState(() => _refreshing = true);
        try {
          await ref.read(orderNotificationsProvider.notifier).refresh();
        } finally {
          if (mounted) setState(() => _refreshing = false);
        }
      },
    );
  }
}

class _NotificationTile extends ConsumerStatefulWidget {
  const _NotificationTile({required this.event});

  final QrOrderEvent event;

  @override
  ConsumerState<_NotificationTile> createState() => _NotificationTileState();
}

class _NotificationTileState extends ConsumerState<_NotificationTile> {
  // Scoped to this one tile instance (not a shared Set<int>, unlike
  // receipts_screen.dart's `_printingIds`) — each notification is its own
  // widget in the list, so a per-tile flag already fully guards against a
  // double-tap on THIS tile's buttons. The backend's own
  // requireSubmittedForReview check is the authoritative guard against any
  // other path to a double accept/reject (e.g. two terminals racing), and
  // its rejection is surfaced to the cashier as an error below.
  bool _accepting = false;
  bool _rejecting = false;

  bool get _busy => _accepting || _rejecting;

  QrOrderEvent get event => widget.event;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final source = _sourceLabel(l10n, event.orderSource);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                event.orderSource == 'WAITER'
                    ? Icons.room_service_outlined
                    : Icons.smartphone,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '${l10n.orderNotificationsTableLabel} ${event.tableNumber}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color:
                                Theme.of(context).colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            source,
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${l10n.orderNotificationsOrderLabel} ${event.saleNumber} · '
                      '${l10n.orderNotificationsItemsCount(event.itemCount)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatAmount(event.grandTotal, event.currency),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    formatReceiptTime(event.timestamp).substring(0, 5),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ],
          ),
          if (Permissions.has(ref.watch(currentUserProvider), 'DINING_KITCHEN_SEND')) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  key: Key('reject_order_${event.saleId}'),
                  onPressed: _busy ? null : _reject,
                  child: _rejecting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(l10n.orderNotificationsReject),
                ),
                const SizedBox(width: 4),
                FilledButton(
                  key: Key('accept_order_${event.saleId}'),
                  onPressed: _busy ? null : _accept,
                  child: _accepting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : Text(l10n.orderNotificationsAccept),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _accept() async {
    setState(() => _accepting = true);
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(saleServiceProvider).acceptOrder(event.saleId);
      if (!mounted) return;
      ref
          .read(orderNotificationsProvider.notifier)
          .removeBySaleId(event.saleId);
      messenger.showSnackBar(SnackBar(
        content: Text(l10n.orderNotificationsAccepted),
        backgroundColor: Colors.green,
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _accepting = false);
      messenger.showSnackBar(SnackBar(
        content: Text(e is ApiException
            ? e.message
            : l10n.orderNotificationsActionFailed),
      ));
    }
  }

  Future<void> _reject() async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => HeaderedAlertDialog(
        title: Text(l10n.orderNotificationsRejectConfirmTitle),
        content: Text(l10n.orderNotificationsRejectConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.orderNotificationsReject),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _rejecting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(saleServiceProvider).rejectOrder(event.saleId);
      if (!mounted) return;
      ref
          .read(orderNotificationsProvider.notifier)
          .removeBySaleId(event.saleId);
      messenger.showSnackBar(SnackBar(
        content: Text(l10n.orderNotificationsRejected),
        backgroundColor: Colors.green,
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _rejecting = false);
      messenger.showSnackBar(SnackBar(
        content: Text(e is ApiException
            ? e.message
            : l10n.orderNotificationsActionFailed),
      ));
    }
  }

  String _sourceLabel(AppLocalizations l10n, String? orderSource) {
    switch (orderSource) {
      case 'CUSTOMER':
        return l10n.orderNotificationsSourceCustomer;
      case 'WAITER':
        return l10n.orderNotificationsSourceWaiter;
      case 'POS':
        return l10n.orderNotificationsSourcePos;
      default:
        return orderSource ?? '';
    }
  }
}
