import '../../../../core/config/currency_utils.dart';
import '../../../../core/models/daily_close_model.dart';
import 'x_report_print_document.dart';
import 'z_report_print_document.dart';

/// The printable store daily close, shared by the 80mm and A4 renderers (it reuses [XReportPrintDocument], like the Z Report).
/// Formatting only: every figure is a field of the [DailyClose] the screen shows, under the header of the store.
class DailyClosePrintDocument {
  const DailyClosePrintDocument._();

  static XReportPrintDocument fromClose(
    DailyClose close,
    ZReportPrintLabels labels, {
    required String currency,
    String? businessName,
    DateTime? printedAt,
  }) {
    final l = labels.l;
    String money(double v) => formatAmount(v, currency);
    bool has(String? v) => v != null && v.isNotEmpty;
    final h = close.storeHeader;
    final sa = close.sales;
    final pa = close.payments;
    final rf = close.refunds;
    final d = close.cashDrawer;

    return XReportPrintDocument.assembled(
      businessName: has(h?.businessName)
          ? h!.businessName!.trim()
          : (businessName == null || businessName.trim().isEmpty) ? 'KAKNNEA' : businessName.trim(),
      title: l.dailyCloseTitle,
      readOnly: l.dailyCloseNote,
      footer: '${l.dailyCloseTitle} ${close.date}',
      generatedAt: printedAt ?? DateTime.now(),
      generatedLabel: l.reportPdfGeneratedLabel,
      pageLabel: l.reportPdfPageLabel,
      header: [
        if (has(h?.address)) XReportPrintRow(h!.address!, '', false, true),
        if (has(h?.phone)) XReportPrintRow(h!.phone!, '', false, true),
        if (has(h?.taxIdLine)) XReportPrintRow(h!.taxIdLine!, '', false, true),
        XReportPrintRow(l.dailyCloseDate, close.date, true),
        if (has(close.storeName)) XReportPrintRow(l.xReportStore, close.storeName!),
        XReportPrintRow(l.dailyCloseShifts, close.shiftCount.toString()),
      ],
      sections: [
        XReportPrintSection(l.dailyCloseZReports, [
          for (final z in close.shiftReports)
            XReportPrintRow('${z.reportNumber}${has(z.registerCode) ? ' - ${z.registerCode}' : ''}', money(z.netSales)),
          if (close.shiftReports.isEmpty) XReportPrintRow(l.dailyCloseNoShifts, '', false, true),
        ]),
        XReportPrintSection(l.xReportSales, [
          XReportPrintRow(l.xReportSalesCount, sa.salesCount.toString()),
          XReportPrintRow(l.xReportGrossSales, money(sa.grossSales)),
          XReportPrintRow(l.xReportDiscounts, money(close.discounts)),
          XReportPrintRow(l.xReportTax, money(sa.tax)),
          XReportPrintRow(l.xReportNetSales, money(sa.netSales), true),
          XReportPrintRow(l.dailyCloseVoids, '${close.voids.count} / ${money(close.voids.total)}'),
        ]),
        XReportPrintSection(l.xReportPayments, [
          for (final m in pa.byMethod) XReportPrintRow('${m.method}${m.count > 0 ? ' (${m.count})' : ''}', money(m.total)),
          XReportPrintRow(l.xReportTotal, money(pa.total), true),
        ]),
        XReportPrintSection(l.xReportRefunds, [
          XReportPrintRow(l.xReportCashRefunds, money(rf.cashRefunds)),
          XReportPrintRow(l.xReportNonCashRefunds, money(rf.nonCashRefunds)),
          XReportPrintRow(l.xReportTotalRefunds, money(rf.totalRefunds), true),
        ]),
        XReportPrintSection(l.xReportCashDrawer, [
          XReportPrintRow(l.xReportOpeningCash, money(d.openingCash)),
          XReportPrintRow(l.xReportExpectedCash, money(d.expectedCash), true),
          if (d.closingCash != null) XReportPrintRow(l.xReportCountedCash, money(d.closingCash!), true),
          if (d.variance != null) XReportPrintRow(l.xReportVariance, money(d.variance!), true),
        ]),
      ],
    );
  }
}
