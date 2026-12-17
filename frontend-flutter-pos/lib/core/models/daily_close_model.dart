import 'x_report_model.dart';
import 'z_report_model.dart';

/// `GET /api/shifts/daily-close` (multi-store decision 38): one store's day, made by adding up the Z Reports of all its shifts finalized that
/// business day. The figures are the server's; nothing here is recalculated. With no store (an all-stores caller) [byStore] holds each store's
/// own close and the top-level figures are their total.
class DailyClose {
  const DailyClose({
    required this.date,
    required this.shiftCount,
    required this.shiftReports,
    required this.sales,
    required this.discounts,
    required this.payments,
    required this.refunds,
    required this.repayments,
    required this.cashDrawer,
    required this.voids,
    this.storeId,
    this.storeName,
    this.storeHeader,
    this.byStore,
  });

  final String date;
  final int? storeId;
  final String? storeName;
  final ZReportStoreHeader? storeHeader;
  final int shiftCount;
  final List<DailyCloseZLine> shiftReports;
  final XReportSales sales;
  final double discounts;
  final XReportPayments payments;
  final XReportRefunds refunds;
  final XReportRepayments repayments;
  final XReportCashDrawer cashDrawer;
  final DailyCloseVoids voids;
  final List<DailyClose>? byStore;

  factory DailyClose.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic> section(String key) => (json[key] as Map<String, dynamic>?) ?? const <String, dynamic>{};
    final header = json['storeHeader'];
    final parts = json['byStore'];
    return DailyClose(
      date: json['date'] as String? ?? '',
      storeId: (json['storeId'] as num?)?.toInt(),
      storeName: json['storeName'] as String?,
      storeHeader: header is Map<String, dynamic> ? ZReportStoreHeader.fromJson(header) : null,
      shiftCount: (json['shiftCount'] as num?)?.toInt() ?? 0,
      shiftReports: [
        for (final z in (json['shiftReports'] as List<dynamic>? ?? const [])) DailyCloseZLine.fromJson(z as Map<String, dynamic>),
      ],
      sales: XReportSales.fromJson(section('sales')),
      discounts: (json['discounts'] as num?)?.toDouble() ?? 0,
      payments: XReportPayments.fromJson(section('payments')),
      refunds: XReportRefunds.fromJson(section('refunds')),
      repayments: XReportRepayments.fromJson(section('repayments')),
      cashDrawer: XReportCashDrawer.fromJson(section('cashDrawer')),
      voids: DailyCloseVoids.fromJson(section('voids')),
      byStore: parts is List<dynamic> ? [for (final p in parts) DailyClose.fromJson(p as Map<String, dynamic>)] : null,
    );
  }
}

/// One Z Report that went into the close.
class DailyCloseZLine {
  const DailyCloseZLine({required this.shiftId, required this.reportNumber, this.registerCode, this.registerName, this.openedBy, this.netSales = 0});

  final int shiftId;
  final String reportNumber;
  final String? registerCode;
  final String? registerName;
  final String? openedBy;
  final double netSales;

  factory DailyCloseZLine.fromJson(Map<String, dynamic> json) => DailyCloseZLine(
        shiftId: (json['shiftId'] as num?)?.toInt() ?? 0,
        reportNumber: json['reportNumber'] as String? ?? '',
        registerCode: json['registerCode'] as String?,
        registerName: json['registerName'] as String?,
        openedBy: json['openedBy'] as String?,
        netSales: (json['netSales'] as num?)?.toDouble() ?? 0,
      );
}

class DailyCloseVoids {
  const DailyCloseVoids({this.count = 0, this.total = 0});

  final int count;
  final double total;

  factory DailyCloseVoids.fromJson(Map<String, dynamic> json) =>
      DailyCloseVoids(count: (json['count'] as num?)?.toInt() ?? 0, total: (json['total'] as num?)?.toDouble() ?? 0);
}
