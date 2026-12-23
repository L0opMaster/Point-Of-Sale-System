// The detailed reports and shift reports: the endpoints the POS's report screens use, ported for the web panel.
//
//   GET /api/reports/sales-summary?from=&to=&storeId=&page=&size=      one row per day + totals (REPORTS_SALES_VIEW)
//   GET /api/reports/sales?from=&to=&storeId=&page=&size=              every sale, a server-side PAGE + the period's summary (REPORTS_SALES_VIEW)
//   GET /api/reports/profit-loss?from=&to=&storeId=&includeDailyPurchases=   the P&L statement (REPORTS_PROFIT_VIEW)
//   GET /api/shifts/history?storeId=                                   every shift (SHIFTS_HISTORY_VIEW)
//   GET /api/shifts/{id}/x-report                                      a shift's running X report (SHIFTS_XREPORT_VIEW or SHIFTS_REPORTS_VIEW_ALL);
//                                                                      the web has no register, so /x-report/current never applies here
//   GET /api/shifts/z-report/history?storeId=&limit=, /{id}/z-report   the finalized shifts and their stored Z snapshot (SHIFTS_ZREPORT_VIEW)
//
// Store: every read sends storeQueryProvider (the App Bar's store; nothing on "All stores" - an all-stores caller then gets every store;
// nothing for a branch manager - the server answers with theirs). The reports' store scope on the server decides again.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';
import '../../core/widgets/period_picker.dart';

double _d(final Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
double? _dn(final Object? v) => v == null ? null : _d(v);
int? _i(final Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
DateTime? _t(final Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();
Map<String, dynamic> _m(final Object? v) => v is Map<String, dynamic> ? v : const {};
List<Map<String, dynamic>> _l(final Object? v) => v is List ? v.whereType<Map<String, dynamic>>().toList() : const [];

// ── Sales summary ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class SalesDay {
  const SalesDay({required this.date, this.orders = 0, this.quantity = 0, this.gross = 0, this.discount = 0, this.tax = 0, this.net = 0});

  factory SalesDay.fromJson(final Map<String, dynamic> j) => SalesDay(
        date: '${j['date'] ?? ''}',
        orders: _i(j['orders']) ?? 0,
        quantity: _d(j['quantity']),
        gross: _d(j['gross']),
        discount: _d(j['discount']),
        tax: _d(j['tax']),
        net: _d(j['net']),
      );

  final String date;
  final int orders;
  final double quantity;
  final double gross;
  final double discount;
  final double tax;
  final double net;
}

class SalesSummary {
  const SalesSummary({required this.totals, this.days = const []});

  /// The period's totals (its [SalesDay.date] is empty).
  final SalesDay totals;
  final List<SalesDay> days;
}

final salesSummaryProvider = FutureProvider.autoDispose.family<SalesSummary, DateSpan>((ref, span) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>('/api/reports/sales-summary',
      // one page holds a year of days
      queryParameters: {...span.query, ...store, 'page': 0, 'size': 400});
  final Map<String, dynamic> j = response.data ?? const {};
  return SalesSummary(
    totals: SalesDay.fromJson({'date': '', ..._m(j['totals'])}),
    days: [for (final r in _l(_m(j['rows'])['content'])) SalesDay.fromJson(r)],
  );
});

// ── Detailed sales ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class SaleRow {
  const SaleRow({
    required this.id,
    this.number,
    this.date = '',
    this.customer,
    this.cashier,
    this.payment,
    this.gross = 0,
    this.discount = 0,
    this.tax = 0,
    this.net = 0,
    this.paid = 0,
    this.balance = 0,
    this.status = '',
    this.items = 0,
  });

  factory SaleRow.fromJson(final Map<String, dynamic> j) => SaleRow(
        id: _i(j['saleId']) ?? 0,
        number: (j['billNumber'] ?? j['saleNumber']) as String?,
        date: '${j['saleDate'] ?? ''}',
        customer: j['customerName'] as String?,
        cashier: j['cashierName'] as String?,
        payment: j['paymentMethod'] as String?,
        gross: _d(j['grossAmount']),
        discount: _d(j['discountAmount']),
        tax: _d(j['taxAmount']),
        net: _d(j['netAmount']),
        paid: _d(j['paidAmount']),
        balance: _d(j['balance']),
        status: '${j['status'] ?? ''}',
        items: _l(j['items']).length,
      );

  final int id;
  final String? number;
  final String date;
  final String? customer;
  final String? cashier;
  final String? payment;
  final double gross;
  final double discount;
  final double tax;
  final double net;
  final double paid;
  final double balance;
  final String status;
  final int items;
}

class SalesPage {
  const SalesPage({this.rows = const [], this.total = 0, this.count = 0, this.netSales = 0, this.grossSales = 0, this.average = 0});

  final List<SaleRow> rows;

  /// Every sale of the period (all pages).
  final int total;
  final int count;
  final double netSales;
  final double grossSales;
  final double average;
}

/// One page of the period's sales: `(period, page)`; [salesPageSize] a page.
const int salesPageSize = 50;

final salesPageProvider = FutureProvider.autoDispose.family<SalesPage, (DateSpan, int)>((ref, key) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>('/api/reports/sales',
      queryParameters: {...key.$1.query, ...store, 'page': key.$2, 'size': salesPageSize});
  final Map<String, dynamic> j = response.data ?? const {};
  final Map<String, dynamic> page = _m(j['sales']);
  final Map<String, dynamic> s = _m(j['summary']);
  return SalesPage(
    rows: [for (final r in _l(page['content'])) SaleRow.fromJson(r)],
    total: _i(page['totalElements']) ?? 0,
    count: _i(s['totalSalesCount']) ?? 0,
    netSales: _d(s['totalNetSales']),
    grossSales: _d(s['totalGrossSales']),
    average: _d(s['averageSaleAmount']),
  );
});

