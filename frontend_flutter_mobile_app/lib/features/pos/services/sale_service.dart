import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/store_scoped_reads.dart';
import '../../../core/storage/offline_database.dart';
import '../models/dining_session_models.dart';

// ═══════════════════════════════════════════════════════════════════
// DTOs
// ═══════════════════════════════════════════════════════════════════
class PaymentMethodDto {
  final int id;
  final String code;
  final String name;
  final bool isCash;
  final bool active;

  PaymentMethodDto({
    required this.id,
    required this.code,
    required this.name,
    required this.isCash,
    required this.active,
  });

  factory PaymentMethodDto.fromJson(Map<String, dynamic> json) {
    return PaymentMethodDto(
      id: json['id'] as int,
      code: json['code'] as String,
      name: json['name'] as String,
      isCash: json['cash'] as bool? ?? json['isCash'] as bool? ?? false,
      active: json['active'] as bool? ?? true,
    );
  }
}

class SaleResponse {
  final int id;
  final String? invoiceNumber;

  /// The shared dining-session "Pay Bill" number this Sale was settled
  /// under (e.g. "BILL-2026-00001"), if any — null for a sale paid on its
  /// own. Several sales can share one billNumber when a table's multiple
  /// held tickets were settled together in one "Pay Bill" tap; see
  /// SaleService.stampBillNumber (backend).
  final String? billNumber;

  /// The shared combined multi-table "Pay Bill" number this Sale was
  /// settled under (e.g. "CBILL-2026-00048"), if any — null for a sale paid
  /// alone or as part of a single-table bill. Several sales across
  /// DIFFERENT tables share one combinedBillNumber when their tables were
  /// paid together in one "Pay Bill" tap; see
  /// SaleService.stampCombinedBillNumber (backend). Distinct from
  /// [billNumber], which each table still keeps its own value of even when
  /// paid combined.
  final String? combinedBillNumber;
  final String status;
  final double grandTotal;
  final double paidAmount;
  final int? customerId;
  final String? customerName;
  final String? cashierName;
  final String? createdAt;
  final String? currency;
  final List<PaymentSummary> payments;

  /// The table this order was placed for — null for a walk-in/takeaway
  /// sale with no table. Mirrors `Sale.table`/`SaleDtos.SaleResponse
  /// .tableId`/`.tableNumber` (backend).
  final int? tableId;
  final String? tableNumber;

  /// The reward redeemed on this sale, if any — see Sale.redeemedReward (backend).
  final int? redeemedRewardId;
  final String? redeemedRewardName;
  final int pointsRedeemed;

  /// Points earned by this specific sale — only meaningful right after
  /// `paySale` succeeds (0 before payment). See SaleService#pay (backend).
  final int pointsEarned;

  /// The customer's points balance right after this sale settled — null if
  /// no customer is attached.
  final int? customerLoyaltyPoints;

  /// ISO-8601 instant this credit sale is due — null for a non-credit sale.
  final String? creditDueAt;

  /// ISO-8601 instant the credit agreement expires — null if unset/non-credit.
  final String? creditExpiresAt;

  /// OPEN|PARTIALLY_PAID|PAID|OVERDUE|EXPIRED|CANCELLED — computed
  /// server-side, null for a sale that was never a credit sale. See
  /// SaleService.computeCreditStatus (backend) for the exact rules.
  final String? creditStatus;

  /// Staff review status of a customer/waiter-submitted order —
  /// SUBMITTED|ACCEPTED|REJECTED, null for a sale never submitted through
  /// that flow (e.g. a POS-created ticket). Orthogonal to [status], which
  /// stays HOLD throughout. See Sale.acceptanceStatus (backend) and
  /// SaleService.accept/reject.
  final String? acceptanceStatus;

