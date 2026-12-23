/// Event type broadcast over `/ws/qr-orders` (see
/// `qr_order_events_client.dart`) whenever a customer confirms a QR
/// self-order or adds items to one that's already open.
enum QrOrderEventType {
  /// A brand-new order was placed from a table's QR code.
  newOrder,

  /// An already-open QR order had items added to it.
  orderUpdated,

  /// The general "a new customer/waiter order arrived" event — backend
  /// wire type `NEW_ORDER`. Broadcast by QrOrderService alongside [newOrder]
  /// (never alone, today — a future Waiter-app order would fire only this
  /// one, no paired [newOrder]), so it's handled as a genuinely distinct
  /// case: it feeds `order_notifications_provider.dart`'s bell/badge
  /// instead of [QrOrderEventsNotifier]'s existing banner, to avoid two
  /// banners firing for one real order. See that provider's doc comment.
  orderNotification,

  /// A kitchen ticket was just created for an accepted order — backend wire
  /// type `KITCHEN_TICKET_CREATED`. [kitchenStatus] is `WAITING` on this
  /// event. Feeds `kitchen_ticket_status_provider.dart`.
  kitchenTicketCreated,

  /// A kitchen ticket's status changed (WAITING/COOKING/FINISHED/
  /// CANCELLED) — backend wire type `KITCHEN_STATUS_CHANGED`, published by
  /// the Kitchen Display app (or another POS terminal) via
  /// `KitchenTicketController`. [kitchenStatus] carries the new status.
  /// Feeds `kitchen_ticket_status_provider.dart`.
  kitchenStatusChanged,

  /// A modifier or product was created/updated/deleted/archived — backend
  /// wire type `CATALOG_UPDATED`, published by ModifierService/
  /// ProductService. Carries no sale/table fields (see
  /// `QrOrderEvent.fromJson`'s defaults for this event). Feeds
  /// `catalog_refresh_provider.dart`.
  catalogUpdated,

  /// A customer/waiter order was accepted on another terminal — backend wire
  /// type `ORDER_ACCEPTED`, published by `SaleService#accept`. Feeds
  /// `order_notifications_provider.dart` so other POS devices drop it from
  /// their pending-review notifications immediately.
  orderAccepted,

  /// A customer/waiter order was rejected on another terminal — backend wire
  /// type `ORDER_REJECTED`, published by `SaleService#reject`. Feeds
  /// `order_notifications_provider.dart` so other POS devices drop it from
  /// their pending-review notifications immediately.
  orderRejected,

  /// A held/open ticket was held, resumed, released, split, merged, moved,
  /// assigned, or voided on any terminal — backend wire type
  /// `HELD_TICKETS_UPDATED`. Triggers a clean refetch of `heldTicketProvider`.
  heldTicketsUpdated,

  /// Unrecognized `type` — kept instead of throwing so a future server-side
  /// event type doesn't crash older POS builds; callers should just ignore
  /// events of this type.
  unknown,
}

QrOrderEventType _typeFromWire(String? raw) {
  switch (raw) {
    case 'NEW_QR_ORDER':
      return QrOrderEventType.newOrder;
    case 'QR_ORDER_UPDATED':
      return QrOrderEventType.orderUpdated;
    case 'NEW_ORDER':
      return QrOrderEventType.orderNotification;
    case 'KITCHEN_TICKET_CREATED':
      return QrOrderEventType.kitchenTicketCreated;
    case 'KITCHEN_STATUS_CHANGED':
      return QrOrderEventType.kitchenStatusChanged;
    case 'CATALOG_UPDATED':
      return QrOrderEventType.catalogUpdated;
    case 'ORDER_ACCEPTED':
      return QrOrderEventType.orderAccepted;
    case 'ORDER_REJECTED':
      return QrOrderEventType.orderRejected;
    case 'HELD_TICKETS_UPDATED':
      return QrOrderEventType.heldTicketsUpdated;
    default:
      return QrOrderEventType.unknown;
  }
}

