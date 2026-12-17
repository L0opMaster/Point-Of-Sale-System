import '../utils/receipt_date_format.dart';
import 'x_report_model.dart';

/// The Z Report: the FINAL, immutable report of one finalized shift, exactly as the backend stores it
/// (`GET /api/shifts/{id}/z-report`).
///
/// Presentation only. Every figure is the server's frozen value; nothing here adds, subtracts or derives a
/// financial value. A required money field the server did not send is a [FormatException] - never a silent zero.
///
/// The money sections (sales, payments, refunds, repayments, cash drawer) are the very same shapes the X Report uses
/// (the backend reuses its section types), so they are parsed by the X Report's section classes. The Z Report itself
/// is a separate type on purpose: it is final, it has a number, and it must never be mistaken for a live X Report.
class ZReport {
  const ZReport({
    required this.reportNumber,
    required this.schemaVersion,
    required this.finalizedAt,
    required this.currency,
    required this.figuresBasis,
    required this.shift,
    required this.sales,
    required this.payments,
    required this.refunds,
    required this.repayments,
    required this.cashDrawer,
    required this.cashReconciled,
    this.approval,
    this.forceClose,
    this.openItemsAtClose,
    this.storeHeader,
  });

  /// The server's number, e.g. `Z-2026-000283`. Never generated here.
  final String reportNumber;
  final int schemaVersion;
  final DateTime? finalizedAt;

  /// Currency code frozen when the shift was finalized; null if the server sent none.
  final String? currency;

  /// Raw server value: CASHIER_COUNT, CLOSE or APPROVAL_FALLBACK (an unknown value is kept, not hidden).
  final String figuresBasis;
  final ZReportShift shift;

  /// The header of the shift's store as it was when the report was finalized; null in a report made before stores had their own header.
  final ZReportStoreHeader? storeHeader;
  final ZReportApproval? approval;

  /// Present only when a manager force-closed another cashier's shift.
  final ZReportForceClose? forceClose;
  final ZReportOpenItems? openItemsAtClose;
  final XReportSales sales;
  final XReportPayments payments;
  final XReportRefunds refunds;
  final XReportRepayments repayments;
  final XReportCashDrawer cashDrawer;

  /// The server's own verdict; the screen never recomputes it.
  final bool cashReconciled;

  factory ZReport.fromJson(Map<String, dynamic> json) => ZReport(
        reportNumber: _str(json, 'reportNumber'),
        schemaVersion: _int(json, 'schemaVersion'),
        finalizedAt: parseBackendTimestamp(_str(json, 'finalizedAt')),
        currency: json['currency'] as String?,
        figuresBasis: _str(json, 'figuresBasis'),
        shift: ZReportShift.fromJson(_section(json, 'shift')),
        storeHeader: _optSection(json, 'storeHeader', ZReportStoreHeader.fromJson),
        approval: _optSection(json, 'approval', ZReportApproval.fromJson),
        forceClose: _optSection(json, 'forceClose', ZReportForceClose.fromJson),
        openItemsAtClose: _optSection(json, 'openItemsAtClose', ZReportOpenItems.fromJson),
        sales: _wrap('sales', () => XReportSales.fromJson(_section(json, 'sales'))),
        payments: _wrap('payments', () => XReportPayments.fromJson(_section(json, 'payments'))),
        refunds: _wrap('refunds', () => XReportRefunds.fromJson(_section(json, 'refunds'))),
        repayments: _wrap('repayments', () => XReportRepayments.fromJson(_section(json, 'repayments'))),
        cashDrawer: _wrap('cashDrawer', () => XReportCashDrawer.fromJson(_section(json, 'cashDrawer'))),
        cashReconciled: _bool(json, 'cashReconciled'),
      );
}

class ZReportShift {
  const ZReportShift({
    required this.shiftId,
    required this.status,
    this.storeName,
    this.registerCode,
    this.registerName,
    this.openedBy,
    this.openedAt,
    this.countedAt,
    this.closedBy,
    this.closedAt,
    this.closingCash,
    this.variance,
  });