// ── Profit & loss ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class ProfitLoss {
  const ProfitLoss({
    required this.totals,
    this.profitMode = 'COGS',
    this.inventoryContext,
    this.daily = const [],
    this.expenseByCategory = const [],
    this.byStore = const [],
    this.storeName,
  });

  /// The statement (ProfitLossTotals, as the server sends it: salesRevenue, cogs, grossProfit, operatingExpenses, supplierPurchases, netProfit, ...).
  final Map<String, dynamic> totals;
  final String profitMode;
  final Map<String, dynamic>? inventoryContext;
  final List<Map<String, dynamic>> daily;
  final List<Map<String, dynamic>> expenseByCategory;

  /// Every store's own figures (on "All stores").
  final List<Map<String, dynamic>> byStore;
  final String? storeName;

  bool get isPurchasesMode => profitMode.toUpperCase() == 'PURCHASES';
  double of(final String field) => _d(totals[field]);
}

/// `(period, include day-to-day purchases, optional explicit profitMode)`.
final profitLossProvider = FutureProvider.autoDispose.family<ProfitLoss, (DateSpan, bool, String?)>((ref, key) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>('/api/reports/profit-loss',
      queryParameters: {
        ...key.$1.query,
        ...store,
        'includeDailyPurchases': key.$2,
        if (key.$3 != null) 'profitMode': key.$3,
      });
  final Map<String, dynamic> j = response.data ?? const {};
  return ProfitLoss(
    totals: _m(j['totals']),
    profitMode: '${j['profitMode'] ?? 'COGS'}',
    inventoryContext: j['inventoryContext'] is Map<String, dynamic>
        ? Map<String, dynamic>.from(j['inventoryContext'] as Map<String, dynamic>)
        : null,
    daily: _l(j['daily']),
    expenseByCategory: _l(j['expenseByCategory']),
    byStore: _l(j['byStore']),
    storeName: j['storeName'] as String?,
  );
});

// ── Shifts and their X / Z reports ─────────────────────────────────────────────────────────────────────────────────────────────────

class ShiftRow {
  const ShiftRow({
    required this.id,
    this.status = '',
    this.openedAt,
    this.closedAt,
    this.storeName,
    this.register,
    this.openedBy,
    this.closedBy,
    this.openingCash,
    this.expectedCash,
    this.closingCash,
    this.variance,
    this.salesTotal,
    this.salesCount = 0,
  });

  factory ShiftRow.fromJson(final Map<String, dynamic> j) => ShiftRow(
        id: _i(j['id'] ?? j['shiftId']) ?? 0,
        status: '${j['status'] ?? ''}',
        openedAt: _t(j['openedAt']),
        closedAt: _t(j['closedAt']),
        storeName: j['storeName'] as String?,
        register: (j['registerName'] ?? j['registerCode']) as String?,
        // openedBy / closedBy are user ids on a shift: the names are separate fields
        openedBy: j['openedByName'] as String?,
        closedBy: j['closedByName'] as String?,
        openingCash: _dn(j['openingCash']),
        expectedCash: _dn(j['expectedCash']),
        closingCash: _dn(j['closingCash']),
        variance: _dn(j['variance']),
        salesTotal: _dn(j['salesTotal']),
        salesCount: _i(j['salesCount']) ?? 0,
      );

  final int id;
  final String status;
  final DateTime? openedAt;
  final DateTime? closedAt;
  final String? storeName;
  final String? register;
  final String? openedBy;
  final String? closedBy;
  final double? openingCash;
  final double? expectedCash;
  final double? closingCash;
  final double? variance;
  final double? salesTotal;
  final int salesCount;

  /// Still running (an X report is its live view).
  bool get isOpen => status == 'OPEN' || status == 'PENDING_APPROVAL';

  /// Waiting for a manager to approve or reject the closing cash variance.
  bool get isPendingApproval => status == 'PENDING_APPROVAL';
}

Future<void> approveShiftVariance(
  final AuthService auth,
  final int shiftId, {
  required final String managerEmail,
  required final String password,
  final String? note,
}) =>
    auth.client.post<Map<String, dynamic>>(
      '/api/shifts/$shiftId/approve-variance',
      data: {
        'managerEmail': managerEmail.trim(),
        'password': password,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
    );

Future<void> rejectShiftVariance(
  final AuthService auth,
  final int shiftId, {
  required final String managerEmail,
  required final String password,
  required final String reason,
}) =>
    auth.client.post<Map<String, dynamic>>(
      '/api/shifts/$shiftId/reject-variance',
      data: {
        'managerEmail': managerEmail.trim(),
        'password': password,
        'reason': reason.trim(),
      },
    );

Future<ShiftRow> forceCloseShift(
  final AuthService auth,
  final int shiftId, {
  required final double closingCash,
  required final String managerEmail,
  required final String managerPassword,
  required final String overrideReason,
}) async {
  final response = await auth.client.post<Map<String, dynamic>>(
    '/api/shifts/$shiftId/close',
    data: {
      'closingCash': closingCash,
      'forceClose': true,
      'managerEmail': managerEmail.trim(),
      'managerPassword': managerPassword,
      'overrideReason': overrideReason.trim(),
    },
  );
  return ShiftRow.fromJson(response.data ?? const {});
}

final shiftHistoryProvider = FutureProvider.autoDispose<List<ShiftRow>>((ref) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>('/api/shifts/history', queryParameters: store);
  final rows = [for (final r in response.data ?? const []) if (r is Map<String, dynamic>) ShiftRow.fromJson(r)];
  rows.sort((a, b) => (b.openedAt ?? DateTime(0)).compareTo(a.openedAt ?? DateTime(0)));
  return rows;
});

