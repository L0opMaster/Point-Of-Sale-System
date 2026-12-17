/// A day-to-day purchase with no supplier (market, shop): what was bought,
/// how much, in which unit, and what it cost. Mirrors
/// DailyPurchaseDtos.DailyPurchaseResponse (`/api/daily-purchases`).
class DailyPurchase {
  final int? id;
  final String purchaseDate;
  final String itemName;
  final double quantity;
  final String? unit;
  final double unitPrice;
  final double totalPrice;
  final String? note;
  final String? createdByName;

  const DailyPurchase({
    this.id,
    required this.purchaseDate,
    required this.itemName,
    required this.quantity,
    this.unit,
    required this.unitPrice,
    required this.totalPrice,
    this.note,
    this.createdByName,
  });

  factory DailyPurchase.fromJson(Map<String, dynamic> json) => DailyPurchase(
        id: (json['id'] as num?)?.toInt(),
        purchaseDate: json['purchaseDate'] as String? ?? '',
        itemName: json['itemName'] as String? ?? '',
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
        unit: json['unit'] as String?,
        unitPrice: (json['unitPrice'] as num?)?.toDouble() ?? 0,
        totalPrice: (json['totalPrice'] as num?)?.toDouble() ?? 0,
        note: json['note'] as String?,
        createdByName: json['createdByName'] as String?,
      );

  /// Request body for create / update (DailyPurchaseRequest).
  Map<String, dynamic> toJson() => {
        'purchaseDate': purchaseDate,
        'itemName': itemName,
        'quantity': quantity,
        if (unit != null && unit!.isNotEmpty) 'unit': unit,
        'unitPrice': unitPrice,
        'totalPrice': totalPrice,
        if (note != null && note!.isNotEmpty) 'note': note,
      };
}

/// What a period's purchases add up to.
class DailyPurchaseSummary {
  final int count;
  final double totalAmount;

  const DailyPurchaseSummary({this.count = 0, this.totalAmount = 0});

  factory DailyPurchaseSummary.fromJson(Map<String, dynamic> json) =>
      DailyPurchaseSummary(
        count: (json['count'] as num?)?.toInt() ?? 0,
        totalAmount: (json['totalAmount'] as num?)?.toDouble() ?? 0,
      );
}
