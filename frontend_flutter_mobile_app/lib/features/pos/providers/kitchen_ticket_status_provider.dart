import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/qr_order_event.dart';
import '../services/sale_service.dart';
import 'qr_order_events_provider.dart';

/// Live kitchen-ticket status per sale — `WAITING`/`COOKING`/`FINISHED`/
/// `CANCELLED`, keyed by `Sale.id`. Always the backend's own KitchenTicket
/// status string (see `KitchenTicketController`/`KitchenTicketService` on
/// the backend), never a POS-only status invented here.
///
/// Fed two ways:
///  - live: `KITCHEN_TICKET_CREATED`/`KITCHEN_STATUS_CHANGED` events on the
///    already-open `/ws/qr-orders` connection (reuses
///    `qr_order_events_provider.dart`'s single connection — no second
///    socket) — this is how a status set by the Kitchen Display app (or
///    another POS terminal) reaches this session immediately.
///  - on demand: [ensureLoaded] calls `GET /api/pos/sales/{id}/kitchen-
///    ticket` once per sale id, for a ticket that already existed (in
///    whatever status) before this POS session connected, so the live feed
///    never announced it.
///
/// Works the same for customer and waiter orders — both go through
/// `SaleService#accept` -> `KitchenTicketService#create` on the backend
/// (see `Sale.orderSource`), and this class keys purely by sale id, with
/// no source-specific branching.
class KitchenTicketStatusNotifier extends StateNotifier<Map<int, String>> {
  KitchenTicketStatusNotifier(this._ref) : super(const {}) {
    _eventsSubscription = _ref
        .read(qrOrderEventsProvider.notifier)
        .events
        .listen(_handleEvent);
  }

  final Ref _ref;
  StreamSubscription<QrOrderEvent>? _eventsSubscription;

  /// Sale ids already resolved this session (from a live event or a
  /// completed [ensureLoaded] call) — including ones with no kitchen
  /// ticket at all (`null` status), so [ensureLoaded] doesn't repeat a
  /// network call for a sale that will never have one.
  final Set<int> _checkedSaleIds = {};

  void _handleEvent(QrOrderEvent event) {
    if (event.type != QrOrderEventType.kitchenTicketCreated &&
        event.type != QrOrderEventType.kitchenStatusChanged) {
      return;
    }
    final status = event.kitchenStatus;
    if (status == null) return;
    _checkedSaleIds.add(event.saleId);
    state = {...state, event.saleId: status};
  }

  /// Bootstraps [saleId]'s kitchen status from the backend if this session
  /// doesn't already know it. Safe to call repeatedly (e.g. once per Held
  /// Tickets list rebuild) — a no-op after the first successful check.
  Future<void> ensureLoaded(int saleId) async {
    if (_checkedSaleIds.contains(saleId)) return;
    _checkedSaleIds.add(saleId);
    try {
      final status = await _ref
          .read(saleServiceProvider)
          .getKitchenTicketStatus(saleId);
      if (status == null || !mounted) return;
      state = {...state, saleId: status};
    } catch (e) {
      // Leave saleId out of `state` (no chip shown) and out of
      // `_checkedSaleIds` isn't necessary either way — a network hiccup
      // here shouldn't crash Held Tickets, and a later rebuild will retry
      // it via the same `_checkedSaleIds` guard... except that guard
      // already marked it checked above; that's intentional: repeatedly
      // retrying a failing lookup on every rebuild would hammer the
      // backend for one persistently-erroring sale.
      debugPrint('Kitchen ticket status lookup failed for sale $saleId: $e');
    }
  }

  @override
  void dispose() {
    unawaited(_eventsSubscription?.cancel());
    super.dispose();
  }
}

final StateNotifierProvider<KitchenTicketStatusNotifier, Map<int, String>>
kitchenTicketStatusProvider =
    StateNotifierProvider<KitchenTicketStatusNotifier, Map<int, String>>(
      (ref) => KitchenTicketStatusNotifier(ref),
    );