class ZListItem {
  const ZListItem({required this.shiftId, this.number, this.finalizedAt, this.storeName, this.register, this.openedBy, this.closingCash, this.variance});

  factory ZListItem.fromJson(final Map<String, dynamic> j) => ZListItem(
        shiftId: _i(j['shiftId']) ?? 0,
        number: j['reportNumber'] as String?,
        finalizedAt: _t(j['finalizedAt']),
        storeName: j['storeName'] as String?,
        register: (j['registerName'] ?? j['registerCode']) as String?,
        openedBy: j['openedBy'] as String?,
        closingCash: _dn(j['closingCash']),
        variance: _dn(j['variance']),
      );

  final int shiftId;
  final String? number;
  final DateTime? finalizedAt;
  final String? storeName;
  final String? register;
  final String? openedBy;
  final double? closingCash;
  final double? variance;
}

final zReportListProvider = FutureProvider.autoDispose<List<ZListItem>>((ref) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>('/api/shifts/z-report/history',
      queryParameters: {...store, 'limit': 500});
  return [for (final r in response.data ?? const []) if (r is Map<String, dynamic>) ZListItem.fromJson(r)];
});

/// A shift report - X (running) or Z (the stored snapshot) - as the sections both share: shift, sales, payments, refunds, repayments and
/// the cash drawer. Kept as the server's maps: the view prints them field by field.
class ShiftReport {
  const ShiftReport({this.number, this.shift = const {}, this.sections = const {}});

  factory ShiftReport.fromJson(final Map<String, dynamic> j) => ShiftReport(
        number: j['reportNumber'] as String?,
        shift: _m(j['shift']),
        sections: {for (final s in ['sales', 'payments', 'refunds', 'repayments', 'cashDrawer']) s: _m(j[s])},
      );

  final String? number;
  final Map<String, dynamic> shift;
  final Map<String, Map<String, dynamic>> sections;
}

/// `('x' | 'z', shift id)`.
final shiftReportProvider = FutureProvider.autoDispose.family<ShiftReport, (String, int)>((ref, key) async {
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>('/api/shifts/${key.$2}/${key.$1}-report');
  return ShiftReport.fromJson(response.data ?? const {});
});


// ── Breakdown & Compliance Reports ─────────────────────────────────────────────────────────────────────────────────────────────────

class PagedList<T> {
  const PagedList({
    this.rows = const [],
    this.page = 0,
    this.size = 20,
    this.totalElements = 0,
    this.totalPages = 0,
  });

  final List<T> rows;
  final int page;
  final int size;
  final int totalElements;
  final int totalPages;
}

typedef ReportPageQuery = ({DateSpan span, int page});

PagedList<T> _parsePage<T>(final Map<String, dynamic> j, final int fallbackPage, final T Function(Map<String, dynamic>) parse) {
  final list = [for (final r in _l(j['content'])) parse(r)];
  return PagedList<T>(
    rows: list,
    page: _i(j['number']) ?? fallbackPage,
    size: _i(j['size']) ?? 20,
    totalElements: _i(j['totalElements']) ?? list.length,
    totalPages: _i(j['totalPages']) ?? (list.isEmpty ? 0 : 1),
  );
}

class SalesByItemRow {
  const SalesByItemRow({
    required this.productId,
    required this.name,
    this.sku,
    this.category,
    this.quantitySold = 0,
    this.grossSales = 0,
    this.discount = 0,
    this.netSales = 0,
    this.cogs = 0,
    this.grossProfit = 0,
    this.grossMarginPercent = 0,
  });

  factory SalesByItemRow.fromJson(final Map<String, dynamic> j) => SalesByItemRow(
        productId: _i(j['productId']) ?? 0,
        name: '${j['nameEn'] ?? j['nameKm'] ?? 'Item'}',
        sku: j['sku'] as String?,
        category: (j['categoryNameEn'] ?? j['categoryNameKm']) as String?,
        quantitySold: _d(j['quantitySold']),
        grossSales: _d(j['grossSales']),
        discount: _d(j['discount']),
        netSales: _d(j['netSales'] ?? j['revenue']),
        cogs: _d(j['cogs']),
        grossProfit: _d(j['grossProfit']),
        grossMarginPercent: _d(j['grossMarginPercent']),
      );

  final int productId;
  final String name;
  final String? sku;
  final String? category;
  final double quantitySold;
  final double grossSales;
  final double discount;
  final double netSales;
  final double cogs;
  final double grossProfit;
  final double grossMarginPercent;
}

final salesByItemProvider = FutureProvider.autoDispose.family<PagedList<SalesByItemRow>, ReportPageQuery>((ref, q) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>(
        '/api/reports/sales-by-item',
        queryParameters: {...q.span.query, ...store, 'page': q.page, 'size': 20, 'sort': 'revenue'},
      );
  return _parsePage(response.data ?? const {}, q.page, SalesByItemRow.fromJson);
});

class CategorySalesRow {
  const CategorySalesRow({required this.categoryId, required this.name, this.quantity = 0, this.total = 0});

  factory CategorySalesRow.fromJson(final Map<String, dynamic> j) => CategorySalesRow(
        categoryId: _i(j['categoryId']) ?? 0,
        name: '${j['categoryNameEn'] ?? j['categoryNameKm'] ?? 'Uncategorized'}',
        quantity: _d(j['quantity']),
        total: _d(j['total']),
      );