  final int shiftId;
  final String status;
  final String? storeName;
  final String? registerCode;
  final String? registerName;
  final String? openedBy;
  final DateTime? openedAt;

  /// When the cashier's count was taken and the figures were frozen.
  final DateTime? countedAt;
  final String? closedBy;
  final DateTime? closedAt;

  /// The server's counted cash and variance for the shift (the cash drawer section carries them too).
  final double? closingCash;
  final double? variance;

  factory ZReportShift.fromJson(Map<String, dynamic> json) => ZReportShift(
        shiftId: _int(json, 'shiftId'),
        status: _str(json, 'status'),
        storeName: json['storeName'] as String?,
        registerCode: json['registerCode'] as String?,
        registerName: json['registerName'] as String?,
        openedBy: json['openedBy'] as String?,
        openedAt: parseBackendTimestamp(json['openedAt'] as String?),
        countedAt: parseBackendTimestamp(json['countedAt'] as String?),
        closedBy: json['closedBy'] as String?,
        closedAt: parseBackendTimestamp(json['closedAt'] as String?),
        closingCash: (json['closingCash'] as num?)?.toDouble(),
        variance: (json['variance'] as num?)?.toDouble(),
      );
}

/// The header a store's receipts and reports carry (its own settings over the company's), frozen into the Z Report.
class ZReportStoreHeader {
  const ZReportStoreHeader({this.businessName, this.address, this.phone, this.taxIdLine, this.footer});

  final String? businessName;
  final String? address;
  final String? phone;
  final String? taxIdLine;
  final String? footer;

  factory ZReportStoreHeader.fromJson(Map<String, dynamic> json) => ZReportStoreHeader(
        businessName: json['businessName'] as String?,
        address: json['address'] as String?,
        phone: json['phone'] as String?,
        taxIdLine: json['taxIdLine'] as String?,
        footer: json['footer'] as String?,
      );
}

class ZReportApproval {
  const ZReportApproval({
    this.closePath,
    this.varianceOverThreshold = false,
    this.approvedBy,
    this.approvedAt,
    this.approvalNote,
  });

  /// CASHIER_CLOSE, MANAGER_CLOSE, APPROVED_AFTER_PENDING or FORCE_CLOSE (an unknown value is kept as is).
  final String? closePath;
  final bool varianceOverThreshold;
  final String? approvedBy;
  final DateTime? approvedAt;
  final String? approvalNote;

  factory ZReportApproval.fromJson(Map<String, dynamic> json) => ZReportApproval(
        closePath: json['closePath'] as String?,
        varianceOverThreshold: json['varianceOverThreshold'] == true,
        approvedBy: json['approvedBy'] as String?,
        approvedAt: parseBackendTimestamp(json['approvedAt'] as String?),
        approvalNote: json['approvalNote'] as String?,
      );
}

class ZReportForceClose {
  const ZReportForceClose({this.forceClosedBy, this.authorisedBy, this.reason});

  final String? forceClosedBy;
  final String? authorisedBy;
  final String? reason;

  factory ZReportForceClose.fromJson(Map<String, dynamic> json) => ZReportForceClose(
        forceClosedBy: json['forceClosedBy'] as String?,
        authorisedBy: json['authorisedBy'] as String?,
        reason: json['reason'] as String?,
      );
}

/// One entry of the "which Z Reports can I open" list (`GET /api/shifts/z-report/history`).
///
/// The server lists only finalized shifts the caller may open - the caller's own, or any for a manager / report
/// viewer - so the list has no status to filter on and the screen makes no authorization decision of its own.
class ZReportListItem {
  const ZReportListItem({
    required this.shiftId,
    required this.reportNumber,
    this.finalizedAt,
    this.storeName,
    this.registerCode,
    this.registerName,
    this.openedBy,
    this.openedAt,
    this.closedAt,
    this.closingCash,
    this.variance,
  });

