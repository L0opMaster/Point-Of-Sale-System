import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../models/kitchen_ticket.dart';
import '../models/kitchen_ticket_event.dart';
import '../services/kitchen_ticket_service.dart';
import '../services/kitchen_ticket_events_client.dart';
import 'kitchen_ticket_events_provider.dart';

/// Holds kitchen tickets for this display's board, and lets it move one
/// from WAITING to COOKING, or COOKING to FINISHED.
///
/// A ticket is added either live, on `KITCHEN_TICKET_CREATED` (status
/// WAITING at that point — see `QrOrderBroadcastService#broadcastKitchenEvent`),
/// or via [_fetchMissedTickets]'s catch-up fetch (`GET
/// /api/pos/kitchen-tickets?status=WAITING&status=COOKING`) run every time
/// the socket (re)connects — without that, a ticket created while this
/// display was closed or disconnected would never fire that event for it
/// and would simply never appear, full stop, since there was previously no
/// other way for this app to learn about it. Printing is manual only (the
/// "Print Ticket" button on each card, see `kitchen_display_screen.dart`) —
/// no ticket is ever printed automatically just by arriving here. FINISHED
/// tickets are deliberately never backfilled this way — once done, an old
/// one reappearing on a freshly (re)started display would just be clutter,
/// not something still needing attention. Once tracked, a ticket's status
/// is kept in sync two ways: locally, right after this display's own
/// [startCooking]/[finish] call succeeds, and via `KITCHEN_STATUS_CHANGED`
/// events (which also covers another kitchen display terminal, or a future
/// POS/Waiter action, moving the same ticket). CANCELLED handling is a
/// later task — a ticket that reaches it is simply left wherever it was.
class KitchenTicketsNotifier extends StateNotifier<List<KitchenTicket>> {
  KitchenTicketsNotifier(this._ref) : super(const []) {
    _eventsSubscription = _ref
        .read(kitchenTicketEventsProvider.notifier)
        .events
        .listen(_handleEvent);
    _ref.listen<KitchenTicketEventsConnectionState>(kitchenTicketEventsProvider,
        (final previous, final next) {
      if (next == KitchenTicketEventsConnectionState.connected) {
        unawaited(_fetchMissedTickets());
      }
    }, fireImmediately: true);
    _ref.listen<bool>(isAuthenticatedProvider, (final previous, final isAuth) {
      if (!isAuth) {
        _seenKeys.clear();
        state = const [];
      }
    });
  }

  final Ref _ref;
  StreamSubscription<KitchenTicketEvent>? _eventsSubscription;

  /// Defensive replay guard: the server never intentionally sends the same
  /// logical event twice, but a dropped/reconnected socket could in theory
  /// replay one — same bounded-queue approach as the POS app's
  /// `qr_order_events_provider.dart`. Also naturally absorbs the
  /// `KITCHEN_STATUS_CHANGED` echo of this display's own [startCooking]
  /// call (applying the same status twice is harmless, but there's no
  /// reason to do the work twice).
  static const int _maxSeenKeys = 50;
  final Queue<String> _seenKeys = Queue<String>();

  Future<void> _handleEvent(final KitchenTicketEvent event) async {
    switch (event.type) {
      case KitchenTicketEventType.created:
        await _handleCreated(event);
      case KitchenTicketEventType.statusChanged:
        _handleStatusChanged(event);
      case KitchenTicketEventType.unknown:
        break;
    }
  }

  Future<void> _handleCreated(final KitchenTicketEvent event) async {
    if (!_markSeen(event)) return;
    if (state.any((final ticket) => ticket.id == event.kitchenTicketId)) {
      return;
    }

    try {
      final ticket = await _ref
          .read(kitchenTicketServiceProvider)
          .getById(event.kitchenTicketId);
      if (!mounted) return;
      if (state.any((final existing) => existing.id == ticket.id)) {
        return;
      }
      state = [...state, ticket];
    } catch (error) {
      debugPrint('Failed to fetch kitchen ticket ${event.kitchenTicketId}: '
          '$error');
    }
  }

  /// Manual or reconnect catch-up fetch: adds missing WAITING/COOKING tickets
  /// and reconciles status changes for already-tracked tickets.
  Future<void> refresh() => _fetchMissedTickets();