  final int categoryId;
  final String name;
  final double quantity;
  final double total;
}

final salesByCategoryProvider = FutureProvider.autoDispose.family<PagedList<CategorySalesRow>, ReportPageQuery>((ref, q) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>(
        '/api/reports/category-performance',
        queryParameters: {...q.span.query, ...store, 'page': q.page, 'size': 20},
      );
  return _parsePage(response.data ?? const {}, q.page, CategorySalesRow.fromJson);
});

class CashierSalesRow {
  const CashierSalesRow({required this.cashierId, required this.name, this.salesCount = 0, this.salesTotal = 0});

  factory CashierSalesRow.fromJson(final Map<String, dynamic> j) => CashierSalesRow(
        cashierId: _i(j['cashierId']) ?? 0,
        name: '${j['cashierName'] ?? '—'}',
        salesCount: _i(j['salesCount']) ?? 0,
        salesTotal: _d(j['salesTotal']),
      );

  final int cashierId;
  final String name;
  final int salesCount;
  final double salesTotal;
}

final salesByCashierProvider = FutureProvider.autoDispose.family<PagedList<CashierSalesRow>, ReportPageQuery>((ref, q) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>(
        '/api/reports/cashier-performance',
        queryParameters: {...q.span.query, ...store, 'page': q.page, 'size': 20},
      );
  return _parsePage(response.data ?? const {}, q.page, CashierSalesRow.fromJson);
});

class PaymentMixRow {
  const PaymentMixRow({required this.method, this.count = 0, this.total = 0});

  factory PaymentMixRow.fromJson(final Map<String, dynamic> j) => PaymentMixRow(
        method: '${j['method'] ?? ''}',
        count: _i(j['count']) ?? 0,
        total: _d(j['total']),
      );

  final String method;
  final int count;
  final double total;
}

final salesByPaymentProvider = FutureProvider.autoDispose.family<PagedList<PaymentMixRow>, ReportPageQuery>((ref, q) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>(
        '/api/reports/payment-mix',
        queryParameters: {...q.span.query, ...store, 'page': q.page, 'size': 20},
      );
  return _parsePage(response.data ?? const {}, q.page, PaymentMixRow.fromJson);
});

class DiscountReportRow {
  const DiscountReportRow({
    required this.saleId,
    required this.saleNumber,
    this.date = '',
    this.employeeName,
    this.discountType,
    this.amount = 0,
    this.reason,
  });

  factory DiscountReportRow.fromJson(final Map<String, dynamic> j) => DiscountReportRow(
        saleId: _i(j['saleId']) ?? 0,
        saleNumber: '${j['saleNumber'] ?? ''}',
        date: '${j['date'] ?? ''}',
        employeeName: j['employeeName'] as String?,
        discountType: j['discountType'] as String?,
        amount: _d(j['amount']),
        reason: j['reason'] as String?,
      );

  final int saleId;
  final String saleNumber;
  final String date;
  final String? employeeName;
  final String? discountType;
  final double amount;
  final String? reason;
}

class DiscountReportView {
  const DiscountReportView({required this.page, this.totalCount = 0, this.totalAmount = 0});

  final PagedList<DiscountReportRow> page;
  final int totalCount;
  final double totalAmount;
}

final discountReportProvider = FutureProvider.autoDispose.family<DiscountReportView, ReportPageQuery>((ref, q) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>(
        '/api/reports/discounts',
        queryParameters: {...q.span.query, ...store, 'page': q.page, 'size': 20},
      );
  final Map<String, dynamic> j = response.data ?? const {};
  final Map<String, dynamic> totals = _m(j['totals']);
  return DiscountReportView(
    page: _parsePage(_m(j['rows']), q.page, DiscountReportRow.fromJson),
    totalCount: _i(totals['count']) ?? 0,
    totalAmount: _d(totals['totalAmount']),
  );
});

class TaxReportDayRow {
  const TaxReportDayRow({required this.date, this.taxableSales = 0, this.taxCollected = 0, this.salesCount = 0});

  factory TaxReportDayRow.fromJson(final Map<String, dynamic> j) => TaxReportDayRow(
        date: '${j['date'] ?? ''}',
        taxableSales: _d(j['taxableSales']),
        taxCollected: _d(j['taxCollected']),
        salesCount: _i(j['salesCount']) ?? 0,
      );

  final String date;
  final double taxableSales;
  final double taxCollected;
  final int salesCount;
}

class TaxReportView {
  const TaxReportView({required this.page, this.totalTaxCollected = 0});

  final PagedList<TaxReportDayRow> page;
  final double totalTaxCollected;
}

final taxReportProvider = FutureProvider.autoDispose.family<TaxReportView, ReportPageQuery>((ref, q) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>(
        '/api/reports/tax-report',
        queryParameters: {...q.span.query, ...store, 'page': q.page, 'size': 20},
      );
  final Map<String, dynamic> j = response.data ?? const {};
  return TaxReportView(
    page: _parsePage(_m(j['rows']), q.page, TaxReportDayRow.fromJson),
    totalTaxCollected: _d(j['totalTaxCollected']),
  );
});

// ── Owner End of Day ───────────────────────────────────────────────────────────────────────────────────────────────────────────────

class OwnerEodCollection {
  const OwnerEodCollection({required this.paymentMethod, this.totalAmount = 0, this.transactionCount = 0});

