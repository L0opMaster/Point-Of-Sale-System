import '../utils/receipt_date_format.dart';

/// The Daily Report: ONE business day, exactly as the backend builds it (`GET /api/reports/daily` -> `financials`).
///
/// Presentation only. Every figure is the server's value; nothing in this file adds, subtracts or derives a financial
/// value (no totals, taxes, expected cash, variances or late-completion counts are computed here). Sections the server
/// may omit are nullable - they are shown only when present, never replaced by zeros. A report that lacks the
/// `financials.totals` block is a [FormatException]: it is an unreadable response, not an empty day.
class DailyReport {
  const DailyReport({
    required this.date,
    required this.timezone,
    required this.totals,
    required this.stores,
    this.filters,
    this.filterSemantics,
    this.unassigned,
  });

  final String date;
  final String? timezone;
  final DailyFiltersEcho? filters;

  /// What a payment-method filter did to each section (`NOT_ATTRIBUTABLE`, `FILTERED`, ...); null when no method filter.
  final Map<String, String>? filterSemantics;
  final DailyTotals totals;
  final List<DailyStoreNode> stores;
  final DailyUnassigned? unassigned;

  factory DailyReport.fromJson(Map<String, dynamic> json) {
    final fin = json['financials'];
    if (fin is! Map<String, dynamic>) {
      throw const FormatException('Daily Report: financials is missing');
    }
    final totals = fin['totals'];
    if (totals is! Map<String, dynamic>) {
      throw const FormatException('Daily Report: financials.totals is missing');
    }
    final semantics = (fin['filterSemantics'] ?? json['filterSemantics']);
    return DailyReport(
      date: (fin['date'] as String?) ?? '',
      timezone: fin['timezone'] as String?,
      filters: _opt(fin['filters'] ?? json['filters'], DailyFiltersEcho.fromJson),
      filterSemantics: semantics is Map<String, dynamic>
          ? semantics.map((k, v) => MapEntry(k, v.toString()))
          : null,
      totals: DailyTotals.fromJson(totals),
      stores: _list(fin['stores'], DailyStoreNode.fromJson),
      unassigned: _opt(fin['unassigned'], DailyUnassigned.fromJson),
    );
  }
}

class DailyFiltersEcho {
  const DailyFiltersEcho({this.storeId, this.registerId, this.shiftId, this.paymentMethod});
  final int? storeId;
  final int? registerId;
  final int? shiftId;
  final String? paymentMethod;

  factory DailyFiltersEcho.fromJson(Map<String, dynamic> j) => DailyFiltersEcho(
        storeId: (j['storeId'] as num?)?.toInt(),
        registerId: (j['registerId'] as num?)?.toInt(),
        shiftId: (j['shiftId'] as num?)?.toInt(),
        paymentMethod: j['paymentMethod'] as String?,
      );
}

/// The six independent ledgers of a day. Each one is optional so a missing section is never shown as zero.
class DailyTotals {
  const DailyTotals({this.sales, this.payments, this.refunds, this.repayments, this.creditReturns, this.cashMovement});

  final DailySalesTotals? sales;
  final DailyMoneySection? payments;
  final DailyMoneySection? refunds;
  final DailyMoneySection? repayments;
  final DailyCreditReturns? creditReturns;
  final DailyCashMovement? cashMovement;

  factory DailyTotals.fromJson(Map<String, dynamic> j) => DailyTotals(
        sales: _opt(j['sales'], DailySalesTotals.fromJson),
        payments: _opt(j['payments'], DailyMoneySection.fromJson),
        refunds: _opt(j['refunds'], DailyMoneySection.fromJson),
        repayments: _opt(j['repayments'], DailyMoneySection.fromJson),
        creditReturns: _opt(j['creditReturns'], DailyCreditReturns.fromJson),
        cashMovement: _opt(j['cashMovement'], DailyCashMovement.fromJson),
      );
}

class DailySalesTotals {
  const DailySalesTotals({
    required this.salesCount,
    required this.subtotal,
    required this.discounts,
    required this.charges,
    required this.tax,
    required this.totalSales,
    required this.salesBeforeTax,
    required this.creditSalesCount,
    required this.creditSales,
    required this.completedAfterShiftClose,
    required this.lateCompletionCount,
    required this.lateCompletionTotal,
  });

  final int salesCount;
  final double subtotal;
  final double discounts;
  final double charges;
  final double tax;

  /// The server's Total Sales, tax included.
  final double totalSales;
  final double salesBeforeTax;
  final int creditSalesCount;
  final double creditSales;
  final bool completedAfterShiftClose;
  final int lateCompletionCount;
  final double lateCompletionTotal;

