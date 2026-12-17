/// Read-model mirror of the backend's `DiningSessionDtos` (see
/// `DiningSessionController`/`DiningSessionService` on the backend) — the
/// "one table, many orders, one open tab" grouping:
///
/// ```
/// Table 1
/// ├─ Order #101
/// ├─ Order #102
/// └─ Order #103
///    ↓
/// One DiningSession
///    ↓
/// One openBill
/// ```
///
/// These models are purely additive: they describe how to interpret
/// `GET /api/pos/dining-sessions/open`, `GET /api/pos/dining-sessions/{id}`,
/// and the response bodies of the session-level `POST .../pay` and
/// `POST .../credit` endpoints ([SessionBillReceipt]/[SessionCreditReceipt]
/// below). They never merge, split, or otherwise mutate the underlying
/// Sales — [DiningSession.orders] keeps every order (Sale) as its own entry
/// (own `saleId`/`saleNumber`/status),
/// exactly like Kitchen still sees one kitchen ticket per Sale regardless
/// of which session it belongs to.
library;

/// One line item on a session's combined open bill — still tagged with the
/// Sale it came from (`saleId`/`saleNumber`), so combining several orders'
/// items into one bill never loses which order an item belongs to. Mirrors
/// `DiningSessionDtos.BillItem`.
class DiningSessionBillItem {
  const DiningSessionBillItem({
    required this.saleId,
    this.saleNumber,
    this.orderSource,
    this.productId,
    this.productNameEn,
    required this.quantity,
    required this.unitPrice,
    required this.lineTotal,
    this.modifierSummary,
    this.note,
  });

  final int? saleId;
  final String? saleNumber;

  /// "POS", "CUSTOMER" (QR self-order), or "WAITER" — see the backend's
  /// `Sale.orderSource` / `DiningSessionDtos.BillItem.orderSource`. Carried
  /// through on every bill/receipt this item appears on, including a
  /// combined multi-table payment, so which channel an order came in
  /// through is never lost even when several tables settle together.
  final String? orderSource;

  final int? productId;
  final String? productNameEn;
  final double quantity;
  final double unitPrice;
  final double lineTotal;

  /// Human-readable modifier summary for this line, e.g. "Sugar Level: 50%"
  /// — null when the line has no modifiers. Mirrors `SaleLine.modifierSummary`
  /// via `DiningSessionDtos.BillItem.modifierSummary`.
  final String? modifierSummary;

  final String? note;

  factory DiningSessionBillItem.fromJson(Map<String, dynamic> json) =>
      DiningSessionBillItem(
        saleId: (json['saleId'] as num?)?.toInt(),
        saleNumber: json['saleNumber'] as String?,
        orderSource: json['orderSource'] as String?,
        productId: (json['productId'] as num?)?.toInt(),
        productNameEn: json['productNameEn'] as String?,
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
        unitPrice: (json['unitPrice'] as num?)?.toDouble() ?? 0,
        lineTotal: (json['lineTotal'] as num?)?.toDouble() ?? 0,
        modifierSummary: json['modifierSummary'] as String?,
        note: json['note'] as String?,
      );
}

/// One order's own slice of a bill/receipt — its items plus its own
/// subtotal/discount/tax/total, exactly as that Sale itself carries them.
/// Mirrors `DiningSessionDtos.BillTicketSummary`. [discountAmount] can't be
/// reconstructed from [DiningSessionBillItem.lineTotal] sums (an
/// invoice-level discount is subtracted after the lines, not baked into any
/// one line), so this always comes from the backend, never derived here.
class BillTicketSummary {
  const BillTicketSummary({
    this.saleId,
    this.saleNumber,
    required this.items,
    required this.subtotal,
    required this.discountAmount,
    required this.taxAmount,
    required this.grandTotal,
  });

  final int? saleId;
  final String? saleNumber;
  final List<DiningSessionBillItem> items;
  final double subtotal;
  final double discountAmount;
  final double taxAmount;
  final double grandTotal;