  factory OwnerEodCollection.fromJson(final Map<String, dynamic> j) => OwnerEodCollection(
        paymentMethod: '${j['paymentMethod'] ?? ''}',
        totalAmount: _d(j['totalAmount']),
        transactionCount: _i(j['transactionCount']) ?? 0,
      );

  final String paymentMethod;
  final double totalAmount;
  final int transactionCount;
}

class OwnerEodAging {
  const OwnerEodAging({required this.agingBucket, this.totalBalance = 0, this.invoiceCount = 0});

  factory OwnerEodAging.fromJson(final Map<String, dynamic> j) => OwnerEodAging(
        agingBucket: '${j['agingBucket'] ?? ''}',
        totalBalance: _d(j['totalBalance']),
        invoiceCount: _i(j['invoiceCount']) ?? 0,
      );

  final String agingBucket;
  final double totalBalance;
  final int invoiceCount;
}

class OwnerEodInvoice {
  const OwnerEodInvoice({
    required this.saleId,
    required this.invoiceNo,
    this.invoiceDate = '',
    this.customerName,
    this.totalSale = 0,
    this.paidAmount = 0,
    this.balance = 0,
    this.daysOutstanding = 0,
    this.paymentStatus = '',
  });

  factory OwnerEodInvoice.fromJson(final Map<String, dynamic> j) => OwnerEodInvoice(
        saleId: _i(j['saleId']) ?? 0,
        invoiceNo: '${j['invoiceNo'] ?? ''}',
        invoiceDate: '${j['invoiceDate'] ?? ''}',
        customerName: j['customerName'] as String?,
        totalSale: _d(j['totalSale']),
        paidAmount: _d(j['paidAmount']),
        balance: _d(j['balance']),
        daysOutstanding: _i(j['daysOutstanding']) ?? 0,
        paymentStatus: '${j['paymentStatus'] ?? ''}',
      );

  final int saleId;
  final String invoiceNo;
  final String invoiceDate;
  final String? customerName;
  final double totalSale;
  final double paidAmount;
  final double balance;
  final int daysOutstanding;
  final String paymentStatus;
}

class OwnerEodCustomerCredit {
  const OwnerEodCustomerCredit({
    required this.customerId,
    required this.customerName,
    this.creditLimit = 0,
    this.currentBalance = 0,
    this.status = '',
  });

  factory OwnerEodCustomerCredit.fromJson(final Map<String, dynamic> j) => OwnerEodCustomerCredit(
        customerId: _i(j['customerId']) ?? 0,
        customerName: '${j['customerName'] ?? ''}',
        creditLimit: _d(j['creditLimit']),
        currentBalance: _d(j['currentBalance']),
        status: '${j['status'] ?? ''}',
      );

  final int customerId;
  final String customerName;
  final double creditLimit;
  final double currentBalance;
  final String status;
}

class OwnerEodReport {
  const OwnerEodReport({
    required this.eodDate,
    this.status = '',
    this.source = '',
    this.snapshotBacked = false,
    this.netSalesToday = 0,
    this.cashCollectedToday = 0,
    this.newCreditToday = 0,
    this.totalArBalance = 0,
    this.overdueGt30Days = 0,
    this.totalSalesCount = 0,
    this.totalPaymentsCount = 0,
    this.collections = const [],
    this.aging = const [],
    this.invoices = const [],
    this.customerCredits = const [],
  });

  factory OwnerEodReport.fromJson(final Map<String, dynamic> j) {
    final s = _m(j['summary']);
    return OwnerEodReport(
      eodDate: '${s['eodDate'] ?? ''}',
      status: '${s['status'] ?? ''}',
      source: '${s['source'] ?? ''}',
      snapshotBacked: s['snapshotBacked'] == true,
      netSalesToday: _d(s['netSalesToday']),
      cashCollectedToday: _d(s['cashCollectedToday']),
      newCreditToday: _d(s['newCreditToday']),
      totalArBalance: _d(s['totalArBalance']),
      overdueGt30Days: _d(s['overdueGt30Days']),
      totalSalesCount: _i(s['totalSalesCount']) ?? 0,
      totalPaymentsCount: _i(s['totalPaymentsCount']) ?? 0,
      collections: [for (final c in _l(j['collectionSummary'])) OwnerEodCollection.fromJson(c)],
      aging: [for (final a in _l(j['agingSummary'])) OwnerEodAging.fromJson(a)],
      invoices: [for (final i in _l(j['invoices'])) OwnerEodInvoice.fromJson(i)],
      customerCredits: [for (final c in _l(j['customerCredits'])) OwnerEodCustomerCredit.fromJson(c)],
    );
  }

  final String eodDate;
  final String status;
  final String source;
  final bool snapshotBacked;
  final double netSalesToday;
  final double cashCollectedToday;
  final double newCreditToday;
  final double totalArBalance;
  final double overdueGt30Days;
  final int totalSalesCount;
  final int totalPaymentsCount;
  final List<OwnerEodCollection> collections;
  final List<OwnerEodAging> aging;
  final List<OwnerEodInvoice> invoices;
  final List<OwnerEodCustomerCredit> customerCredits;
}

final ownerEodProvider = FutureProvider.autoDispose.family<OwnerEodReport, String>((ref, date) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>(
        '/api/owner/eod',
        queryParameters: {'date': date, ...store},
      );
  return OwnerEodReport.fromJson(response.data ?? const {});
});

Future<String> runOwnerEodSnapshot(final AuthService auth, final String date, final Map<String, dynamic> storeQuery) async {
  final response = await auth.client.post<Map<String, dynamic>>(
    '/api/owner/eod/run',
    queryParameters: {'date': date, ...storeQuery},
  );
  return '${response.data?['message'] ?? 'EOD snapshot completed'}';
}

