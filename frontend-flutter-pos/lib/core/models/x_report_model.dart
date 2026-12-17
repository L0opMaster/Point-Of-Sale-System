import '../utils/receipt_date_format.dart';

/// The X Report: a read-only snapshot of one shift on one register, exactly as the backend
/// (`GET /api/shifts/x-report/current`) returns it.
///
/// Presentation only. Every figure is the server's; nothing here adds, subtracts or derives a financial value.
/// A money field the server did not send is a [FormatException] - never a silent zero - so a malformed answer can
/// not be mistaken for an empty drawer. (Only `closingCash` / `variance` are legitimately absent: the shift has not
/// been counted yet.) Cash-drawer and refund figures are signed as the ledger stores them: money leaving is negative.
class XReport {
  const XReport({
    required this.generatedAt,
    required this.activeShift,
    required this.shift,
    required this.sales,
    required this.payments,
    required this.refunds,
    required this.repayments,
    required this.cashDrawer,
  });

  final DateTime? generatedAt;
  final bool activeShift;
  final XReportShift shift;
  final XReportSales sales;
  final XReportPayments payments;
  final XReportRefunds refunds;
  final XReportRepayments repayments;
  final XReportCashDrawer cashDrawer;

  factory XReport.fromJson(Map<String, dynamic> json) => XReport(
        generatedAt: parseBackendTimestamp(json['generatedAt'] as String?),
        activeShift: _bool(json, 'activeShift'),
        shift: XReportShift.fromJson(_section(json, 'shift')),
        sales: XReportSales.fromJson(_section(json, 'sales')),
        payments: XReportPayments.fromJson(_section(json, 'payments')),
        refunds: XReportRefunds.fromJson(_section(json, 'refunds')),
        repayments: XReportRepayments.fromJson(_section(json, 'repayments')),
        cashDrawer: XReportCashDrawer.fromJson(_section(json, 'cashDrawer')),
      );
}

class XReportShift {
  const XReportShift({
    required this.shiftId,
    required this.status,
    this.storeName,
    this.registerCode,
    this.registerName,
    this.openedBy,
    this.openedAt,
    this.closedBy,
    this.closedAt,
  });

  final int shiftId;
  final String status;
  final String? storeName;
  final String? registerCode;
  final String? registerName;
  final String? openedBy;
  final DateTime? openedAt;
  final String? closedBy;
  final DateTime? closedAt;

  factory XReportShift.fromJson(Map<String, dynamic> json) => XReportShift(
        shiftId: (_req(json, 'shiftId') as num).toInt(),
        status: _req(json, 'status') as String,
        storeName: json['storeName'] as String?,
        registerCode: json['registerCode'] as String?,
        registerName: json['registerName'] as String?,
        openedBy: json['openedBy'] as String?,
        openedAt: parseBackendTimestamp(json['openedAt'] as String?),
        closedBy: json['closedBy'] as String?,
        closedAt: parseBackendTimestamp(json['closedAt'] as String?),
      );
}

class XReportSales {
  const XReportSales({
    required this.salesCount,
    required this.grossSales,
    required this.discounts,
    required this.tax,
    required this.netSales,
    required this.creditSalesCount,
    required this.creditSales,
    required this.refundedSalesCount,
    required this.creditReturns,
  });

  final int salesCount;
  final double grossSales;
  final double discounts;
  final double tax;
  final double netSales;
  final int creditSalesCount;
  final double creditSales;
  final int refundedSalesCount;
  final double creditReturns;

  factory XReportSales.fromJson(Map<String, dynamic> json) => XReportSales(
        salesCount: _int(json, 'salesCount'),
        grossSales: _money(json, 'grossSales'),
        discounts: _money(json, 'discounts'),
        tax: _money(json, 'tax'),
        netSales: _money(json, 'netSales'),
        creditSalesCount: _int(json, 'creditSalesCount'),
        creditSales: _money(json, 'creditSales'),
        refundedSalesCount: _int(json, 'refundedSalesCount'),
        creditReturns: _money(json, 'creditReturns'),
      );
}

/// One payment / refund / repayment method as the server names it (CASH, KHQR, CARD ... - never a fixed list).
class XReportMethodTotal {
  const XReportMethodTotal({required this.method, required this.total, required this.count});

  final String method;
  final double total;
  final int count;

  bool get isCash => method.toUpperCase() == 'CASH';

  factory XReportMethodTotal.fromJson(Map<String, dynamic> json) => XReportMethodTotal(
        method: _req(json, 'method') as String,
        total: _money(json, 'total'),
        count: _int(json, 'count'),
      );
}