  factory BillTicketSummary.fromJson(Map<String, dynamic> json) =>
      BillTicketSummary(
        saleId: (json['saleId'] as num?)?.toInt(),
        saleNumber: json['saleNumber'] as String?,
        items: (json['items'] as List<dynamic>? ?? const <dynamic>[])
            .map(
              (dynamic e) =>
                  DiningSessionBillItem.fromJson(e as Map<String, dynamic>),
            )
            .toList(),
        subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0,
        discountAmount: (json['discountAmount'] as num?)?.toDouble() ?? 0,
        taxAmount: (json['taxAmount'] as num?)?.toDouble() ?? 0,
        grandTotal: (json['grandTotal'] as num?)?.toDouble() ?? 0,
      );
}

List<BillTicketSummary> _ticketsFromJson(Map<String, dynamic> json) =>
    (json['tickets'] as List<dynamic>? ?? const <dynamic>[])
        .map(
          (dynamic e) => BillTicketSummary.fromJson(e as Map<String, dynamic>),
        )
        .toList();

/// "Table 5 has orders 101/102/103, and they all owe one combined bill" —
/// every unpaid+accepted order (Sale) in the session, combined into one
/// aggregate. Mirrors `DiningSessionDtos.OpenBill`. This is a read-side
/// aggregation only: it never changes the underlying Sales, which stay
/// exactly as many rows as there are orders.
class DiningSessionOpenBill {
  const DiningSessionOpenBill({
    required this.items,
    required this.tickets,
    required this.subtotal,
    this.discountAmount = 0,
    required this.taxAmount,
    required this.grandTotal,
    required this.paidAmount,
    required this.balanceDue,
    this.currency,
    this.customerId,
    this.customerName,
    this.customerLoyaltyPoints,
  });

  final List<DiningSessionBillItem> items;

  /// The same [items], grouped one entry per order — see
  /// [BillTicketSummary]. Empty (not null) when the backend omitted it.
  final List<BillTicketSummary> tickets;
  final double subtotal;

  /// Everything taken off before tax — every ticket's own discount — so
  /// `subtotal - discountAmount + taxAmount = grandTotal`. 0 from a backend
  /// that doesn't send it.
  final double discountAmount;
  final double taxAmount;
  final double grandTotal;
  final double paidAmount;
  final double balanceDue;
  final String? currency;

  /// The customer already attached to one of this session's billable
  /// orders, if any — null for a walk-in table with no customer on any
  /// order yet. Mirrors `DiningSessionDtos.OpenBill#customerId`. Used to
  /// carry the customer into a new ticket started on this same table (see
  /// `DiningSessionTicketCard._startNewOrder`) and into the session-level
  /// "Pay Bill" screen so loyalty redemption works there too.
  final int? customerId;
  final String? customerName;
  final int? customerLoyaltyPoints;

  factory DiningSessionOpenBill.fromJson(Map<String, dynamic> json) =>
      DiningSessionOpenBill(
        items: (json['items'] as List<dynamic>? ?? const <dynamic>[])
            .map(
              (dynamic e) =>
                  DiningSessionBillItem.fromJson(e as Map<String, dynamic>),
            )
            .toList(),
        tickets: _ticketsFromJson(json),
        subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0,
        discountAmount: (json['discountAmount'] as num?)?.toDouble() ?? 0,
        taxAmount: (json['taxAmount'] as num?)?.toDouble() ?? 0,
        grandTotal: (json['grandTotal'] as num?)?.toDouble() ?? 0,
        paidAmount: (json['paidAmount'] as num?)?.toDouble() ?? 0,
        balanceDue: (json['balanceDue'] as num?)?.toDouble() ?? 0,
        currency: json['currency'] as String?,
        customerId: (json['customerId'] as num?)?.toInt(),
        customerName: json['customerName'] as String?,
        customerLoyaltyPoints: (json['customerLoyaltyPoints'] as num?)?.toInt(),
      );
}

