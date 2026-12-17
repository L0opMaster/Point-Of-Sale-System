/// Event type broadcast over `/ws/qr-orders` that this app cares about —
/// see `kitchen_ticket_events_client.dart` for the socket connection.
enum KitchenTicketEventType {
  /// Wire type `KITCHEN_TICKET_CREATED` — a new kitchen ticket was just
  /// created (status WAITING at this point), published by
  /// `KitchenTicketService#create` right after `SaleService#accept`
  /// transitions an order to ACCEPTED. This is the only event type this
  /// app currently reacts to.
  created,

  /// Wire type `KITCHEN_STATUS_CHANGED` — a ticket's status moved to
  /// COOKING/FINISHED/CANCELLED elsewhere (POS or another display). Not
  /// yet acted on by this app (COOKING/FINISHED handling is a later task)
  /// but parsed and kept distinct from [unknown] so that later work doesn't
  /// need to touch this enum.
  statusChanged,

  /// Every other event on the shared `/ws/qr-orders` feed (NEW_QR_ORDER,
  /// QR_ORDER_UPDATED, NEW_ORDER, ORDER_ACCEPTED, ...) — this app ignores
  /// these. Kept instead of throwing so an unrecognized future event type
  /// doesn't crash this app either.
  unknown,
}

KitchenTicketEventType _typeFromWire(final String? raw) {
  switch (raw) {
    case 'KITCHEN_TICKET_CREATED':
      return KitchenTicketEventType.created;
    case 'KITCHEN_STATUS_CHANGED':
      return KitchenTicketEventType.statusChanged;
    default:
      return KitchenTicketEventType.unknown;
  }
}

/// One `/ws/qr-orders` event, filtered/parsed for kitchen-ticket purposes.
///
/// This is a thin notification only — see `QrOrderBroadcastService
/// #broadcastKitchenEvent` on the backend: it carries ids and status but
/// not line items/table details beyond `tableNumber`. A [created] event's
/// [kitchenTicketId] is used to fetch the full ticket (table, order number,
/// items, quantities, modifiers) via `GET /api/pos/kitchen-tickets/{id}` —
/// see `kitchen_ticket_service.dart`.
class KitchenTicketEvent {
  const KitchenTicketEvent({
    required this.type,
    required this.kitchenTicketId,
    required this.saleId,
    required this.saleNumber,
    required this.tableNumber,
    required this.status,
    required this.timestamp,
  });

  factory KitchenTicketEvent.fromJson(final Map<String, dynamic> json) =>
      KitchenTicketEvent(
        type: _typeFromWire(json['type'] as String?),
        kitchenTicketId: (json['kitchenTicketId'] as num?)?.toInt() ?? 0,
        saleId: (json['saleId'] as num?)?.toInt() ?? 0,
        saleNumber: json['saleNumber'] as String? ?? '',
        tableNumber: json['tableNumber'] as String?,
        status: json['status'] as String?,
        // Wire value is UTC (Instant.toString()); .toLocal() so it's
        // meaningful if ever displayed — see qr_order_event.dart's
        // identical doc note for why plain tryParse alone isn't enough.
        timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '')
                ?.toLocal() ??
            DateTime.now(),
      );

  final KitchenTicketEventType type;
  final int kitchenTicketId;
  final int saleId;
  final String saleNumber;
  final String? tableNumber;

  /// WAITING/COOKING/FINISHED/CANCELLED — only meaningful for
  /// [KitchenTicketEventType.statusChanged], but always present on the wire.
  final String? status;
  final DateTime timestamp;

  /// A stable-enough identity for defensive dedupe of a replayed event
  /// after a dropped/reconnected socket — see `kitchen_tickets_provider.dart`.
  String get dedupeKey => '$kitchenTicketId|${timestamp.toIso8601String()}';
}
