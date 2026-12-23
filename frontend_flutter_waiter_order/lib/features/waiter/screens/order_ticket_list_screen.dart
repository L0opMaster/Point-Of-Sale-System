import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/config/waiter_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/utils/bilingual.dart';
import '../../../core/widgets/pos_filter_chip.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/waiter_ticket.dart';
import '../providers/waiter_tickets_provider.dart';

/// The waiter's order-ticket list — every open order, across the full
/// submitted -> accepted -> waiting -> cooking -> finished ->
/// customer-received pipeline (see `WaiterTicket`'s doc comment), grouped
/// by a status filter row and loaded a page at a time: more arrive as the
/// waiter scrolls near the bottom (see `waiter_tickets_provider.dart`). The
/// backend (`WaiterTicketService`, itself reading `Sale.acceptanceStatus`
/// and `KitchenTicket.status`) is the sole source of truth — this screen
/// never invents or infers a status client-side, and every status
/// transition it can trigger (currently just "Customer Received") goes
/// through the same backend endpoint the Kitchen Display / POS use for
/// their own transitions, never a local-only state change.
class OrderTicketListScreen extends ConsumerWidget {
  const OrderTicketListScreen({super.key, this.openStatusFilter = false});

  /// Purely cosmetic (a different AppBar title for the "Orders by Status"
  /// home tile vs. "Order Tickets") — both land on the exact same screen
  /// and data, since they're the same feature entered two ways.
  final bool openStatusFilter;

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final ticketsState = ref.watch(waiterTicketsProvider);
    final selectedStatus = ref.watch(selectedTicketStatusProvider);
    final notifier = ref.read(waiterTicketsProvider.notifier);

    final Widget body;
    if (ticketsState.isLoading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (ticketsState.error != null) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${ticketsState.error}'),
            const SizedBox(height: WaiterTheme.spacingSm),
            OutlinedButton(
              onPressed: notifier.load,
              child: Text(l10n.commonRetry),
            ),
          ],
        ),
      );
    } else if (ticketsState.tickets.isEmpty) {
      body = Center(child: Text(l10n.ticketListEmpty));
    } else {
      body = RefreshIndicator(
        onRefresh: notifier.refresh,
        child: _PagedTicketList(
          tickets: ticketsState.tickets,
          hasMore: ticketsState.hasMore,
          isLoadingMore: ticketsState.isLoadingMore,
          onLoadMore: notifier.loadMore,
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          openStatusFilter ? l10n.homeOrdersByStatus : l10n.ticketListTitle,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: l10n.commonRetry,
            onPressed: notifier.load,
          ),
        ],
      ),
      body: Column(
        children: [
          _StatusFilterBar(selected: selectedStatus),
          Expanded(child: body),
        ],
      ),
    );
  }
}

/// The ticket cards, loading the next page when the waiter scrolls within
/// 200px of the bottom — ADAPTED from `product_selection_screen.dart`'s
/// `_ProductGrid`, which pages the same way.
class _PagedTicketList extends StatefulWidget {
  const _PagedTicketList({
    required this.tickets,
    required this.hasMore,
    required this.isLoadingMore,
    required this.onLoadMore,
  });

  final List<WaiterTicket> tickets;
  final bool hasMore;
  final bool isLoadingMore;
  final VoidCallback onLoadMore;

  @override
  State<_PagedTicketList> createState() => _PagedTicketListState();
}