/// One order (Sale) placed under a dining session — full history entry,
/// regardless of status (HOLD, PAID, CREDIT, VOID, ...). Mirrors
/// `DiningSessionDtos.OrderSummary`. This is the "#101"/"#102"/"#103" in
/// the class doc comment above — each stays its own Sale, own kitchen
/// ticket, own acceptance workflow; this model never merges them.
class DiningSessionOrderSummary {
  const DiningSessionOrderSummary({
    required this.saleId,
    this.saleNumber,
    required this.status,
    this.orderSource,
    required this.grandTotal,
    this.createdAt,
    this.sentToKitchen = false,
    this.acceptanceStatus,
  });

  final int saleId;
  final String? saleNumber;

  /// Sale.status — HOLD, IN_PROGRESS, PAID, CREDIT, VOID, ...
  final String status;

  /// "POS", "CUSTOMER", or "WAITER" — see backend `Sale.orderSource`.
  final String? orderSource;

  final double grandTotal;
  final String? createdAt;

  /// True once this order has a kitchen ticket — see backend
  /// `KitchenTicketRepository.existsBySaleId`. False means this order is
  /// still new/unsent and should be picked up by the session's
  /// "Send to Kitchen" action.
  final bool sentToKitchen;

  /// Staff review of a customer/waiter-submitted order — `"SUBMITTED"`,
  /// `"ACCEPTED"`, `"REJECTED"`, or null. Orthogonal to [status] — see
  /// backend `Sale.acceptanceStatus`'s doc comment.
  final String? acceptanceStatus;

  /// Whether a cashier declined this order after a customer/waiter
  /// submitted it — see [acceptanceStatus].
  bool get isRejected => acceptanceStatus == 'REJECTED';

  factory DiningSessionOrderSummary.fromJson(Map<String, dynamic> json) =>
      DiningSessionOrderSummary(
        saleId: (json['saleId'] as num).toInt(),
        saleNumber: json['saleNumber'] as String?,
        status: json['status'] as String? ?? '',
        orderSource: json['orderSource'] as String?,
        grandTotal: (json['grandTotal'] as num?)?.toDouble() ?? 0,
        createdAt: json['createdAt'] as String?,
        sentToKitchen: json['sentToKitchen'] as bool? ?? false,
        acceptanceStatus: json['acceptanceStatus'] as String?,
      );
}

/// A table's dining session — the "one table, one open tab" grouping.
/// Mirrors `DiningSessionDtos.DiningSessionResponse`, returned by
/// `GET /api/pos/dining-sessions/open` (every table's currently payable
/// session) and `GET /api/pos/dining-sessions/{id}` (one session's detail).
///
/// Deliberately does NOT merge [orders] into fewer rows or synthesize a
/// combined Sale — [orders] keeps one entry per underlying Sale (so Kitchen
/// tickets, which are one-per-Sale, are entirely unaffected by this model
/// existing), while [openBill] is the separate, purely additive aggregate
/// for display/payment purposes.
class DiningSession {
  const DiningSession({
    required this.id,
    this.tableId,
    this.tableNumber,
    required this.status,
    this.openedAt,
    this.closedAt,
    this.openedByName,
    required this.orders,
    this.openBill,
  });

  final int id;
  final int? tableId;
  final String? tableNumber;

  /// OPEN or CLOSED — see backend `DiningSession.status`.
  final String status;

  final String? openedAt;
  final String? closedAt;
  final String? openedByName;

  /// Every order (Sale) placed under this session, oldest first — full
  /// history, regardless of status.
  final List<DiningSessionOrderSummary> orders;

  /// All currently-unpaid, accepted items across every order in this
  /// session, combined — null only if the backend omitted it (shouldn't
  /// happen for a real session response, but callers should still not
  /// assume non-null).
  final DiningSessionOpenBill? openBill;

  bool get isOpen => status.toUpperCase() == 'OPEN';

