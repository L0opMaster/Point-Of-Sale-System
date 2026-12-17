/// One line item on a [WaiterTicket] — either a snapshot of a kitchen
/// ticket line (`KitchenTicketDtos.KitchenTicketLineResponse`, once the
/// order has been accepted) or, for a still-`SUBMITTED` order with no
/// kitchen ticket yet, a plain sale line (`SaleDtos.SaleLineResponse`) —
/// both shapes carry the same fields needed here.
class WaiterTicketLine {
  const WaiterTicketLine({
    required this.productNameEn,
    required this.productNameKm,
    required this.quantity,
    required this.modifierSummary,
    required this.note,
  });

  factory WaiterTicketLine.fromJson(final Map<String, dynamic> json) =>
      WaiterTicketLine(
        productNameEn: json['productNameEn'] as String? ?? '',
        productNameKm: json['productNameKm'] as String?,
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
        modifierSummary: json['modifierSummary'] as String?,
        note: json['note'] as String?,
      );

  final String productNameEn;
  final String? productNameKm;
  final double quantity;
  final String? modifierSummary;
  final String? note;
}

/// The waiter-facing lifecycle, unified across `Sale.acceptanceStatus`
/// (SUBMITTED/ACCEPTED, before a kitchen ticket exists) and
/// `KitchenTicket.status` (WAITING/COOKING/FINISHED/CUSTOMER_RECEIVED,
/// once it does) — see `WaiterTicketService` for exactly how the two
/// backend sources are combined into this one list.
enum WaiterTicketStatus {
  submitted,
  accepted,
  waiting,
  cooking,
  finished,
  customerReceived,
  unknown,
}

WaiterTicketStatus waiterTicketStatusFromWire(final String? status) {
  switch (status) {
    case 'SUBMITTED':
      return WaiterTicketStatus.submitted;
    case 'ACCEPTED':
      return WaiterTicketStatus.accepted;
    case 'WAITING':
      return WaiterTicketStatus.waiting;
    case 'COOKING':
      return WaiterTicketStatus.cooking;
    case 'FINISHED':
      return WaiterTicketStatus.finished;
    case 'CUSTOMER_RECEIVED':
      return WaiterTicketStatus.customerReceived;
    default:
      return WaiterTicketStatus.unknown;
  }
}

/// One row on the waiter's order-ticket list — a single order (Sale),
/// wherever it currently is in the submitted -> accepted -> waiting ->
/// cooking -> finished -> customer-received pipeline. [kitchenTicketId] is
/// null exactly when [status] is `submitted`/`accepted` (no kitchen ticket
/// has been created for it yet) — that's also what gates the
/// "Customer Received" action, which needs a kitchen ticket id to call.
class WaiterTicket {
  const WaiterTicket({
    required this.kitchenTicketId,
    required this.saleId,
    required this.saleNumber,
    required this.tableNumber,
    required this.orderSource,
    required this.status,
    required this.time,
    required this.lines,
  });

  /// From `GET /api/pos/kitchen-tickets` — an order already accepted into
  /// the kitchen's flow.
  factory WaiterTicket.fromKitchenTicketJson(final Map<String, dynamic> json) =>
      WaiterTicket(
        kitchenTicketId: (json['id'] as num).toInt(),
        saleId: (json['saleId'] as num).toInt(),
        saleNumber: json['saleNumber'] as String? ?? '',
        tableNumber: json['tableNumber'] as String?,
        orderSource: json['orderSource'] as String? ?? 'POS',
        status: waiterTicketStatusFromWire(json['status'] as String?),
        time: json['createdAt'] as String?,
        lines: (json['lines'] as List<dynamic>? ?? const [])
            .map((final l) => WaiterTicketLine.fromJson(l as Map<String, dynamic>))
            .toList(),
      );

  /// From `GET /api/pos/sales` — an order still `SUBMITTED`/`ACCEPTED`
  /// with no kitchen ticket yet (see `WaiterTicketService.listAwaitingKitchen`).
  factory WaiterTicket.fromSaleJson(final Map<String, dynamic> json) =>
      WaiterTicket(
        kitchenTicketId: null,
        saleId: (json['id'] as num).toInt(),
        saleNumber: json['invoiceNumber'] as String? ?? '',
        tableNumber: json['tableNumber'] as String?,
        orderSource: json['orderSource'] as String? ?? 'POS',
        status: waiterTicketStatusFromWire(json['acceptanceStatus'] as String?),
        time: json['createdAt'] as String?,
        lines: (json['lines'] as List<dynamic>? ?? const [])
            .map((final l) => WaiterTicketLine.fromJson(l as Map<String, dynamic>))
            .toList(),
      );

  final int? kitchenTicketId;
  final int saleId;
  final String saleNumber;
  final String? tableNumber;
  final String orderSource;
  final WaiterTicketStatus status;
  final String? time;
  final List<WaiterTicketLine> lines;

  WaiterTicket copyWith({final WaiterTicketStatus? status}) => WaiterTicket(
        kitchenTicketId: kitchenTicketId,
        saleId: saleId,
        saleNumber: saleNumber,
        tableNumber: tableNumber,
        orderSource: orderSource,
        status: status ?? this.status,
        time: time,
        lines: lines,
      );
}
