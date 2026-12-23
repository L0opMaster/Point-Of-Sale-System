/// One line (product + quantity + modifiers) on a kitchen ticket, as
/// returned by `GET /api/pos/kitchen-tickets/{id}`. A snapshot taken when
/// the ticket was created — see `KitchenTicketLineResponse` on the backend.
class KitchenTicketLine {
  const KitchenTicketLine({
    required this.productNameEn,
    required this.productNameKm,
    required this.quantity,
    required this.modifierSummary,
    required this.note,
  });

  factory KitchenTicketLine.fromJson(final Map<String, dynamic> json) =>
      KitchenTicketLine(
        productNameEn: json['productNameEn'] as String? ?? '',
        productNameKm: json['productNameKm'] as String?,
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
        // Pre-flattened by the backend — there is no structured per-
        // modifier breakdown in this DTO, only this summary string.
        modifierSummary: json['modifierSummary'] as String?,
        note: json['note'] as String?,
      );

  final String productNameEn;
  final String? productNameKm;
  final double quantity;
  final String? modifierSummary;
  final String? note;
}

/// A kitchen ticket, as returned by `GET /api/pos/kitchen-tickets/{id}` —
/// see `KitchenTicketDtos.KitchenTicketResponse` on the backend.
class KitchenTicket {
  const KitchenTicket({
    required this.id,
    required this.saleNumber,
    required this.tableNumber,
    this.waitingNumber,
    this.storeId,
    this.storeName,
    required this.orderSource,
    required this.status,
    required this.createdAt,
    required this.lines,
  });

  factory KitchenTicket.fromJson(final Map<String, dynamic> json) =>
      KitchenTicket(
        id: (json['id'] as num?)?.toInt() ?? 0,
        saleNumber: json['saleNumber'] as String? ?? '',
        tableNumber: json['tableNumber'] as String?,
        waitingNumber: json['waitingNumber'] as String?,
        storeId: (json['storeId'] as num?)?.toInt(),
        storeName: json['storeName'] as String?,
        orderSource: json['orderSource'] as String?,
        status: json['status'] as String? ?? 'WAITING',
        createdAt: json['createdAt'] as String?,
        lines: (json['lines'] as List<dynamic>? ?? const [])
            .map((final line) =>
                KitchenTicketLine.fromJson(line as Map<String, dynamic>))
            .toList(),
      );

  final int id;
  final String saleNumber;

  /// Null for a takeaway/counter order with no table (see Sale.table).
  final String? tableNumber;

  /// Café waiting/queue number (e.g. "012") when applicable.
  final String? waitingNumber;
  final int? storeId;
  final String? storeName;

  /// "POS", "CUSTOMER", or "WAITER" — see Sale.orderSource.
  final String? orderSource;

  /// WAITING, COOKING, FINISHED, or CANCELLED. Never CUSTOMER_RECEIVED —
  /// this app never reads or sets that value (see KitchenTicketService's
  /// doc comment on the backend: the kitchen's own job ends at FINISHED).
  final String status;

  /// When the order entered the kitchen's queue — `KitchenTicket.createdAt`
  /// on the backend (ISO-8601, via `BaseEntity`'s auditing).
  final String? createdAt;
  final List<KitchenTicketLine> lines;

  /// Used to apply a `KITCHEN_STATUS_CHANGED` event locally without a
  /// re-fetch — that event carries only the new status, not updated lines
  /// (lines don't change on a status transition anyway, see
  /// `kitchen_tickets_provider.dart`).
  KitchenTicket copyWith({final String? status}) => KitchenTicket(
        id: id,
        saleNumber: saleNumber,
        tableNumber: tableNumber,
        waitingNumber: waitingNumber,
        storeId: storeId,
        storeName: storeName,
        orderSource: orderSource,
        status: status ?? this.status,
        createdAt: createdAt,
        lines: lines,
      );
}
