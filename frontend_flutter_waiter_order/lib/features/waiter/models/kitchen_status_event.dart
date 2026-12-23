/// Event type broadcast over `/ws/qr-orders` that this app cares about —
/// see `kitchen_status_events_client.dart` for the socket connection.
/// Ported from `frontend_flutter_displayscreen_kitchen`'s
/// `kitchen_ticket_event.dart` (originally this app only cared about
/// kitchen status, not the QR-order-specific events POS listens to; it now
/// doubles as this app's general staff-event parser for [catalogUpdated]
/// too, same shared channel POS uses).
enum KitchenStatusEventType {
  /// Wire type `KITCHEN_TICKET_CREATED` — a kitchen ticket was just
  /// created for an order this waiter (or another source) submitted;
  /// status is WAITING at this point.
  created,

  /// Wire type `KITCHEN_STATUS_CHANGED` — a ticket's status moved to
  /// COOKING/FINISHED/CANCELLED.
  statusChanged,

  /// Wire type `ORDER_ACCEPTED` — POS accepted a SUBMITTED order; when KDS
  /// is disabled no kitchen ticket is created, so this moves the waiter's
  /// view from SUBMITTED to ACCEPTED immediately.
  orderAccepted,

  /// Wire type `ORDER_REJECTED` — POS declined a SUBMITTED order this
  /// waiter placed (see `QrOrderBroadcastService#broadcastOrderRejected`
  /// on the backend). Unlike [created]/[statusChanged], this never becomes
  /// a kitchen ticket at all — the order was rejected before reaching the
  /// kitchen — so `order_kitchen_status_provider.dart` treats it as a
  /// synthetic `"REJECTED"` status for the sale rather than a real
  /// KitchenTicket status string.
  orderRejected,

  /// Wire type `CATALOG_UPDATED` — a modifier or product was
  /// created/updated/deleted/archived. Feeds `catalog_refresh_provider.dart`.
  catalogUpdated,

  /// Wire type `HELD_TICKETS_UPDATED` — an open order/table changed on POS
  /// (voided, moved, split, merged, or released).
  heldTicketsUpdated,

  /// Every other event on the shared `/ws/qr-orders` feed — ignored.
  unknown,
}

KitchenStatusEventType _typeFromWire(final String? raw) {
  switch (raw) {
    case 'KITCHEN_TICKET_CREATED':
      return KitchenStatusEventType.created;
    case 'KITCHEN_STATUS_CHANGED':
      return KitchenStatusEventType.statusChanged;
    case 'ORDER_ACCEPTED':
      return KitchenStatusEventType.orderAccepted;
    case 'ORDER_REJECTED':
      return KitchenStatusEventType.orderRejected;
    case 'CATALOG_UPDATED':
      return KitchenStatusEventType.catalogUpdated;
    case 'HELD_TICKETS_UPDATED':
      return KitchenStatusEventType.heldTicketsUpdated;
    default:
      return KitchenStatusEventType.unknown;
  }
}

/// One `/ws/qr-orders` event, filtered/parsed for kitchen-status purposes.
/// See `QrOrderBroadcastService#broadcastKitchenEvent` on the backend for
/// the exact wire shape — carries the sale id (what this app's screens key
/// on) and the backend's own status string, passed through verbatim.
class KitchenStatusEvent {
  const KitchenStatusEvent({
    required this.type,
    required this.saleId,
    required this.status,
    required this.timestamp,
  });

  factory KitchenStatusEvent.fromJson(final Map<String, dynamic> json) =>
      KitchenStatusEvent(
        type: _typeFromWire(json['type'] as String?),
        saleId: (json['saleId'] as num?)?.toInt() ?? 0,
        status: json['status'] as String?,
        timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '')
                ?.toLocal() ??
            DateTime.now(),
      );

  final KitchenStatusEventType type;
  final int saleId;

  /// WAITING/COOKING/FINISHED/CANCELLED — the backend's own KitchenTicket
  /// status string, unmodified.
  final String? status;
  final DateTime timestamp;

  /// A stable-enough identity for defensive dedupe of a replayed event
  /// after a dropped/reconnected socket.
  String get dedupeKey => '${type.name}|$saleId|${timestamp.toIso8601String()}';
}