  factory DailySalesTotals.fromJson(Map<String, dynamic> j) => DailySalesTotals(
        salesCount: _int(j['salesCount']),
        subtotal: _num(j['subtotal']),
        discounts: _num(j['discounts']),
        charges: _num(j['charges']),
        tax: _num(j['tax']),
        totalSales: _num(j['totalSales']),
        salesBeforeTax: _num(j['salesBeforeTax']),
        creditSalesCount: _int(j['creditSalesCount']),
        creditSales: _num(j['creditSales']),
        completedAfterShiftClose: j['completedAfterShiftClose'] == true,
        lateCompletionCount: _int(j['lateCompletionCount']),
        lateCompletionTotal: _num(j['lateCompletionTotal']),
      );
}

/// Payments, refunds and repayments share one server shape. Refunds are NEGATIVE amounts, exactly as sent.
class DailyMoneySection {
  const DailyMoneySection({required this.cash, required this.nonCash, required this.total, required this.byMethod});
  final double cash;
  final double nonCash;
  final double total;
  final List<DailyMethodAmount> byMethod;

  factory DailyMoneySection.fromJson(Map<String, dynamic> j) => DailyMoneySection(
        cash: _num(j['cash']),
        nonCash: _num(j['nonCash']),
        total: _num(j['total']),
        byMethod: _list(j['byMethod'], DailyMethodAmount.fromJson),
      );
}

class DailyMethodAmount {
  const DailyMethodAmount({required this.method, required this.total, required this.count});
  final String method;
  final double total;
  final int count;

  factory DailyMethodAmount.fromJson(Map<String, dynamic> j) =>
      DailyMethodAmount(method: (j['method'] ?? '').toString(), total: _num(j['total']), count: _int(j['count']));
}

class DailyCreditReturns {
  const DailyCreditReturns({
    required this.count,
    required this.returnedAmount,
    required this.returnedTax,
    required this.cashRefunded,
    required this.bySource,
    this.includedInRefunds,
    this.additionalCashOutflow,
  });

  final int count;
  final double returnedAmount;
  final double returnedTax;

  /// Informational: the money handed back by a credit return. It is already inside the refunds section.
  final double cashRefunded;

  /// The server's accounting flags (`cashRefundAccounting`); null if an older server did not send them.
  final bool? includedInRefunds;
  final bool? additionalCashOutflow;
  final List<DailyCreditReturnSource> bySource;

  factory DailyCreditReturns.fromJson(Map<String, dynamic> j) {
    final acc = j['cashRefundAccounting'];
    return DailyCreditReturns(
      count: _int(j['count']),
      returnedAmount: _num(j['returnedAmount']),
      returnedTax: _num(j['returnedTax']),
      cashRefunded: _num(j['cashRefunded']),
      includedInRefunds: acc is Map<String, dynamic> ? acc['includedInRefunds'] as bool? : null,
      additionalCashOutflow: acc is Map<String, dynamic> ? acc['additionalCashOutflow'] as bool? : null,
      bySource: _list(j['bySource'], DailyCreditReturnSource.fromJson),
    );
  }
}

class DailyCreditReturnSource {
  const DailyCreditReturnSource({
    required this.source,
    required this.datePrecision,
    required this.count,
    required this.returnedAmount,
    required this.returnedTax,
    required this.cashRefunded,
  });
  final String source;
  final String datePrecision;
  final int count;
  final double returnedAmount;
  final double returnedTax;
  final double cashRefunded;

  factory DailyCreditReturnSource.fromJson(Map<String, dynamic> j) => DailyCreditReturnSource(
        source: (j['source'] ?? '').toString(),
        datePrecision: (j['datePrecision'] ?? '').toString(),
        count: _int(j['count']),
        returnedAmount: _num(j['returnedAmount']),
        returnedTax: _num(j['returnedTax']),
        cashRefunded: _num(j['cashRefunded']),
      );
}

class DailyCashMovement {
  const DailyCashMovement({
    required this.saleCash,
    required this.cashRepayments,
    required this.cashRefunds,
    required this.cashIn,
    required this.paidIn,
    required this.cashOut,
    required this.paidOut,
    required this.netMovement,
  });
  final double saleCash;
  final double cashRepayments;
  final double cashRefunds;
  final double cashIn;
  final double paidIn;
  final double cashOut;
  final double paidOut;

  /// The server's signed net movement of the drawer.
  final double netMovement;

  factory DailyCashMovement.fromJson(Map<String, dynamic> j) => DailyCashMovement(
        saleCash: _num(j['saleCash']),
        cashRepayments: _num(j['cashRepayments']),
        cashRefunds: _num(j['cashRefunds']),
        cashIn: _num(j['cashIn']),
        paidIn: _num(j['paidIn']),
        cashOut: _num(j['cashOut']),
        paidOut: _num(j['paidOut']),
        netMovement: _num(j['netMovement']),
      );
}

class DailyStoreNode {
  const DailyStoreNode({
    required this.storeId,
    required this.storeName,
    required this.registers,
    required this.shiftsWithoutRegister,
    this.totals,
  });
  final int? storeId;
  final String? storeName;
  final DailyTotals? totals;
  final List<DailyRegisterNode> registers;
  final List<DailyShiftNode> shiftsWithoutRegister;

