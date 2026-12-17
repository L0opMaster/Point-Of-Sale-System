/// Models for Advanced Inventory Management — Stock Adjustments, Inventory
/// Counts, Transfer Orders, Purchase Orders, Suppliers, Inventory History
/// and Valuation. Field shapes are matched directly against the backend
/// DTOs (InventoryDtos, SupplierDtos, PurchasingWorkflowDtos, TransferDtos)
/// rather than guessed — see each class for which backend DTO it mirrors.

// ─────────────────────────────────────────────────────────────
// Stock Movement (backs both Stock Adjustments and Inventory History —
// same backend shape: InventoryDtos.StockMovementResponse, from
// GET /api/inventory/movements).
// ─────────────────────────────────────────────────────────────
class StockMovementEntry {
  final int? id;
  final int productId;
  final String productName;
  final int? storeId;
  final String? storeName;
  final String movementType;
  final double quantity;
  final String? reason;
  final String? createdBy;
  final DateTime createdAt;

  StockMovementEntry({
    this.id,
    required this.productId,
    required this.productName,
    this.storeId,
    this.storeName,
    required this.movementType,
    required this.quantity,
    this.reason,
    this.createdBy,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  factory StockMovementEntry.fromJson(Map<String, dynamic> json) {
    return StockMovementEntry(
      id: (json['id'] as num?)?.toInt(),
      productId: (json['productId'] as num?)?.toInt() ?? 0,
      productName: json['productNameEn'] as String? ?? '',
      storeId: (json['storeId'] as num?)?.toInt(),
      storeName: json['storeName'] as String?,
      movementType: json['movementType'] as String? ?? '',
      quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
      reason: json['reason'] as String?,
      createdBy: json['createdBy'] as String?,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}

/// Request payload to record a manual stock adjustment.
/// Mirrors InventoryDtos.StockAdjustRequest (POST /api/inventory/adjust).
class StockAdjustmentRequest {
  final int productId;
  final double quantity;
  /// The device's trusted store (see inventoryStoreProvider) - the backend rejects any other.
  final int storeId;
  final String? reason;

  StockAdjustmentRequest({
    required this.productId,
    required this.quantity,
    required this.storeId,
    this.reason,
  });

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'quantity': quantity,
        'storeId': storeId,
        if (reason != null) 'reason': reason,
      };
}

// ─────────────────────────────────────────────────────────────
// Inventory Count
// ─────────────────────────────────────────────────────────────
enum CountStatus { draft, inProgress, completed, cancelled }

extension CountStatusExt on CountStatus {
  String get label {
    switch (this) {
      case CountStatus.draft:
        return 'Draft';
      case CountStatus.inProgress:
        return 'In Progress';
      case CountStatus.completed:
        return 'Completed';
      case CountStatus.cancelled:
        return 'Cancelled';
    }
  }
}

class InventoryCountItem {
  final int? snapshotId;
  final int productId;
  final String productName;

  /// Stock when the count was started (the snapshot).
  final double snapshotStock;

  /// System quantity at the moment the physical count was submitted. null until
  /// the line is counted, and on counts made before this was recorded (legacy).
  final double? expectedAtCount;

  /// What was physically counted. null means NOT COUNTED YET - never the same
  /// thing as 0, which is a valid count.
  final double? countedStock;

  /// counted - expectedAtCount, fixed by the backend when the count is
  /// submitted. null = not counted (not "0", which means counted and matching).
  final double? discrepancy;

  /// The correction added to stock when the line was posted; null until posted
  /// (and on legacy lines).
  final double? appliedVariance;
  final DateTime? countedAt;
  final String? countedBy;
  final DateTime? postedAt;
  final String? postedBy;
  final String? countStatus;

  InventoryCountItem({
    this.snapshotId,
    required this.productId,
    required this.productName,
    required this.snapshotStock,
    this.expectedAtCount,
    this.countedStock,
    this.discrepancy,
    this.appliedVariance,
    this.countedAt,
    this.countedBy,
    this.postedAt,
    this.postedBy,
    this.countStatus,
  });

  /// The quantity to compare the physical count with: what the system held when
  /// it was counted, or - before that - the snapshot.
  double get expectedStock => expectedAtCount ?? snapshotStock;

  bool get isCounted => countedStock != null;

  bool get isPosted =>
      (countStatus ?? '').toUpperCase() == 'POSTED' || postedAt != null;

  /// A posted line is final; SNAPSHOT and COUNTED lines can be (re)counted.
  bool get canEdit => snapshotId != null && !isPosted;

  /// Counted and not yet posted: something the Post action would apply.
  bool get canPost => isCounted && !isPosted;

  /// Takes part in the variance totals: it has a variance, and it is either POSTED
  /// (a legacy POSTED line keeps its stored variance - the final recorded result) or
  /// COUNTED against an expected-at-count the backend froze. A COUNTED line without
  /// expectedAtCount predates the hybrid model, is not settled (it has to be counted
  /// again before it can be posted) and is left out; SNAPSHOT lines have no variance.
  bool get countsTowardVariance {
    if (discrepancy == null) return false;
    if (isPosted) return true;
    return (countStatus ?? '').toUpperCase() == 'COUNTED' && expectedAtCount != null;
  }

  static double? _number(Object? value) => (value as num?)?.toDouble();

  static DateTime? _time(Object? value) {
    if (value is String) return DateTime.tryParse(value);
    if (value is num) {
      // Jackson writes an Instant as epoch seconds when timestamps are on.
      return DateTime.fromMillisecondsSinceEpoch(
        (value * 1000).round(),
        isUtc: true,
      );
    }
    return null;
  }

  factory InventoryCountItem.fromJson(Map<String, dynamic> json) {
    return InventoryCountItem(
      snapshotId: (json['snapshotId'] as num?)?.toInt(),
      productId: (json['productId'] as num?)?.toInt() ?? 0,
      productName: json['productNameEn'] as String? ?? '',
      snapshotStock: _number(json['expectedQuantity']) ?? 0,
      expectedAtCount: _number(json['expectedAtCount']),
      countedStock: _number(json['countedQuantity']),
      discrepancy: _number(json['varianceQuantity']),
      appliedVariance: _number(json['appliedVariance']),
      countedAt: _time(json['countedAt']),
      countedBy: json['countedBy'] as String?,
      postedAt: _time(json['postedAt']),
      postedBy: json['postedBy'] as String?,
      countStatus: json['countStatus'] as String?,
    );
  }
}

/// Net / gross variance of a count, in whole hundredths so that sums of
/// 2-decimal quantities are exact (0.10 + 0.20 is 30, not 0.30000000000000004).
/// Based on the physical-count variance (varianceQuantity), never on appliedVariance.
class CountVarianceSummary {
  const CountVarianceSummary({
    required this.netHundredths,
    required this.grossHundredths,
    required this.countedLineCount,
  });

  /// Σ variance - positive: net overage, negative: net shortage.
  final int netHundredths;

  /// Σ |variance| - positive and negative differences do not cancel.
  final int grossHundredths;

  /// Lines that take part in the totals (see [InventoryCountItem.countsTowardVariance]).
  final int countedLineCount;

  double get net => netHundredths / 100;
  double get gross => grossHundredths / 100;
}

/// A day's inventory count — grouped client-side from InventoryCountItem
/// entries returned by GET /api/inventory/counts?date=...&storeId=....
/// There's no single backend "count" entity; a count is just "the set of
/// snapshot entries for a given date".
class InventoryCount {
  final String snapshotDate;
  final CountStatus status;
  final List<InventoryCountItem> items;

  InventoryCount({
    required this.snapshotDate,
    required this.status,
    this.items = const [],
  });

  /// The variance totals - the one place they are calculated. Quantities have two
  /// decimals, so each variance is turned into whole hundredths and summed as
  /// integers; nothing is rounded line by line.
  CountVarianceSummary get varianceSummary {
    var net = 0;
    var gross = 0;
    var counted = 0;
    for (final item in items) {
      if (!item.countsTowardVariance) continue;
      final hundredths = (item.discrepancy! * 100).round();
      net += hundredths;
      gross += hundredths.abs();
      counted++;
    }
    return CountVarianceSummary(
      netHundredths: net,
      grossHundredths: gross,
      countedLineCount: counted,
    );
  }

  /// True when at least one line is counted and not yet posted - the only case
  /// where posting does anything. A count can mix POSTED, COUNTED and
  /// uncounted lines.
  bool get hasUnpostedCountedLines => items.any((item) => item.canPost);

  int get itemCount => items.length;
}

// ─────────────────────────────────────────────────────────────
// Supplier — mirrors SupplierDtos.SupplierRequest / SupplierResponse.
// ─────────────────────────────────────────────────────────────
class Supplier {
  final int? id;
  final String name;
  final String? contactPerson;
  final String? phone;
  final String? email;
  final String? address;
  final String? paymentTerms;
  final int? leadTimeDays;
  final String? taxId;
  final String defaultCurrency;
  final bool active;
  final String? notes;

  // Response-only fields (ignored on create/update).
  final int? catalogItemCount;
  final double? openPayable;
  final String? lastPurchaseDate;

  Supplier({
    this.id,
    required this.name,
    this.contactPerson,
    this.phone,
    this.email,
    this.address,
    this.paymentTerms,
    this.leadTimeDays,
    this.taxId,
    this.defaultCurrency = 'KHR',
    this.active = true,
    this.notes,
    this.catalogItemCount,
    this.openPayable,
    this.lastPurchaseDate,
  });

  factory Supplier.fromJson(Map<String, dynamic> json) => Supplier(
        id: (json['id'] as num?)?.toInt(),
        name: json['name'] as String? ?? '',
        contactPerson: json['contactPerson'] as String?,
        phone: json['phone'] as String?,
        email: json['email'] as String?,
        address: json['address'] as String?,
        paymentTerms: json['paymentTerms'] as String?,
        leadTimeDays: (json['leadTimeDays'] as num?)?.toInt(),
        taxId: json['taxId'] as String?,
        defaultCurrency: json['defaultCurrency'] as String? ?? 'KHR',
        active: json['active'] as bool? ?? true,
        notes: json['notes'] as String?,
        catalogItemCount: (json['catalogItemCount'] as num?)?.toInt(),
        openPayable: (json['openPayable'] as num?)?.toDouble(),
        lastPurchaseDate: json['lastPurchaseDate'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        if (contactPerson != null) 'contactPerson': contactPerson,
        if (phone != null) 'phone': phone,
        if (email != null) 'email': email,
        if (address != null) 'address': address,
        if (paymentTerms != null) 'paymentTerms': paymentTerms,
        if (leadTimeDays != null) 'leadTimeDays': leadTimeDays,
        if (taxId != null) 'taxId': taxId,
        'defaultCurrency': defaultCurrency,
        'active': active,
        if (notes != null) 'notes': notes,
      };
}

// ─────────────────────────────────────────────────────────────
// Purchase Order — mirrors PurchasingWorkflowDtos.PurchaseOrderRequest /
// PurchaseOrderResponse (POST/GET/PUT /api/purchase-orders, transitions
// via POST /api/purchase-orders/{id}/{action}).
// ─────────────────────────────────────────────────────────────
class PurchaseOrderLine {
  final int? id;
  final int productId;
  final String? productNameEn;
  final double quantity;
  final double? receivedQuantity;
  final double unitCost;
  final double? lineTotal;
  final String? lineNote;

  PurchaseOrderLine({
    this.id,
    required this.productId,
    this.productNameEn,
    required this.quantity,
    this.receivedQuantity,
    required this.unitCost,
    this.lineTotal,
    this.lineNote,
  });

  /// How much of this line has still to arrive.
  double get openQuantity {
    final open = quantity - (receivedQuantity ?? 0);
    if (open < 0) return 0;
    // Purchasing documents hold at most 3 decimals (V161), so the exact difference has at most 3 as well; rounding to 3
    // removes the floating-point noise (0.3 - 0.1 = 0.19999999999999998) that the server would otherwise refuse when this
    // value is sent back untouched by the Receive goods dialog, without cutting a real third decimal (1.125 - 0.5).
    return double.parse(open.toStringAsFixed(3));
  }

  factory PurchaseOrderLine.fromJson(Map<String, dynamic> json) =>
      PurchaseOrderLine(
        id: (json['id'] as num?)?.toInt(),
        productId: (json['productId'] as num?)?.toInt() ?? 0,
        productNameEn: json['productNameEn'] as String?,
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
        receivedQuantity: (json['receivedQuantity'] as num?)?.toDouble(),
        unitCost: (json['unitCost'] as num?)?.toDouble() ?? 0,
        lineTotal: (json['lineTotal'] as num?)?.toDouble(),
        lineNote: json['lineNote'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'quantity': quantity,
        'unitCost': unitCost,
        if (lineNote != null) 'lineNote': lineNote,
      };
}

/// One line of a goods receipt to post against a purchase order — mirrors
/// PurchasingWorkflowDtos.PurchaseDocumentLineRequest (POST /api/goods-receipts).
/// [purchaseOrderLineId] ties it to the PO line it fulfils so the backend can
/// track how much of that line is still open.
class GoodsReceiptLineInput {
  final int purchaseOrderLineId;
  final int productId;
  final double quantity;
  final double unitCost;

  const GoodsReceiptLineInput({
    required this.purchaseOrderLineId,
    required this.productId,
    required this.quantity,
    required this.unitCost,
  });

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'purchaseOrderLineId': purchaseOrderLineId,
        'quantity': quantity,
        'unitCost': unitCost,
      };
}

class PurchaseOrder {
  final int? id;
  final String? referenceNumber;
  final int supplierId;
  final String? supplierName;
  final int? storeId;
  final String? storeName;
  final String status;
  final DateTime? orderDeadline;
  final DateTime? expectedArrival;
  final double taxRate;
  final double? subtotal;
  final double? taxAmount;
  final double? totalAmount;
  final String? notes;
  final List<PurchaseOrderLine> lines;

  PurchaseOrder({
    this.id,
    this.referenceNumber,
    required this.supplierId,
    this.supplierName,
    this.storeId,
    this.storeName,
    this.status = 'DRAFT',
    this.orderDeadline,
    this.expectedArrival,
    this.taxRate = 0,
    this.subtotal,
    this.taxAmount,
    this.totalAmount,
    this.notes,
    this.lines = const [],
  });

  int get totalItems => lines.length;

  factory PurchaseOrder.fromJson(Map<String, dynamic> json) => PurchaseOrder(
        id: (json['id'] as num?)?.toInt(),
        referenceNumber: json['referenceNumber'] as String?,
        supplierId: (json['supplierId'] as num?)?.toInt() ?? 0,
        supplierName: json['supplierName'] as String?,
        storeId: (json['storeId'] as num?)?.toInt(),
        storeName: json['storeName'] as String?,
        status: json['status'] as String? ?? 'DRAFT',
        orderDeadline: json['orderDeadline'] != null
            ? DateTime.tryParse(json['orderDeadline'] as String)
            : null,
        expectedArrival: json['expectedArrival'] != null
            ? DateTime.tryParse(json['expectedArrival'] as String)
            : null,
        taxRate: (json['taxRate'] as num?)?.toDouble() ?? 0,
        subtotal: (json['subtotal'] as num?)?.toDouble(),
        taxAmount: (json['taxAmount'] as num?)?.toDouble(),
        totalAmount: (json['totalAmount'] as num?)?.toDouble(),
        notes: json['notes'] as String?,
        lines: (json['lines'] as List<dynamic>?)
                ?.map((e) =>
                    PurchaseOrderLine.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
      );

  /// Request payload for create/update (PurchaseOrderRequest shape).
  Map<String, dynamic> toJson() => {
        'supplierId': supplierId,
        if (storeId != null) 'storeId': storeId,
        if (orderDeadline != null)
          'orderDeadline': _dateOnly(orderDeadline!),
        if (expectedArrival != null)
          'expectedArrival': _dateOnly(expectedArrival!),
        'taxRate': taxRate,
        if (notes != null) 'notes': notes,
        'lines': lines.map((e) => e.toJson()).toList(),
      };

  static String _dateOnly(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

// ─────────────────────────────────────────────────────────────
// Transfer Order — mirrors TransferDtos.TransferCreateRequest /
// TransferResponse (POST/GET /api/inventory/transfers,
// POST /{id}/complete, POST /{id}/cancel — no arbitrary update).
// ─────────────────────────────────────────────────────────────
class TransferOrderLine {
  final int productId;
  final String? productNameEn;
  final String? stockUnitCode;
  final double quantity;

  TransferOrderLine({
    required this.productId,
    this.productNameEn,
    this.stockUnitCode,
    required this.quantity,
  });

  factory TransferOrderLine.fromJson(Map<String, dynamic> json) =>
      TransferOrderLine(
        productId: (json['productId'] as num?)?.toInt() ?? 0,
        productNameEn: json['productNameEn'] as String?,
        stockUnitCode: json['stockUnitCode'] as String?,
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'quantity': quantity,
      };
}

class TransferOrder {
  final int? id;
  final String? transferNumber;
  final int fromStoreId;
  final String? fromStoreName;
  final int toStoreId;
  final String? toStoreName;
  final String status;
  final String? notes;
  final DateTime? createdAt;
  final DateTime? completedAt;
  final List<TransferOrderLine> lines;

  TransferOrder({
    this.id,
    this.transferNumber,
    required this.fromStoreId,
    this.fromStoreName,
    required this.toStoreId,
    this.toStoreName,
    this.status = 'DRAFT',
    this.notes,
    this.createdAt,
    this.completedAt,
    this.lines = const [],
  });

  int get totalItems => lines.length;

  factory TransferOrder.fromJson(Map<String, dynamic> json) => TransferOrder(
        id: (json['id'] as num?)?.toInt(),
        transferNumber: json['transferNumber'] as String?,
        fromStoreId: (json['fromStoreId'] as num?)?.toInt() ?? 0,
        fromStoreName: json['fromStoreName'] as String?,
        toStoreId: (json['toStoreId'] as num?)?.toInt() ?? 0,
        toStoreName: json['toStoreName'] as String?,
        status: json['status'] as String? ?? 'DRAFT',
        notes: json['notes'] as String?,
        createdAt: json['createdAt'] != null
            ? DateTime.tryParse(json['createdAt'] as String)
            : null,
        completedAt: json['completedAt'] != null
            ? DateTime.tryParse(json['completedAt'] as String)
            : null,
        lines: (json['lines'] as List<dynamic>?)
                ?.map((e) =>
                    TransferOrderLine.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
      );

  /// Request payload for create (TransferCreateRequest shape).
  Map<String, dynamic> toJson() => {
        'fromStoreId': fromStoreId,
        'toStoreId': toStoreId,
        if (notes != null) 'notes': notes,
        'lines': lines.map((e) => e.toJson()).toList(),
      };
}

// ─────────────────────────────────────────────────────────────
// Inventory Valuation — mirrors InventoryDtos.StockValuationResponse,
// whose `items` are plain StockResponse rows.
// ─────────────────────────────────────────────────────────────
class InventoryValuationItem {
  final int productId;
  final String productName;
  final String sku;
  final double stock;
  final double cost;
  final double totalValue;

  /// The store this row is for, and its low-stock line. Set by the server on every row; only the "all stores" views show the name.
  final int? storeId;
  final String? storeName;
  final double? lowStockThreshold;

  InventoryValuationItem({
    required this.productId,
    required this.productName,
    required this.sku,
    required this.stock,
    required this.cost,
    required this.totalValue,
    this.storeId,
    this.storeName,
    this.lowStockThreshold,
  });

  factory InventoryValuationItem.fromJson(Map<String, dynamic> json) =>
      InventoryValuationItem(
        productId: (json['productId'] as num?)?.toInt() ?? 0,
        productName: json['productNameEn'] as String? ?? '',
        sku: json['productCode'] as String? ?? '',
        stock: (json['quantity'] as num?)?.toDouble() ?? 0,
        cost: (json['unitCost'] as num?)?.toDouble() ?? 0,
        totalValue: (json['totalValue'] as num?)?.toDouble() ?? 0,
        storeId: (json['storeId'] as num?)?.toInt(),
        storeName: json['storeName'] as String?,
        lowStockThreshold: (json['lowStockThreshold'] as num?)?.toDouble(),
      );
}

class InventoryValuationReport {
  final String? valuedAt;
  final List<InventoryValuationItem> items;
  final double totalValue;

  InventoryValuationReport({
    this.valuedAt,
    this.items = const [],
    this.totalValue = 0,
  });

  int get totalProducts => items.length;
  double get totalStock => items.fold(0, (sum, i) => sum + i.stock);

  factory InventoryValuationReport.fromJson(Map<String, dynamic> json) =>
      InventoryValuationReport(
        valuedAt: json['valuedAt'] as String?,
        items: (json['items'] as List<dynamic>?)
                ?.map((e) => InventoryValuationItem.fromJson(
                    e as Map<String, dynamic>))
                .toList() ??
            [],
        totalValue: (json['totalValue'] as num?)?.toDouble() ?? 0,
      );
}

// ─────────────────────────────────────────────────────────────
// Store / Location
// ─────────────────────────────────────────────────────────────
class StoreLocation {
  final int? id;
  final String name;
  final String? address;
  final bool active;

  StoreLocation({
    this.id,
    required this.name,
    this.address,
    this.active = true,
  });

  factory StoreLocation.fromJson(Map<String, dynamic> json) => StoreLocation(
        id: (json['id'] as num?)?.toInt(),
        name: json['name'] as String? ?? '',
        address: json['address'] as String?,
        active: json['active'] as bool? ?? true,
      );

  static StoreLocation sample() => StoreLocation(id: 1, name: 'Main Store');
}
