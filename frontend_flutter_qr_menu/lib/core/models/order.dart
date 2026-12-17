/// Mirrors `QrPublicDtos.QrOrderResponse` (POST /orders response).
class OrderConfirmation {
  const OrderConfirmation({
    required this.saleId,
    required this.saleNumber,
    required this.tableNumber,
    required this.itemCount,
    required this.grandTotal,
    required this.currency,
    required this.created,
  });

  factory OrderConfirmation.fromJson(Map<String, dynamic> json) =>
      OrderConfirmation(
        saleId: (json['saleId'] as num).toInt(),
        saleNumber: json['saleNumber'] as String? ?? '',
        tableNumber: json['tableNumber'] as String? ?? '',
        itemCount: (json['itemCount'] as num?)?.toInt() ?? 0,
        grandTotal: (json['grandTotal'] as num?)?.toDouble() ?? 0.0,
        currency: json['currency'] as String? ?? 'USD',
        created: json['created'] as bool? ?? true,
      );

  final int saleId;
  final String saleNumber;
  final String tableNumber;
  final int itemCount;
  final double grandTotal;
  final String currency;
  final bool created;
}

/// The only four honest customer-facing statuses the backend ever returns.
enum OrderStatus { sent, completed, cancelled, rejected }

OrderStatus orderStatusFromString(String value) {
  switch (value.toUpperCase()) {
    case 'COMPLETED':
      return OrderStatus.completed;
    case 'CANCELLED':
      return OrderStatus.cancelled;
    case 'REJECTED':
      return OrderStatus.rejected;
    case 'SENT':
    default:
      return OrderStatus.sent;
  }
}

/// Mirrors `QrPublicDtos.QrOrderStatusResponse` (GET /orders/{id} response).
class OrderStatusInfo {
  const OrderStatusInfo({
    required this.saleId,
    required this.saleNumber,
    required this.tableNumber,
    required this.status,
    required this.itemCount,
    required this.grandTotal,
    required this.currency,
  });

  factory OrderStatusInfo.fromJson(Map<String, dynamic> json) =>
      OrderStatusInfo(
        saleId: (json['saleId'] as num).toInt(),
        saleNumber: json['saleNumber'] as String? ?? '',
        tableNumber: json['tableNumber'] as String? ?? '',
        status: orderStatusFromString(json['status'] as String? ?? 'SENT'),
        itemCount: (json['itemCount'] as num?)?.toInt() ?? 0,
        grandTotal: (json['grandTotal'] as num?)?.toDouble() ?? 0.0,
        currency: json['currency'] as String? ?? 'USD',
      );

  final int saleId;
  final String saleNumber;
  final String tableNumber;
  final OrderStatus status;
  final int itemCount;
  final double grandTotal;
  final String currency;
}