List<XReportMethodTotal> _methods(Map<String, dynamic> json) {
  final raw = _req(json, 'byMethod');
  if (raw is! List) throw const FormatException('byMethod is not a list');
  return raw.map((e) => XReportMethodTotal.fromJson(e as Map<String, dynamic>)).toList(growable: false);
}

class XReportPayments {
  const XReportPayments({required this.cash, required this.nonCash, required this.total, required this.byMethod});

  final double cash;
  final double nonCash;
  final double total;
  final List<XReportMethodTotal> byMethod;

  factory XReportPayments.fromJson(Map<String, dynamic> json) => XReportPayments(
        cash: _money(json, 'cash'),
        nonCash: _money(json, 'nonCash'),
        total: _money(json, 'total'),
        byMethod: _methods(json),
      );
}

class XReportRefunds {
  const XReportRefunds({
    required this.cashRefunds,
    required this.nonCashRefunds,
    required this.totalRefunds,
    required this.byMethod,
  });

  final double cashRefunds;
  final double nonCashRefunds;
  final double totalRefunds;
  final List<XReportMethodTotal> byMethod;

  factory XReportRefunds.fromJson(Map<String, dynamic> json) => XReportRefunds(
        cashRefunds: _money(json, 'cashRefunds'),
        nonCashRefunds: _money(json, 'nonCashRefunds'),
        totalRefunds: _money(json, 'totalRefunds'),
        byMethod: _methods(json),
      );
}

class XReportRepayments {
  const XReportRepayments({
    required this.cashRepayments,
    required this.nonCashRepayments,
    required this.totalRepayments,
    required this.byMethod,
  });

  final double cashRepayments;
  final double nonCashRepayments;
  final double totalRepayments;
  final List<XReportMethodTotal> byMethod;

  factory XReportRepayments.fromJson(Map<String, dynamic> json) => XReportRepayments(
        cashRepayments: _money(json, 'cashRepayments'),
        nonCashRepayments: _money(json, 'nonCashRepayments'),
        totalRepayments: _money(json, 'totalRepayments'),
        byMethod: _methods(json),
      );
}

class XReportCashDrawer {
  const XReportCashDrawer({
    required this.openingCash,
    required this.cashSales,
    required this.cashRepayments,
    required this.cashRefunds,
    required this.cashIn,
    required this.paidIn,
    required this.cashOut,
    required this.paidOut,
    required this.expectedCash,
    this.closingCash,
    this.variance,
  });

  final double openingCash;
  final double cashSales;
  final double cashRepayments;
  final double cashRefunds;
  final double cashIn;
  final double paidIn;
  final double cashOut;
  final double paidOut;

  /// The server's expected cash. The screen shows this number; it never adds the lines above itself.
  final double expectedCash;

  /// Present only once the shift has been counted.
  final double? closingCash;
  final double? variance;

  factory XReportCashDrawer.fromJson(Map<String, dynamic> json) => XReportCashDrawer(
        openingCash: _money(json, 'openingCash'),
        cashSales: _money(json, 'cashSales'),
        cashRepayments: _money(json, 'cashRepayments'),
        cashRefunds: _money(json, 'cashRefunds'),
        cashIn: _money(json, 'cashIn'),
        paidIn: _money(json, 'paidIn'),
        cashOut: _money(json, 'cashOut'),
        paidOut: _money(json, 'paidOut'),
        expectedCash: _money(json, 'expectedCash'),
        closingCash: (json['closingCash'] as num?)?.toDouble(),
        variance: (json['variance'] as num?)?.toDouble(),
      );
}

// ── strict readers: a missing field is an error, never a zero ──────────────

Object _req(Map<String, dynamic> json, String key) {
  final v = json[key];
  if (v == null) throw FormatException('X Report field "$key" is missing');
  return v;
}

Map<String, dynamic> _section(Map<String, dynamic> json, String key) {
  final v = _req(json, key);
  if (v is! Map<String, dynamic>) throw FormatException('X Report section "$key" is malformed');
  return v;
}

double _money(Map<String, dynamic> json, String key) {
  final v = _req(json, key);
  if (v is! num) throw FormatException('X Report field "$key" is not a number');
  return v.toDouble();
}

int _int(Map<String, dynamic> json, String key) {
  final v = _req(json, key);
  if (v is! num) throw FormatException('X Report field "$key" is not a number');
  return v.toInt();
}

bool _bool(Map<String, dynamic> json, String key) {
  final v = _req(json, key);
  if (v is! bool) throw FormatException('X Report field "$key" is not a boolean');
  return v;
}
