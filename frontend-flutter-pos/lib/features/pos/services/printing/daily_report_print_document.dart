import '../../../../core/config/currency_utils.dart';
import '../../../../core/models/daily_report_model.dart';
import '../../../../core/utils/receipt_date_format.dart';
import '../../../../l10n/generated/app_localizations.dart';
import 'x_report_print_document.dart';

/// Every word of a printed Daily Report, already localized - resolved once so the 80mm and A4 renderers print the same
/// wording (Khmer or English) and neither needs a BuildContext of its own. The wording is the Daily Report screen's own
/// (`dailyReport*`) plus the X Report's column labels, so paper and screen read the same.
class DailyReportPrintLabels {
  const DailyReportPrintLabels(this.l);
  final AppLocalizations l;

  factory DailyReportPrintLabels.fromL10n(AppLocalizations l) => DailyReportPrintLabels(l);

  String get itemColumn => l.xReportItem;
  String get amountColumn => l.xReportAmount;
}

/// The printable form of one [DailyReport], shared by the 80mm and A4 renderers.
///
/// Presentation only. Each figure printed is a field of the [DailyReport] the Daily Report screen is showing, passed
/// through [formatAmount]; nothing is added, subtracted or derived here, so the paper can never disagree with the
/// screen or the backend. Signs are the backend's (refunds stay negative); method names, scopes, sources and date
/// precisions are the server's own words, only mapped to labels. It becomes the same rows-and-sections document the X
/// and Z Reports use, so the existing thermal and A4 renderers print it unchanged.
///
/// What it must never do (and the tests pin): sum a credit return's cash into the cash movement, put a shift's
/// reconciliation among the day's totals, or work out a date slice.
class DailyReportPrintDocument {
  const DailyReportPrintDocument._();

