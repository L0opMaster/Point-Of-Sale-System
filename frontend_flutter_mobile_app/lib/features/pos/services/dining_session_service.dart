import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../models/dining_session_models.dart';

/// Talks to the backend's `/api/pos/dining-sessions` endpoints (see
/// `DiningSessionController`/`DiningSessionService` on the backend) — both
/// the read side (open sessions / one session's detail) and the two
/// session-level settlement actions (pay / credit the whole open bill).
/// Deliberately separate from `SaleService`'s per-Sale `pay`/`credit`
/// (`POST /api/pos/sales/{id}/pay|credit`), which stays exactly as-is for
/// walk-in tickets — settling a table session must never fall back to the
/// create-new-Sale -> pay -> release-held-ticket flow those use.
abstract class DiningSessionService {
  final ApiService api;
  DiningSessionService(this.api);

  /// Every table's dining session that is currently OPEN with a positive
  /// balance due — `GET /api/pos/dining-sessions/open`. This is the list
  /// that lets "Table 1: Order #101/#102/#103" render as one open bill
  /// instead of three unrelated held tickets.
  Future<List<DiningSession>> listOpen();

  /// One session's full detail — its orders and combined open bill —
  /// `GET /api/pos/dining-sessions/{id}`.
  Future<DiningSession> getById(int id);

  /// [tableId]'s currently OPEN session, if any — `GET
  /// /api/pos/dining-sessions/active?tableId=X`. Null when the table has no
  /// active session right now (backend returns an empty body in that case).
  /// This is what lets the table grid answer "what's this table's ticket?"
  /// directly, instead of only surfacing sessions through the Open Tickets
  /// list.
  Future<DiningSession?> getActive(int tableId);

  /// Pays session [sessionId]'s whole open bill in one shot and closes the
  /// session — `POST /api/pos/dining-sessions/{id}/pay`. [payments] is the
  /// same `{method, amount}` shape `SaleService.paySale` already sends;
  /// the backend requires the tendered total to cover the entire balance
  /// due (all-or-nothing — a partial payment against one order still goes
  /// through the per-Sale endpoint instead).
  ///
  /// [customerId]/[redeemedRewardId] mirror the backend's
  /// `SaleDtos.PayRequest` fields of the same name (`LoyaltyService#applyReward`
  /// via `SaleService#payDiningSessionBill`) — without them the backend still
  /// earns points for whichever customer is already on the bill's orders,
  /// but a reward can't be redeemed and a still-customer-less bill can't
  /// attach one either.
  Future<SessionBillReceipt> payOpenBill(
    int sessionId,
    List<Map<String, dynamic>> payments, {
    int? customerId,
    int? redeemedRewardId,
  });

  /// What paying [sessionIds]' bills costs with [redeemedRewardId] redeemed
  /// (none if null) — `POST /api/pos/dining-sessions/bill-preview`. Read-only.
  /// Null means "no preview available" (this base class's default, for
  /// implementations that don't talk to the backend); callers then fall back
  /// to what they already know.
  Future<BillPreview?> previewBill(
    List<int> sessionIds, {
    int? redeemedRewardId,
  }) async => null;

  /// Converts session [sessionId]'s whole open bill to customer debt and
  /// closes the session — `POST /api/pos/dining-sessions/{id}/credit`.
  Future<SessionCreditReceipt> creditOpenBill(
    int sessionId, {
    required int customerId,
    String? dueDate,
    String? expiresAt,
    String? notes,
  });

  /// Pays several tables' open bills together in one combined payment and
  /// closes every one of those sessions — `POST
  /// /api/pos/dining-sessions/pay-combined`. [sessionIds] must be at least
  /// two of the sessions returned by [listOpen]; [payments] is the same
  /// `{method, amount}` shape [payOpenBill] sends, tendered against the
  /// combined balance due across every selected table. All-or-nothing on
  /// the backend: either every selected table ends up PAID and CLOSED, or
  /// none of them do.
  Future<CombinedBillReceipt> payCombined(
    List<int> sessionIds,
    List<Map<String, dynamic>> payments, {
    int? customerId,
    int? redeemedRewardId,
  });

  /// Converts several tables' open bills to ONE customer's combined debt at
  /// once and closes every one of those sessions — `POST
  /// /api/pos/dining-sessions/credit-combined`. Same all-or-nothing
  /// contract as [payCombined], but for the debt path — [customerId] is
  /// always required here (unlike the cash/card combined payment, credit
  /// must always be owed by someone).
  Future<CombinedBillCreditReceipt> creditCombined(
    List<int> sessionIds, {
    required int customerId,
    String? dueDate,
    String? expiresAt,
    String? notes,
  });

  /// Sends every currently-unsent order in session [sessionId] to the
  /// kitchen — `POST /api/pos/dining-sessions/{id}/send-to-kitchen`. Never
  /// resends an order that already has a kitchen ticket (see
  /// `DiningSessionOrderSummary.sentToKitchen`), so this is safe to call
  /// repeatedly — a call with nothing unsent just returns 0. Returns the
  /// number of orders actually sent by this call, for a confirmation
  /// snackbar.
  Future<int> sendToKitchen(int sessionId);

