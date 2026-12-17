import '../../../../core/config/currency_utils.dart';
import '../../../../core/models/x_report_model.dart';
import '../../../../core/models/z_report_model.dart';
import '../../../../core/utils/receipt_date_format.dart';
import '../../../../l10n/generated/app_localizations.dart';
import 'x_report_print_document.dart';

/// Every word of a printed Z Report, already localized - resolved once so the 80mm and A4 renderers print the same
/// wording (Khmer or English) and neither needs a BuildContext of its own.
class ZReportPrintLabels {
  const ZReportPrintLabels(this.l);

  /// The localized strings. The Z Report reuses the X Report's money-section wording (cash drawer, sales, payments ...)
  /// and adds its own for what only a final report has.
  final AppLocalizations l;

  factory ZReportPrintLabels.fromL10n(AppLocalizations l) => ZReportPrintLabels(l);

  String get itemColumn => l.xReportItem;
  String get amountColumn => l.xReportAmount;
}

/// The printable form of one [ZReport], shared by the 80mm and A4 renderers.
///
/// This is formatting only. Each figure printed is a field of the [ZReport] the screen is showing, passed through
/// [formatAmount] - nothing is added, subtracted or derived here, so the paper can never disagree with the stored
/// report. Signs are the ledger's (money leaving stays negative); method names are the server's own; amounts use the
/// currency frozen into the report. It reuses [XReportPrintDocument] (rows and sections) so the existing thermal and
/// A4 renderers print it unchanged.
class ZReportPrintDocument {
  const ZReportPrintDocument._();