  factory DiningSession.fromJson(Map<String, dynamic> json) => DiningSession(
    id: (json['id'] as num).toInt(),
    tableId: (json['tableId'] as num?)?.toInt(),
    tableNumber: json['tableNumber'] as String?,
    status: json['status'] as String? ?? '',
    openedAt: json['openedAt'] as String?,
    closedAt: json['closedAt'] as String?,
    openedByName: json['openedByName'] as String?,
    orders: (json['orders'] as List<dynamic>? ?? const <dynamic>[])
        .map(
          (dynamic e) =>
              DiningSessionOrderSummary.fromJson(e as Map<String, dynamic>),
        )
        .toList(),
    openBill: json['openBill'] != null
        ? DiningSessionOpenBill.fromJson(
            json['openBill'] as Map<String, dynamic>,
          )
        : null,
  );
}

/// The receipt for settling a whole table's open bill in one payment —
/// mirrors the backend's `DiningSessionDtos.BillReceiptResponse`, returned
/// by `POST /api/pos/dining-sessions/{id}/pay`. Every order that was on the
/// open bill at the moment of payment is folded into these totals
/// ([items]/[subtotal]/[grandTotal]), with [saleIds] keeping the per-order
/// paper trail — this is the one document the POS should build a receipt
/// from for a session payment, never a per-Sale `GET /sales/{id}/receipt`
/// fetch (there is no longer one single Sale this payment was "for").
class SessionBillReceipt {
  const SessionBillReceipt({
    this.billNumber,
    required this.sessionId,
    this.tableId,
    this.tableNumber,
    required this.saleIds,
    required this.items,
    required this.tickets,
    required this.subtotal,
    required this.taxAmount,
    required this.grandTotal,
    required this.amountPaid,
    required this.changeAmount,
    this.currency,
    this.paidAt,
    this.discountAmount = 0,
    this.redeemedRewardName,
    this.pointsRedeemed = 0,
    this.pointsEarned = 0,
    this.customerLoyaltyPoints,
    this.customerId,
    this.customerName,
  });

  final String? billNumber;
  final int sessionId;
  final int? tableId;
  final String? tableNumber;
  final List<int> saleIds;
  final List<DiningSessionBillItem> items;
  final List<BillTicketSummary> tickets;
  final double subtotal;
  final double taxAmount;
  final double grandTotal;
  final double amountPaid;
  final double changeAmount;
  final String? currency;
  final String? paidAt;

  /// The reward's currency value, if one was redeemed on this bill — 0 otherwise.
  final double discountAmount;
  final String? redeemedRewardName;
  final int pointsRedeemed;

  /// Summed across every Sale this bill settled.
  final int pointsEarned;
  final int? customerLoyaltyPoints;

  /// The customer this bill was billed to, if any — a table sale never
  /// requires one. Null means no "Customer" line on the printed receipt.
  final int? customerId;
  final String? customerName;

  factory SessionBillReceipt.fromJson(Map<String, dynamic> json) =>
      SessionBillReceipt(
        billNumber: json['billNumber'] as String?,
        sessionId: (json['sessionId'] as num).toInt(),
        tableId: (json['tableId'] as num?)?.toInt(),
        tableNumber: json['tableNumber'] as String?,
        saleIds: (json['saleIds'] as List<dynamic>? ?? const <dynamic>[])
            .map((dynamic e) => (e as num).toInt())
            .toList(),
        items: (json['items'] as List<dynamic>? ?? const <dynamic>[])
            .map(
              (dynamic e) =>
                  DiningSessionBillItem.fromJson(e as Map<String, dynamic>),
            )
            .toList(),
        tickets: _ticketsFromJson(json),
        subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0,
        taxAmount: (json['taxAmount'] as num?)?.toDouble() ?? 0,
        grandTotal: (json['grandTotal'] as num?)?.toDouble() ?? 0,
        amountPaid: (json['amountPaid'] as num?)?.toDouble() ?? 0,
        changeAmount: (json['changeAmount'] as num?)?.toDouble() ?? 0,
        currency: json['currency'] as String?,
        paidAt: json['paidAt'] as String?,
        discountAmount: (json['discountAmount'] as num?)?.toDouble() ?? 0,
        redeemedRewardName: json['redeemedRewardName'] as String?,
        pointsRedeemed: (json['pointsRedeemed'] as num?)?.toInt() ?? 0,
        pointsEarned: (json['pointsEarned'] as num?)?.toInt() ?? 0,
        customerLoyaltyPoints: (json['customerLoyaltyPoints'] as num?)?.toInt(),
        customerId: (json['customerId'] as num?)?.toInt(),
        customerName: json['customerName'] as String?,
      );
}