class _PagedTicketListState extends State<_PagedTicketList> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadMoreIfShort();
  }

  @override
  void didUpdateWidget(covariant final _PagedTicketList oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only when the ticket list actually changed (a page arrived) — NOT on
    // every isLoadingMore flip, or a failing request would be retried in a
    // tight loop.
    if (oldWidget.tickets.length != widget.tickets.length) {
      _loadMoreIfShort();
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  /// A page that doesn't overflow the viewport leaves nothing to scroll, so
  /// no scroll event would ever ask for the next one — few, short cards on
  /// a tablet fit a whole page. Check once layout is done and keep going,
  /// page after page, until the list overflows (or there is nothing more).
  void _loadMoreIfShort() {
    WidgetsBinding.instance.addPostFrameCallback((final _) {
      if (mounted) _onScroll();
    });
  }

  /// Triggers loadMore when scrolled within 200px of the bottom.
  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 200 &&
        widget.hasMore &&
        !widget.isLoadingMore) {
      widget.onLoadMore();
    }
  }

  @override
  Widget build(final BuildContext context) {
    final itemCount = widget.tickets.length;
    // One extra row for the loading indicator while more pages remain.
    final totalCount = widget.hasMore ? itemCount + 1 : itemCount;
    return ListView.separated(
      controller: _scrollController,
      // So pull-to-refresh works even when the cards don't fill the screen.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(WaiterTheme.spacingLg),
      itemCount: totalCount,
      separatorBuilder: (final _, final _) =>
          const SizedBox(height: WaiterTheme.spacingSm),
      itemBuilder: (final context, final index) {
        if (index >= itemCount) {
          return const Padding(
            padding: EdgeInsets.all(WaiterTheme.spacingLg),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        return _TicketCard(ticket: widget.tickets[index]);
      },
    );
  }
}

String _statusLabel(
  final AppLocalizations l10n,
  final WaiterTicketStatus status,
) {
  switch (status) {
    case WaiterTicketStatus.submitted:
      return l10n.statusSubmitted;
    case WaiterTicketStatus.accepted:
      return l10n.statusAccepted;
    case WaiterTicketStatus.waiting:
      return l10n.statusWaiting;
    case WaiterTicketStatus.cooking:
      return l10n.statusCooking;
    case WaiterTicketStatus.finished:
      return l10n.statusFinished;
    case WaiterTicketStatus.customerReceived:
      return l10n.statusCustomerReceived;
    case WaiterTicketStatus.unknown:
      return l10n.statusUnknown;
  }
}

Color _statusColor(final WaiterTicketStatus status) {
  switch (status) {
    case WaiterTicketStatus.submitted:
      return WaiterTheme.statusSubmitted;
    case WaiterTicketStatus.accepted:
      return WaiterTheme.statusAccepted;
    case WaiterTicketStatus.waiting:
      return WaiterTheme.statusWaiting;
    case WaiterTicketStatus.cooking:
      return WaiterTheme.statusCooking;
    case WaiterTicketStatus.finished:
      return WaiterTheme.statusFinished;
    case WaiterTicketStatus.customerReceived:
      return WaiterTheme.statusCustomerReceived;
    case WaiterTicketStatus.unknown:
      return WaiterTheme.textHint;
  }
}

class _StatusFilterBar extends ConsumerWidget {
  const _StatusFilterBar({required this.selected});

  final WaiterTicketStatus? selected;

  static const _allFilters = [
    null,
    WaiterTicketStatus.submitted,
    WaiterTicketStatus.accepted,
    WaiterTicketStatus.waiting,
    WaiterTicketStatus.cooking,
    WaiterTicketStatus.finished,
    WaiterTicketStatus.customerReceived,
  ];

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final kdsEnabled =
        ref.watch(currentUserProvider)?.hasModule(ModuleKeys.kitchenDisplay) ??
            true;
    final filters = kdsEnabled
        ? _allFilters
        : const [null, WaiterTicketStatus.submitted, WaiterTicketStatus.accepted];
    return SizedBox(
      height: 56,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: WaiterTheme.spacingLg,
          vertical: WaiterTheme.spacingSm,
        ),
        itemCount: filters.length,
        separatorBuilder: (final _, final _) =>
            const SizedBox(width: WaiterTheme.spacingSm),
        itemBuilder: (final context, final index) {
          final status = filters[index];
          final label = status == null
              ? l10n.ticketFilterAll
              : _statusLabel(l10n, status);
          final isSelected = selected == status;
          return PosFilterChip(
            label: label,
            selected: isSelected,
            // null (the "All" chip) falls back to the app's main color;
            // every status option keeps its own color-coding (same colors
            // _TicketCard's status pill/left border already use) instead of
            // all sharing one color.
            color: status == null ? null : _statusColor(status),
            onTap: () =>
                ref.read(selectedTicketStatusProvider.notifier).state = status,
          );
        },
      ),
    );
  }
}

