import '../../../../core/config/currency_utils.dart';
import '../../../../core/models/x_report_model.dart';
import '../../../../core/utils/receipt_date_format.dart';
import '../../../../l10n/generated/app_localizations.dart';

/// Every word of a printed X Report, already localized - resolved once so the 80mm and A4 renderers print the same
/// wording (Khmer or English) and neither needs a BuildContext of its own.
class XReportPrintLabels {
  const XReportPrintLabels({
    required this.title,
    required this.readOnly,
    required this.shiftNumber,
    required this.store,
    required this.register,
    required this.cashier,
    required this.openedAt,
    required this.status,
    required this.statusOpen,
    required this.statusPending,
    required this.statusClosed,
    required this.updatedAt,
    required this.cashDrawer,
    required this.openingCash,
    required this.cashSales,
    required this.cashRepayments,
    required this.cashRefunds,
    required this.cashIn,
    required this.paidIn,
    required this.cashOut,
    required this.paidOut,
    required this.expectedCash,
    required this.countedCash,
    required this.variance,
    required this.sales,
    required this.salesCount,
    required this.grossSales,
    required this.discounts,
    required this.tax,
    required this.netSales,
    required this.creditSales,
    required this.refundedSales,
    required this.creditReturns,
    required this.payments,
    required this.paymentsNote,
    required this.noPayments,
    required this.refunds,
    required this.refundsNote,
    required this.nonCashRefunds,
    required this.totalRefunds,
    required this.repayments,
    required this.repaymentsNote,
    required this.nonCashRepayments,
    required this.totalRepayments,
    required this.total,
    required this.amount,
    required this.item,
    required this.generated,
    required this.page,
  });

  final String title;
  final String readOnly;
  final String Function(String id) shiftNumber;
  final String store;
  final String register;
  final String cashier;
  final String openedAt;
  final String status;
  final String statusOpen;
  final String statusPending;
  final String statusClosed;
  final String Function(String time) updatedAt;
  final String cashDrawer;
  final String openingCash;
  final String cashSales;
  final String cashRepayments;
  final String cashRefunds;
  final String cashIn;
  final String paidIn;
  final String cashOut;
  final String paidOut;
  final String expectedCash;
  final String countedCash;
  final String variance;
  final String sales;
  final String salesCount;
  final String grossSales;
  final String discounts;
  final String tax;
  final String netSales;
  final String Function(String count) creditSales;
  final String refundedSales;
  final String creditReturns;
  final String payments;
  final String paymentsNote;
  final String noPayments;
  final String refunds;
  final String refundsNote;
  final String nonCashRefunds;
  final String totalRefunds;
  final String repayments;
  final String repaymentsNote;
  final String nonCashRepayments;
  final String totalRepayments;
  final String total;
  final String amount;
  final String item;
  final String generated;
  final String page;

  factory XReportPrintLabels.fromL10n(AppLocalizations l) => XReportPrintLabels(
        title: l.xReportTitle,
        readOnly: l.xReportReadOnlyBadge,
        shiftNumber: l.xReportShiftNumber,
        store: l.xReportStore,
        register: l.xReportRegister,
        cashier: l.xReportCashier,
        openedAt: l.xReportOpenedAt,
        status: l.xReportStatus,
        statusOpen: l.xReportStatusOpen,
        statusPending: l.xReportStatusPending,
        statusClosed: l.xReportStatusClosed,
        updatedAt: l.xReportUpdatedAt,
        cashDrawer: l.xReportCashDrawer,
        openingCash: l.xReportOpeningCash,
        cashSales: l.xReportCashSales,
        cashRepayments: l.xReportCashRepayments,
        cashRefunds: l.xReportCashRefunds,
        cashIn: l.xReportCashIn,
        paidIn: l.xReportPaidIn,
        cashOut: l.xReportCashOut,
        paidOut: l.xReportPaidOut,
        expectedCash: l.xReportExpectedCash,
        countedCash: l.xReportCountedCash,
        variance: l.xReportVariance,
        sales: l.xReportSales,
        salesCount: l.xReportSalesCount,
        grossSales: l.xReportGrossSales,
        discounts: l.xReportDiscounts,
        tax: l.xReportTax,
        netSales: l.xReportNetSales,
        creditSales: l.xReportCreditSales,
        refundedSales: l.xReportRefundedSales,
        creditReturns: l.xReportCreditReturns,
        payments: l.xReportPayments,
        paymentsNote: l.xReportPaymentsNote,
        noPayments: l.xReportNoPayments,
        refunds: l.xReportRefunds,
        refundsNote: l.xReportRefundsNote,
        nonCashRefunds: l.xReportNonCashRefunds,
        totalRefunds: l.xReportTotalRefunds,
        repayments: l.xReportRepayments,
        repaymentsNote: l.xReportRepaymentsNote,
        nonCashRepayments: l.xReportNonCashRepayments,
        totalRepayments: l.xReportTotalRepayments,
        total: l.xReportTotal,
        amount: l.xReportAmount,
        item: l.xReportItem,
        generated: l.reportPdfGeneratedLabel,
        page: l.reportPdfPageLabel,
      );
}