/// One table's own slice of a [CombinedBillReceipt] — mirrors the backend's
/// `DiningSessionDtos.TableBillSection`. Kept as its own breakdown (never
/// flattened into the combined totals) so the receipt/UI can always show
/// which items came from which table, even after several tables were paid
/// together in one shot.
class TableBillSection {
  const TableBillSection({
    required this.sessionId,
    this.tableId,
    this.tableNumber,
    this.billNumber,
    required this.saleIds,
    required this.items,
    required this.tickets,
    required this.subtotal,
    required this.taxAmount,
    required this.grandTotal,
  });

  final int sessionId;
  final int? tableId;
  final String? tableNumber;
  final String? billNumber;
  final List<int> saleIds;
  final List<DiningSessionBillItem> items;
  final List<BillTicketSummary> tickets;
  final double subtotal;
  final double taxAmount;
  final double grandTotal;

  factory TableBillSection.fromJson(Map<String, dynamic> json) =>
      TableBillSection(
        sessionId: (json['sessionId'] as num).toInt(),
        tableId: (json['tableId'] as num?)?.toInt(),
        tableNumber: json['tableNumber'] as String?,
        billNumber: json['billNumber'] as String?,
        saleIds: (json['saleIds'] as List<dynamic>? ?? const <dynamic>[])
            .map((dynamic e) => (e as num).toInt())
            .toList(),
        items: (json['items'] as List<dynamic>? ?? const <dynamic>[])
            .map(
              (dynamic e) =>
                  DiningSessionBillItem.fromJson(e as Map<String, dynamic>),
            )
            .toList(),
        tickets: _ticketsFromJson(json),
        subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0,
        taxAmount: (json['taxAmount'] as num?)?.toDouble() ?? 0,
        grandTotal: (json['grandTotal'] as num?)?.toDouble() ?? 0,
      );
}

/// The receipt for paying several tables' open bills together in one
/// combined payment — mirrors the backend's
/// `DiningSessionDtos.CombinedBillReceiptResponse`, returned by `POST
/// /api/pos/dining-sessions/pay-combined`. Every table stays its own
/// [TableBillSection] ([tables]) — this never merges tables into one
/// anonymous line list, so it's always possible to see which items/orders
/// came from which original table/ticket (see [TableBillSection.items],
/// still tagged with each item's own `saleId`/`saleNumber`).
class CombinedBillReceipt {
  const CombinedBillReceipt({
    this.combinedBillNumber,
    required this.tables,
    required this.subtotal,
    required this.taxAmount,
    required this.grandTotal,
    required this.amountPaid,
    required this.changeAmount,
    this.currency,
    this.paidAt,
    this.discountAmount = 0,
    this.redeemedRewardName,
    this.pointsRedeemed = 0,
    this.pointsEarned = 0,
    this.customerLoyaltyPoints,
    this.customerId,
    this.customerName,
  });

  final String? combinedBillNumber;
  final List<TableBillSection> tables;
  final double subtotal;
  final double taxAmount;
  final double grandTotal;
  final double amountPaid;
  final double changeAmount;
  final String? currency;
  final String? paidAt;

  /// The reward's currency value, if one was redeemed on this combined bill — 0 otherwise.
  final double discountAmount;
  final String? redeemedRewardName;
  final int pointsRedeemed;

  /// Summed across every Sale every included table's bill settled.
  final int pointsEarned;
  final int? customerLoyaltyPoints;

  /// The customer this combined bill was billed to, if any — only ever set
  /// when the "combined-table loyalty" setting is on. Null means no
  /// "Customer" line on the printed receipt.
  final int? customerId;
  final String? customerName;