  /// [printedAt] stamps the "Generated" line: when the paper was made, not a report figure.
  ///
  /// [explicitScope] (the file exports) also names the scopes that were NOT filtered ("All Registers", "All Shifts",
  /// payment method "All"), so a saved file states its context in full. Printing leaves it off and is unchanged.
  static XReportPrintDocument fromReport(
    DailyReport report,
    DailyReportPrintLabels labels, {
    required String currency,
    String? businessName,
    DateTime? printedAt,
    bool explicitScope = false,
  }) {
    final l = labels.l;
    String money(double v) => formatAmount(v, currency);
    String dt(DateTime t) => '${formatReceiptDate(t)} ${formatReceiptTime(t)}';
    bool has(String? v) => v != null && v.isNotEmpty;
    final sem = report.filterSemantics;
    final t = report.totals;

    String sourceLabel(String s) {
      switch (s) {
        case 'LIVE':
          return l.dailyReportSourceLive;
        case 'BACKFILL_AUDIT':
          return l.dailyReportSourceAudit;
        case 'BACKFILL_UNDATED':
          return l.dailyReportSourceUndated;
        default:
          return l.dailyReportSourceOther(s);
      }
    }

    String precisionLabel(String p) {
      switch (p) {
        case 'EXACT':
          return l.dailyReportPrecisionExact;
        case 'SALE_DAY_FALLBACK':
          return l.dailyReportPrecisionFallback;
        default:
          return l.dailyReportPrecisionUnknown;
      }
    }

    String becauseLabel(String r) {
      switch (r) {
        case 'ACTIVITY':
          return l.dailyReportAppearsActivity;
        case 'OPENED':
          return l.dailyReportAppearsOpened;
        case 'CLOSED':
          return l.dailyReportAppearsClosed;
        case 'APPROVED':
          return l.dailyReportAppearsApproved;
        case 'COUNTED':
          return l.dailyReportAppearsCounted;
        default:
          return r;
      }
    }

    String reconBasis(String? s) {
      switch (s) {
        case 'LIVE':
          return l.dailyReportReconLive;
        case 'PENDING_SNAPSHOT':
          return l.dailyReportReconPending;
        case 'Z_FINAL':
          return l.dailyReportReconFinal;
        case 'STORED_SHIFT':
          return l.dailyReportReconStored;
        default:
          return s ?? '';
      }
    }

    List<XReportPrintRow> methodRows(DailyMoneySection m) => [
          if (m.byMethod.isEmpty) XReportPrintRow(l.dailyReportNoneRecorded, '', false, true),
          for (final x in m.byMethod) XReportPrintRow('${x.method}${x.count > 0 ? ' (${x.count})' : ''}', money(x.total)),
          if (m.byMethod.isNotEmpty) XReportPrintRow(l.dailyReportTotal, money(m.total), true),
        ];

    List<XReportPrintRow> cashRows(DailyCashMovement c) => [
          XReportPrintRow(l.dailyReportSaleCash, money(c.saleCash)),
          XReportPrintRow(l.dailyReportCashRepayments, money(c.cashRepayments)),
          XReportPrintRow(l.dailyReportCashRefunds, money(c.cashRefunds)),
          XReportPrintRow(l.dailyReportCashIn, money(c.cashIn)),
          XReportPrintRow(l.dailyReportPaidIn, money(c.paidIn)),
          XReportPrintRow(l.dailyReportCashOut, money(c.cashOut)),
          XReportPrintRow(l.dailyReportPaidOut, money(c.paidOut)),
          // the server's net movement, printed as is - never rebuilt from the lines above
          XReportPrintRow(l.dailyReportNetMovement, money(c.netMovement), true),
        ];

    List<XReportPrintRow> creditReturnRows(DailyCreditReturns c) => [
          XReportPrintRow('${l.dailyReportReturned} (${c.count})', money(c.returnedAmount)),
          XReportPrintRow(l.dailyReportReturnedTax, money(c.returnedTax)),
          XReportPrintRow(l.dailyReportCashRefunded, money(c.cashRefunded)),
          // The server's accounting flags: this money is already inside Refunds, never a further outflow.
          if (c.includedInRefunds == true && c.additionalCashOutflow != true)
            XReportPrintRow(l.dailyReportIncludedInRefunds, '', false, true),
          for (final s in c.bySource) ...[
            XReportPrintRow('${sourceLabel(s.source)} (${s.count})', money(s.returnedAmount), true),
            XReportPrintRow(precisionLabel(s.datePrecision), '', false, true),
          ],
        ];

    // A compact block of one set of totals (a shift, or the unassigned bucket): the server's figures, one row each.
    List<XReportPrintRow> compactRows(DailyTotals x) => [
          if (x.sales != null) XReportPrintRow(l.dailyReportTotalSales, money(x.sales!.totalSales)),
          if (x.payments != null) XReportPrintRow(l.dailyReportPayments, money(x.payments!.total)),
          if (x.refunds != null) XReportPrintRow(l.dailyReportRefunds, money(x.refunds!.total)),
          if (x.repayments != null) XReportPrintRow(l.dailyReportRepayments, money(x.repayments!.total)),
          if (x.cashMovement != null) XReportPrintRow(l.dailyReportCashMovement, money(x.cashMovement!.netMovement)),
          if (x.creditReturns != null && x.creditReturns!.count > 0)
            XReportPrintRow('${l.dailyReportCreditReturns} (${x.creditReturns!.count})', money(x.creditReturns!.returnedAmount)),
          if ((x.sales?.lateCompletionCount ?? 0) > 0)
            XReportPrintRow('${l.dailyReportLateCompletions} (${l.dailyReportLateCount(x.sales!.lateCompletionCount)})',
                money(x.sales!.lateCompletionTotal)),
        ];

    bool totalsEmpty(DailyTotals x) =>
        compactRows(x).isEmpty ||
        ((x.sales?.salesCount ?? 0) == 0 &&
            (x.payments?.byMethod.isEmpty ?? true) &&
            (x.refunds?.byMethod.isEmpty ?? true) &&
            (x.repayments?.byMethod.isEmpty ?? true) &&
            (x.creditReturns?.count ?? 0) == 0 &&
            (x.cashMovement?.netMovement ?? 0) == 0);

    // ── header: what the paper is, which day, which scope / filters ────────────────────────────────────────────────
    final f = report.filters;
    DailyStoreNode? store;
    DailyRegisterNode? register;
    DailyShiftNode? shift;
    final allShifts = <MapEntry<DailyShiftNode, String>>[];
    for (final s in report.stores) {
      if (f?.storeId != null && s.storeId == f!.storeId) store = s;
      for (final r in s.registers) {
        if (f?.registerId != null && r.registerId == f!.registerId) register = r;
        for (final sh in r.shifts) {
          if (f?.shiftId != null && sh.shiftId == f!.shiftId) shift = sh;
          allShifts.add(MapEntry(sh, '${s.storeName ?? ''} / ${r.label}'));
        }
      }
      for (final sh in s.shiftsWithoutRegister) {
        if (f?.shiftId != null && sh.shiftId == f!.shiftId) shift = sh;
        allShifts.add(MapEntry(sh, s.storeName ?? ''));
      }
    }
    final unassigned = report.unassigned;
    for (final sh in unassigned?.shifts ?? const <DailyShiftNode>[]) {
      allShifts.add(MapEntry(sh, l.dailyReportUnassigned));
    }

    // ── sections ───────────────────────────────────────────────────────────────────────────────────────────────────
    final sections = <XReportPrintSection>[
      XReportPrintSection(l.dailyReportSummary, [
        if (t.sales != null) XReportPrintRow(l.dailyReportTotalSales, money(t.sales!.totalSales), true),
        if (t.payments != null) XReportPrintRow(l.dailyReportPayments, money(t.payments!.total)),
        if (t.refunds != null) XReportPrintRow(l.dailyReportRefunds, money(t.refunds!.total)),
        if (t.repayments != null) XReportPrintRow(l.dailyReportRepayments, money(t.repayments!.total)),
        if (t.cashMovement != null) XReportPrintRow(l.dailyReportCashMovement, money(t.cashMovement!.netMovement)),
      ]),
      if (t.sales != null)
        XReportPrintSection(
          l.dailyReportSalesSection,
          [
            XReportPrintRow(l.dailyReportSalesCount, t.sales!.salesCount.toString()),
            XReportPrintRow(l.dailyReportGrossSales, money(t.sales!.subtotal)),
            XReportPrintRow(l.dailyReportDiscounts, money(t.sales!.discounts)),
            if (t.sales!.charges != 0) XReportPrintRow(l.dailyReportCharges, money(t.sales!.charges)),
            XReportPrintRow(l.dailyReportBeforeTax, money(t.sales!.salesBeforeTax)),
            XReportPrintRow(l.dailyReportTax, money(t.sales!.tax)),
            // the server's total, tax included
            XReportPrintRow(l.dailyReportTotalSales, money(t.sales!.totalSales), true),
            if (t.sales!.creditSalesCount > 0)
              XReportPrintRow('${l.dailyReportCreditSales} (${t.sales!.creditSalesCount})', money(t.sales!.creditSales)),
          ],
          note: sem?['sales'] == 'NOT_ATTRIBUTABLE' ? l.dailyReportSalesNotFiltered : null,
        ),
      if (t.payments != null) XReportPrintSection(l.dailyReportPayments, methodRows(t.payments!)),
      if (t.refunds != null) XReportPrintSection(l.dailyReportRefunds, methodRows(t.refunds!), note: l.dailyReportRefundsHint),
      if (t.repayments != null)
        XReportPrintSection(l.dailyReportRepayments, methodRows(t.repayments!), note: l.dailyReportRepaymentsHint),
      if (t.cashMovement != null)
        XReportPrintSection(
          l.dailyReportCashMovement,
          cashRows(t.cashMovement!),
          note: sem?['cashMovement'] == 'PAYMENT_EVENTS_ONLY'
              ? l.dailyReportCashMovementPaymentOnly
              : sem?['cashMovement'] == 'EMPTY_FOR_METHOD'
                  ? l.dailyReportCashMovementEmpty
                  : null,
        ),
      if (t.creditReturns != null)
        XReportPrintSection(
          l.dailyReportCreditReturns,
          creditReturnRows(t.creditReturns!),
          note: sem?['creditReturns'] == 'NOT_ATTRIBUTABLE' ? l.dailyReportCreditReturnsNotFiltered : null,
        ),
      if ((t.sales?.lateCompletionCount ?? 0) > 0)
        XReportPrintSection(
          l.dailyReportLateCompletions,
          [XReportPrintRow(l.dailyReportLateCount(t.sales!.lateCompletionCount), money(t.sales!.lateCompletionTotal))],
          note: l.dailyReportLateHint,
        ),
      if (unassigned != null && ((unassigned.totals != null && !totalsEmpty(unassigned.totals!)) || unassigned.shifts.isNotEmpty))
        XReportPrintSection(
          l.dailyReportUnassigned,
          unassigned.totals == null ? const [] : compactRows(unassigned.totals!),
          note: unassigned.scope == 'OUTSIDE_SELECTED_SCOPE' ? l.dailyReportUnassignedOutside : l.dailyReportUnassignedIncluded,
        ),
    ];

    // One block per shift as the backend lists it (a date slice stays a slice), and each shift's drawer count apart.
    for (final e in allShifts) {
      final s = e.key;
      sections.add(XReportPrintSection(
        '${l.dailyReportShiftTitle(s.shiftId.toString())} - ${e.value}',
        [
          if (has(s.status)) XReportPrintRow(s.status!, '', false, true),
          if (has(s.openedBy)) XReportPrintRow(l.dailyReportOpenedBy(s.openedBy!), '', false, true),
          if (s.appearsBecause.isNotEmpty) XReportPrintRow(s.appearsBecause.map(becauseLabel).join(', '), '', false, true),
          if (s.spansDates) XReportPrintRow(l.dailyReportSpansDates, '', false, true),
          if (s.dateSlice) XReportPrintRow(l.dailyReportDateSlice, '', true, true),
          if (s.totals != null) ...compactRows(s.totals!),
        ],
      ));
      final r = s.reconciliation;
      if (r != null) {
        sections.add(XReportPrintSection(
          '${l.dailyReportReconciliation} - ${l.dailyReportShiftTitle(s.shiftId.toString())}',
          [
            if (has(r.source)) XReportPrintRow(reconBasis(r.source), '', false, true),
            if (r.openingCash != null) XReportPrintRow(l.dailyReportOpeningCash, money(r.openingCash!)),
            if (r.expectedCash != null) XReportPrintRow(l.dailyReportExpectedCash, money(r.expectedCash!)),
            if (r.countedCash != null) XReportPrintRow(l.dailyReportCountedCash, money(r.countedCash!)),
            if (r.variance != null) XReportPrintRow(l.dailyReportVariance, money(r.variance!), true),
            if (r.countedAt != null) XReportPrintRow(l.dailyReportCountedAt, dt(r.countedAt!)),
            if (has(r.zReportNumber)) XReportPrintRow(l.dailyReportZReport, r.zReportNumber!),
          ],
          note: l.dailyReportReconciliationHint,
        ));
      }
    }

    return XReportPrintDocument.assembled(
      businessName: (businessName == null || businessName.trim().isEmpty) ? 'KAKNNEA' : businessName.trim(),
      title: l.reportsHubDailyReportTitle.toUpperCase(),
      readOnly: l.dailyReportLiveNote,
      footer: '${l.reportsHubDailyReportTitle.toUpperCase()} ${report.date}',
      generatedAt: printedAt ?? DateTime.now(),
      generatedLabel: l.reportPdfGeneratedLabel,
      pageLabel: l.reportPdfPageLabel,
      header: [
        XReportPrintRow(l.dailyReportBusinessDay(report.date), '', true),
        if (store != null && has(store.storeName))
          XReportPrintRow(l.dailyReportFilterStore, store.storeName!)
        else if (explicitScope)
          XReportPrintRow(l.dailyReportFilterStore, l.dailyReportAllStores),
        if (register != null)
          XReportPrintRow(l.dailyReportFilterRegister, register.label)
        else if (explicitScope)
          XReportPrintRow(l.dailyReportFilterRegister, l.dailyReportAllRegisters),
        if (shift != null)
          XReportPrintRow(l.dailyReportFilterShift, '#${shift.shiftId}${has(shift.openedBy) ? ' - ${shift.openedBy}' : ''}')
        else if (explicitScope)
          XReportPrintRow(l.dailyReportFilterShift, l.dailyReportAllShifts),
        if (f != null && has(f.paymentMethod))
          XReportPrintRow(l.dailyReportFilterMethod, f.paymentMethod!, true)
        else if (explicitScope)
          XReportPrintRow(l.dailyReportFilterMethod, l.dailyReportFilterAll),
      ],
      sections: sections,
    );
  }
}
