/// Report models for the POS reports module.
/// Matches the backend DTOs in ReportDtos.java.

// ──────────────────────────────────────────────
// Daily / X-Report
// ──────────────────────────────────────────────

class DailySalesSummary {
  final String date;
  final double grossSales;
  final double netSales;
  final int salesCount;

  DailySalesSummary({
    required this.date,
    required this.grossSales,
    required this.netSales,
    this.salesCount = 0,
  });

  factory DailySalesSummary.fromJson(Map<String, dynamic> json) =>
      DailySalesSummary(
        date: json['date'] as String? ?? '',
        grossSales: (json['grossSales'] as num?)?.toDouble() ?? 0,
        netSales: (json['netSales'] as num?)?.toDouble() ?? 0,
        salesCount: json['salesCount'] as int? ?? 0,
      );
}

class TopProduct {
  final int productId;
  final String nameEn;
  final String? nameKm;
  final double quantity;
  final double total;

  TopProduct({
    required this.productId,
    required this.nameEn,
    this.nameKm,
    this.quantity = 0,
    this.total = 0,
  });

  factory TopProduct.fromJson(Map<String, dynamic> json) => TopProduct(
        productId: json['productId'] as int,
        nameEn: json['nameEn'] as String? ?? '',
        nameKm: json['nameKm'] as String?,
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
        total: (json['total'] as num?)?.toDouble() ?? 0,
      );
}

class CashierPerformance {
  final int cashierId;
  final String cashierName;
  final double salesTotal;
  final int salesCount;

  CashierPerformance({
    required this.cashierId,
    required this.cashierName,
    this.salesTotal = 0,
    this.salesCount = 0,
  });

  factory CashierPerformance.fromJson(Map<String, dynamic> json) =>
      CashierPerformance(
        cashierId: json['cashierId'] as int,
        cashierName: json['cashierName'] as String? ?? '',
        salesTotal: (json['salesTotal'] as num?)?.toDouble() ?? 0,
        salesCount: json['salesCount'] as int? ?? 0,
      );
}

class PaymentBreakdown {
  final String method;
  final double total;
  final int count;

  PaymentBreakdown({
    required this.method,
    this.total = 0,
    this.count = 0,
  });

  factory PaymentBreakdown.fromJson(Map<String, dynamic> json) =>
      PaymentBreakdown(
        method: json['method'] as String? ?? '',
        total: (json['total'] as num?)?.toDouble() ?? 0,
        count: json['count'] as int? ?? 0,
      );
}

class ShiftSummary {
  final int shiftId;
  final String? openedBy;
  final String? openedAt;
  final String? closedAt;
  final double openingCash;
  final double closingCash;
  final double expectedCash;
  final double variance;
  final String? status;
  final double salesTotal;
  final int salesCount;

  ShiftSummary({
    required this.shiftId,
    this.openedBy,
    this.openedAt,
    this.closedAt,
    this.openingCash = 0,
    this.closingCash = 0,
    this.expectedCash = 0,
    this.variance = 0,
    this.status,
    this.salesTotal = 0,
    this.salesCount = 0,
  });

  factory ShiftSummary.fromJson(Map<String, dynamic> json) => ShiftSummary(
        shiftId: json['shiftId'] as int,
        openedBy: json['openedBy'] as String?,
        openedAt: json['openedAt'] as String?,
        closedAt: json['closedAt'] as String?,
        openingCash: (json['openingCash'] as num?)?.toDouble() ?? 0,
        closingCash: (json['closingCash'] as num?)?.toDouble() ?? 0,
        expectedCash: (json['expectedCash'] as num?)?.toDouble() ?? 0,
        variance: (json['variance'] as num?)?.toDouble() ?? 0,
        status: json['status'] as String?,
        salesTotal: (json['salesTotal'] as num?)?.toDouble() ?? 0,
        salesCount: json['salesCount'] as int? ?? 0,
      );
}

class DailyReportResponse {
  final DailySalesSummary? summary;
  final List<TopProduct> topProducts;
  final List<CashierPerformance> cashiers;
  final List<PaymentBreakdown> payments;
  final List<ShiftSummary> shifts;

  DailyReportResponse({
    this.summary,
    this.topProducts = const [],
    this.cashiers = const [],
    this.payments = const [],
    this.shifts = const [],
  });