  /// Moves [sessionId]'s whole open tab (every unpaid order on it) to the free
  /// table [targetTableId] — `POST /api/pos/dining-sessions/{id}/move-table`.
  /// The backend refuses (message in the thrown error) when the target is in
  /// use or an order of the tab is checked out into a cart. Returns the
  /// session as it now stands, on its new table.
  Future<DiningSession> moveTable(int sessionId, int targetTableId) =>
      throw UnimplementedError('moveTable');
}

class ApiDiningSessionService extends DiningSessionService {
  ApiDiningSessionService(super.api);

  static const String _base = '/api/pos/dining-sessions';

  @override
  Future<List<DiningSession>> listOpen() async {
    final response = await api.get<List<dynamic>>('$_base/open');
    return response
        .cast<Map<String, dynamic>>()
        .map(DiningSession.fromJson)
        .toList();
  }

  @override
  Future<DiningSession> getById(int id) async {
    final response = await api.get<Map<String, dynamic>>('$_base/$id');
    return DiningSession.fromJson(response);
  }

  @override
  Future<DiningSession?> getActive(int tableId) async {
    return api.get<DiningSession?>(
      '$_base/active',
      queryParameters: {'tableId': tableId},
      // The backend writes no body at all for a null result (see
      // DiningSessionController#active) — Dio decodes that as either null
      // or an empty string depending on platform, so guard both.
      fromJson: (data) {
        if (data == null) return null;
        if (data is String && data.isEmpty) return null;
        return DiningSession.fromJson(data as Map<String, dynamic>);
      },
    );
  }

  @override
  Future<SessionBillReceipt> payOpenBill(
    int sessionId,
    List<Map<String, dynamic>> payments, {
    int? customerId,
    int? redeemedRewardId,
  }) async {
    final response = await api.post<Map<String, dynamic>>(
      '$_base/$sessionId/pay',
      data: {
        'payments': payments,
        if (customerId != null) 'customerId': customerId,
        if (redeemedRewardId != null) 'redeemedRewardId': redeemedRewardId,
      },
    );
    return SessionBillReceipt.fromJson(response);
  }

  @override
  Future<BillPreview?> previewBill(
    List<int> sessionIds, {
    int? redeemedRewardId,
  }) async {
    final response = await api.post<Map<String, dynamic>>(
      '$_base/bill-preview',
      data: {
        'sessionIds': sessionIds,
        if (redeemedRewardId != null) 'redeemedRewardId': redeemedRewardId,
      },
    );
    return BillPreview.fromJson(response);
  }

  @override
  Future<SessionCreditReceipt> creditOpenBill(
    int sessionId, {
    required int customerId,
    String? dueDate,
    String? expiresAt,
    String? notes,
  }) async {
    final response = await api.post<Map<String, dynamic>>(
      '$_base/$sessionId/credit',
      data: {
        'customerId': customerId,
        if (dueDate != null) 'dueDate': dueDate,
        if (expiresAt != null) 'expiresAt': expiresAt,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
      },
    );
    return SessionCreditReceipt.fromJson(response);
  }

  @override
  Future<CombinedBillReceipt> payCombined(
    List<int> sessionIds,
    List<Map<String, dynamic>> payments, {
    int? customerId,
    int? redeemedRewardId,
  }) async {
    final response = await api.post<Map<String, dynamic>>(
      '$_base/pay-combined',
      data: {
        'sessionIds': sessionIds,
        'payments': payments,
        if (customerId != null) 'customerId': customerId,
        if (redeemedRewardId != null) 'redeemedRewardId': redeemedRewardId,
      },
    );
    return CombinedBillReceipt.fromJson(response);
  }

  @override
  Future<CombinedBillCreditReceipt> creditCombined(
    List<int> sessionIds, {
    required int customerId,
    String? dueDate,
    String? expiresAt,
    String? notes,
  }) async {
    final response = await api.post<Map<String, dynamic>>(
      '$_base/credit-combined',
      data: {
        'sessionIds': sessionIds,
        'customerId': customerId,
        if (dueDate != null) 'dueDate': dueDate,
        if (expiresAt != null) 'expiresAt': expiresAt,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
      },
    );
    return CombinedBillCreditReceipt.fromJson(response);
  }

  @override
  Future<int> sendToKitchen(int sessionId) async {
    final response = await api.post<List<dynamic>>(
      '$_base/$sessionId/send-to-kitchen',
    );
    return response.length;
  }

  @override
  Future<DiningSession> moveTable(int sessionId, int targetTableId) async {
    final response = await api.post<Map<String, dynamic>>(
      '$_base/$sessionId/move-table',
      data: {'targetTableId': targetTableId},
    );
    return DiningSession.fromJson(response);
  }
}

final Provider<DiningSessionService> diningSessionServiceProvider =
    Provider<DiningSessionService>((final ref) {
      final ApiService api = ref.read(apiServiceProvider);
      return ApiDiningSessionService(api);
    });
