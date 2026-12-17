/// Read-only summary of a table's active dining session — just enough for
/// the table-selection screen to warn a waiter "this table already has an
/// open order" before they start a fresh cart for it, without pulling in
/// the POS app's full session/bill model (this app never pays or edits a
/// session, only submits new orders onto it via `POST
/// /api/pos/waiter-orders` — see `WaiterOrderService` on the backend).
/// Mirrors the relevant subset of the backend's
/// `DiningSessionDtos.DiningSessionResponse`.
class ActiveTableSession {
  const ActiveTableSession({
    required this.id,
    this.ticketNumber,
    required this.orderCount,
    required this.grandTotal,
    this.currency,
  });

  final int id;

  /// The table's stable ticket number for this session (e.g.
  /// "TK-2026-00007") — see the backend's `DocumentNumberUtil#ticketNumber`.
  final String? ticketNumber;

  /// How many orders (Sales) have been placed under this session so far —
  /// this is what tells the waiter "you'd be adding a 3rd order," not
  /// starting a fresh table.
  final int orderCount;

  /// The session's current combined open-bill total, 0 if nothing on it is
  /// billable yet (e.g. every order so far is still awaiting POS review).
  final double grandTotal;

  final String? currency;

  factory ActiveTableSession.fromJson(Map<String, dynamic> json) {
    final orders = json['orders'] as List<dynamic>? ?? const <dynamic>[];
    final openBill = json['openBill'] as Map<String, dynamic>?;
    return ActiveTableSession(
      id: (json['id'] as num).toInt(),
      ticketNumber: json['ticketNumber'] as String?,
      orderCount: orders.length,
      grandTotal: (openBill?['grandTotal'] as num?)?.toDouble() ?? 0,
      currency: openBill?['currency'] as String?,
    );
  }
}
