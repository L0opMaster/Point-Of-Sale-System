import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../models/kitchen_status_event.dart';
import '../models/waiter_ticket.dart';
import '../services/kitchen_status_events_client.dart';
import '../services/waiter_order_service.dart';
import '../services/waiter_ticket_service.dart';
import 'kitchen_status_events_provider.dart';

/// Live kitchen-ticket status per sale — `WAITING`/`COOKING`/`FINISHED`/
/// `CANCELLED`, keyed by `Sale.id`. Always the backend's own KitchenTicket
/// status string (see `KitchenTicketController`/`KitchenTicketService` on
/// the backend), never a status invented by this app — same rule and same
/// shape as `frontend-flutter-pos`'s `kitchen_ticket_status_provider.dart`.
/// The one exception is `"REJECTED"` (see [_handleEvent]'s `orderRejected`
/// branch) — there is no KitchenTicket at all for a rejected order, so this
/// app synthesizes that one string itself purely so `order_status_screen.dart`
/// can render it through the same status-badge code path as a real status.
///
/// Fed two ways:
///  - live: `KITCHEN_TICKET_CREATED`/`KITCHEN_STATUS_CHANGED`/
///    `ORDER_REJECTED` events on the already-open `/ws/qr-orders`
///    connection — this is how a status set by the Kitchen Display app (or
///    a reject decision made in POS) reaches this session immediately,
///    moving an order through WAITING -> COOKING -> FINISHED (or straight
///    to REJECTED) without this app ever calling any status-changing
///    endpoint itself.
///  - on demand: [ensureLoaded] calls `GET /api/pos/sales/{id}/kitchen-
///    ticket` once per sale id, for a ticket that already existed (in
///    whatever status) before this app connected or before the order was
///    submitted this session.
class OrderKitchenStatusNotifier extends StateNotifier<Map<int, String>> {
  OrderKitchenStatusNotifier(this._ref) : super(const {}) {
    _eventsSubscription = _ref
        .read(kitchenStatusEventsProvider.notifier)
        .events
        .listen(_handleEvent);
    _ref.listen<KitchenStatusEventsConnectionState>(
      kitchenStatusEventsProvider,
      (final prev, final next) {
        if (next == KitchenStatusEventsConnectionState.connected &&
            prev != KitchenStatusEventsConnectionState.connected) {
          unawaited(_refreshTrackedActive());
        }
      },
    );
    _ref.listen<bool>(isAuthenticatedProvider, (final prev, final isAuth) {
      if (!isAuth) {
        _checkedSaleIds.clear();
        state = const {};
      }
    });
  }

  final Ref _ref;
  StreamSubscription<KitchenStatusEvent>? _eventsSubscription;
  final Set<int> _checkedSaleIds = {};

  void _handleEvent(final KitchenStatusEvent event) {
    if (event.type == KitchenStatusEventType.orderRejected) {
      // No KitchenTicket exists for a rejected order — see this class's
      // doc comment — so there's no `event.status` to read; the rejection
      // itself is the whole signal.
      _checkedSaleIds.add(event.saleId);
      state = {...state, event.saleId: 'REJECTED'};
      return;
    }
    if (event.type == KitchenStatusEventType.orderAccepted) {
      _checkedSaleIds.add(event.saleId);
      final current = state[event.saleId];
      if (current == null || current == 'SUBMITTED') {
        state = {...state, event.saleId: 'ACCEPTED'};
      }
      return;
    }
    if (event.type == KitchenStatusEventType.heldTicketsUpdated) {
      unawaited(_refreshTrackedActive());
      return;
    }
    if (event.type != KitchenStatusEventType.created &&
        event.type != KitchenStatusEventType.statusChanged) {
      return;
    }
    final status = event.status;
    if (status == null) return;
    _checkedSaleIds.add(event.saleId);
    state = {...state, event.saleId: status};
  }

  Future<String?> _resolveStatusForSale(final int saleId) async {
    final kitchenStatus =
        await _ref.read(waiterOrderServiceProvider).getKitchenStatus(saleId);
    if (kitchenStatus != null) return kitchenStatus;
    try {
      final awaiting =
          await _ref.read(waiterTicketServiceProvider).listAwaitingKitchen();
      for (final ticket in awaiting) {
        if (ticket.saleId == saleId) {
          switch (ticket.status) {
            case WaiterTicketStatus.accepted:
              return 'ACCEPTED';
            case WaiterTicketStatus.submitted:
              return 'SUBMITTED';
            default:
              return null;
          }
        }
      }
    } catch (_) {
      // Best-effort fallback when no kitchen ticket exists yet.
    }
    return null;
  }

  Future<void> _refreshTrackedActive() async {
    const terminal = {'FINISHED', 'CANCELLED', 'REJECTED', 'CUSTOMER_RECEIVED'};
    final activeIds = [
      for (final saleId in _checkedSaleIds)
        if (!terminal.contains(state[saleId])) saleId,
    ];
    for (final saleId in activeIds) {
      if (!mounted) return;
      try {
        final status = await _resolveStatusForSale(saleId);
        if (status != null && mounted) {
          state = {...state, saleId: status};
        }
      } catch (e) {
        debugPrint('Kitchen status reconnect refresh failed for sale $saleId: $e');
      }
    }
  }

  /// Bootstraps [saleId]'s kitchen status from the backend if this session
  /// doesn't already know it. Safe to call repeatedly — a no-op after the
  /// first successful/failed check.
  Future<void> ensureLoaded(final int saleId) async {
    if (_checkedSaleIds.contains(saleId)) return;
    _checkedSaleIds.add(saleId);
    try {
      final status = await _resolveStatusForSale(saleId);
      if (status == null || !mounted) return;
      state = {...state, saleId: status};
    } catch (e) {
      _checkedSaleIds.remove(saleId);
      debugPrint('Kitchen status lookup failed for sale $saleId: $e');
    }
  }

  @override
  void dispose() {
    unawaited(_eventsSubscription?.cancel());
    super.dispose();
  }
}

final StateNotifierProvider<OrderKitchenStatusNotifier, Map<int, String>>
    orderKitchenStatusProvider =
    StateNotifierProvider<OrderKitchenStatusNotifier, Map<int, String>>(
        (final Ref ref) => OrderKitchenStatusNotifier(ref));