  SaleResponse({
    required this.id,
    this.invoiceNumber,
    this.billNumber,
    this.combinedBillNumber,
    required this.status,
    required this.grandTotal,
    required this.paidAmount,
    this.customerId,
    this.customerName,
    this.cashierName,
    this.createdAt,
    this.currency,
    this.payments = const [],
    this.creditDueAt,
    this.creditExpiresAt,
    this.creditStatus,
    this.acceptanceStatus,
    this.tableId,
    this.tableNumber,
    this.redeemedRewardId,
    this.redeemedRewardName,
    this.pointsRedeemed = 0,
    this.pointsEarned = 0,
    this.customerLoyaltyPoints,
  });

  /// Remaining balance on this sale (never negative).
  double get remainingBalance {
    // Rounded to cents — grandTotal/paidAmount are doubles decoded from
    // JSON, so a "fully paid" sale can land on something like
    // 2.9999999999999996 instead of exactly 3.0. Left unrounded, a cashier
    // typing the displayed "3.00" would fail an `amount > remainingBalance`
    // check by that same sub-cent sliver (reported as "Amount exceeds
    // remaining balance" on an exact full-balance payment).
    final remaining = double.parse(
      (grandTotal - paidAmount).toStringAsFixed(2),
    );
    return remaining > 0 ? remaining : 0;
  }

  factory SaleResponse.fromJson(Map<String, dynamic> json) {
    return SaleResponse(
      id: json['id'] as int,
      invoiceNumber: json['invoiceNumber'] as String?,
      billNumber: json['billNumber'] as String?,
      combinedBillNumber: json['combinedBillNumber'] as String?,
      status: json['status'] as String? ?? '',
      grandTotal: (json['grandTotal'] as num?)?.toDouble() ?? 0,
      paidAmount: (json['paidAmount'] as num?)?.toDouble() ?? 0,
      customerId: json['customerId'] as int?,
      customerName: json['customerName'] as String?,
      cashierName: json['cashierName'] as String?,
      createdAt: json['createdAt'] as String?,
      currency: json['currency'] as String?,
      payments:
          (json['payments'] as List<dynamic>?)
              ?.map((e) => PaymentSummary.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      creditDueAt: json['creditDueAt'] as String?,
      creditExpiresAt: json['creditExpiresAt'] as String?,
      creditStatus: json['creditStatus'] as String?,
      acceptanceStatus: json['acceptanceStatus'] as String?,
      tableId: json['tableId'] as int?,
      tableNumber: json['tableNumber'] as String?,
      redeemedRewardId: json['redeemedRewardId'] as int?,
      redeemedRewardName: json['redeemedRewardName'] as String?,
      pointsRedeemed: (json['pointsRedeemed'] as num?)?.toInt() ?? 0,
      pointsEarned: (json['pointsEarned'] as num?)?.toInt() ?? 0,
      customerLoyaltyPoints: json['customerLoyaltyPoints'] as int?,
    );
  }
}

class PaymentSummary {
  final int? id;
  final String method;
  final double amount;
  final String status;

  PaymentSummary({
    this.id,
    required this.method,
    required this.amount,
    required this.status,
  });