  /// Every table's items, flattened for display — still individually
  /// tagged with their own `saleId`/`saleNumber` (see
  /// [DiningSessionBillItem]), so nothing about an item's original
  /// order/table is lost by combining the lists.
  List<DiningSessionBillItem> get allItems =>
      tables.expand((t) => t.items).toList();

  factory CombinedBillReceipt.fromJson(Map<String, dynamic> json) =>
      CombinedBillReceipt(
        combinedBillNumber: json['combinedBillNumber'] as String?,
        tables: (json['tables'] as List<dynamic>? ?? const <dynamic>[])
            .map(
              (dynamic e) =>
                  TableBillSection.fromJson(e as Map<String, dynamic>),
            )
            .toList(),
        subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0,
        taxAmount: (json['taxAmount'] as num?)?.toDouble() ?? 0,
        grandTotal: (json['grandTotal'] as num?)?.toDouble() ?? 0,
        amountPaid: (json['amountPaid'] as num?)?.toDouble() ?? 0,
        changeAmount: (json['changeAmount'] as num?)?.toDouble() ?? 0,
        currency: json['currency'] as String?,
        paidAt: json['paidAt'] as String?,
        discountAmount: (json['discountAmount'] as num?)?.toDouble() ?? 0,
        redeemedRewardName: json['redeemedRewardName'] as String?,
        pointsRedeemed: (json['pointsRedeemed'] as num?)?.toInt() ?? 0,
        pointsEarned: (json['pointsEarned'] as num?)?.toInt() ?? 0,
        customerLoyaltyPoints: (json['customerLoyaltyPoints'] as num?)?.toInt(),
        customerId: (json['customerId'] as num?)?.toInt(),
        customerName: json['customerName'] as String?,
      );
}

/// The receipt for converting several tables' bills to ONE combined
/// customer debt — mirrors the backend's
/// `DiningSessionDtos.CombinedBillCreditReceiptResponse`, returned by `POST
/// /api/pos/dining-sessions/credit-combined`. Same per-table [tables]
/// breakdown as [CombinedBillReceipt], but for the debt path — no
/// payments/change/loyalty-redemption fields, since credit conversion never
/// redeems a reward (same as [SessionCreditReceipt] vs [SessionBillReceipt]).
class CombinedBillCreditReceipt {
  const CombinedBillCreditReceipt({
    this.combinedBillNumber,
    required this.tables,
    required this.subtotal,
    required this.taxAmount,
    required this.grandTotal,
    this.currency,
    this.customerId,
    this.customerName,
    required this.creditAmount,
    this.dueAt,
    this.creditedAt,
  });

  final String? combinedBillNumber;
  final List<TableBillSection> tables;
  final double subtotal;
  final double taxAmount;
  final double grandTotal;
  final String? currency;
  final int? customerId;
  final String? customerName;
  final double creditAmount;
  final String? dueAt;
  final String? creditedAt;

  /// Every table's items, flattened for display — see
  /// [CombinedBillReceipt.allItems].
  List<DiningSessionBillItem> get allItems =>
      tables.expand((t) => t.items).toList();

  factory CombinedBillCreditReceipt.fromJson(Map<String, dynamic> json) =>
      CombinedBillCreditReceipt(
        combinedBillNumber: json['combinedBillNumber'] as String?,
        tables: (json['tables'] as List<dynamic>? ?? const <dynamic>[])
            .map(
              (dynamic e) =>
                  TableBillSection.fromJson(e as Map<String, dynamic>),
            )
            .toList(),
        subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0,
        taxAmount: (json['taxAmount'] as num?)?.toDouble() ?? 0,
        grandTotal: (json['grandTotal'] as num?)?.toDouble() ?? 0,
        currency: json['currency'] as String?,
        customerId: (json['customerId'] as num?)?.toInt(),
        customerName: json['customerName'] as String?,
        creditAmount: (json['creditAmount'] as num?)?.toDouble() ?? 0,
        dueAt: json['dueAt'] as String?,
        creditedAt: json['creditedAt'] as String?,
      );
}

