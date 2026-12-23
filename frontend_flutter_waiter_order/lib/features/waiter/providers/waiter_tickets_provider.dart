import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/providers/auth_provider.dart';
import '../models/kitchen_status_event.dart';
import '../models/waiter_ticket.dart';
import '../services/kitchen_status_events_client.dart';
import '../services/waiter_ticket_service.dart';
import 'kitchen_status_events_provider.dart';

/// Paged ticket state for `OrderTicketListScreen` — same shape as
/// `products_provider.dart`'s `WaiterProductsState`.
class WaiterTicketsState {
  const WaiterTicketsState({
    this.tickets = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.currentPage = 0,
    this.error,
  });

  /// Orders still waiting on a kitchen ticket first (see
  /// [WaiterTicketService.listAwaitingKitchen]), then kitchen tickets in the
  /// backend's page order.
  final List<WaiterTicket> tickets;

  /// The first page of the current status filter is loading (the list shows
  /// a spinner instead of the previous results).
  final bool isLoading;

  /// A further page is loading (the list shows a spinner at its end).
  final bool isLoadingMore;

  /// Whether another page of kitchen tickets may follow [tickets].
  final bool hasMore;

  /// Zero-based index of the last kitchen-ticket page fetched.
  final int currentPage;

  /// Why the first page failed to load; null otherwise.
  final Object? error;

  WaiterTicketsState copyWith({
    final List<WaiterTicket>? tickets,
    final bool? isLoading,
    final bool? isLoadingMore,
    final bool? hasMore,
    final int? currentPage,
    final Object? error,
    final bool clearError = false,
  }) =>
      WaiterTicketsState(
        tickets: tickets ?? this.tickets,
        isLoading: isLoading ?? this.isLoading,
        isLoadingMore: isLoadingMore ?? this.isLoadingMore,
        hasMore: hasMore ?? this.hasMore,
        currentPage: currentPage ?? this.currentPage,
        error: clearError ? null : (error ?? this.error),
      );
}

/// Backs the waiter's order-ticket list (`OrderTicketListScreen`) — loads
/// the open orders across both backend sources (see `WaiterTicketService`) a
/// page at a time: a first page so the list appears fast, then more as the
/// waiter scrolls near the bottom — the way `products_provider.dart` pages
/// the product grid. The status chip is applied on the server too (see
/// [_kitchenStatusesFor]), so paging keeps working while filtered.
///
/// Kept live via the same `/ws/qr-orders` feed `orderKitchenStatusProvider`
/// already uses: any `KITCHEN_TICKET_CREATED`/`KITCHEN_STATUS_CHANGED` event
/// triggers a quiet [refresh], since either can move an order across the
/// buckets this list groups by (e.g. accepted -> a ticket now exists;
/// finished -> eligible for "Customer Received").
class WaiterTicketsNotifier extends StateNotifier<WaiterTicketsState> {
  WaiterTicketsNotifier(this._ref)
      : super(const WaiterTicketsState(isLoading: true)) {
    load();
    _eventsSubscription = _ref
        .read(kitchenStatusEventsProvider.notifier)
        .events
        .listen(_handleEvent);
    // H-06: Resync tickets from REST whenever the WebSocket reconnects so
    // status changes missed while offline are never dropped.
    _ref.listen<KitchenStatusEventsConnectionState>(
      kitchenStatusEventsProvider,
      (final previous, final next) {
        if (previous != KitchenStatusEventsConnectionState.connected &&
            next == KitchenStatusEventsConnectionState.connected) {
          unawaited(refresh());
        }
      },
    );
    _ref.listen<bool>(isAuthenticatedProvider, (final prev, final isAuth) {
      if (prev == true && !isAuth) {
        _requestId++;
        state = const WaiterTicketsState();
      } else if (prev == false && isAuth) {
        unawaited(load());
      }
    });
  }

  /// Kitchen tickets per page. Cards are tall (one per order, with its
  /// lines), so a page is a screen or two.
  static const int pageSize = 20;

  /// Most a [refresh] re-fetches in one request when the list has scrolled
  /// far — kept under the backend's 500-item page cap.
  static const int _maxRefreshSize = 20 * pageSize;

  final Ref _ref;
  StreamSubscription<KitchenStatusEvent>? _eventsSubscription;

  // The status filter the tickets on screen were loaded with. loadMore and
  // refresh keep using it rather than re-reading the provider.
  WaiterTicketStatus? _status;

  // Bumped on every load()/refresh(). Each request captures it before its
  // network await and discards its response if it no longer matches —
  // otherwise a slow response for a superseded filter (or a loadMore for a
  // list that has since been replaced) would land on top of the newer one.
  int _requestId = 0;