// ── Sales by Modifier ──────────────────────────────────────────────────────────────────────────────────────────────────────────────

class ModifierSalesRow {
  const ModifierSalesRow({required this.groupName, required this.optionName, this.quantity = 0, this.revenue = 0});

  factory ModifierSalesRow.fromJson(final Map<String, dynamic> j) => ModifierSalesRow(
        groupName: '${j['groupName'] ?? '—'}',
        optionName: '${j['optionName'] ?? '—'}',
        quantity: _d(j['quantity']),
        revenue: _d(j['revenue']),
      );

  final String groupName;
  final String optionName;
  final double quantity;
  final double revenue;
}

final salesByModifierProvider = FutureProvider.autoDispose.family<PagedList<ModifierSalesRow>, ReportPageQuery>((ref, q) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>(
        '/api/reports/sales-by-modifier',
        queryParameters: {...q.span.query, ...store, 'page': q.page, 'size': 20},
      );
  return _parsePage(response.data ?? const {}, q.page, ModifierSalesRow.fromJson);
});

// ── Income Report ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class IncomeChannelRow {
  const IncomeChannelRow({required this.key, required this.name, this.amount = 0, this.count = 0});

  factory IncomeChannelRow.fromJson(final Map<String, dynamic> j) => IncomeChannelRow(
        key: '${j['key'] ?? ''}',
        name: '${j['nameEn'] ?? j['key'] ?? '—'}',
        amount: _d(j['amount']),
        count: _i(j['count']) ?? 0,
      );

  final String key;
  final String name;
  final double amount;
  final int count;
}

class IncomeLineRow {
  const IncomeLineRow({
    this.date = '',
    this.source = '',
    this.documentNumber = '',
    this.channel = '',
    this.counterparty = '',
    this.category = '',
    this.status = '',
    this.paymentMethod = '',
    this.amount = 0,
    this.cashReceived = 0,
    this.outstanding = 0,
    this.tax = 0,
  });

  factory IncomeLineRow.fromJson(final Map<String, dynamic> j) => IncomeLineRow(
        date: '${j['date'] ?? ''}',
        source: '${j['source'] ?? ''}',
        documentNumber: '${j['documentNumber'] ?? ''}',
        channel: '${j['channel'] ?? ''}',
        counterparty: '${j['counterparty'] ?? ''}',
        category: '${j['category'] ?? ''}',
        status: '${j['status'] ?? ''}',
        paymentMethod: '${j['paymentMethod'] ?? ''}',
        amount: _d(j['amount']),
        cashReceived: _d(j['cashReceived']),
        outstanding: _d(j['outstanding']),
        tax: _d(j['tax']),
      );

  final String date;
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
  final double tax;
}

class IncomeReport {
  const IncomeReport({
    this.salesRevenue = 0,
    this.otherIncome = 0,
    this.totalIncome = 0,
    this.taxCollected = 0,
    this.cashReceivedOnSales = 0,
    this.receivableOutstanding = 0,
    this.byChannel = const [],
    this.rows = const [],
  });

  factory IncomeReport.fromJson(final Map<String, dynamic> j) {
    final t = _m(j['totals']);
    return IncomeReport(
      salesRevenue: _d(t['salesRevenue']),
      otherIncome: _d(t['otherIncome']),
      totalIncome: _d(t['totalIncome']),
      taxCollected: _d(t['taxCollected']),
      cashReceivedOnSales: _d(t['cashReceivedOnSales']),
      receivableOutstanding: _d(t['receivableOutstanding']),
      byChannel: [for (final c in _l(j['byChannel'])) IncomeChannelRow.fromJson(c)],
      rows: [for (final r in _l(j['rows'])) IncomeLineRow.fromJson(r)],
    );
  }

  final double salesRevenue;
  final double otherIncome;
  final double totalIncome;
  final double taxCollected;
  final double cashReceivedOnSales;
  final double receivableOutstanding;
  final List<IncomeChannelRow> byChannel;
  final List<IncomeLineRow> rows;
}

typedef IncomeQuery = ({DateSpan span, String? channel});

final incomeReportProvider = FutureProvider.autoDispose.family<IncomeReport, IncomeQuery>((ref, q) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>(
        '/api/reports/income',
        queryParameters: {
          ...q.span.query,
          ...store,
          if (q.channel != null && q.channel!.isNotEmpty) 'channel': q.channel,
        },
      );
  return IncomeReport.fromJson(response.data ?? const {});
});

// ── Cost of Goods Sold (COGS) ──────────────────────────────────────────────────────────────────────────────────────────────────────

class CogsRow {
  const CogsRow({
    this.date = '',
    this.saleNumber = '',
    this.storeName = '',
    this.productName = '',
    this.sku = '',
    this.categoryName = '',
    this.quantitySold = 0,
    this.unitCost = 0,
    this.costKnown = true,
    this.revenue = 0,
    this.cogs = 0,
    this.grossProfit = 0,
  });

  factory CogsRow.fromJson(final Map<String, dynamic> j) => CogsRow(
        date: '${j['date'] ?? ''}',
        saleNumber: '${j['saleNumber'] ?? ''}',
        storeName: '${j['storeName'] ?? ''}',
        productName: '${j['productNameEn'] ?? j['productName'] ?? ''}',
        sku: '${j['sku'] ?? ''}',
        categoryName: '${j['categoryNameEn'] ?? ''}',
        quantitySold: _d(j['quantitySold']),
        unitCost: _d(j['unitCost']),
        costKnown: j['costKnown'] as bool? ?? (j['unitCost'] != null),
        revenue: _d(j['revenue']),
        cogs: _d(j['cogs']),
        grossProfit: _d(j['grossProfit']),
      );