/// One `/ws/qr-orders` event — a customer confirmed a new order or added
/// items to an already-open one. See `qr_order_events_client.dart` for the
/// exact wire JSON shape this parses.
class QrOrderEvent {
  const QrOrderEvent({
    required this.type,
    required this.saleId,
    required this.saleNumber,
    required this.tableId,
    required this.tableNumber,
    this.section,
    this.orderSource,
    required this.itemCount,
    required this.deltaItemCount,
    required this.grandTotal,
    this.kitchenTicketId,
    this.kitchenStatus,
    required this.currency,
    required this.timestamp,
  });

  final QrOrderEventType type;
  final int saleId;
  final String saleNumber;
  final int tableId;
  final String tableNumber;
  final String? section;

  /// "CUSTOMER", "WAITER", or "POS" — see Sale.orderSource on the backend.
  /// Null on older wire payloads that predate this field (harmless — every
  /// consumer treats a null/unrecognized source as a generic fallback).
  final String? orderSource;

  /// Total items currently on the order (after this event).
  final int itemCount;

  /// Items added by THIS event — used for the "+N items" wording on
  /// [QrOrderEventType.orderUpdated] banners. Always present on the wire,
  /// but defaults to 0 if missing.
  final int deltaItemCount;
  final double grandTotal;
  final String currency;
  final DateTime timestamp;

  /// Only present on [QrOrderEventType.kitchenTicketCreated]/
  /// [QrOrderEventType.kitchenStatusChanged] — the KitchenTicket's own id
  /// (distinct from [saleId]). Null on every other event type.
  final int? kitchenTicketId;

  /// Only present on [QrOrderEventType.kitchenTicketCreated]/
  /// [QrOrderEventType.kitchenStatusChanged] — the exact status string the
  /// backend's KitchenTicket entity stores: `WAITING`, `COOKING`,
  /// `FINISHED`, or `CANCELLED` (see `KitchenTicketController` on the
  /// backend). Passed through verbatim, never translated to a POS-only
  /// status. Null on every other event type.
  final String? kitchenStatus;

  /// A stable identity for defensive dedupe of live + REST catch-up events
  /// after a dropped/reconnected socket (H-06): live WS NEW_ORDER stamps
  /// Instant.now() while REST pending-review stamps sale.createdAt, so
  /// keying new-order notifications by saleId prevents duplicate badges.
  String get dedupeKey {
    if (type == QrOrderEventType.orderNotification ||
        type == QrOrderEventType.newOrder ||
        type == QrOrderEventType.orderAccepted ||
        type == QrOrderEventType.orderRejected) {
      return '$saleId|${type.name}';
    }
    if (type == QrOrderEventType.kitchenStatusChanged) {
      return '$saleId|${type.name}|${kitchenStatus ?? ''}';
    }
    return '$saleId|${type.name}|${timestamp.toIso8601String()}';
  }

  factory QrOrderEvent.fromJson(Map<String, dynamic> json) {
    return QrOrderEvent(
      type: _typeFromWire(json['type'] as String?),
      saleId: (json['saleId'] as num?)?.toInt() ?? 0,
      saleNumber: json['saleNumber'] as String? ?? '',
      tableId: (json['tableId'] as num?)?.toInt() ?? 0,
      tableNumber: json['tableNumber'] as String? ?? '',
      section: json['section'] as String?,
      orderSource: json['orderSource'] as String?,
      itemCount: (json['itemCount'] as num?)?.toInt() ?? 0,
      deltaItemCount: (json['deltaItemCount'] as num?)?.toInt() ?? 0,
      grandTotal: (json['grandTotal'] as num?)?.toDouble() ?? 0.0,
      currency: json['currency'] as String? ?? 'KHR',
      kitchenTicketId: (json['kitchenTicketId'] as num?)?.toInt(),
      kitchenStatus: json['status'] as String?,
      // .toLocal(): the wire value is UTC (Instant.toString(), always
      // trailing 'Z' — see receipt_date_format.dart's parseBackendTimestamp
      // doc comment for the same conversion, done once there for the same
      // reason). DateTime.tryParse alone marks the result isUtc == true but
      // does NOT convert .hour/.minute — this field was never actually
      // rendered to a user before order_notifications_provider.dart, so the
      // missing conversion was latent until now.
      timestamp:
          DateTime.tryParse(json['timestamp'] as String? ?? '')?.toLocal() ??
              DateTime.now(),
    );
  }
}
