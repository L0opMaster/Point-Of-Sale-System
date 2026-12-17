import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../models/waiter_cart_item.dart';

/// Result of a successful order submission — see
/// `WaiterOrderDtos.WaiterOrderResponse` on the backend.
class WaiterOrderResult {
  const WaiterOrderResult({
    required this.saleId,
    required this.saleNumber,
    required this.tableNumber,
    required this.orderSource,
    required this.acceptanceStatus,
    required this.itemCount,
    required this.grandTotal,
    required this.currency,
  });

  factory WaiterOrderResult.fromJson(final Map<String, dynamic> json) =>
      WaiterOrderResult(
        saleId: (json['saleId'] as num).toInt(),
        saleNumber: json['saleNumber'] as String? ?? '',
        tableNumber: json['tableNumber'] as String?,
        orderSource: json['orderSource'] as String? ?? 'WAITER',
        acceptanceStatus: json['acceptanceStatus'] as String? ?? 'SUBMITTED',
        itemCount: (json['itemCount'] as num?)?.toInt() ?? 0,
        grandTotal: (json['grandTotal'] as num?)?.toDouble() ?? 0,
        currency: json['currency'] as String? ?? 'KHR',
      );

  final int saleId;
  final String saleNumber;
  final String? tableNumber;
  final String orderSource;
  final String acceptanceStatus;
  final int itemCount;
  final double grandTotal;
  final String currency;
}

/// `POST /api/pos/waiter-orders` — submits the waiter's cart for a table.
/// Deliberately has no accept/reject method: only POS can accept or reject
/// what this submits (see `WaiterOrderController`'s doc comment on the
/// backend).
class WaiterOrderService {
  WaiterOrderService(this._apiService);
  final ApiService _apiService;

  Future<WaiterOrderResult> submitOrder({
    required final int tableId,
    required final String roundId,
    required final List<WaiterCartItem> items,
    final String? note,
  }) async {
    final data = await _apiService.post<Map<String, dynamic>>(
      '/api/pos/waiter-orders',
      data: <String, dynamic>{
        'tableId': tableId,
        'roundId': roundId,
        if (note != null && note.isNotEmpty) 'note': note,
        'items': items.map((final item) => item.toRequestJson()).toList(),
      },
    );
    return WaiterOrderResult.fromJson(data);
  }

  /// The kitchen ticket status for [saleId] — `WAITING`, `COOKING`,
  /// `FINISHED`, `CANCELLED`, or null if no kitchen ticket has been
  /// created for it yet (POS hasn't accepted it yet — see
  /// `Sale.acceptanceStatus`). `GET /api/pos/sales/{id}/kitchen-ticket`
  /// (see `SaleController` on the backend) — the same call the POS app
  /// makes for the same purpose. Returns the backend's own status string
  /// verbatim; this app defines no separate status of its own.
  Future<String?> getKitchenStatus(final int saleId) async {
    // A sale with no kitchen ticket yet comes back as an empty body
    // (`Content-Length: 0`, no body at all) rather than a JSON `null` —
    // Dio's transformer then hands back an empty string, not `null`, so
    // this checks the runtime type instead of casting straight to
    // `Map<String, dynamic>?` (which throws on that empty-string case).
    final data =
        await _apiService.get<dynamic>('/api/pos/sales/$saleId/kitchen-ticket');
    if (data is! Map<String, dynamic>) return null;
    return data['status'] as String?;
  }

  /// The kitchen ticket's own id for [saleId], or null if none exists yet —
  /// needed by `OrderStatusScreen`'s "Customer Received" action, which
  /// addresses the ticket by its own id (`POST /api/pos/kitchen-tickets/
  /// {id}/customer-received`), not the sale id.
  Future<int?> getKitchenTicketId(final int saleId) async {
    final data =
        await _apiService.get<dynamic>('/api/pos/sales/$saleId/kitchen-ticket');
    if (data is! Map<String, dynamic>) return null;
    return (data['id'] as num?)?.toInt();
  }
}

final Provider<WaiterOrderService> waiterOrderServiceProvider =
    Provider<WaiterOrderService>(
        (final Ref ref) => WaiterOrderService(ref.watch(apiServiceProvider)));