  /// Which kitchen statuses [status] needs from the kitchen-tickets endpoint.
  /// Empty for Submitted/Accepted: those orders have no kitchen ticket yet,
  /// so they come only from the awaiting-kitchen source.
  static List<String> _kitchenStatusesFor(final WaiterTicketStatus? status) {
    switch (status) {
      case null:
        return WaiterTicketService.kitchenStatuses;
      case WaiterTicketStatus.waiting:
        return const ['WAITING'];
      case WaiterTicketStatus.cooking:
        return const ['COOKING'];
      case WaiterTicketStatus.finished:
        return const ['FINISHED'];
      case WaiterTicketStatus.customerReceived:
        return const ['CUSTOMER_RECEIVED'];
      case WaiterTicketStatus.submitted:
      case WaiterTicketStatus.accepted:
      case WaiterTicketStatus.unknown:
        return const [];
    }
  }

  /// Whether the awaiting-kitchen orders belong under [status].
  static bool _showsAwaiting(final WaiterTicketStatus? status) =>
      status == null ||
      status == WaiterTicketStatus.submitted ||
      status == WaiterTicketStatus.accepted;

  /// Page 0 of the current filter: the orders awaiting a kitchen ticket
  /// (all of them — they are few) followed by the first [size] kitchen
  /// tickets, fetched together.
  Future<({List<WaiterTicket> tickets, bool hasMore})> _fetchFirst({
    required final int size,
  }) async {
    final service = _ref.read(waiterTicketServiceProvider);
    final status = _status;
    final kdsEnabled =
        _ref.read(currentUserProvider)?.hasModule(ModuleKeys.kitchenDisplay) ??
            true;
    final kitchenStatuses =
        kdsEnabled ? _kitchenStatusesFor(status) : const <String>[];
    final results = await Future.wait<List<WaiterTicket>>([
      _showsAwaiting(status)
          ? service.listAwaitingKitchen()
          : Future.value(const <WaiterTicket>[]),
      kitchenStatuses.isEmpty
          ? Future.value(const <WaiterTicket>[])
          : service.listKitchenTickets(
              statuses: kitchenStatuses,
              page: 0,
              size: size,
            ),
    ]);
    final awaiting = status == null
        ? results[0]
        : results[0].where((final t) => t.status == status).toList();
    final kitchen = results[1];
    return (
      tickets: [...awaiting, ...kitchen],
      // Only a full page can have a next one; a shorter page was the last.
      hasMore: kitchen.length == size && kitchenStatuses.isNotEmpty,
    );
  }

  void _handleEvent(final KitchenStatusEvent event) {
    if (event.type == KitchenStatusEventType.created ||
        event.type == KitchenStatusEventType.statusChanged ||
        event.type == KitchenStatusEventType.orderAccepted ||
        event.type == KitchenStatusEventType.orderRejected ||
        event.type == KitchenStatusEventType.heldTicketsUpdated) {
      unawaited(refresh());
    }
  }

  /// Loads the first page of the current status filter, replacing what is
  /// shown.
  Future<void> load() async {
    final requestId = ++_requestId;
    _status = _ref.read(selectedTicketStatusProvider);

    state = state.copyWith(
      isLoading: true,
      // A loadMore still in flight is about to be discarded as stale (see
      // _requestId) — and that early return is the only thing that would
      // have cleared this flag.
      isLoadingMore: false,
      hasMore: true,
      currentPage: 0,
      clearError: true,
    );

    try {
      final first = await _fetchFirst(size: pageSize);
      if (requestId != _requestId) return;
      state = WaiterTicketsState(
        tickets: first.tickets,
        hasMore: first.hasMore,
      );
    } catch (error) {
      if (requestId != _requestId) return;
      // Drop the previous results: they belong to a different filter.
      state = WaiterTicketsState(hasMore: false, error: error);
    }
  }