  factory DailyStoreNode.fromJson(Map<String, dynamic> j) => DailyStoreNode(
        storeId: (j['storeId'] as num?)?.toInt(),
        storeName: j['storeName'] as String?,
        totals: _opt(j['totals'], DailyTotals.fromJson),
        registers: _list(j['registers'], DailyRegisterNode.fromJson),
        shiftsWithoutRegister: _list(j['shiftsWithoutRegister'], DailyShiftNode.fromJson),
      );
}

class DailyRegisterNode {
  const DailyRegisterNode({required this.registerId, this.code, this.name, this.totals, this.shifts = const []});
  final int? registerId;
  final String? code;
  final String? name;
  final DailyTotals? totals;
  final List<DailyShiftNode> shifts;

  String get label => (name != null && name!.isNotEmpty) ? name! : (code ?? '#$registerId');

  factory DailyRegisterNode.fromJson(Map<String, dynamic> j) => DailyRegisterNode(
        registerId: (j['registerId'] as num?)?.toInt(),
        code: j['code'] as String?,
        name: j['name'] as String?,
        totals: _opt(j['totals'], DailyTotals.fromJson),
        shifts: _list(j['shifts'], DailyShiftNode.fromJson),
      );
}

class DailyShiftNode {
  const DailyShiftNode({
    required this.shiftId,
    required this.appearsBecause,
    required this.spansDates,
    required this.dateSlice,
    this.status,
    this.openedBy,
    this.openedAt,
    this.closedAt,
    this.reconciliation,
    this.totals,
  });
  final int? shiftId;
  final String? status;
  final String? openedBy;
  final DateTime? openedAt;
  final DateTime? closedAt;

  /// Why the shift is listed on this date: ACTIVITY, OPENED, CLOSED, APPROVED, COUNTED.
  final List<String> appearsBecause;
  final bool spansDates;

  /// True when the totals below are only this date's slice of a shift that spans dates.
  final bool dateSlice;
  final DailyReconciliation? reconciliation;
  final DailyTotals? totals;

  factory DailyShiftNode.fromJson(Map<String, dynamic> j) => DailyShiftNode(
        shiftId: (j['shiftId'] as num?)?.toInt(),
        status: j['status'] as String?,
        openedBy: j['openedBy'] as String?,
        openedAt: parseBackendTimestamp(j['openedAt'] as String?),
        closedAt: parseBackendTimestamp(j['closedAt'] as String?),
        appearsBecause: ((j['appearsBecause'] as List<dynamic>?) ?? const []).map((e) => e.toString()).toList(),
        spansDates: j['spansDates'] == true,
        dateSlice: j['dateSlice'] == true,
        reconciliation: _opt(j['reconciliation'], DailyReconciliation.fromJson),
        totals: _opt(j['totals'], DailyTotals.fromJson),
      );
}

/// A shift's drawer count facts. Kept apart from the day's business totals: it is never summed or merged with them.
class DailyReconciliation {
  const DailyReconciliation({
    this.source,
    this.openingCash,
    this.countedCash,
    this.expectedCash,
    this.variance,
    this.countedAt,
    this.zReportNumber,
  });
  final String? source;
  final double? openingCash;
  final double? countedCash;
  final double? expectedCash;
  final double? variance;
  final DateTime? countedAt;
  final String? zReportNumber;

  factory DailyReconciliation.fromJson(Map<String, dynamic> j) => DailyReconciliation(
        source: j['source'] as String?,
        openingCash: (j['openingCash'] as num?)?.toDouble(),
        countedCash: (j['countedCash'] as num?)?.toDouble(),
        expectedCash: (j['expectedCash'] as num?)?.toDouble(),
        variance: (j['variance'] as num?)?.toDouble(),
        countedAt: parseBackendTimestamp(j['countedAt'] as String?),
        zReportNumber: j['zReportNumber'] as String?,
      );
}

class DailyUnassigned {
  const DailyUnassigned({required this.scope, required this.includedInTotals, this.totals, this.shifts = const []});

  /// `INCLUDED` or `OUTSIDE_SELECTED_SCOPE`.
  final String scope;
  final bool includedInTotals;
  final DailyTotals? totals;
  final List<DailyShiftNode> shifts;

  factory DailyUnassigned.fromJson(Map<String, dynamic> j) => DailyUnassigned(
        scope: (j['scope'] ?? 'INCLUDED').toString(),
        includedInTotals: j['includedInTotals'] != false,
        totals: _opt(j['totals'], DailyTotals.fromJson),
        shifts: _list(j['shifts'], DailyShiftNode.fromJson),
      );
}

// ── tolerant primitives: a number the server omitted inside a PRESENT section reads as 0; a missing SECTION stays null ──

double _num(Object? v) => v is num ? v.toDouble() : 0;
int _int(Object? v) => v is num ? v.toInt() : 0;

T? _opt<T>(Object? v, T Function(Map<String, dynamic>) parse) => v is Map<String, dynamic> ? parse(v) : null;

List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) parse) =>
    v is List ? v.whereType<Map<String, dynamic>>().map(parse).toList() : <T>[];