  final int shiftId;
  final String reportNumber;
  final DateTime? finalizedAt;
  final String? storeName;
  final String? registerCode;
  final String? registerName;
  final String? openedBy;
  final DateTime? openedAt;
  final DateTime? closedAt;
  final double? closingCash;
  final double? variance;

  factory ZReportListItem.fromJson(Map<String, dynamic> json) => ZReportListItem(
        shiftId: _int(json, 'shiftId'),
        reportNumber: _str(json, 'reportNumber'),
        finalizedAt: parseBackendTimestamp(json['finalizedAt'] as String?),
        storeName: json['storeName'] as String?,
        registerCode: json['registerCode'] as String?,
        registerName: json['registerName'] as String?,
        openedBy: json['openedBy'] as String?,
        openedAt: parseBackendTimestamp(json['openedAt'] as String?),
        closedAt: parseBackendTimestamp(json['closedAt'] as String?),
        closingCash: (json['closingCash'] as num?)?.toDouble(),
        variance: (json['variance'] as num?)?.toDouble(),
      );
}

/// What was still open when the shift closed - frozen values, not live ones.
class ZReportOpenItems {
  const ZReportOpenItems({required this.heldTickets, required this.inProgressTickets, required this.outstandingCredit});

  final int heldTickets;
  final int inProgressTickets;
  final double outstandingCredit;

  factory ZReportOpenItems.fromJson(Map<String, dynamic> json) => ZReportOpenItems(
        heldTickets: _int(json, 'heldTickets'),
        inProgressTickets: _int(json, 'inProgressTickets'),
        outstandingCredit: _money(json, 'outstandingCredit'),
      );
}

// ── strict readers: a missing field is an error, never a zero ──────────────
//
// Every message names the Z Report, never another report: "Invalid Z Report response: ...".

FormatException _invalid(String detail) => FormatException('Invalid Z Report response: $detail');

Object _req(Map<String, dynamic> json, String key) {
  final v = json[key];
  if (v == null) throw _invalid('field "$key" is missing');
  return v;
}

String _str(Map<String, dynamic> json, String key) {
  final v = _req(json, key);
  if (v is! String) throw _invalid('field "$key" is not text');
  return v;
}

Map<String, dynamic> _section(Map<String, dynamic> json, String key) {
  final v = _req(json, key);
  if (v is! Map<String, dynamic>) throw _invalid('the $key section is malformed');
  return v;
}

T? _optSection<T>(Map<String, dynamic> json, String key, T Function(Map<String, dynamic>) parse) {
  final v = json[key];
  if (v == null) return null;
  if (v is! Map<String, dynamic>) throw _invalid('the $key section is malformed');
  return parse(v);
}

/// The money sections (sales, payments, refunds, repayments, cash drawer) are parsed by the same section classes the
/// X Report uses, which word their errors for the X Report. Re-word them here: the reader sees which Z Report section
/// and field is wrong, and the text never names another report.
T _wrap<T>(String section, T Function() parse) {
  try {
    return parse();
  } on FormatException catch (e) {
    final detail = e.message.replaceFirst(RegExp(r'^X Report '), '');
    throw _invalid('the $section section: $detail');
  } on TypeError {
    throw _invalid('the $section section is malformed');
  }
}

double _money(Map<String, dynamic> json, String key) {
  final v = _req(json, key);
  if (v is! num) throw _invalid('field "$key" is not a number');
  return v.toDouble();
}

int _int(Map<String, dynamic> json, String key) {
  final v = _req(json, key);
  if (v is! num) throw _invalid('field "$key" is not a number');
  return v.toInt();
}

bool _bool(Map<String, dynamic> json, String key) {
  final v = _req(json, key);
  if (v is! bool) throw _invalid('field "$key" is not a boolean');
  return v;
}
