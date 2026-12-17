/// Models matching the backend ReceiptResponse DTO.
/// Used by the ReceiptsScreen to render a structured receipt view.

/// Full receipt response from the backend.
class ReceiptResponse {
  final String? businessName;
  final String? address;
  final String? phone;
  final String? website;
  final String? currency;
  final String? footer;

  /// The store's tax-id line for the header; null when the sale's store has none.
  final String? taxIdLine;
  final int saleId;
  final String? saleNumber;
  final int? shiftId;
  final int? storeId;
  final String? createdAt;
  final String? cashierName;
  final String? storeName;
  final String? customerName;
  final String? customerPhone;
  final int? tableId;
  final String? tableNumber;
  final String? orderMode;
  final String? status;
  final List<ReceiptLine> lines;
  final List<ReceiptPayment> payments;
  final double subtotal;
  final double taxAmount;
  final double discountAmount;
  final double deliveryCharge;
  final double otherCharge;
  final double total;
  final double paidAmount;
  final double changeAmount;
  final double refundedAmount;

  /// Set when the sale was voided (a full refund per payment method made by
  /// the Void action) rather than refunded by hand.
  final bool voided;
  final String? voidedAt;
  final String? voidReason;
  final String? voidedBy;
  final String? voidApprover;
  final String? qrImageData;
  final String? logoUrl;

  /// KHR-per-USD rate that was in effect when this sale was created —
  /// frozen at that moment, so it stays correct even if Settings' rate
  /// changes later. Null for sales made before this was tracked.
  final double? exchangeRateKhr;

  /// ISO-8601 instant this credit sale is due — null for a non-credit sale.
  final String? creditDueAt;

  /// ISO-8601 instant the credit agreement expires — null if unset/non-credit.
  final String? creditExpiresAt;

  /// OPEN|PARTIALLY_PAID|PAID|OVERDUE|EXPIRED|CANCELLED — computed
  /// server-side, null for a sale that was never a credit sale.
  final String? creditStatus;

  /// total - paidAmount for this sale specifically.
  final double? remainingBalance;

  /// The reward redeemed on this sale, if any — see Sale.redeemedReward (backend).
  final String? redeemedRewardName;
  final int pointsRedeemed;

  /// Points earned by this specific sale — 0 if unpaid or no customer attached.
  final int pointsEarned;

  /// The customer's points balance right after this sale — null if no customer is attached.
  final int? customerLoyaltyPoints;

  ReceiptResponse({
    this.businessName,
    this.address,
    this.phone,
    this.website,
    this.currency,
    this.footer,
    this.taxIdLine,
    required this.saleId,
    this.saleNumber,
    this.shiftId,
    this.storeId,
    this.createdAt,
    this.cashierName,
    this.storeName,
    this.customerName,
    this.customerPhone,
    this.tableId,
    this.tableNumber,
    this.orderMode,
    this.status,
    this.lines = const [],
    this.payments = const [],
    this.subtotal = 0,
    this.taxAmount = 0,
    this.discountAmount = 0,
    this.deliveryCharge = 0,
    this.otherCharge = 0,
    this.total = 0,
    this.paidAmount = 0,
    this.changeAmount = 0,
    this.refundedAmount = 0,
    this.voided = false,
    this.voidedAt,
    this.voidReason,
    this.voidedBy,
    this.voidApprover,
    this.qrImageData,
    this.logoUrl,
    this.exchangeRateKhr,
    this.creditDueAt,
    this.creditExpiresAt,
    this.creditStatus,
    this.remainingBalance,
    this.redeemedRewardName,
    this.pointsRedeemed = 0,
    this.pointsEarned = 0,
    this.customerLoyaltyPoints,
  });