  factory PaymentSummary.fromJson(Map<String, dynamic> json) {
    return PaymentSummary(
      id: json['id'] as int?,
      method: json['method'] as String? ?? '',
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      status: json['status'] as String? ?? '',
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// Service — wraps ApiService for sale/payment operations
// ═══════════════════════════════════════════════════════════════════
class SaleService {
  final ApiService _api;

  SaleService(this._api);

  Future<List<PaymentMethodDto>> getPaymentMethods() async {
    try {
      final dynamic data = await _api.get<dynamic>(
        '/api/settings/payment-methods',
      );
      final List<dynamic> items;
      if (data is List) {
        items = data;
      } else if (data is Map<String, dynamic>) {
        items =
            (data['content'] as List<dynamic>?) ??
            (data['items'] as List<dynamic>?) ??
            const <dynamic>[];
      } else {
        items = const <dynamic>[];
      }
      return items
          .map((e) => PaymentMethodDto.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('Failed to fetch payment methods: $e');
      try {
        final cached =
            await OfflineDatabase.instance.queryCachedPaymentMethods();
        if (cached.isNotEmpty) {
          return cached.map(PaymentMethodDto.fromJson).toList();
        }
      } catch (_) {}
      return _fallbackMethods();
    }
  }

  Future<SaleResponse> createSale(Map<String, dynamic> request) async {
    final Map<String, dynamic> payload = Map<String, dynamic>.from(request);
    if (!payload.containsKey('storeId') && StoreScopedReads.currentStoreId != null) {
      payload['storeId'] = StoreScopedReads.currentStoreId;
    }
    final data =
        await _api.post('/api/pos/sales', data: payload)
            as Map<String, dynamic>;
    return SaleResponse.fromJson(data);
  }

  /// Updates an existing (unpaid) sale's lines/discount/etc. in place —
  /// `PUT /api/pos/sales/{saleId}`. Used to sync a resumed held ticket's
  /// cart back onto its own Sale row before paying it directly, instead of
  /// creating a second Sale for the same order (see payment_screen.dart's
  /// `_submitSaleToBackend`/`_submitCreditSale`).
  Future<SaleResponse> updateSale(
    int saleId,
    Map<String, dynamic> request,
  ) async {
    final data =
        await _api.put('/api/pos/sales/$saleId', data: request)
            as Map<String, dynamic>;
    return SaleResponse.fromJson(data);
  }

  Future<SaleResponse> paySale(
    int saleId,
    List<Map<String, dynamic>> payments, {
    String? idempotencyKey,
  }) async {
    final key = (idempotencyKey != null && idempotencyKey.trim().isNotEmpty)
        ? idempotencyKey.trim()
        : TerminalIdStore.uuidV4();
    final data =
        await _api.post(
              '/api/pos/sales/$saleId/pay',
              headers: <String, dynamic>{'Idempotency-Key': key},
              data: {'payments': payments, 'clientRef': key},
            )
            as Map<String, dynamic>;
    return SaleResponse.fromJson(data);
  }

  /// Combined bill view for [billNumber] (e.g. "BILL-2026-00039") — `GET
  /// /api/pos/sales/bill/{billNumber}`. Unlike [getSale]/[getReceipt] (one
  /// Sale each), this aggregates every Sale a "Pay Bill"/credit settlement
  /// stamped with that number back into the one combined view it was shown
  /// as right after paying — see SaleService#getBillByNumber (backend).
  Future<BillDetailResponse> getBillByNumber(String billNumber) async {
    final data =
        await _api.get('/api/pos/sales/bill/$billNumber')
            as Map<String, dynamic>;
    return BillDetailResponse.fromJson(data);
  }

  /// Combined multi-table bill view for [combinedBillNumber] (e.g.
  /// "CBILL-2026-00048") — `GET /api/pos/sales/combined-bill/
  /// $combinedBillNumber`. [getBillByNumber]'s counterpart for a bill that
  /// covered more than one table; the response's `tableSections` keeps each
  /// table's items distinct instead of flattening them together.
  Future<BillDetailResponse> getCombinedBillByNumber(
    String combinedBillNumber,
  ) async {
    final data =
        await _api.get('/api/pos/sales/combined-bill/$combinedBillNumber')
            as Map<String, dynamic>;
    return BillDetailResponse.fromJson(data);
  }

  Future<SaleResponse> getSale(int saleId) async {
    final data =
        await _api.get('/api/pos/sales/$saleId') as Map<String, dynamic>;
    return SaleResponse.fromJson(data);
  }

  /// Accepts a customer/waiter-submitted order — `POST
  /// /api/pos/sales/{id}/accept`. SUBMITTED -> ACCEPTED; the sale's
  /// `status` (HOLD), table, and dining session are untouched — this is a
  /// pure review step on top of the existing held-ticket. Backend rejects
  /// (400) an order that isn't currently SUBMITTED, e.g. a second attempt
  /// to accept the same order.
  Future<SaleResponse> acceptOrder(int saleId) async {
    final data =
        await _api.post('/api/pos/sales/$saleId/accept')
            as Map<String, dynamic>;
    return SaleResponse.fromJson(data);
  }

  /// Rejects a customer/waiter-submitted order — `POST
  /// /api/pos/sales/{id}/reject`. SUBMITTED -> REJECTED. Same
  /// not-currently-SUBMITTED guard as [acceptOrder].
  Future<SaleResponse> rejectOrder(int saleId) async {
    final data =
        await _api.post('/api/pos/sales/$saleId/reject')
            as Map<String, dynamic>;
    return SaleResponse.fromJson(data);
  }

  /// The kitchen ticket status for [saleId] — `WAITING`, `COOKING`,
  /// `FINISHED`, `CANCELLED`, or null if no kitchen ticket has been created
  /// for this sale yet (not yet accepted, or a walk-in POS sale that was
  /// never sent to the kitchen). `GET /api/pos/sales/{id}/kitchen-ticket`
  /// (see `SaleController` on the backend) — same call any Waiter app would
  /// make to show the same status. Returns the backend's own status string
  /// verbatim; this app defines no separate status of its own.
  Future<String?> getKitchenTicketStatus(int saleId) async {
    // A sale with no kitchen ticket yet comes back as an empty body
    // (`Content-Length: 0`, no body at all) rather than a JSON `null` —
    // Dio's transformer then hands back an empty string, not `null`, so
    // this checks the runtime type instead of casting straight to
    // `Map<String, dynamic>?` (which throws on that empty-string case;
    // found via frontend_flutter_waiter_order's live kitchen-status test).
    final data = await _api.get<dynamic>(
      '/api/pos/sales/$saleId/kitchen-ticket',
    );
    if (data is! Map<String, dynamic>) return null;
    return data['status'] as String?;
  }

  /// Sends a single walk-in/individual ticket to the kitchen —
  /// `POST /api/pos/sales/{id}/kitchen-ticket` (see `KitchenTicketService
  /// #create` on the backend). The dining-session counterpart to this is
  /// `DiningSessionService#sendToKitchen`, which sends every unsent order in
  /// a table's session at once; this sends just the one sale, for a ticket
  /// held with no table selected (so it never joined a session). Throws
  /// [ApiException] if a kitchen ticket already exists for this sale, the
  /// sale has no lines, or it's still awaiting accept/reject.
  Future<String?> sendToKitchen(int saleId) async {
    final data =
        await _api.post('/api/pos/sales/$saleId/kitchen-ticket')
            as Map<String, dynamic>;
    return data['status'] as String?;
  }

  Future<Map<String, dynamic>> getReceipt(int saleId) async {
    return await _api.get('/api/pos/sales/$saleId/receipt')
        as Map<String, dynamic>;
  }

  /// Every still-SUBMITTED order, in the same wire shape as a live
  /// `/ws/qr-orders` NEW_ORDER event — the catch-up counterpart to that feed
  /// for a POS terminal that was closed or offline when an order actually
  /// came in. See `order_notifications_provider.dart`, which calls this
  /// once the socket (re)connects.
  Future<List<Map<String, dynamic>>> getPendingReviewNotifications() async {
    final data = await _api.get<List<dynamic>>(
      '/api/pos/sales/pending-review-notifications',
    );
    return data.cast<Map<String, dynamic>>();
  }

  /// [page]/[size]: the receipts screen's own current-shift list loads a
  /// small first page and fetches more as it scrolls. Omit both for the
  /// WHOLE shift in one call, exactly as before — used whenever the list
  /// must be searched/filtered client-side over every sale, not just the
  /// pages loaded so far.
  Future<List<SaleResponse>> getActiveShiftSales({
    String status = 'PAID',
    int? page,
    int? size,
  }) async {
    final data = await _api.get<List<dynamic>>(
      '/api/pos/sales/active-shift',
      queryParameters: {
        'status': status,
        if (page != null) 'page': page,
        if (size != null) 'size': size,
      },
    );
    return data
        .cast<Map<String, dynamic>>()
        .map(SaleResponse.fromJson)
        .toList();
  }

  /// Voids a sale - `PUT /api/pos/sales/{id}/void`. A caller without `VOID_SALE` sends a manager's one-time [approvalToken]
  /// (`POST /api/approvals`, action VOID_SALE, this sale, its total).
  Future<SaleResponse> voidSale(int saleId, {String? reason, String? approvalToken}) async {
    final data = await _api.put('/api/pos/sales/$saleId/void', data: {
      if (reason != null && reason.isNotEmpty) 'reason': reason,
      if (approvalToken != null) 'approvalToken': approvalToken,
    }) as Map<String, dynamic>;
    return SaleResponse.fromJson(data);
  }

  Future<SaleResponse> refundSale(
    int saleId, {
    required double amount,
    required String method,
    String? reason,
    String? managerEmail,
    String? managerPassword,
    String? approvalToken,
    String? idempotencyKey,
  }) async {
    final key = (idempotencyKey != null && idempotencyKey.trim().isNotEmpty)
        ? idempotencyKey.trim()
        : TerminalIdStore.uuidV4();
    final data =
        await _api.post(
              '/api/pos/sales/$saleId/refund',
              headers: <String, dynamic>{'Idempotency-Key': key},
              data: {
                'amount': amount,
                'method': method,
                'clientRef': key,
                if (approvalToken != null) 'approvalToken': approvalToken,
                if (reason != null && reason.isNotEmpty) 'reason': reason,
                if (managerEmail != null && managerEmail.isNotEmpty)
                  'managerEmail': managerEmail,
                if (managerPassword != null && managerPassword.isNotEmpty)
                  'managerPassword': managerPassword,
              },
            )
            as Map<String, dynamic>;
    return SaleResponse.fromJson(data);
  }

  /// Reverses a mistaken void/delete — `POST /api/pos/sales/{id}/restore`.
  /// Requires a manager's own credentials, same step-up-approval shape as
  /// [refundSale]'s `managerEmail`/`managerPassword` — see
  /// `SaleService#restore`'s doc comment (backend) for why.
  Future<SaleResponse> restoreSale(
    int saleId, {
    String? managerEmail,
    String? managerPassword,
    String? approvalToken,
  }) async {
    final data =
        await _api.post(
              '/api/pos/sales/$saleId/restore',
              data: {
                if (managerEmail != null) 'managerEmail': managerEmail,
                if (managerPassword != null) 'managerPassword': managerPassword,
                if (approvalToken != null) 'approvalToken': approvalToken,
              },
            )
            as Map<String, dynamic>;
    return SaleResponse.fromJson(data);
  }

  /// Converts an already-created (unpaid or partially-paid) sale into a
  /// credit/"pay later" sale — `POST /api/pos/sales/{id}/credit`. [dueDate]/
  /// [expiresAt], when omitted, fall back to the backend's legacy
  /// term-days-from-`paymentTerms` behavior. Dates are sent as plain
  /// `YYYY-MM-DD` (local calendar date — matches what the due-date picker
  /// shows the cashier, not a UTC-shifted instant).
  Future<SaleResponse> creditSale(
    int saleId, {
    DateTime? dueDate,
    DateTime? expiresAt,
    String? notes,
    String? idempotencyKey,
  }) async {
    final key = (idempotencyKey != null && idempotencyKey.trim().isNotEmpty)
        ? idempotencyKey.trim()
        : TerminalIdStore.uuidV4();
    final data =
        await _api.post(
              '/api/pos/sales/$saleId/credit',
              headers: <String, dynamic>{'Idempotency-Key': key},
              data: {
                'clientRef': key,
                if (dueDate != null) 'dueDate': _isoDate(dueDate),
                if (expiresAt != null) 'expiresAt': _isoDate(expiresAt),
                if (notes != null && notes.isNotEmpty) 'notes': notes,
              },
            )
            as Map<String, dynamic>;
    return SaleResponse.fromJson(data);
  }

  /// Records a repayment against an open credit sale — `POST
  /// /api/pos/sales/{id}/repayments`. The backend rejects `amount` that
  /// exceeds the remaining balance and locks the row for the duration of the
  /// request, so two concurrent repayments against the same sale can never
  /// together overpay it.
  Future<SaleResponse> repayCreditSale(
    int saleId, {
    required double amount,
    required String method,
    String? notes,
    String? idempotencyKey,
  }) async {
    final key = (idempotencyKey != null && idempotencyKey.trim().isNotEmpty)
        ? idempotencyKey.trim()
        : TerminalIdStore.uuidV4();
    final data =
        await _api.post(
              '/api/pos/sales/$saleId/repayments',
              headers: <String, dynamic>{'Idempotency-Key': key},
              data: {
                'amount': amount,
                'method': method,
                'clientRef': key,
                if (notes != null && notes.isNotEmpty) 'notes': notes,
              },
            )
            as Map<String, dynamic>;
    return SaleResponse.fromJson(data);
  }

  String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// [dateFrom]/[dateTo]: passed straight through as `Instant` query params
  /// to the backend's `SaleRepository#findFiltered` (`createdAt >= dateFrom
  /// AND createdAt < dateTo` — [dateTo] is exclusive), so callers filtering
  /// by a single calendar day should pass that day's local midnight and the
  /// NEXT day's local midnight, both converted to UTC (see
  /// `receipts_screen.dart`'s day-range helper).
  Future<List<SaleResponse>> listSales({
    String? query,
    String? status,
    DateTime? dateFrom,
    DateTime? dateTo,
  }) async {
    final data = await _api.get<List<dynamic>>(
      '/api/pos/sales',
      queryParameters: {
        if (query != null && query.isNotEmpty) 'query': query,
        if (status != null && status.isNotEmpty) 'status': status,
        if (dateFrom != null) 'dateFrom': dateFrom.toUtc().toIso8601String(),
        if (dateTo != null) 'dateTo': dateTo.toUtc().toIso8601String(),
      },
    );
    return data
        .cast<Map<String, dynamic>>()
        .map(SaleResponse.fromJson)
        .toList();
  }

  /// Replays an offline sale idempotently to the backend via `clientRef` /
  /// `Idempotency-Key`.
  Future<Map<String, dynamic>> syncOfflineSale(
    Map<String, dynamic> payload,
  ) async {
    final clientRef = payload['clientRef']?.toString();
    return _api.postBackground<Map<String, dynamic>>(
      '/api/pos/offline-sync/sales',
      data: payload,
      headers: (clientRef != null && clientRef.isNotEmpty)
          ? <String, dynamic>{'Idempotency-Key': clientRef}
          : null,
    );
  }

  List<PaymentMethodDto> _fallbackMethods() {
    return [
      PaymentMethodDto(
        id: 1,
        code: 'CASH',
        name: 'Cash',
        isCash: true,
        active: true,
      ),
      PaymentMethodDto(
        id: 2,
        code: 'CARD',
        name: 'Card',
        isCash: false,
        active: true,
      ),
      PaymentMethodDto(
        id: 3,
        code: 'ABA',
        name: 'ABA Pay',
        isCash: false,
        active: true,
      ),
      PaymentMethodDto(
        id: 4,
        code: 'KHQR',
        name: 'KHQR',
        isCash: false,
        active: true,
      ),
      PaymentMethodDto(
        id: 5,
        code: 'BANK_TRANSFER',
        name: 'Bank Transfer',
        isCash: false,
        active: true,
      ),
      PaymentMethodDto(
        id: 6,
        code: 'WING',
        name: 'Wing',
        isCash: false,
        active: true,
      ),
      PaymentMethodDto(
        id: 7,
        code: 'ACLEDA',
        name: 'ACLEDA Bank',
        isCash: false,
        active: true,
      ),
      PaymentMethodDto(
        id: 8,
        code: 'CHECK',
        name: 'Check',
        isCash: false,
        active: true,
      ),
    ];
  }
}

// ═══════════════════════════════════════════════════════════════════
// Providers
// ═══════════════════════════════════════════════════════════════════
final saleServiceProvider = Provider<SaleService>((ref) {
  return SaleService(ref.watch(apiServiceProvider));
});

final paymentMethodsProvider = FutureProvider<List<PaymentMethodDto>>((ref) {
  return ref.watch(saleServiceProvider).getPaymentMethods();
});