class _TicketCard extends ConsumerWidget {
  const _TicketCard({required this.ticket});

  final WaiterTicket ticket;

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final language = ref.watch(appLanguageProvider);
    final color = _statusColor(ticket.status);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(WaiterTheme.spacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.ticketOrderNumber(ticket.saleNumber),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: WaiterTheme.fontSizeMd,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: WaiterTheme.spacingSm,
                    vertical: WaiterTheme.spacingXs,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(WaiterTheme.radiusPill),
                    border: Border.all(color: color),
                  ),
                  child: Text(
                    _statusLabel(l10n, ticket.status),
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w600,
                      fontSize: WaiterTheme.fontSizeXs,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: WaiterTheme.spacingXs),
            Text(
              ticket.tableNumber != null
                  ? l10n.ticketTable(ticket.tableNumber!)
                  : l10n.ticketNoTable,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: WaiterTheme.fontSizeSm,
              ),
            ),
            if (ticket.time != null) ...[
              const SizedBox(height: WaiterTheme.spacingXs),
              Text(
                _formatTime(ticket.time!),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: WaiterTheme.fontSizeXs,
                ),
              ),
            ],
            const Divider(height: WaiterTheme.spacingLg),
            for (final line in ticket.lines)
              Padding(
                padding: const EdgeInsets.only(bottom: WaiterTheme.spacingXs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.ticketQuantityShort(_formatQty(line.quantity)),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: WaiterTheme.spacingSm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(line.localizedName(language)),
                          if (line.modifierSummary != null &&
                              line.modifierSummary!.isNotEmpty)
                            Text(
                              line.modifierSummary!,
                              style: TextStyle(
                                fontSize: WaiterTheme.fontSizeXs,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                            ),
                          if (line.note != null && line.note!.isNotEmpty)
                            Text(
                              '${l10n.commonNote}: ${line.note}',
                              style: TextStyle(
                                fontSize: WaiterTheme.fontSizeXs,
                                fontStyle: FontStyle.italic,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            if (ticket.status == WaiterTicketStatus.finished &&
                ticket.kitchenTicketId != null &&
                PermissionNames.holds(
                  ref.watch(currentUserProvider)?.permissions,
                  PermissionNames.diningKitchenDeliver,
                )) ...[
              const SizedBox(height: WaiterTheme.spacingSm),
              _CustomerReceivedButton(
                kitchenTicketId: ticket.kitchenTicketId!,
                label: l10n.customerReceivedButton,
                confirmedMessage: l10n.customerReceivedConfirmed,
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _formatQty(final double qty) =>
      qty == qty.roundToDouble() ? qty.toInt().toString() : qty.toString();

  String _formatTime(final String iso) {
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return iso;
    final local = parsed.toLocal();
    String two(final int v) => v.toString().padLeft(2, '0');
    return '${two(local.hour)}:${two(local.minute)}';
  }
}

class _CustomerReceivedButton extends ConsumerStatefulWidget {
  const _CustomerReceivedButton({
    required this.kitchenTicketId,
    required this.label,
    required this.confirmedMessage,
  });

  final int kitchenTicketId;
  final String label;
  final String confirmedMessage;

  @override
  ConsumerState<_CustomerReceivedButton> createState() =>
      _CustomerReceivedButtonState();
}

class _CustomerReceivedButtonState
    extends ConsumerState<_CustomerReceivedButton> {
  bool _submitting = false;

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(waiterTicketsProvider.notifier)
          .markCustomerReceived(widget.kitchenTicketId);
      messenger.showSnackBar(SnackBar(content: Text(widget.confirmedMessage)));
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(final BuildContext context) => SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          icon: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.delivery_dining),
          label: Text(widget.label),
          style: FilledButton.styleFrom(
            backgroundColor: WaiterTheme.statusCustomerReceived,
          ),
          onPressed: _submitting ? null : _submit,
        ),
      );
}