  final String date;
  final String saleNumber;
  final String storeName;
  final String productName;
  final String sku;
  final String categoryName;
  final double quantitySold;
  final double unitCost;
  final bool costKnown;
  final double revenue;
  final double cogs;
  final double grossProfit;
}

class CogsReport {
  const CogsReport({
    this.costMethod = '',
    this.lineCount = 0,
    this.revenue = 0,
    this.cogs = 0,
    this.grossProfit = 0,
    this.grossMarginPercent = 0,
    this.uncostedLines = 0,
    this.uncostedRevenue = 0,
    this.costComplete = true,
    this.rows = const [],
  });

  factory CogsReport.fromJson(final Map<String, dynamic> j) {
    final t = _m(j['totals']);
    final uncosted = _i(t['uncostedLines']) ?? 0;
    return CogsReport(
      costMethod: '${j['costMethod'] ?? ''}',
      lineCount: _i(t['lineCount']) ?? 0,
      revenue: _d(t['revenue']),
      cogs: _d(t['cogs']),
      grossProfit: _d(t['grossProfit']),
      grossMarginPercent: _d(t['grossMarginPercent']),
      uncostedLines: uncosted,
      uncostedRevenue: _d(t['uncostedRevenue']),
      costComplete: t['costComplete'] as bool? ?? (uncosted == 0),
      rows: [for (final r in _l(j['rows'])) CogsRow.fromJson(r)],
    );
  }

  final String costMethod;
  final int lineCount;
  final double revenue;
  final double cogs;
  final double grossProfit;
  final double grossMarginPercent;
  final int uncostedLines;
  final double uncostedRevenue;
  final bool costComplete;
  final List<CogsRow> rows;
}

final cogsReportProvider = FutureProvider.autoDispose.family<CogsReport, DateSpan>((ref, span) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>(
        '/api/reports/cogs',
        queryParameters: {...span.query, ...store},
      );
  return CogsReport.fromJson(response.data ?? const {});
});

// ── Purchase Cost Report ───────────────────────────────────────────────────────────────────────────────────────────────────────────

class PurchaseCostSupplierRow {
  const PurchaseCostSupplierRow({
    required this.supplierName,
    this.purchaseOrders = 0,
    this.orderedValue = 0,
    this.receivedValue = 0,
    this.billedValue = 0,
    this.paidValue = 0,
    this.outstandingValue = 0,
    this.costValue = 0,
  });

  factory PurchaseCostSupplierRow.fromJson(final Map<String, dynamic> j) => PurchaseCostSupplierRow(
        supplierName: '${j['supplierName'] ?? '—'}',
        purchaseOrders: _i(j['purchaseOrders']) ?? 0,
        orderedValue: _d(j['orderedValue']),
        receivedValue: _d(j['receivedValue']),
        billedValue: _d(j['billedValue']),
        paidValue: _d(j['paidValue']),
        outstandingValue: _d(j['outstandingValue']),
        costValue: _d(j['costValue']),
      );

  final String supplierName;
  final int purchaseOrders;
  final double orderedValue;
  final double receivedValue;
  final double billedValue;
  final double paidValue;
  final double outstandingValue;
  final double costValue;
}

class PurchaseCostDailyRow {
  const PurchaseCostDailyRow({
    required this.date,
    this.supplierCost = 0,
    this.dailyPurchaseCount = 0,
    this.dailyPurchases = 0,
    this.totalCost = 0,
  });

  factory PurchaseCostDailyRow.fromJson(final Map<String, dynamic> j) => PurchaseCostDailyRow(
        date: '${j['date'] ?? ''}',
        supplierCost: _d(j['supplierCost']),
        dailyPurchaseCount: _i(j['dailyPurchaseCount']) ?? 0,
        dailyPurchases: _d(j['dailyPurchases']),
        totalCost: _d(j['totalCost']),
      );

  final String date;
  final double supplierCost;
  final int dailyPurchaseCount;
  final double dailyPurchases;
  final double totalCost;
}

class PurchaseCostReport {
  const PurchaseCostReport({
    this.costBasis = 'RECEIVED',
    this.suppliersCount = 0,
    this.orderedValue = 0,
    this.receivedValue = 0,
    this.billedValue = 0,
    this.paidValue = 0,
    this.outstandingValue = 0,
    this.dailyPurchases = 0,
    this.totalPurchaseCost = 0,
    this.purchaseReturns = 0,
    this.netPurchaseCost = 0,
    this.suppliers = const [],
    this.daily = const [],
  });

  factory PurchaseCostReport.fromJson(final Map<String, dynamic> j) {
    final t = _m(j['totals']);
    return PurchaseCostReport(
      costBasis: '${j['costBasis'] ?? 'RECEIVED'}',
      suppliersCount: _i(t['suppliers']) ?? 0,
      orderedValue: _d(t['orderedValue']),
      receivedValue: _d(t['receivedValue']),
      billedValue: _d(t['billedValue']),
      paidValue: _d(t['paidValue']),
      outstandingValue: _d(t['outstandingValue']),
      dailyPurchases: _d(t['dailyPurchases']),
      totalPurchaseCost: _d(t['totalPurchaseCost']),
      purchaseReturns: _d(t['purchaseReturns']),
      netPurchaseCost: _d(t['netPurchaseCost']),
      suppliers: [for (final s in _l(j['suppliers'])) PurchaseCostSupplierRow.fromJson(s)],
      daily: [for (final d in _l(j['daily'])) PurchaseCostDailyRow.fromJson(d)],
    );
  }