/// The receipt for converting a whole table's open bill to customer debt —
/// mirrors the backend's `DiningSessionDtos.CreditReceiptResponse`, returned
/// by `POST /api/pos/dining-sessions/{id}/credit`. Same combined-items
/// shape as [SessionBillReceipt], plus the customer the debt now belongs to.
class SessionCreditReceipt {
  const SessionCreditReceipt({
    this.billNumber,
    required this.sessionId,
    this.tableId,
    this.tableNumber,
    required this.saleIds,
    required this.items,
    required this.tickets,
    required this.subtotal,
    required this.taxAmount,
    required this.grandTotal,
    this.customerId,
    this.customerName,
    required this.creditAmount,
    this.dueAt,
    this.currency,
    this.creditedAt,
  });

  final String? billNumber;
  final int sessionId;
  final int? tableId;
  final String? tableNumber;
  final List<int> saleIds;
  final List<DiningSessionBillItem> items;
  final List<BillTicketSummary> tickets;
  final double subtotal;
  final double taxAmount;
  final double grandTotal;
  final int? customerId;
  final String? customerName;
  final double creditAmount;
  final String? dueAt;
  final String? currency;
  final String? creditedAt;

  factory SessionCreditReceipt.fromJson(Map<String, dynamic> json) =>
      SessionCreditReceipt(
        billNumber: json['billNumber'] as String?,
        sessionId: (json['sessionId'] as num).toInt(),
        tableId: (json['tableId'] as num?)?.toInt(),
        tableNumber: json['tableNumber'] as String?,
        saleIds: (json['saleIds'] as List<dynamic>? ?? const <dynamic>[])
            .map((dynamic e) => (e as num).toInt())
            .toList(),
        items: (json['items'] as List<dynamic>? ?? const <dynamic>[])
            .map(
              (dynamic e) =>
                  DiningSessionBillItem.fromJson(e as Map<String, dynamic>),
            )
            .toList(),
        tickets: _ticketsFromJson(json),
        subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0,
        taxAmount: (json['taxAmount'] as num?)?.toDouble() ?? 0,
        grandTotal: (json['grandTotal'] as num?)?.toDouble() ?? 0,
        customerId: (json['customerId'] as num?)?.toInt(),
        customerName: json['customerName'] as String?,
        creditAmount: (json['creditAmount'] as num?)?.toDouble() ?? 0,
        dueAt: json['dueAt'] as String?,
        currency: json['currency'] as String?,
        creditedAt: json['creditedAt'] as String?,
      );
}

/// Looked-up-after-the-fact counterpart to [SessionBillReceipt]/
/// [SessionCreditReceipt] — mirrors the backend's
/// `DiningSessionDtos.BillDetailResponse`, returned by `GET
/// /api/pos/sales/bill/{billNumber}`. Unlike those two (each returned once,
/// fresh, right after a settlement call), this is fetched on demand from
/// the Receipts screen so an already-settled bill can be found and shown
/// as one combined view again, instead of only ever appearing as the
/// separate TKT rows that share its number. [paymentType] ("PAID" or
/// "CREDIT") says which of [paidAt] or [customerId]/[customerName]/[dueAt]/
/// [creditedAt] is meaningful — the other side stays null, mirroring the
/// backend DTO's own doc comment on why this is one shared shape rather
/// than two.
class BillDetailResponse {
  const BillDetailResponse({
    required this.billNumber,
    this.tableId,
    this.tableNumber,
    required this.saleIds,
    required this.items,
    required this.tickets,
    required this.subtotal,
    this.discountAmount = 0,
    required this.taxAmount,
    required this.grandTotal,
    required this.paidAmount,
    this.currency,
    required this.paymentType,
    this.paidAt,
    this.customerId,
    this.customerName,
    this.dueAt,
    this.creditedAt,
    this.tableSections,
  });