/// One printed line: a label and, usually, its value. [bold] marks a total; [note] is an explanatory line with no value.
class XReportPrintRow {
  const XReportPrintRow(this.label, [this.value = '', this.bold = false, this.note = false]);

  final String label;
  final String value;
  final bool bold;
  final bool note;
}

class XReportPrintSection {
  const XReportPrintSection(this.title, this.rows, {this.note});

  final String title;
  final List<XReportPrintRow> rows;
  final String? note;
}

/// The printable form of one [XReport] snapshot, shared by the 80mm and A4 renderers.
///
/// This is formatting only. Each number printed is a field of the [XReport] the screen is showing, passed through
/// [formatAmount] - nothing is added, subtracted or derived here, so the paper can never disagree with the server.
/// Signs are the ledger's: money leaving the drawer stays negative. Method names are the server's own.
class XReportPrintDocument {
  XReportPrintDocument._({
    required this.businessName,
    required this.title,
    required this.readOnly,
    required this.footer,
    required this.generatedAt,
    required this.generatedLabel,
    required this.pageLabel,
    required this.header,
    required this.sections,
  });

  /// Builds a document from rows another report has already formatted (the Z Report). The 80mm and A4 renderers only
  /// know rows and sections, so a final report reuses them unchanged: this adds a way in, not a behaviour.
  factory XReportPrintDocument.assembled({
    required String businessName,
    required String title,
    required String readOnly,
    required String footer,
    required DateTime generatedAt,
    required String generatedLabel,
    required String pageLabel,
    required List<XReportPrintRow> header,
    required List<XReportPrintSection> sections,
  }) =>
      XReportPrintDocument._(
        businessName: businessName,
        title: title,
        readOnly: readOnly,
        footer: footer,
        generatedAt: generatedAt,
        generatedLabel: generatedLabel,
        pageLabel: pageLabel,
        header: header,
        sections: sections,
      );

  final String businessName;
  final String title;
  final String readOnly;

  /// "READ ONLY - X REPORT" (plain ASCII hyphen: a native thermal line cannot encode a dash).
  final String footer;
  final DateTime generatedAt;
  final String generatedLabel;
  final String pageLabel;

  /// Shift identity lines (store, register, shift, cashier, opened, status).
  final List<XReportPrintRow> header;
  final List<XReportPrintSection> sections;

  /// Every string on the document - used to decide whether it needs the Khmer bitmap path.
  Iterable<String> get allText sync* {
    yield businessName;
    yield title;
    yield readOnly;
    yield footer;
    for (final r in header) {
      yield r.label;
      yield r.value;
    }
    for (final s in sections) {
      yield s.title;
      if (s.note != null) yield s.note!;
      for (final r in s.rows) {
        yield r.label;
        yield r.value;
      }
    }
  }