  final String costBasis;
  final int suppliersCount;
  final double orderedValue;
  final double receivedValue;
  final double billedValue;
  final double paidValue;
  final double outstandingValue;
  final double dailyPurchases;
  final double totalPurchaseCost;
  final double purchaseReturns;
  final double netPurchaseCost;
  final List<PurchaseCostSupplierRow> suppliers;
  final List<PurchaseCostDailyRow> daily;
}

typedef PurchaseCostQuery = ({DateSpan span, String costBasis});

final purchaseCostReportProvider = FutureProvider.autoDispose.family<PurchaseCostReport, PurchaseCostQuery>((ref, q) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>(
        '/api/reports/purchase-cost',
        queryParameters: {...q.span.query, ...store, 'costBasis': q.costBasis},
      );
  return PurchaseCostReport.fromJson(response.data ?? const {});
});

// ── Daily Report ───────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class DailyReport {
  const DailyReport({
    this.date = '',
    this.grossSales = 0,
    this.netSales = 0,
    this.salesCount = 0,
    this.discounts = 0,
    this.tax = 0,
    this.totalSales = 0,
    this.topProducts = const [],
    this.cashiers = const [],
    this.payments = const [],
    this.shifts = const [],
  });

  factory DailyReport.fromJson(final Map<String, dynamic> j) {
    final s = _m(j['summary']);
    return DailyReport(
      date: '${s['date'] ?? ''}',
      grossSales: _d(s['grossSales']),
      netSales: _d(s['netSales']),
      salesCount: _i(s['salesCount']) ?? 0,
      discounts: _d(s['discounts']),
      tax: _d(s['tax']),
      totalSales: _d(s['totalSales']),
      topProducts: _l(j['topProducts']),
      cashiers: _l(j['cashiers']),
      payments: _l(j['payments']),
      shifts: _l(j['shifts']),
    );
  }

  final String date;
  final double grossSales;
  final double netSales;
  final int salesCount;
  final double discounts;
  final double tax;
  final double totalSales;
  final List<Map<String, dynamic>> topProducts;
  final List<Map<String, dynamic>> cashiers;
  final List<Map<String, dynamic>> payments;
  final List<Map<String, dynamic>> shifts;
}

final dailyReportProvider = FutureProvider.autoDispose.family<DailyReport, String>((ref, date) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>(
        '/api/reports/daily',
        queryParameters: {'date': date, ...store},
      );
  return DailyReport.fromJson(response.data ?? const {});
});

// ── Top Products Report ────────────────────────────────────────────────────────────────────────────────────────────────────────────

class TopProductRow {
  const TopProductRow({required this.productId, required this.nameEn, this.nameKm, this.quantity = 0, this.total = 0});

  factory TopProductRow.fromJson(final Map<String, dynamic> j) => TopProductRow(
        productId: _i(j['productId']) ?? 0,
        nameEn: '${j['nameEn'] ?? j['productName'] ?? '—'}',
        nameKm: j['nameKm'] as String?,
        quantity: _d(j['quantity']),
        total: _d(j['total']),
      );

  final int productId;
  final String nameEn;
  final String? nameKm;
  final double quantity;
  final double total;
}

final topProductsReportProvider = FutureProvider.autoDispose.family<List<TopProductRow>, DateSpan>((ref, span) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>(
        '/api/reports/top-products',
        queryParameters: {...span.query, ...store},
      );
  return [for (final r in _l(response.data)) TopProductRow.fromJson(r)];
});

// ── Monthly Sales Report ───────────────────────────────────────────────────────────────────────────────────────────────────────────

class MonthlySalesRow {
  const MonthlySalesRow({required this.month, this.total = 0, this.count = 0});

  factory MonthlySalesRow.fromJson(final Map<String, dynamic> j) => MonthlySalesRow(
        month: '${j['month'] ?? ''}',
        total: _d(j['total']),
        count: _i(j['count']) ?? 0,
      );

  final String month;
  final double total;
  final int count;
}

final monthlySalesReportProvider = FutureProvider.autoDispose.family<List<MonthlySalesRow>, int>((ref, year) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>(
        '/api/reports/monthly',
        queryParameters: {'year': year, ...store},
      );
  return [for (final r in _l(response.data)) MonthlySalesRow.fromJson(r)];
});

// ── Stock Movements Report ─────────────────────────────────────────────────────────────────────────────────────────────────────────

class StockMovementRow {
  const StockMovementRow({
    required this.productId,
    required this.productName,
    required this.movementType,
    this.quantity = 0,
    this.storeId,
    this.createdAt,
  });

  factory StockMovementRow.fromJson(final Map<String, dynamic> j) => StockMovementRow(
        productId: _i(j['productId']) ?? 0,
        productName: '${j['productNameEn'] ?? j['productName'] ?? '—'}',
        movementType: '${j['movementType'] ?? ''}',
        quantity: _d(j['quantity']),
        storeId: _i(j['storeId']),
        createdAt: _t(j['createdAt']),
      );

  final int productId;
  final String productName;
  final String movementType;
  final double quantity;
  final int? storeId;
  final DateTime? createdAt;
}

final stockMovementsReportProvider = FutureProvider.autoDispose.family<List<StockMovementRow>, DateSpan>((ref, span) async {
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>(
        '/api/reports/stock-movements',
        queryParameters: {...span.query, ...store},
      );
  return [for (final r in _l(response.data)) StockMovementRow.fromJson(r)];
});