  final String billNumber;
  final int? tableId;
  final String? tableNumber;
  final List<int> saleIds;
  final List<DiningSessionBillItem> items;
  final List<BillTicketSummary> tickets;
  final double subtotal;

  /// Everything taken off before tax (each ticket's discount and any redeemed
  /// reward's share) — `subtotal - discountAmount + taxAmount = grandTotal`.
  final double discountAmount;
  final double taxAmount;
  final double grandTotal;
  final double paidAmount;
  final String? currency;
  final String paymentType;
  final String? paidAt;
  final int? customerId;
  final String? customerName;
  final String? dueAt;
  final String? creditedAt;

  /// Set only when this is a combined multi-table bill (fetched via
  /// [SaleService.getCombinedBillByNumber]) — each table's own section, so
  /// it can be rendered grouped by table the same way it originally
  /// printed. Null for a single-table bill, where [items]/[tickets] above
  /// are already the complete flat list.
  final List<TableBillSection>? tableSections;

  bool get isCredit => paymentType == 'CREDIT';

  factory BillDetailResponse.fromJson(Map<String, dynamic> json) =>
      BillDetailResponse(
        billNumber: json['billNumber'] as String,
        tableId: (json['tableId'] as num?)?.toInt(),
        tableNumber: json['tableNumber'] as String?,
        saleIds: (json['saleIds'] as List<dynamic>? ?? const <dynamic>[])
            .map((dynamic e) => (e as num).toInt())
            .toList(),
        items: (json['items'] as List<dynamic>? ?? const <dynamic>[])
            .map(
              (dynamic e) =>
                  DiningSessionBillItem.fromJson(e as Map<String, dynamic>),
            )
            .toList(),
        tickets: _ticketsFromJson(json),
        subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0,
        discountAmount: (json['discountAmount'] as num?)?.toDouble() ?? 0,
        taxAmount: (json['taxAmount'] as num?)?.toDouble() ?? 0,
        grandTotal: (json['grandTotal'] as num?)?.toDouble() ?? 0,
        paidAmount: (json['paidAmount'] as num?)?.toDouble() ?? 0,
        currency: json['currency'] as String?,
        paymentType: json['paymentType'] as String? ?? 'PAID',
        paidAt: json['paidAt'] as String?,
        customerId: (json['customerId'] as num?)?.toInt(),
        customerName: json['customerName'] as String?,
        dueAt: json['dueAt'] as String?,
        creditedAt: json['creditedAt'] as String?,
        tableSections: (json['tableSections'] as List<dynamic>?)
            ?.map(
              (dynamic e) =>
                  TableBillSection.fromJson(e as Map<String, dynamic>),
            )
            .toList(),
      );
}

/// What paying one or more tables' bills costs, optionally with a reward
/// redeemed — `POST /api/pos/dining-sessions/bill-preview`. A reward comes off
/// the price before tax, so it lowers the tax too and the bill is NOT simply
/// "total minus the reward's value"; the backend works it out so the amount
/// asked of the customer is the amount it will record.
/// `subtotal - discountAmount + taxAmount = grandTotal`; [balanceDue] is what is
/// still to be paid. [rewardAmount] is the reward's share of [discountAmount].
class BillPreview {
  const BillPreview({
    required this.subtotal,
    required this.discountAmount,
    required this.rewardAmount,
    required this.taxAmount,
    required this.grandTotal,
    required this.balanceDue,
  });

  final double subtotal;
  final double discountAmount;
  final double rewardAmount;
  final double taxAmount;
  final double grandTotal;
  final double balanceDue;

  factory BillPreview.fromJson(Map<String, dynamic> json) => BillPreview(
    subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0,
    discountAmount: (json['discountAmount'] as num?)?.toDouble() ?? 0,
    rewardAmount: (json['rewardAmount'] as num?)?.toDouble() ?? 0,
    taxAmount: (json['taxAmount'] as num?)?.toDouble() ?? 0,
    grandTotal: (json['grandTotal'] as num?)?.toDouble() ?? 0,
    balanceDue: (json['balanceDue'] as num?)?.toDouble() ?? 0,
  );
}