  /// [currency] is only the fallback for a report that carries no currency of its own.
  /// [printedAt] stamps the A4 "Generated" line; it is when the paper was made, not a report figure.
  static XReportPrintDocument fromReport(
    ZReport report,
    ZReportPrintLabels labels, {
    required String currency,
    String? businessName,
    DateTime? printedAt,
  }) {
    final l = labels.l;
    final cur = (report.currency != null && report.currency!.isNotEmpty) ? report.currency! : currency;
    String money(double v) => formatAmount(v, cur);
    String dt(DateTime t) => '${formatReceiptDate(t)} ${formatReceiptTime(t)}';
    bool has(String? v) => v != null && v.isNotEmpty;

    final s = report.shift;
    final a = report.approval;
    final f = report.forceClose;
    final d = report.cashDrawer;
    final sa = report.sales;
    final pa = report.payments;
    final rf = report.refunds;
    final rp = report.repayments;
    final register = [s.registerCode, s.registerName].where(has).join(' - ');

    String basisCode(String b) => b.replaceAll('_', ' ');
    String basisMeaning(String b) {
      switch (b) {
        case 'CASHIER_COUNT':
          return l.zReportBasisCashierCount;
        case 'CLOSE':
          return l.zReportBasisClose;
        case 'APPROVAL_FALLBACK':
          return l.zReportBasisFallback;
        default:
          return b;
      }
    }

    String pathLabel(String p) {
      switch (p) {
        case 'CASHIER_CLOSE':
          return l.zReportPathCashierClose;
        case 'MANAGER_CLOSE':
          return l.zReportPathManagerClose;
        case 'APPROVED_AFTER_PENDING':
          return l.zReportPathApprovedAfterPending;
        case 'FORCE_CLOSE':
          return l.zReportPathForceClose;
        default:
          return p;
      }
    }

    List<XReportPrintRow> methodRows(List<XReportMethodTotal> methods) => [
          for (final m in methods) XReportPrintRow('${m.method}${m.count > 0 ? ' (${m.count})' : ''}', money(m.total)),
        ];

    // The drawer section carries the count; the shift block is the server's same figure if the section has none.
    final counted = d.closingCash ?? s.closingCash;
    final variance = d.variance ?? s.variance;
    final o = report.openItemsAtClose;

    return XReportPrintDocument.assembled(
      // the store's own name (frozen into the report) first; an older report falls back to the name the caller passes
      businessName: has(report.storeHeader?.businessName)
          ? report.storeHeader!.businessName!.trim()
          : (businessName == null || businessName.trim().isEmpty) ? 'KAKNNEA' : businessName.trim(),
      title: l.zReportTitle,
      readOnly: l.zReportFinalTitle,
      footer: '${l.zReportPrintFooter} ${report.reportNumber}',
      generatedAt: printedAt ?? DateTime.now(),
      generatedLabel: l.reportPdfGeneratedLabel,
      pageLabel: l.reportPdfPageLabel,
      header: [
        if (has(report.storeHeader?.address)) XReportPrintRow(report.storeHeader!.address!, '', false, true),
        if (has(report.storeHeader?.phone)) XReportPrintRow(report.storeHeader!.phone!, '', false, true),
        if (has(report.storeHeader?.taxIdLine)) XReportPrintRow(report.storeHeader!.taxIdLine!, '', false, true),
        // The server's number, printed as is.
        XReportPrintRow(l.zReportNumber, report.reportNumber, true),
        XReportPrintRow(l.xReportShiftNumber(s.shiftId.toString())),
        if (has(s.storeName)) XReportPrintRow(l.xReportStore, s.storeName!),
        if (register.isNotEmpty) XReportPrintRow(l.xReportRegister, register),
        if (has(s.openedBy)) XReportPrintRow(l.xReportCashier, s.openedBy!),
        if (s.openedAt != null) XReportPrintRow(l.xReportOpenedAt, dt(s.openedAt!)),
        if (s.closedAt != null) XReportPrintRow(l.zReportClosedAt, dt(s.closedAt!)),
        if (s.countedAt != null) XReportPrintRow(l.zReportCountedAt, dt(s.countedAt!)),
        if (report.finalizedAt != null) XReportPrintRow(l.zReportFinalizedAt, dt(report.finalizedAt!)),
        XReportPrintRow(l.zReportFiguresBasis, basisCode(report.figuresBasis), true),
        XReportPrintRow(basisMeaning(report.figuresBasis), '', false, true),
        if (a != null && has(a.closePath)) XReportPrintRow(l.zReportClosePath, pathLabel(a.closePath!), true),
      ],
      sections: [
        XReportPrintSection(l.zReportClosure, [
          if (has(s.closedBy)) XReportPrintRow(l.zReportClosedBy, s.closedBy!),
          if (a != null && has(a.approvedBy)) XReportPrintRow(l.zReportApprovedBy, a.approvedBy!),
          if (a?.approvedAt != null) XReportPrintRow(l.zReportApprovedAt, dt(a!.approvedAt!)),
          if (a != null && has(a.approvalNote)) XReportPrintRow(l.zReportApprovalNote, a.approvalNote!),
          if (a != null && a.varianceOverThreshold) XReportPrintRow(l.zReportVarianceOverThreshold, '', false, true),
          if (f != null) ...[
            XReportPrintRow(l.zReportPathForceClose, '', true),
            if (has(f.forceClosedBy)) XReportPrintRow(l.zReportForceClosedBy, f.forceClosedBy!),
            if (has(f.authorisedBy)) XReportPrintRow(l.zReportAuthorisedBy, f.authorisedBy!),
            if (has(f.reason)) XReportPrintRow(l.zReportForceReason, f.reason!),
          ],
        ]),
        XReportPrintSection(l.xReportCashDrawer, [
          XReportPrintRow(l.xReportOpeningCash, money(d.openingCash)),
          XReportPrintRow(l.xReportCashSales, money(d.cashSales)),
          XReportPrintRow(l.xReportCashRepayments, money(d.cashRepayments)),
          XReportPrintRow(l.xReportCashRefunds, money(d.cashRefunds)),
          XReportPrintRow(l.xReportCashIn, money(d.cashIn)),
          XReportPrintRow(l.xReportPaidIn, money(d.paidIn)),
          XReportPrintRow(l.xReportCashOut, money(d.cashOut)),
          XReportPrintRow(l.xReportPaidOut, money(d.paidOut)),
          // The server's expected cash, printed as is - never rebuilt from the lines above.
          XReportPrintRow(l.xReportExpectedCash, money(d.expectedCash), true),
          if (counted != null) XReportPrintRow(l.xReportCountedCash, money(counted), true),
          if (variance != null) XReportPrintRow(l.xReportVariance, money(variance), true),
          // The server's own verdict.
          XReportPrintRow(l.zReportCashReconciliation, report.cashReconciled ? l.zReportReconciled : l.zReportNotReconciled, true),
        ]),
        XReportPrintSection(l.xReportSales, [
          XReportPrintRow(l.xReportSalesCount, sa.salesCount.toString()),
          XReportPrintRow(l.xReportGrossSales, money(sa.grossSales)),
          XReportPrintRow(l.xReportDiscounts, money(sa.discounts)),
          XReportPrintRow(l.xReportTax, money(sa.tax)),
          XReportPrintRow(l.xReportNetSales, money(sa.netSales), true),
          if (sa.creditSalesCount > 0)
            XReportPrintRow(l.xReportCreditSales(sa.creditSalesCount.toString()), money(sa.creditSales)),
          if (sa.refundedSalesCount > 0) XReportPrintRow(l.xReportRefundedSales, sa.refundedSalesCount.toString()),
          if (sa.creditReturns != 0) XReportPrintRow(l.xReportCreditReturns, money(sa.creditReturns)),
        ]),
        XReportPrintSection(
          l.xReportPayments,
          [
            if (pa.byMethod.isEmpty) XReportPrintRow(l.xReportNoPayments, '', false, true),
            ...methodRows(pa.byMethod),
            if (pa.byMethod.isNotEmpty) XReportPrintRow(l.xReportTotal, money(pa.total), true),
          ],
          note: l.xReportPaymentsNote,
        ),
        XReportPrintSection(
          l.xReportRefunds,
          [
            XReportPrintRow(l.xReportCashRefunds, money(rf.cashRefunds)),
            XReportPrintRow(l.xReportNonCashRefunds, money(rf.nonCashRefunds)),
            XReportPrintRow(l.xReportTotalRefunds, money(rf.totalRefunds), true),
            ...methodRows(rf.byMethod),
          ],
          note: l.xReportRefundsNote,
        ),
        XReportPrintSection(
          l.xReportRepayments,
          [
            XReportPrintRow(l.xReportCashRepayments, money(rp.cashRepayments)),
            XReportPrintRow(l.xReportNonCashRepayments, money(rp.nonCashRepayments)),
            XReportPrintRow(l.xReportTotalRepayments, money(rp.totalRepayments), true),
            ...methodRows(rp.byMethod),
          ],
          note: l.xReportRepaymentsNote,
        ),
        // Frozen at the cashier's count - titled and noted so it can never be read as the current state.
        if (o != null)
          XReportPrintSection(
            l.zReportOpenItems,
            [
              XReportPrintRow(l.zReportHeldTickets, o.heldTickets.toString()),
              XReportPrintRow(l.zReportInProgress, o.inProgressTickets.toString()),
              XReportPrintRow(l.zReportOutstandingCredit, money(o.outstandingCredit)),
            ],
            note: l.zReportOpenItemsNote,
          ),
      ],
    );
  }
}