  /// Loads the next page of kitchen tickets and appends it. Called on
  /// scroll-to-bottom.
  Future<void> loadMore() async {
    if (state.isLoading || state.isLoadingMore || !state.hasMore) return;
    final kdsEnabled =
        _ref.read(currentUserProvider)?.hasModule(ModuleKeys.kitchenDisplay) ??
            true;
    final kitchenStatuses =
        kdsEnabled ? _kitchenStatusesFor(_status) : const <String>[];
    if (kitchenStatuses.isEmpty) {
      state = state.copyWith(hasMore: false);
      return;
    }

    final requestId = _requestId;
    state = state.copyWith(isLoadingMore: true);
    final nextPage = state.currentPage + 1;

    try {
      final list = await _ref.read(waiterTicketServiceProvider).listKitchenTickets(
            statuses: kitchenStatuses,
            page: nextPage,
            size: pageSize,
          );
      if (requestId != _requestId) return;
      final knownIds = {
        for (final t in state.tickets)
          if (t.kitchenTicketId != null) t.kitchenTicketId,
      };
      state = state.copyWith(
        tickets: [
          ...state.tickets,
          ...list.where((final t) => !knownIds.contains(t.kitchenTicketId)),
        ],
        isLoadingMore: false,
        hasMore: list.length == pageSize,
        currentPage: nextPage,
      );
    } catch (_) {
      if (requestId != _requestId) return;
      // Keep what is shown; scrolling again retries.
      state = state.copyWith(isLoadingMore: false);
    }
  }

  /// Re-fetches what is on screen after a ticket changed elsewhere, without
  /// undoing the waiter's scrolling: everything loaded so far comes back in
  /// ONE request (rounded up to whole pages, capped at [_maxRefreshSize]),
  /// and silently — no `isLoading`, which would swap the list for a spinner
  /// and drop the scroll position. [WaiterTicketsState.currentPage] is set
  /// to the last page covered so [loadMore] carries on from the right offset.
  Future<void> refresh() async {
    // A load (the first one, or a filter change) may still be in flight — at
    // startup the live feed connecting can fire this right after the list's
    // own first load. Bumping the id below discards that load's answer, so
    // THIS request has to finish the job: it fetches the same thing, and
    // must clear `isLoading`, or the list stays on its spinner.
    final finishesALoad = state.isLoading;
    final requestId = ++_requestId;
    final kitchenLoaded =
        state.tickets.where((final t) => t.kitchenTicketId != null).length;
    final pagesLoaded = max(1, (kitchenLoaded / pageSize).ceil());
    final size = min(pagesLoaded * pageSize, _maxRefreshSize);

    try {
      final first = await _fetchFirst(size: size);
      if (requestId != _requestId) return;
      state = WaiterTicketsState(
        tickets: first.tickets,
        hasMore: first.hasMore,
        currentPage: size ~/ pageSize - 1,
      );
    } catch (error) {
      if (requestId != _requestId) return;
      // A silent refresh keeps what is on screen (the next ticket event
      // retries). But if it took over a load that was still spinning, that
      // load can no longer report — surface the failure instead of spinning
      // forever.
      state = state.copyWith(
        isLoading: false,
        isLoadingMore: false,
        error: finishesALoad ? error : null,
      );
    }
  }

  /// FINISHED -> CUSTOMER_RECEIVED for [kitchenTicketId]. Updates the
  /// matching row in place on success rather than waiting for the next
  /// `/ws/qr-orders` event, so the waiter sees it immediately — or drops it,
  /// when the status filter no longer matches it (a "Finished" list loses the
  /// order it just delivered). Rethrows on failure (e.g. the backend
  /// rejecting a not-yet-FINISHED ticket) so the calling screen can show
  /// the error.
  Future<void> markCustomerReceived(final int kitchenTicketId) async {
    final updated = await _ref
        .read(waiterTicketServiceProvider)
        .markCustomerReceived(kitchenTicketId);
    if (!mounted) return;
    final status = _status;
    state = state.copyWith(
      tickets: [
        for (final ticket in state.tickets)
          if (ticket.kitchenTicketId != kitchenTicketId)
            ticket
          else if (status == null || updated.status == status)
            updated,
      ],
    );
  }

  @override
  void dispose() {
    unawaited(_eventsSubscription?.cancel());
    // Invalidates any request still in flight, so its answer can't set state
    // on a disposed notifier.
    _requestId++;
    super.dispose();
  }
}

final StateNotifierProvider<WaiterTicketsNotifier, WaiterTicketsState>
    waiterTicketsProvider =
    StateNotifierProvider<WaiterTicketsNotifier, WaiterTicketsState>(
        (final Ref ref) {
  final notifier = WaiterTicketsNotifier(ref);
  ref.listen<WaiterTicketStatus?>(
    selectedTicketStatusProvider,
    (final _, final _) => unawaited(notifier.load()),
  );
  return notifier;
});

/// The currently-selected status filter tab on the ticket list — `null`
/// means "All". Applied on the server: changing it reloads the first page
/// (see [waiterTicketsProvider]).
final StateProvider<WaiterTicketStatus?> selectedTicketStatusProvider =
    StateProvider<WaiterTicketStatus?>((final Ref ref) => null);