  factory ReceiptResponse.fromJson(Map<String, dynamic> json) {
    return ReceiptResponse(
      businessName: json['businessName'] as String?,
      address: json['address'] as String?,
      phone: json['phone'] as String?,
      website: json['website'] as String?,
      currency: json['currency'] as String?,
      footer: json['footer'] as String?,
      taxIdLine: json['taxIdLine'] as String?,
      saleId: (json['saleId'] as num?)?.toInt() ?? 0,
      saleNumber: json['saleNumber'] as String?,
      shiftId: (json['shiftId'] as num?)?.toInt(),
      storeId: (json['storeId'] as num?)?.toInt(),
      createdAt: json['createdAt'] as String?,
      cashierName: json['cashierName'] as String?,
      storeName: json['storeName'] as String?,
      customerName: json['customerName'] as String?,
      customerPhone: json['customerPhone'] as String?,
      tableId: (json['tableId'] as num?)?.toInt(),
      tableNumber: json['tableNumber'] as String?,
      orderMode: json['orderMode'] as String?,
      status: json['status'] as String?,
      lines:
          (json['lines'] as List<dynamic>?)
              ?.map((e) => ReceiptLine.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      payments:
          (json['payments'] as List<dynamic>?)
              ?.map((e) => ReceiptPayment.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0,
      taxAmount: (json['taxAmount'] as num?)?.toDouble() ?? 0,
      discountAmount: (json['discountAmount'] as num?)?.toDouble() ?? 0,
      deliveryCharge: (json['deliveryCharge'] as num?)?.toDouble() ?? 0,
      otherCharge: (json['otherCharge'] as num?)?.toDouble() ?? 0,
      total: (json['total'] as num?)?.toDouble() ?? 0,
      paidAmount: (json['paidAmount'] as num?)?.toDouble() ?? 0,
      changeAmount: (json['changeAmount'] as num?)?.toDouble() ?? 0,
      refundedAmount: (json['refundedAmount'] as num?)?.toDouble() ?? 0,
      voided: json['voided'] == true,
      voidedAt: json['voidedAt'] as String?,
      voidReason: json['voidReason'] as String?,
      voidedBy: json['voidedBy'] as String?,
      voidApprover: json['voidApprover'] as String?,
      qrImageData: json['qrImageData'] as String?,
      logoUrl: json['logoUrl'] as String?,
      exchangeRateKhr: (json['exchangeRateKhr'] as num?)?.toDouble(),
      creditDueAt: json['creditDueAt'] as String?,
      creditExpiresAt: json['creditExpiresAt'] as String?,
      creditStatus: json['creditStatus'] as String?,
      remainingBalance: (json['remainingBalance'] as num?)?.toDouble(),
      redeemedRewardName: json['redeemedRewardName'] as String?,
      pointsRedeemed: (json['pointsRedeemed'] as num?)?.toInt() ?? 0,
      pointsEarned: (json['pointsEarned'] as num?)?.toInt() ?? 0,
      customerLoyaltyPoints: json['customerLoyaltyPoints'] as int?,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (businessName != null) 'businessName': businessName,
    if (address != null) 'address': address,
    if (phone != null) 'phone': phone,
    if (website != null) 'website': website,
    if (currency != null) 'currency': currency,
    if (footer != null) 'footer': footer,
    if (taxIdLine != null) 'taxIdLine': taxIdLine,
    'saleId': saleId,
    if (saleNumber != null) 'saleNumber': saleNumber,
    if (shiftId != null) 'shiftId': shiftId,
    if (storeId != null) 'storeId': storeId,
    if (createdAt != null) 'createdAt': createdAt,
    if (cashierName != null) 'cashierName': cashierName,
    if (storeName != null) 'storeName': storeName,
    if (customerName != null) 'customerName': customerName,
    if (customerPhone != null) 'customerPhone': customerPhone,
    if (tableId != null) 'tableId': tableId,
    if (tableNumber != null) 'tableNumber': tableNumber,
    if (orderMode != null) 'orderMode': orderMode,
    if (status != null) 'status': status,
    'lines': lines.map((l) => l.toJson()).toList(),
    'payments': payments.map((p) => p.toJson()).toList(),
    'subtotal': subtotal,
    'taxAmount': taxAmount,
    'discountAmount': discountAmount,
    'deliveryCharge': deliveryCharge,
    'otherCharge': otherCharge,
    'total': total,
    'paidAmount': paidAmount,
    'changeAmount': changeAmount,
    'refundedAmount': refundedAmount,
    'voided': voided,
    if (voidedAt != null) 'voidedAt': voidedAt,
    if (voidReason != null) 'voidReason': voidReason,
    if (voidedBy != null) 'voidedBy': voidedBy,
    if (voidApprover != null) 'voidApprover': voidApprover,
    if (qrImageData != null) 'qrImageData': qrImageData,
    if (logoUrl != null) 'logoUrl': logoUrl,
    if (exchangeRateKhr != null) 'exchangeRateKhr': exchangeRateKhr,
    if (creditDueAt != null) 'creditDueAt': creditDueAt,
    if (creditExpiresAt != null) 'creditExpiresAt': creditExpiresAt,
    if (creditStatus != null) 'creditStatus': creditStatus,
    if (remainingBalance != null) 'remainingBalance': remainingBalance,
    if (redeemedRewardName != null) 'redeemedRewardName': redeemedRewardName,
    'pointsRedeemed': pointsRedeemed,
    'pointsEarned': pointsEarned,
    if (customerLoyaltyPoints != null)
      'customerLoyaltyPoints': customerLoyaltyPoints,
  };
}

/// A single line item on a receipt.
class ReceiptLine {
  final int? saleLineId;
  final String? nameEn;
  final String? nameKm;
  final double qty;
  final String? unitSymbol;
  final double unitPrice;
  final double lineTotal;
  final double refundedQty;

  /// Sum of modifier price deltas baked into [unitPrice] — e.g. 0.50 for a
  /// single "Large +$0.50" option. Zero when the line has no modifiers.
  final double modifierAmount;

  /// Human-readable modifier choices for this line, e.g.
  /// `"Sugar Level: 50%"` — set only when the sale line had any.
  final String? modifierSummary;

  /// [unitPrice] with [modifierAmount] backed out — the plain product price.
  double get basePrice => unitPrice - modifierAmount;

  ReceiptLine({
    this.saleLineId,
    this.nameEn,
    this.nameKm,
    this.qty = 0,
    this.unitSymbol,
    this.unitPrice = 0,
    this.lineTotal = 0,
    this.refundedQty = 0,
    this.modifierAmount = 0,
    this.modifierSummary,
  });

  factory ReceiptLine.fromJson(Map<String, dynamic> json) {
    return ReceiptLine(
      saleLineId: (json['saleLineId'] as num?)?.toInt(),
      nameEn: json['nameEn'] as String?,
      nameKm: json['nameKm'] as String?,
      qty: (json['qty'] as num?)?.toDouble() ?? 0,
      unitSymbol: json['unitSymbol'] as String?,
      unitPrice: (json['unitPrice'] as num?)?.toDouble() ?? 0,
      lineTotal: (json['lineTotal'] as num?)?.toDouble() ?? 0,
      refundedQty: (json['refundedQty'] as num?)?.toDouble() ?? 0,
      modifierAmount: (json['modifierAmount'] as num?)?.toDouble() ?? 0,
      modifierSummary: json['modifierSummary'] as String?,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (saleLineId != null) 'saleLineId': saleLineId,
    if (nameEn != null) 'nameEn': nameEn,
    if (nameKm != null) 'nameKm': nameKm,
    'qty': qty,
    if (unitSymbol != null) 'unitSymbol': unitSymbol,
    'unitPrice': unitPrice,
    'lineTotal': lineTotal,
    'refundedQty': refundedQty,
    'modifierAmount': modifierAmount,
    if (modifierSummary != null) 'modifierSummary': modifierSummary,
  };
}

/// A single payment on a receipt.
class ReceiptPayment {
  final String? method;
  final double amount;

  ReceiptPayment({this.method, this.amount = 0});

  factory ReceiptPayment.fromJson(Map<String, dynamic> json) {
    return ReceiptPayment(
      method: json['method'] as String?,
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (method != null) 'method': method,
    'amount': amount,
  };
}