  factory XReportPrintDocument.fromReport(
    XReport report,
    XReportPrintLabels l, {
    required String currency,
    String? businessName,
  }) {
    String money(double v) => formatAmount(v, currency);
    String dt(DateTime t) => '${formatReceiptDate(t)} ${formatReceiptTime(t)}';
    final s = report.shift;
    final register = [s.registerCode, s.registerName].where((e) => e != null && e.isNotEmpty).join(' - ');
    String status() {
      switch (s.status.toUpperCase()) {
        case 'OPEN':
          return l.statusOpen;
        case 'PENDING_APPROVAL':
          return l.statusPending;
        case 'CLOSED':
          return l.statusClosed;
        default:
          return s.status;
      }
    }

    final d = report.cashDrawer;
    final sa = report.sales;
    final pa = report.payments;
    final rf = report.refunds;
    final rp = report.repayments;

    List<XReportPrintRow> methodRows(List<XReportMethodTotal> methods) => [
          for (final m in methods) XReportPrintRow('${m.method}${m.count > 0 ? ' (${m.count})' : ''}', money(m.total)),
        ];

    return XReportPrintDocument._(
      businessName: (businessName == null || businessName.trim().isEmpty) ? 'KAKNNEA' : businessName.trim(),
      title: l.title,
      readOnly: l.readOnly,
      footer: '${l.readOnly} - ${l.title}',
      generatedAt: report.generatedAt ?? DateTime.now(),
      generatedLabel: l.generated,
      pageLabel: l.page,
      header: [
        XReportPrintRow(l.shiftNumber(s.shiftId.toString())),
        if ((s.storeName ?? '').isNotEmpty) XReportPrintRow(l.store, s.storeName!),
        if (register.isNotEmpty) XReportPrintRow(l.register, register),
        if ((s.openedBy ?? '').isNotEmpty) XReportPrintRow(l.cashier, s.openedBy!),
        if (s.openedAt != null) XReportPrintRow(l.openedAt, dt(s.openedAt!)),
        XReportPrintRow(l.status, status()),
      ],
      sections: [
        XReportPrintSection(l.cashDrawer, [
          XReportPrintRow(l.openingCash, money(d.openingCash)),
          XReportPrintRow(l.cashSales, money(d.cashSales)),
          XReportPrintRow(l.cashRepayments, money(d.cashRepayments)),
          XReportPrintRow(l.cashRefunds, money(d.cashRefunds)),
          XReportPrintRow(l.cashIn, money(d.cashIn)),
          XReportPrintRow(l.paidIn, money(d.paidIn)),
          XReportPrintRow(l.cashOut, money(d.cashOut)),
          XReportPrintRow(l.paidOut, money(d.paidOut)),
          // The server's expected cash, printed as is.
          XReportPrintRow(l.expectedCash, money(d.expectedCash), true),
          if (d.closingCash != null) XReportPrintRow(l.countedCash, money(d.closingCash!)),
          if (d.variance != null) XReportPrintRow(l.variance, money(d.variance!)),
        ]),
        XReportPrintSection(l.sales, [
          XReportPrintRow(l.salesCount, sa.salesCount.toString()),
          XReportPrintRow(l.grossSales, money(sa.grossSales)),
          XReportPrintRow(l.discounts, money(sa.discounts)),
          XReportPrintRow(l.tax, money(sa.tax)),
          XReportPrintRow(l.netSales, money(sa.netSales), true),
          if (sa.creditSalesCount > 0)
            XReportPrintRow(l.creditSales(sa.creditSalesCount.toString()), money(sa.creditSales)),
          if (sa.refundedSalesCount > 0) XReportPrintRow(l.refundedSales, sa.refundedSalesCount.toString()),
          if (sa.creditReturns != 0) XReportPrintRow(l.creditReturns, money(sa.creditReturns)),
        ]),
        XReportPrintSection(
          l.payments,
          [
            if (pa.byMethod.isEmpty) XReportPrintRow(l.noPayments, '', false, true),
            ...methodRows(pa.byMethod),
            if (pa.byMethod.isNotEmpty) XReportPrintRow(l.total, money(pa.total), true),
          ],
          note: l.paymentsNote,
        ),
        XReportPrintSection(
          l.refunds,
          [
            XReportPrintRow(l.cashRefunds, money(rf.cashRefunds)),
            XReportPrintRow(l.nonCashRefunds, money(rf.nonCashRefunds)),
            XReportPrintRow(l.totalRefunds, money(rf.totalRefunds), true),
            ...methodRows(rf.byMethod),
          ],
          note: l.refundsNote,
        ),
        XReportPrintSection(
          l.repayments,
          [
            XReportPrintRow(l.cashRepayments, money(rp.cashRepayments)),
            XReportPrintRow(l.nonCashRepayments, money(rp.nonCashRepayments)),
            XReportPrintRow(l.totalRepayments, money(rp.totalRepayments), true),
            ...methodRows(rp.byMethod),
          ],
          note: l.repaymentsNote,
        ),
      ],
    );
  }
}