  factory DailyReportResponse.fromJson(Map<String, dynamic> json) =>
      DailyReportResponse(
        summary: json['summary'] != null
            ? DailySalesSummary.fromJson(
                json['summary'] as Map<String, dynamic>)
            : null,
        topProducts: (json['topProducts'] as List<dynamic>?)
                ?.map((e) => TopProduct.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
        cashiers: (json['cashiers'] as List<dynamic>?)
                ?.map((e) =>
                    CashierPerformance.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
        payments: (json['payments'] as List<dynamic>?)
                ?.map(
                    (e) => PaymentBreakdown.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
        shifts: (json['shifts'] as List<dynamic>?)
                ?.map((e) => ShiftSummary.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
      );
}

// ──────────────────────────────────────────────
// Sales Summary Report
// ──────────────────────────────────────────────

class SalesSummaryRow {
  final String date;
  final int orders;
  final double quantity;
  final double gross;
  final double discount;
  final double tax;
  final double net;

  SalesSummaryRow({
    required this.date,
    this.orders = 0,
    this.quantity = 0,
    this.gross = 0,
    this.discount = 0,
    this.tax = 0,
    this.net = 0,
  });

  factory SalesSummaryRow.fromJson(Map<String, dynamic> json) =>
      SalesSummaryRow(
        date: json['date'] as String? ?? '',
        orders: json['orders'] as int? ?? 0,
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
        gross: (json['gross'] as num?)?.toDouble() ?? 0,
        discount: (json['discount'] as num?)?.toDouble() ?? 0,
        tax: (json['tax'] as num?)?.toDouble() ?? 0,
        net: (json['net'] as num?)?.toDouble() ?? 0,
      );
}

class SalesSummaryTotals {
  final double totalSales;
  final double gross;
  final double discount;
  final double tax;
  final double net;
  final double quantity;
  final int orders;

  SalesSummaryTotals({
    this.totalSales = 0,
    this.gross = 0,
    this.discount = 0,
    this.tax = 0,
    this.net = 0,
    this.quantity = 0,
    this.orders = 0,
  });

  factory SalesSummaryTotals.fromJson(Map<String, dynamic> json) =>
      SalesSummaryTotals(
        totalSales: (json['totalSales'] as num?)?.toDouble() ?? 0,
        gross: (json['gross'] as num?)?.toDouble() ?? 0,
        discount: (json['discount'] as num?)?.toDouble() ?? 0,
        tax: (json['tax'] as num?)?.toDouble() ?? 0,
        net: (json['net'] as num?)?.toDouble() ?? 0,
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
        orders: json['orders'] as int? ?? 0,
      );
}

class FilterOption {
  final String value;
  final String label;

  FilterOption({required this.value, required this.label});

  factory FilterOption.fromJson(Map<String, dynamic> json) => FilterOption(
        value: json['value'] as String? ?? '',
        label: json['label'] as String? ?? '',
      );
}

class SalesSummaryReportResponse {
  final String? fromDate;
  final String? toDate;
  final int? selectedStoreId;
  final int? selectedCashierId;
  final String? selectedPayment;
  final List<FilterOption> stores;
  final List<FilterOption> cashiers;
  final List<FilterOption> payments;
  final List<SalesSummaryRow> rows;
  final PageMeta rowsMeta;
  final SalesSummaryTotals? totals;

  /// Sales count/total per cashier for the filtered range — same shape as
  /// the dedicated "Sales by Cashier" report, shown here alongside the
  /// daily breakdown so it's visible without switching screens.
  final List<CashierPerformance> cashierBreakdown;

  SalesSummaryReportResponse({
    this.fromDate,
    this.toDate,
    this.selectedStoreId,
    this.selectedCashierId,
    this.selectedPayment,
    this.stores = const [],
    this.cashiers = const [],
    this.payments = const [],
    this.rows = const [],
    this.rowsMeta = PageMeta.empty,
    this.totals,
    this.cashierBreakdown = const [],
  });

  factory SalesSummaryReportResponse.fromJson(Map<String, dynamic> json) {
    final rawRows = json['rows'];
    List<SalesSummaryRow> rows;
    PageMeta rowsMeta;
    if (rawRows is Map<String, dynamic>) {
      // Paginated Page<SalesSummaryRow> shape.
      rows = (rawRows['content'] as List<dynamic>?)
              ?.map((e) =>
                  SalesSummaryRow.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [];
      rowsMeta = PageMeta.fromJson(rawRows);
    } else if (rawRows is List) {
      rows = rawRows
          .map((e) => SalesSummaryRow.fromJson(e as Map<String, dynamic>))
          .toList();
      rowsMeta = PageMeta(
        page: 0,
        size: rows.length,
        totalElements: rows.length,
        totalPages: rows.isEmpty ? 0 : 1,
      );
    } else {
      rows = [];
      rowsMeta = PageMeta.empty;
    }

    return SalesSummaryReportResponse(
      fromDate: json['fromDate'] as String?,
      toDate: json['toDate'] as String?,
      selectedStoreId: json['selectedStoreId'] as int?,
      selectedCashierId: json['selectedCashierId'] as int?,
      selectedPayment: json['selectedPayment'] as String?,
      stores: (json['stores'] as List<dynamic>?)
              ?.map((e) => FilterOption.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      cashiers: (json['cashiers'] as List<dynamic>?)
              ?.map((e) => FilterOption.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      payments: (json['payments'] as List<dynamic>?)
              ?.map((e) => FilterOption.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      rows: rows,
      rowsMeta: rowsMeta,
      totals: json['totals'] != null
          ? SalesSummaryTotals.fromJson(json['totals'] as Map<String, dynamic>)
          : null,
      cashierBreakdown: (json['cashierBreakdown'] as List<dynamic>?)
              ?.map((e) =>
                  CashierPerformance.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
    );
  }
}

// ──────────────────────────────────────────────
// Sales Report (detailed)
// ──────────────────────────────────────────────

class SaleItemDetail {
  final int productId;
  final String productNameEn;
  final String? productNameKm;
  final String? sku;
  final double quantity;
  final double unitPrice;
  final double totalPrice;
  final double unitCost;
  final double totalCost;
  final double discount;
  final double refundedQuantity;

  SaleItemDetail({
    required this.productId,
    required this.productNameEn,
    this.productNameKm,
    this.sku,
    this.quantity = 0,
    this.unitPrice = 0,
    this.totalPrice = 0,
    this.unitCost = 0,
    this.totalCost = 0,
    this.discount = 0,
    this.refundedQuantity = 0,
  });

  factory SaleItemDetail.fromJson(Map<String, dynamic> json) => SaleItemDetail(
        productId: json['productId'] as int,
        productNameEn: json['productNameEn'] as String? ?? '',
        productNameKm: json['productNameKm'] as String?,
        sku: json['sku'] as String?,
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
        unitPrice: (json['unitPrice'] as num?)?.toDouble() ?? 0,
        totalPrice: (json['totalPrice'] as num?)?.toDouble() ?? 0,
        unitCost: (json['unitCost'] as num?)?.toDouble() ?? 0,
        totalCost: (json['totalCost'] as num?)?.toDouble() ?? 0,
        discount: (json['discount'] as num?)?.toDouble() ?? 0,
        refundedQuantity: (json['refundedQuantity'] as num?)?.toDouble() ?? 0,
      );
}

class SalesDetail {
  final int saleId;
  final String? saleNumber;

  /// Shared by every ticket settled with one "Pay Bill" (null if paid alone).
  final String? billNumber;

  /// Shared by every table's tickets of one combined multi-table bill.
  final String? combinedBillNumber;
  final String? saleDate;
  final int? customerId;
  final String? customerName;
  final int? cashierId;
  final String? cashierName;
  final double grossAmount;
  final double netAmount;
  final double paidAmount;
  final double balance;
  final double taxAmount;
  final double discountAmount;
  final String? paymentMethod;
  final String? status;
  final bool creditSale;
  final int? tableId;
  final String? tableNumber;
  final List<SaleItemDetail> items;

  SalesDetail({
    required this.saleId,
    this.saleNumber,
    this.billNumber,
    this.combinedBillNumber,
    this.saleDate,
    this.customerId,
    this.customerName,
    this.cashierId,
    this.cashierName,
    this.grossAmount = 0,
    this.netAmount = 0,
    this.paidAmount = 0,
    this.balance = 0,
    this.taxAmount = 0,
    this.discountAmount = 0,
    this.paymentMethod,
    this.status,
    this.creditSale = false,
    this.tableId,
    this.tableNumber,
    this.items = const [],
  });

  factory SalesDetail.fromJson(Map<String, dynamic> json) => SalesDetail(
        saleId: json['saleId'] as int,
        saleNumber: json['saleNumber'] as String?,
        billNumber: json['billNumber'] as String?,
        combinedBillNumber: json['combinedBillNumber'] as String?,
        saleDate: json['saleDate'] as String?,
        customerId: json['customerId'] as int?,
        customerName: json['customerName'] as String?,
        cashierId: json['cashierId'] as int?,
        cashierName: json['cashierName'] as String?,
        grossAmount: (json['grossAmount'] as num?)?.toDouble() ?? 0,
        netAmount: (json['netAmount'] as num?)?.toDouble() ?? 0,
        paidAmount: (json['paidAmount'] as num?)?.toDouble() ?? 0,
        balance: (json['balance'] as num?)?.toDouble() ?? 0,
        taxAmount: (json['taxAmount'] as num?)?.toDouble() ?? 0,
        discountAmount: (json['discountAmount'] as num?)?.toDouble() ?? 0,
        paymentMethod: json['paymentMethod'] as String?,
        status: json['status'] as String?,
        creditSale: json['creditSale'] as bool? ?? false,
        tableId: (json['tableId'] as num?)?.toInt(),
        tableNumber: json['tableNumber'] as String?,
        items: (json['items'] as List<dynamic>?)
                ?.map((e) => SaleItemDetail.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
      );
}

class SalesReportSummary {
  final String? fromDate;
  final String? toDate;
  final double totalGrossSales;
  final double totalNetSales;
  final double totalPaidAmount;
  final double totalBalance;
  final double totalTax;
  final double totalDiscount;
  final int totalSalesCount;
  final int totalItemsSold;
  final double averageSaleAmount;

  SalesReportSummary({
    this.fromDate,
    this.toDate,
    this.totalGrossSales = 0,
    this.totalNetSales = 0,
    this.totalPaidAmount = 0,
    this.totalBalance = 0,
    this.totalTax = 0,
    this.totalDiscount = 0,
    this.totalSalesCount = 0,
    this.totalItemsSold = 0,
    this.averageSaleAmount = 0,
  });

  factory SalesReportSummary.fromJson(Map<String, dynamic> json) =>
      SalesReportSummary(
        fromDate: json['fromDate'] as String?,
        toDate: json['toDate'] as String?,
        totalGrossSales: (json['totalGrossSales'] as num?)?.toDouble() ?? 0,
        totalNetSales: (json['totalNetSales'] as num?)?.toDouble() ?? 0,
        totalPaidAmount: (json['totalPaidAmount'] as num?)?.toDouble() ?? 0,
        totalBalance: (json['totalBalance'] as num?)?.toDouble() ?? 0,
        totalTax: (json['totalTax'] as num?)?.toDouble() ?? 0,
        totalDiscount: (json['totalDiscount'] as num?)?.toDouble() ?? 0,
        totalSalesCount: json['totalSalesCount'] as int? ?? 0,
        totalItemsSold: json['totalItemsSold'] as int? ?? 0,
        averageSaleAmount: (json['averageSaleAmount'] as num?)?.toDouble() ?? 0,
      );
}

class SalesReportResponse {
  final SalesReportSummary? summary;
  final List<SalesDetail> sales;
  final PageMeta salesMeta;
  final List<PaymentBreakdown> paymentBreakdown;
  final List<TopProduct> topProducts;
  final List<FilterOption> customers;
  final List<FilterOption> stores;
  final List<FilterOption> cashiers;
  final List<FilterOption> paymentOptions;

  SalesReportResponse({
    this.summary,
    this.sales = const [],
    this.salesMeta = PageMeta.empty,
    this.paymentBreakdown = const [],
    this.topProducts = const [],
    this.customers = const [],
    this.stores = const [],
    this.cashiers = const [],
    this.paymentOptions = const [],
  });

  factory SalesReportResponse.fromJson(Map<String, dynamic> json) {
    final rawSales = json['sales'];
    List<SalesDetail> sales;
    PageMeta salesMeta;
    if (rawSales is Map<String, dynamic>) {
      sales = (rawSales['content'] as List<dynamic>?)
              ?.map((e) => SalesDetail.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [];
      salesMeta = PageMeta.fromJson(rawSales);
    } else if (rawSales is List) {
      sales = rawSales
          .map((e) => SalesDetail.fromJson(e as Map<String, dynamic>))
          .toList();
      salesMeta = PageMeta(
        page: 0,
        size: sales.length,
        totalElements: sales.length,
        totalPages: sales.isEmpty ? 0 : 1,
      );
    } else {
      sales = [];
      salesMeta = PageMeta.empty;
    }

    return SalesReportResponse(
      summary: json['summary'] != null
          ? SalesReportSummary.fromJson(
              json['summary'] as Map<String, dynamic>)
          : null,
      sales: sales,
      salesMeta: salesMeta,
      paymentBreakdown: (json['paymentBreakdown'] as List<dynamic>?)
              ?.map(
                  (e) => PaymentBreakdown.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      topProducts: (json['topProducts'] as List<dynamic>?)
              ?.map((e) => TopProduct.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      customers: (json['customers'] as List<dynamic>?)
              ?.map((e) => FilterOption.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      stores: (json['stores'] as List<dynamic>?)
              ?.map((e) => FilterOption.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      cashiers: (json['cashiers'] as List<dynamic>?)
              ?.map((e) => FilterOption.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      paymentOptions: (json['paymentOptions'] as List<dynamic>?)
              ?.map((e) => FilterOption.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
    );
  }
}

// ──────────────────────────────────────────────
// Category Performance
// ──────────────────────────────────────────────

class CategoryPerformance {
  final int categoryId;
  final String? categoryNameEn;
  final String? categoryNameKm;
  final double total;
  final double quantity;

  CategoryPerformance({
    required this.categoryId,
    this.categoryNameEn,
    this.categoryNameKm,
    this.total = 0,
    this.quantity = 0,
  });

  factory CategoryPerformance.fromJson(Map<String, dynamic> json) =>
      CategoryPerformance(
        categoryId: json['categoryId'] as int,
        categoryNameEn: json['categoryNameEn'] as String?,
        categoryNameKm: json['categoryNameKm'] as String?,
        total: (json['total'] as num?)?.toDouble() ?? 0,
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
      );
}

// ──────────────────────────────────────────────
// Monthly Sales
// ──────────────────────────────────────────────

class MonthlySales {
  final String month;
  final double total;
  final int count;

  MonthlySales({
    required this.month,
    this.total = 0,
    this.count = 0,
  });

  factory MonthlySales.fromJson(Map<String, dynamic> json) => MonthlySales(
        month: json['month'] as String? ?? '',
        total: (json['total'] as num?)?.toDouble() ?? 0,
        count: json['count'] as int? ?? 0,
      );
}

// ──────────────────────────────────────────────
// Tax Report
// ──────────────────────────────────────────────

class TaxReport {
  final String date;
  final double taxCollected;

  TaxReport({required this.date, this.taxCollected = 0});

  factory TaxReport.fromJson(Map<String, dynamic> json) => TaxReport(
        date: json['date'] as String? ?? '',
        taxCollected: (json['taxCollected'] as num?)?.toDouble() ?? 0,
      );
}

// ──────────────────────────────────────────────
// Stock Movement
// ──────────────────────────────────────────────

class StockMovementRow {
  final int productId;
  final String? productNameEn;
  final String? movementType;
  final double quantity;
  final int? storeId;
  final String? createdAt;

  StockMovementRow({
    required this.productId,
    this.productNameEn,
    this.movementType,
    this.quantity = 0,
    this.storeId,
    this.createdAt,
  });

  factory StockMovementRow.fromJson(Map<String, dynamic> json) =>
      StockMovementRow(
        productId: json['productId'] as int,
        productNameEn: json['productNameEn'] as String?,
        movementType: json['movementType'] as String?,
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
        storeId: json['storeId'] as int?,
        createdAt: json['createdAt'] as String?,
      );
}

// ──────────────────────────────────────────────
// Date range filter
// ──────────────────────────────────────────────

/// One day of the purchase summary report — mirrors
/// ReportDtos.PurchaseSummaryRow (GET /api/reports/purchase-summary).
class PurchaseSummaryRow {
  final String date;
  final int purchaseOrders;
  final int goodsReceipts;
  final double orderedValue;
  final double receivedValue;

  const PurchaseSummaryRow({
    required this.date,
    this.purchaseOrders = 0,
    this.goodsReceipts = 0,
    this.orderedValue = 0,
    this.receivedValue = 0,
  });

  factory PurchaseSummaryRow.fromJson(Map<String, dynamic> json) =>
      PurchaseSummaryRow(
        date: json['date'] as String? ?? '',
        purchaseOrders: (json['purchaseOrders'] as num?)?.toInt() ?? 0,
        goodsReceipts: (json['goodsReceipts'] as num?)?.toInt() ?? 0,
        orderedValue: (json['orderedValue'] as num?)?.toDouble() ?? 0,
        receivedValue: (json['receivedValue'] as num?)?.toDouble() ?? 0,
      );
}

/// Purchase orders and goods receipts for a date range: the totals for the
/// whole range plus one row per day that had any.
class PurchaseSummaryReport {
  final int purchaseOrders;
  final int goodsReceipts;
  final double orderedValue;
  final double receivedValue;
  final List<PurchaseSummaryRow> rows;

  const PurchaseSummaryReport({
    this.purchaseOrders = 0,
    this.goodsReceipts = 0,
    this.orderedValue = 0,
    this.receivedValue = 0,
    this.rows = const [],
  });

  factory PurchaseSummaryReport.fromJson(Map<String, dynamic> json) {
    final totals = (json['totals'] as Map<String, dynamic>?) ?? const {};
    return PurchaseSummaryReport(
      purchaseOrders: (totals['purchaseOrders'] as num?)?.toInt() ?? 0,
      goodsReceipts: (totals['goodsReceipts'] as num?)?.toInt() ?? 0,
      orderedValue: (totals['orderedValue'] as num?)?.toDouble() ?? 0,
      receivedValue: (totals['receivedValue'] as num?)?.toDouble() ?? 0,
      rows: (json['rows'] as List<dynamic>? ?? const [])
          .map((e) => PurchaseSummaryRow.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// What the stock movements of a period add up to — see [StockMovementTotals.of].
class StockMovementTotals {
  /// Everything that came into stock (positive movements).
  final double stockIn;

  /// Everything that left stock, as a positive number (negative movements).
  final double stockOut;

  /// Number of movements.
  final int count;

  /// Net quantity per movement type (SALE, GRN, ADJUSTMENT, ...), biggest
  /// change first.
  final List<MapEntry<String, double>> byType;

  const StockMovementTotals({
    this.stockIn = 0,
    this.stockOut = 0,
    this.count = 0,
    this.byType = const [],
  });

  double get net => stockIn - stockOut;

  factory StockMovementTotals.of(List<StockMovementRow> rows) {
    var inQty = 0.0;
    var outQty = 0.0;
    final byType = <String, double>{};
    for (final r in rows) {
      if (r.quantity >= 0) {
        inQty += r.quantity;
      } else {
        outQty += -r.quantity;
      }
      final type = r.movementType ?? '';
      byType[type] = (byType[type] ?? 0) + r.quantity;
    }
    final entries = byType.entries.toList()
      ..sort((a, b) => b.value.abs().compareTo(a.value.abs()));
    return StockMovementTotals(
      stockIn: inQty,
      stockOut: outQty,
      count: rows.length,
      byType: entries,
    );
  }
}

/// Which supplier figure counts as the cost of supplier purchases: what
/// suppliers billed us, or what actually arrived. Only one counts, so the same
/// goods are never costed twice. Mirrors the backend's `CostBasis`.
enum CostBasis {
  billed('BILLED'),
  received('RECEIVED');

  const CostBasis(this.api);

  /// The `costBasis` request parameter.
  final String api;
}

double _num(Object? v) => (v as num?)?.toDouble() ?? 0;

/// One day of the Profit & Loss report.
class ProfitLossDay {
  final String date;
  final double salesRevenue;
  final double otherIncome;
  final double cogs;
  final double grossProfit;
  final double supplierPurchases;
  final double operatingExpenses;
  final double netProfit;

  const ProfitLossDay({
    required this.date,
    this.salesRevenue = 0,
    this.otherIncome = 0,
    this.cogs = 0,
    this.grossProfit = 0,
    this.supplierPurchases = 0,
    this.operatingExpenses = 0,
    this.netProfit = 0,
  });

  /// Whether anything happened that day (a long range lists every date).
  bool get hasActivity =>
      salesRevenue != 0 ||
      otherIncome != 0 ||
      cogs != 0 ||
      supplierPurchases != 0 ||
      operatingExpenses != 0;

  factory ProfitLossDay.fromJson(Map<String, dynamic> json) => ProfitLossDay(
        date: json['date'] as String? ?? '',
        salesRevenue: _num(json['salesRevenue']),
        otherIncome: _num(json['otherIncome']),
        cogs: _num(json['cogs']),
        grossProfit: _num(json['grossProfit']),
        supplierPurchases: _num(json['supplierPurchases']),
        operatingExpenses: _num(json['operatingExpenses']),
        netProfit: _num(json['netProfit']),
      );
}

/// A named amount: an expense category, or an income channel.
class AmountBucket {
  final String key;
  final String nameEn;
  final String nameKm;
  final double amount;
  final int count;

  const AmountBucket({
    required this.key,
    this.nameEn = '',
    this.nameKm = '',
    this.amount = 0,
    this.count = 0,
  });

  factory AmountBucket.fromJson(Map<String, dynamic> json) => AmountBucket(
        key: json['key'] as String? ?? '',
        nameEn: json['nameEn'] as String? ?? '',
        nameKm: json['nameKm'] as String? ?? '',
        amount: _num(json['amount']),
        count: (json['count'] as num?)?.toInt() ?? 0,
      );
}

/// Profit & Loss for a period — `GET /api/reports/profit-loss`.
///
///   sales revenue     = finalized sales, tax excluded, net of refunds
///   total income      = sales revenue + other income
///   gross profit      = sales revenue - cost of goods sold
///   net profit        = gross profit + other income - operating expenses
///   gross margin %    = gross profit / sales revenue
///   net margin %      = net profit / total income
///
/// Purchases are not here: stock bought reaches profit only through COGS.
/// The figures of one store, or of the company-wide rows (no store tag, never allocated), inside a profit and loss or income report.
class ProfitLossInventoryContext {
  final double orderedValue;
  final double receivedValue;
  final double billedValue;
  final double paidValue;
  final double outstandingValue;
  final double stockValuation;

  const ProfitLossInventoryContext({
    this.orderedValue = 0,
    this.receivedValue = 0,
    this.billedValue = 0,
    this.paidValue = 0,
    this.outstandingValue = 0,
    this.stockValuation = 0,
  });

  factory ProfitLossInventoryContext.fromJson(Map<String, dynamic> json) =>
      ProfitLossInventoryContext(
        orderedValue: _num(json['orderedValue']),
        receivedValue: _num(json['receivedValue']),
        billedValue: _num(json['billedValue']),
        paidValue: _num(json['paidValue']),
        outstandingValue: _num(json['outstandingValue']),
        stockValuation: _num(json['stockValuation']),
      );
}

class ProfitLossSection {
  final int? storeId;
  final String storeName;
  final double salesRevenue;
  final double cogs;
  final double otherIncome;
  final double expenses;
  final double supplierPurchases;
  final double operatingExpenses;
  final double netProfit;

  const ProfitLossSection({
    this.storeId,
    this.storeName = '',
    this.salesRevenue = 0,
    this.cogs = 0,
    this.otherIncome = 0,
    this.expenses = 0,
    this.supplierPurchases = 0,
    this.operatingExpenses = 0,
    this.netProfit = 0,
  });

  factory ProfitLossSection.fromJson(Map<String, dynamic> json) => ProfitLossSection(
        storeId: (json['storeId'] as num?)?.toInt(),
        storeName: json['storeName'] as String? ?? '',
        salesRevenue: _num(json['salesRevenue']),
        cogs: _num(json['cogs']),
        otherIncome: _num(json['otherIncome']),
        expenses: _num(json['expenses']),
        supplierPurchases: _num(json['supplierPurchases']),
        operatingExpenses: _num(json['operatingExpenses']),
        netProfit: _num(json['netProfit']),
      );
}

class ProfitLossReport {
  /// The store this report is for; null = every store together (or a one-store shop).
  final String? storeName;

  /// Rows with no store tag, apart from the store's figures; null in a one-store shop.
  final ProfitLossSection? companyWide;

  /// The combined view's breakdown, one section per store; empty for one store's report and in a one-store shop.
  final List<ProfitLossSection> byStore;
  final String profitMode;
  final double salesRevenue;
  final double refundedRevenue;
  final double taxCollected;
  final double otherIncome;
  final double totalIncome;
  final double cogs;
  final double grossProfit;
  final double grossMarginPercent;
  final double expenses;
  final double payroll;
  final double employeeExpenses;
  final double dailyPurchases;
  final bool dailyPurchasesIncluded;
  final double supplierPurchases;
  final double operatingExpenses;
  final double netProfit;
  final double netMarginPercent;

  /// Sale lines with no recorded cost (sold before cost tracking). When this
  /// is above zero, COGS is incomplete and gross profit is overstated.
  final int uncostedLines;
  final double uncostedRevenue;
  final bool costComplete;
  final ProfitLossInventoryContext? inventoryContext;
  final List<ProfitLossDay> daily;
  final List<AmountBucket> expenseByCategory;

  const ProfitLossReport({
    this.storeName,
    this.companyWide,
    this.byStore = const [],
    this.profitMode = 'COGS',
    this.salesRevenue = 0,
    this.refundedRevenue = 0,
    this.taxCollected = 0,
    this.otherIncome = 0,
    this.totalIncome = 0,
    this.cogs = 0,
    this.grossProfit = 0,
    this.grossMarginPercent = 0,
    this.expenses = 0,
    this.payroll = 0,
    this.employeeExpenses = 0,
    this.dailyPurchases = 0,
    this.dailyPurchasesIncluded = true,
    this.supplierPurchases = 0,
    this.operatingExpenses = 0,
    this.netProfit = 0,
    this.netMarginPercent = 0,
    this.uncostedLines = 0,
    this.uncostedRevenue = 0,
    this.costComplete = true,
    this.inventoryContext,
    this.daily = const [],
    this.expenseByCategory = const [],
  });

  bool get isPurchasesMode => profitMode.toUpperCase() == 'PURCHASES';

  factory ProfitLossReport.fromJson(Map<String, dynamic> json) {
    final t = (json['totals'] as Map<String, dynamic>?) ?? const {};
    return ProfitLossReport(
      storeName: json['storeName'] as String?,
      companyWide: json['companyWide'] is Map<String, dynamic>
          ? ProfitLossSection.fromJson(json['companyWide'] as Map<String, dynamic>)
          : null,
      byStore: (json['byStore'] as List<dynamic>? ?? const [])
          .map((e) => ProfitLossSection.fromJson(e as Map<String, dynamic>))
          .toList(),
      profitMode: (json['profitMode'] as String?) ?? 'COGS',
      salesRevenue: _num(t['salesRevenue']),
      refundedRevenue: _num(t['refundedRevenue']),
      taxCollected: _num(t['taxCollected']),
      otherIncome: _num(t['otherIncome']),
      totalIncome: _num(t['totalIncome']),
      cogs: _num(t['cogs']),
      grossProfit: _num(t['grossProfit']),
      grossMarginPercent: _num(t['grossMarginPercent']),
      expenses: _num(t['expenses']),
      payroll: _num(t['payroll']),
      employeeExpenses: _num(t['employeeExpenses']),
      dailyPurchases: _num(t['dailyPurchases']),
      dailyPurchasesIncluded: t['dailyPurchasesIncluded'] as bool? ?? true,
      supplierPurchases: _num(t['supplierPurchases']),
      operatingExpenses: _num(t['operatingExpenses']),
      netProfit: _num(t['netProfit']),
      netMarginPercent: _num(t['netMarginPercent']),
      uncostedLines: (t['uncostedLines'] as num?)?.toInt() ?? 0,
      uncostedRevenue: _num(t['uncostedRevenue']),
      costComplete: t['costComplete'] as bool? ?? true,
      inventoryContext: json['inventoryContext'] is Map<String, dynamic>
          ? ProfitLossInventoryContext.fromJson(
              json['inventoryContext'] as Map<String, dynamic>)
          : null,
      daily: (json['daily'] as List<dynamic>? ?? const [])
          .map((e) => ProfitLossDay.fromJson(e as Map<String, dynamic>))
          .toList(),
      expenseByCategory:
          (json['expenseByCategory'] as List<dynamic>? ?? const [])
              .map((e) => AmountBucket.fromJson(e as Map<String, dynamic>))
              .toList(),
    );
  }
}

/// One sale line of the COGS report — `GET /api/reports/cogs`.
class CogsRow {
  final String date;
  final String saleNumber;
  final String channel;
  final String productNameEn;
  final String productNameKm;
  final double quantitySold;
  final double quantityReturned;

  /// Cost of one sale unit when the line was sold; null = never recorded.
  final double? unitCost;
  final double revenue;
  final double cogs;

  /// Revenue - COGS; null when the cost is unknown.
  final double? grossProfit;

  const CogsRow({
    required this.date,
    this.saleNumber = '',
    this.channel = '',
    this.productNameEn = '',
    this.productNameKm = '',
    this.quantitySold = 0,
    this.quantityReturned = 0,
    this.unitCost,
    this.revenue = 0,
    this.cogs = 0,
    this.grossProfit,
  });

  bool get costKnown => unitCost != null;

  factory CogsRow.fromJson(Map<String, dynamic> json) => CogsRow(
        date: json['date'] as String? ?? '',
        saleNumber: json['saleNumber'] as String? ?? '',
        channel: json['channel'] as String? ?? '',
        productNameEn: json['productNameEn'] as String? ?? '',
        productNameKm: json['productNameKm'] as String? ?? '',
        quantitySold: _num(json['quantitySold']),
        quantityReturned: _num(json['quantityReturned']),
        unitCost: (json['unitCost'] as num?)?.toDouble(),
        revenue: _num(json['revenue']),
        cogs: _num(json['cogs']),
        grossProfit: (json['grossProfit'] as num?)?.toDouble(),
      );
}

class CogsReport {
  final double revenue;
  final double cogs;
  final double grossProfit;
  final double grossMarginPercent;
  final int uncostedLines;
  final double uncostedRevenue;
  final bool costComplete;
  final List<CogsRow> rows;

  const CogsReport({
    this.revenue = 0,
    this.cogs = 0,
    this.grossProfit = 0,
    this.grossMarginPercent = 0,
    this.uncostedLines = 0,
    this.uncostedRevenue = 0,
    this.costComplete = true,
    this.rows = const [],
  });

  factory CogsReport.fromJson(Map<String, dynamic> json) {
    final t = (json['totals'] as Map<String, dynamic>?) ?? const {};
    return CogsReport(
      revenue: _num(t['revenue']),
      cogs: _num(t['cogs']),
      grossProfit: _num(t['grossProfit']),
      grossMarginPercent: _num(t['grossMarginPercent']),
      uncostedLines: (t['uncostedLines'] as num?)?.toInt() ?? 0,
      uncostedRevenue: _num(t['uncostedRevenue']),
      costComplete: t['costComplete'] as bool? ?? true,
      rows: (json['rows'] as List<dynamic>? ?? const [])
          .map((e) => CogsRow.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// One entry of the income report: a sale or an other-income record.
class IncomeRow {
  final String date;

  /// `SALE` or `OTHER`.
  final String source;
  final String documentNumber;
  final String channel;
  final String counterparty;
  final String category;
  final String status;
  final String paymentMethod;
  final double amount;
  final double cashReceived;
  final double outstanding;

  const IncomeRow({
    required this.date,
    this.source = 'SALE',
    this.documentNumber = '',
    this.channel = '',
    this.counterparty = '',
    this.category = '',
    this.status = '',
    this.paymentMethod = '',
    this.amount = 0,
    this.cashReceived = 0,
    this.outstanding = 0,
  });

  bool get isSale => source == 'SALE';

  factory IncomeRow.fromJson(Map<String, dynamic> json) => IncomeRow(
        date: json['date'] as String? ?? '',
        source: json['source'] as String? ?? 'SALE',
        documentNumber: json['documentNumber'] as String? ?? '',
        channel: json['channel'] as String? ?? '',
        counterparty: json['counterparty'] as String? ?? '',
        category: json['category'] as String? ?? '',
        status: json['status'] as String? ?? '',
        paymentMethod: json['paymentMethod'] as String? ?? '',
        amount: _num(json['amount']),
        cashReceived: _num(json['cashReceived']),
        outstanding: _num(json['outstanding']),
      );
}

/// Sales revenue and other income, kept apart — `GET /api/reports/income`.
class IncomeReport {
  /// The store this report is for (null = every store / a one-store shop) and the company-wide other income, apart from it.
  final String? storeName;
  final ProfitLossSection? companyWide;
  final double salesRevenue;
  final double otherIncome;
  final double totalIncome;
  final double taxCollected;
  final double cashReceivedOnSales;
  final double receivableOutstanding;
  final List<AmountBucket> byChannel;
  final List<IncomeRow> rows;

  /// Customer cash by PAYMENT date — kept apart from income (by sale date).
  final double immediatePayments;
  final double creditRepayments;
  final double refundsPaid;
  final double netCashFromCustomers;
  final double cashPayments;
  final double nonCashPayments;
  final double cashRefunds;
  final double nonCashRefunds;
  final double netPhysicalCash;
  final double netNonCash;
  final List<AmountBucket> collectionByMethod;
  final double receivableOutstandingNow;
  final double creditSalesRevenue;

  const IncomeReport({
    this.storeName,
    this.companyWide,
    this.immediatePayments = 0,
    this.creditRepayments = 0,
    this.refundsPaid = 0,
    this.netCashFromCustomers = 0,
    this.cashPayments = 0,
    this.nonCashPayments = 0,
    this.cashRefunds = 0,
    this.nonCashRefunds = 0,
    this.netPhysicalCash = 0,
    this.netNonCash = 0,
    this.collectionByMethod = const [],
    this.receivableOutstandingNow = 0,
    this.creditSalesRevenue = 0,
    this.salesRevenue = 0,
    this.otherIncome = 0,
    this.totalIncome = 0,
    this.taxCollected = 0,
    this.cashReceivedOnSales = 0,
    this.receivableOutstanding = 0,
    this.byChannel = const [],
    this.rows = const [],
  });

  factory IncomeReport.fromJson(Map<String, dynamic> json) {
    final t = (json['totals'] as Map<String, dynamic>?) ?? const {};
    final c = (json['collectionTotals'] as Map<String, dynamic>?) ?? const {};
    return IncomeReport(
      storeName: json['storeName'] as String?,
      companyWide: json['companyWide'] is Map<String, dynamic>
          ? ProfitLossSection.fromJson(json['companyWide'] as Map<String, dynamic>)
          : null,
      immediatePayments: _num(c['immediatePayments']),
      creditRepayments: _num(c['creditRepayments']),
      refundsPaid: _num(c['refundsPaid']),
      netCashFromCustomers: _num(c['netCashFromCustomers']),
      cashPayments: _num(c['cashPayments']),
      nonCashPayments: _num(c['nonCashPayments']),
      cashRefunds: _num(c['cashRefunds']),
      nonCashRefunds: _num(c['nonCashRefunds']),
      netPhysicalCash: _num(c['netPhysicalCash']),
      netNonCash: _num(c['netNonCash']),
      collectionByMethod: (c['byMethod'] as List<dynamic>? ?? const [])
          .map((e) => AmountBucket.fromJson(e as Map<String, dynamic>))
          .toList(),
      receivableOutstandingNow: _num(c['receivableOutstandingNow']),
      creditSalesRevenue: _num(c['creditSalesRevenue']),
      salesRevenue: _num(t['salesRevenue']),
      otherIncome: _num(t['otherIncome']),
      totalIncome: _num(t['totalIncome']),
      taxCollected: _num(t['taxCollected']),
      cashReceivedOnSales: _num(t['cashReceivedOnSales']),
      receivableOutstanding: _num(t['receivableOutstanding']),
      byChannel: (json['byChannel'] as List<dynamic>? ?? const [])
          .map((e) => AmountBucket.fromJson(e as Map<String, dynamic>))
          .toList(),
      rows: (json['rows'] as List<dynamic>? ?? const [])
          .map((e) => IncomeRow.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// One supplier's line of the purchase-cost report.
class PurchaseCostSupplier {
  final String name;
  final int purchaseOrders;
  final int goodsReceipts;
  final int bills;
  final double ordered;
  final double received;
  final double billed;
  final double paid;
  final double outstanding;

  /// The part that counts as cost on the chosen basis (billed or received).
  final double cost;

  const PurchaseCostSupplier({
    required this.name,
    this.purchaseOrders = 0,
    this.goodsReceipts = 0,
    this.bills = 0,
    this.ordered = 0,
    this.received = 0,
    this.billed = 0,
    this.paid = 0,
    this.outstanding = 0,
    this.cost = 0,
  });

  factory PurchaseCostSupplier.fromJson(Map<String, dynamic> json) =>
      PurchaseCostSupplier(
        name: json['supplierName'] as String? ?? '',
        purchaseOrders: (json['purchaseOrders'] as num?)?.toInt() ?? 0,
        goodsReceipts: (json['goodsReceipts'] as num?)?.toInt() ?? 0,
        bills: (json['supplierBills'] as num?)?.toInt() ?? 0,
        ordered: _num(json['orderedValue']),
        received: _num(json['receivedValue']),
        billed: _num(json['billedValue']),
        paid: _num(json['paidValue']),
        outstanding: _num(json['outstandingValue']),
        cost: _num(json['costValue']),
      );
}

/// One day of the purchase-cost report.
class PurchaseCostDay {
  final String date;
  final double supplierCost;
  final int dailyCount;
  final double dailyPurchases;
  final double totalCost;

  const PurchaseCostDay({
    required this.date,
    this.supplierCost = 0,
    this.dailyCount = 0,
    this.dailyPurchases = 0,
    this.totalCost = 0,
  });

  factory PurchaseCostDay.fromJson(Map<String, dynamic> json) =>
      PurchaseCostDay(
        date: json['date'] as String? ?? '',
        supplierCost: _num(json['supplierCost']),
        dailyCount: (json['dailyPurchaseCount'] as num?)?.toInt() ?? 0,
        dailyPurchases: _num(json['dailyPurchases']),
        totalCost: _num(json['totalCost']),
      );
}

/// What purchasing cost, per supplier, per day and in total, with the
/// day-to-day purchases (no supplier) added in —
/// `GET /api/reports/purchase-cost`.
class PurchaseCostReport {
  final String costBasis;
  final List<PurchaseCostSupplier> suppliers;
  final List<PurchaseCostDay> daily;
  final double ordered;
  final double received;
  final double billed;
  final double paid;
  final double outstanding;
  final double supplierCost;
  final int dailyCount;
  final double dailyPurchases;
  final double totalCost;

  const PurchaseCostReport({
    this.costBasis = 'BILLED',
    this.suppliers = const [],
    this.daily = const [],
    this.ordered = 0,
    this.received = 0,
    this.billed = 0,
    this.paid = 0,
    this.outstanding = 0,
    this.supplierCost = 0,
    this.dailyCount = 0,
    this.dailyPurchases = 0,
    this.totalCost = 0,
  });

  factory PurchaseCostReport.fromJson(Map<String, dynamic> json) {
    final t = (json['totals'] as Map<String, dynamic>?) ?? const {};
    return PurchaseCostReport(
      costBasis: json['costBasis'] as String? ?? 'BILLED',
      suppliers: (json['suppliers'] as List<dynamic>? ?? const [])
          .map((e) => PurchaseCostSupplier.fromJson(e as Map<String, dynamic>))
          .toList(),
      daily: (json['daily'] as List<dynamic>? ?? const [])
          .map((e) => PurchaseCostDay.fromJson(e as Map<String, dynamic>))
          .toList(),
      ordered: _num(t['orderedValue']),
      received: _num(t['receivedValue']),
      billed: _num(t['billedValue']),
      paid: _num(t['paidValue']),
      outstanding: _num(t['outstandingValue']),
      supplierCost: _num(t['supplierCost']),
      dailyCount: (t['dailyPurchaseCount'] as num?)?.toInt() ?? 0,
      dailyPurchases: _num(t['dailyPurchases']),
      totalCost: _num(t['totalPurchaseCost']),
    );
  }
}

enum ReportPeriod {
  all('All'),
  today('Today'),
  yesterday('Yesterday'),
  thisWeek('This week'),
  lastWeek('Last week'),
  thisMonth('This month'),
  lastMonth('Last month'),
  last7Days('Last 7 days'),
  last30Days('Last 30 days'),
  thisYear('This Year'),
  custom('Custom');

  final String label;
  const ReportPeriod(this.label);
}

// ──────────────────────────────────────────────
// Pagination (Spring Data Page<T> JSON shape)
// ──────────────────────────────────────────────

/// Metadata for a Spring Data `Page<T>` response:
/// `{content, totalElements, totalPages, number, size}`.
///
/// `content` is parsed separately by each caller since Dart generics don't
/// survive JSON decoding.
class PageMeta {
  final int page;
  final int size;
  final int totalElements;
  final int totalPages;

  const PageMeta({
    this.page = 0,
    this.size = 20,
    this.totalElements = 0,
    this.totalPages = 0,
  });

  factory PageMeta.fromJson(Map<String, dynamic> json) => PageMeta(
        page: (json['number'] as num?)?.toInt() ?? 0,
        size: (json['size'] as num?)?.toInt() ?? 0,
        totalElements: (json['totalElements'] as num?)?.toInt() ?? 0,
        totalPages: (json['totalPages'] as num?)?.toInt() ?? 0,
      );

  static const empty = PageMeta();
}

/// Generic wrapper for a paginated list of rows plus its [PageMeta].
class PagedResult<T> {
  final List<T> content;
  final PageMeta meta;

  const PagedResult({required this.content, required this.meta});

  factory PagedResult.empty() =>
      PagedResult<T>(content: const [], meta: PageMeta.empty);
}

// ──────────────────────────────────────────────
// Sales by Item
// ──────────────────────────────────────────────

class SalesByItemRow {
  final int productId;
  final String nameEn;
  final String? nameKm;
  final String? sku;
  final double quantitySold;
  final double grossSales;
  final double discount;
  final double netSales;

  /// Revenue for profit purposes (after invoice discounts, tax excluded), the
  /// cost of goods sold from each sale line's frozen cost, and the result.
  /// Computed by the backend; lines sold before costs were recorded add no COGS
  /// ([uncostedLines] says how many).
  final String? categoryNameEn;
  final String? categoryNameKm;
  final double revenue;
  final double cogs;
  final double grossProfit;
  final double grossMarginPercent;
  final int uncostedLines;

  SalesByItemRow({
    this.categoryNameEn,
    this.categoryNameKm,
    this.revenue = 0,
    this.cogs = 0,
    this.grossProfit = 0,
    this.grossMarginPercent = 0,
    this.uncostedLines = 0,
    required this.productId,
    required this.nameEn,
    this.nameKm,
    this.sku,
    this.quantitySold = 0,
    this.grossSales = 0,
    this.discount = 0,
    this.netSales = 0,
  });

  factory SalesByItemRow.fromJson(Map<String, dynamic> json) =>
      SalesByItemRow(
        productId: (json['productId'] as num?)?.toInt() ?? 0,
        nameEn: json['nameEn'] as String? ?? '',
        nameKm: json['nameKm'] as String?,
        sku: json['sku'] as String?,
        quantitySold: (json['quantitySold'] as num?)?.toDouble() ?? 0,
        grossSales: (json['grossSales'] as num?)?.toDouble() ?? 0,
        discount: (json['discount'] as num?)?.toDouble() ?? 0,
        netSales: (json['netSales'] as num?)?.toDouble() ?? 0,
        categoryNameEn: json['categoryNameEn'] as String?,
        categoryNameKm: json['categoryNameKm'] as String?,
        revenue: (json['revenue'] as num?)?.toDouble() ?? 0,
        cogs: (json['cogs'] as num?)?.toDouble() ?? 0,
        grossProfit: (json['grossProfit'] as num?)?.toDouble() ?? 0,
        grossMarginPercent:
            (json['grossMarginPercent'] as num?)?.toDouble() ?? 0,
        uncostedLines: (json['uncostedLines'] as num?)?.toInt() ?? 0,
      );
}

// ──────────────────────────────────────────────
// Sales by Modifier
// ──────────────────────────────────────────────

class ModifierPerformance {
  final String groupName;
  final String optionName;
  final double quantity;
  final double revenue;

  ModifierPerformance({
    required this.groupName,
    required this.optionName,
    this.quantity = 0,
    this.revenue = 0,
  });

  factory ModifierPerformance.fromJson(Map<String, dynamic> json) =>
      ModifierPerformance(
        groupName: json['groupName'] as String? ?? '',
        optionName: json['optionName'] as String? ?? '',
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
        revenue: (json['revenue'] as num?)?.toDouble() ?? 0,
      );
}

// ──────────────────────────────────────────────
// Discounts
// ──────────────────────────────────────────────

class DiscountRow {
  final int saleId;
  final String? saleNumber;
  final String? date;
  final String? employeeName;
  final String? discountType;
  final double amount;
  final String? reason;

  DiscountRow({
    required this.saleId,
    this.saleNumber,
    this.date,
    this.employeeName,
    this.discountType,
    this.amount = 0,
    this.reason,
  });

  factory DiscountRow.fromJson(Map<String, dynamic> json) => DiscountRow(
        saleId: (json['saleId'] as num?)?.toInt() ?? 0,
        saleNumber: json['saleNumber'] as String?,
        date: json['date'] as String?,
        employeeName: json['employeeName'] as String?,
        discountType: json['discountType'] as String?,
        amount: (json['amount'] as num?)?.toDouble() ?? 0,
        reason: json['reason'] as String?,
      );
}

class DiscountTotals {
  final int count;
  final double totalAmount;

  DiscountTotals({this.count = 0, this.totalAmount = 0});

  factory DiscountTotals.fromJson(Map<String, dynamic> json) =>
      DiscountTotals(
        count: (json['count'] as num?)?.toInt() ?? 0,
        totalAmount: (json['totalAmount'] as num?)?.toDouble() ?? 0,
      );
}

/// Wraps a paginated `Page<DiscountRow>` response with an extra `totals`
/// field (same top-level-Page-plus-extra-field shape used elsewhere, e.g.
/// sales-summary's `rows`+`totals`).
class DiscountsResponse {
  final List<DiscountRow> rows;
  final PageMeta meta;
  final DiscountTotals totals;

  DiscountsResponse({
    this.rows = const [],
    this.meta = PageMeta.empty,
    DiscountTotals? totals,
  }) : totals = totals ?? DiscountTotals();

  factory DiscountsResponse.fromJson(Map<String, dynamic> json) =>
      DiscountsResponse(
        rows: (json['content'] as List<dynamic>?)
                ?.map((e) => DiscountRow.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
        meta: PageMeta.fromJson(json),
        totals: json['totals'] != null
            ? DiscountTotals.fromJson(json['totals'] as Map<String, dynamic>)
            : DiscountTotals(),
      );
}

// ──────────────────────────────────────────────
// Tax range report
// ──────────────────────────────────────────────

class TaxReportRow {
  final String date;
  final double taxableSales;
  final double taxCollected;
  final int salesCount;

  TaxReportRow({
    required this.date,
    this.taxableSales = 0,
    this.taxCollected = 0,
    this.salesCount = 0,
  });

  factory TaxReportRow.fromJson(Map<String, dynamic> json) => TaxReportRow(
        date: json['date'] as String? ?? '',
        taxableSales: (json['taxableSales'] as num?)?.toDouble() ?? 0,
        taxCollected: (json['taxCollected'] as num?)?.toDouble() ?? 0,
        salesCount: (json['salesCount'] as num?)?.toInt() ?? 0,
      );
}

/// Wraps a paginated `Page<TaxReportRow>` response with an extra
/// `totalTaxCollected` field.
class TaxRangeReportResponse {
  final String? fromDate;
  final String? toDate;
  final List<TaxReportRow> rows;
  final PageMeta meta;
  final double totalTaxCollected;

  TaxRangeReportResponse({
    this.fromDate,
    this.toDate,
    this.rows = const [],
    this.meta = PageMeta.empty,
    this.totalTaxCollected = 0,
  });

  factory TaxRangeReportResponse.fromJson(Map<String, dynamic> json) =>
      TaxRangeReportResponse(
        fromDate: json['fromDate'] as String?,
        toDate: json['toDate'] as String?,
        rows: (json['content'] as List<dynamic>?)
                ?.map((e) => TaxReportRow.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
        meta: PageMeta.fromJson(json),
        totalTaxCollected:
            (json['totalTaxCollected'] as num?)?.toDouble() ?? 0,
      );
}