  Future<void> _fetchMissedTickets() async {
    try {
      final tickets = await _ref
          .read(kitchenTicketServiceProvider)
          .list(status: const ['WAITING', 'COOKING']);
      if (!mounted) return;
      final byId = <int, KitchenTicket>{
        for (final t in tickets) t.id: t,
      };
      final List<KitchenTicket> updated = [];
      for (final existing in state) {
        final serverVersion = byId.remove(existing.id);
        if (serverVersion != null) {
          updated.add(serverVersion);
        } else if (existing.status == 'FINISHED') {
          updated.add(existing);
        }
      }
      updated.addAll(byId.values);
      state = updated;
    } catch (error) {
      debugPrint('Failed to fetch missed kitchen tickets: $error');
    }
  }

  void _handleStatusChanged(final KitchenTicketEvent event) {
    if (!_markSeen(event)) return;
    final status = event.status;
    if (status == null) return;
    _applyStatus(event.kitchenTicketId, status);
  }

  bool _markSeen(final KitchenTicketEvent event) {
    if (_seenKeys.contains(event.dedupeKey)) return false;
    _seenKeys.addLast(event.dedupeKey);
    if (_seenKeys.length > _maxSeenKeys) _seenKeys.removeFirst();
    return true;
  }

  void _applyStatus(final int kitchenTicketId, final String status) {
    if (!state.any((final ticket) => ticket.id == kitchenTicketId)) {
      // Not tracked this session (e.g. created before this display
      // connected) — nothing local to update.
      return;
    }
    if (status == 'CANCELLED') {
      final cancelled = state.where((t) => t.id == kitchenTicketId).firstOrNull;
      if (cancelled != null) {
        _ref.read(lastCancelledTicketProvider.notifier).state = cancelled;
      }
    }
    state = [
      for (final ticket in state)
        if (ticket.id == kitchenTicketId)
          ticket.copyWith(status: status)
        else
          ticket,
    ];
  }

  /// Moves [kitchenTicketId] from WAITING to COOKING: calls
  /// `POST /api/pos/kitchen-tickets/{id}/start-cooking` (which persists the
  /// new status on the backend and broadcasts `KITCHEN_STATUS_CHANGED`),
  /// then applies the returned status locally immediately rather than
  /// waiting for that broadcast to round-trip back to this same
  /// connection. Rethrows on failure so the calling widget can show an
  /// error instead of silently leaving the ticket in WAITING.
  Future<void> startCooking(final int kitchenTicketId) async {
    final updated = await _ref
        .read(kitchenTicketServiceProvider)
        .startCooking(kitchenTicketId);
    if (!mounted) return;
    _applyStatus(updated.id, updated.status);
  }

  /// Moves [kitchenTicketId] from COOKING to FINISHED — same shape as
  /// [startCooking]. The backend rejects (and this rethrows) an attempt to
  /// finish a ticket that isn't currently COOKING; this app also never
  /// offers the action outside the COOKING column in the first place, see
  /// `kitchen_status_column.dart`.
  Future<void> finish(final int kitchenTicketId) async {
    final updated =
        await _ref.read(kitchenTicketServiceProvider).finish(kitchenTicketId);
    if (!mounted) return;
    _applyStatus(updated.id, updated.status);
  }

  @override
  void dispose() {
    unawaited(_eventsSubscription?.cancel());
    super.dispose();
  }
}

final StateNotifierProvider<KitchenTicketsNotifier, List<KitchenTicket>>
    kitchenTicketsProvider =
    StateNotifierProvider<KitchenTicketsNotifier, List<KitchenTicket>>(
        (final Ref ref) => KitchenTicketsNotifier(ref));

/// Emits the most recently cancelled ticket so the board can alert kitchen staff.
final StateProvider<KitchenTicket?> lastCancelledTicketProvider =
    StateProvider<KitchenTicket?>((final Ref ref) => null);

/// Tickets currently in WAITING, oldest-received first.
final Provider<List<KitchenTicket>> waitingTicketsProvider =
    Provider<List<KitchenTicket>>((final Ref ref) => ref
        .watch(kitchenTicketsProvider)
        .where((final ticket) => ticket.status == 'WAITING')
        .toList());

/// Tickets currently in COOKING, oldest-received first.
final Provider<List<KitchenTicket>> cookingTicketsProvider =
    Provider<List<KitchenTicket>>((final Ref ref) => ref
        .watch(kitchenTicketsProvider)
        .where((final ticket) => ticket.status == 'COOKING')
        .toList());

/// Tickets currently in FINISHED, oldest-received first.
final Provider<List<KitchenTicket>> finishedTicketsProvider =
    Provider<List<KitchenTicket>>((final Ref ref) => ref
        .watch(kitchenTicketsProvider)
        .where((final ticket) => ticket.status == 'FINISHED')
        .toList());
