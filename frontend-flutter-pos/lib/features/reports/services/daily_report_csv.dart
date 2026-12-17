import 'dart:convert';

import '../../../core/models/daily_report_model.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../pos/services/printing/daily_report_print_document.dart';

/// The Daily Report as a CSV file: one section after another (title row, column-header row, data rows, blank row), so a
/// spreadsheet or an auditor can read it top to bottom.
///
/// Presentation only. Every amount is the backend's value for that cell, written as a plain number (no currency sign,
/// no thousands separator - spreadsheets sum and sort numbers, and the currency is stated once in the header). Signs are
/// the backend's: refunds are negative. Nothing here adds, subtracts or derives a figure: a total, a net movement, an
/// expected cash is copied from the report, never rebuilt from other cells. Reconciliation has its own section, labelled
/// NOT PART OF DAILY TOTALS, and `creditReturns.cashRefunded` carries the server's flag that it is already inside the
/// refunds - there is no second outflow row.
///
/// Codes the backend sends (source, date precision, scope, appearsBecause) are exported as sent, so the file is
/// machine-readable; labels follow the app language.
class DailyReportCsv {
  const DailyReportCsv._();

  /// `KAKNNEA_Daily_Report_2026-10-07.csv`, with a safe suffix when a payment method or a store / register / shift
  /// filter was on (so two exports of one day with different filters never share a name). No ids, no personal data.
  static String fileName(DailyReport report, String extension) {
    final f = report.filters;
    final parts = ['KAKNNEA', 'Daily', 'Report', _safe(report.date)];
    final method = f?.paymentMethod;
    if (method != null && method.isNotEmpty) parts.add(_safe(method));
    if (f != null && (f.storeId != null || f.registerId != null || f.shiftId != null)) parts.add('Scoped');
    return '${parts.join('_')}.$extension';
  }

  static String _safe(String v) => v.replaceAll(RegExp(r'[^A-Za-z0-9\-]'), '-');

  /// The CSV text (UTF-8 with a byte-order mark is added by [encode]).
  static String build(
    DailyReport report,
    DailyReportPrintLabels labels, {
    required String currency,
    DateTime? printedAt,
  }) {
    final l = labels.l;
    final t = report.totals;
    final sem = report.filterSemantics;
    final f = report.filters;
    final rows = <List<String>>[];

    // ── cells ────────────────────────────────────────────────────────────────────────────────────────────────────
    // a text cell: protected against spreadsheet formula injection (a store name that starts with "=" ...)
    String x(String? v) {
      final s = v ?? '';
      return s.isNotEmpty && '=+-@\t\r'.contains(s[0]) ? "'$s" : s;
    }

    // a number cell: the backend's value as a plain number
    String n(double v) => _number(v);
    String b(bool? v) => v == null ? '' : (v ? 'true' : 'false');
    String dt(DateTime? v) => v == null ? '' : '${formatReceiptDate(v)} ${formatReceiptTime(v)}';
    void blank() => rows.add(const []);
    void title(String s) => rows.add([x(s.toUpperCase())]);
    void header(List<String> cols) => rows.add([for (final c in cols) x(c)]);
    void note(String s) => rows.add([x(s)]);
    void kv(String k, String v) => rows.add([x(k), v]);

    // ── context ──────────────────────────────────────────────────────────────────────────────────────────────────
    DailyStoreNode? store;
    DailyRegisterNode? register;
    final shiftNodes = <_ShiftRow>[];
    DailyShiftNode? selectedShift;
    for (final s in report.stores) {
      if (f?.storeId != null && s.storeId == f!.storeId) store = s;
      for (final r in s.registers) {
        if (f?.registerId != null && r.registerId == f!.registerId) register = r;
        for (final sh in r.shifts) {
          if (f?.shiftId != null && sh.shiftId == f!.shiftId) selectedShift = sh;
          shiftNodes.add(_ShiftRow(sh, s.storeName ?? '', r.label));
        }
      }
      for (final sh in s.shiftsWithoutRegister) {
        if (f?.shiftId != null && sh.shiftId == f!.shiftId) selectedShift = sh;
        shiftNodes.add(_ShiftRow(sh, s.storeName ?? '', ''));
      }
    }
    for (final sh in report.unassigned?.shifts ?? const <DailyShiftNode>[]) {
      shiftNodes.add(_ShiftRow(sh, l.dailyReportUnassigned, ''));
    }

    title(l.reportsHubDailyReportTitle);
    kv(l.dailyReportCsvBusinessDay, report.date);
    kv(l.dailyReportFilterStore, x(store?.storeName ?? l.dailyReportAllStores));
    kv(l.dailyReportFilterRegister, x(register?.label ?? l.dailyReportAllRegisters));
    kv(l.dailyReportFilterShift,
        selectedShift == null ? x(l.dailyReportAllShifts) : x('#${selectedShift.shiftId}${(selectedShift.openedBy ?? '').isEmpty ? '' : ' - ${selectedShift.openedBy}'}'));
    kv(l.dailyReportFilterMethod, x((f?.paymentMethod ?? '').isEmpty ? l.dailyReportFilterAll : f!.paymentMethod));
    kv(l.dailyReportCsvCurrency, x(currency));
    if ((report.timezone ?? '').isNotEmpty) kv(l.dailyReportCsvTimezone, x(report.timezone));
    kv(l.reportPdfGeneratedLabel, dt(printedAt ?? DateTime.now()));
    blank();

    // ── summary ──────────────────────────────────────────────────────────────────────────────────────────────────
    title(l.dailyReportSummary);
    header([l.dailyReportCsvMetric, l.xReportAmount]);
    if (t.sales != null) kv(l.dailyReportTotalSales, n(t.sales!.totalSales));
    if (t.payments != null) kv(l.dailyReportPayments, n(t.payments!.total));
    if (t.refunds != null) kv(l.dailyReportRefunds, n(t.refunds!.total));
    if (t.repayments != null) kv(l.dailyReportRepayments, n(t.repayments!.total));
    if (t.cashMovement != null) kv(l.dailyReportCashMovement, n(t.cashMovement!.netMovement));
    blank();

    // ── sales ────────────────────────────────────────────────────────────────────────────────────────────────────
    final sa = t.sales;
    if (sa != null) {
      title(l.dailyReportSalesSection);
      if (sem?['sales'] == 'NOT_ATTRIBUTABLE') note(l.dailyReportSalesNotFiltered);
      header([l.dailyReportCsvMetric, l.xReportAmount]);
      kv(l.dailyReportSalesCount, sa.salesCount.toString());
      kv(l.dailyReportGrossSales, n(sa.subtotal));
      kv(l.dailyReportDiscounts, n(sa.discounts));
      kv(l.dailyReportCharges, n(sa.charges));
      kv(l.dailyReportBeforeTax, n(sa.salesBeforeTax));
      kv(l.dailyReportTax, n(sa.tax));
      kv(l.dailyReportTotalSales, n(sa.totalSales));
      kv('${l.dailyReportCreditSales} (${l.dailyReportCsvCount})', sa.creditSalesCount.toString());
      kv(l.dailyReportCreditSales, n(sa.creditSales));
      blank();
    }

    // ── payments / refunds / repayments ──────────────────────────────────────────────────────────────────────────
    void moneySection(String name, DailyMoneySection? m, {String? sectionNote}) {
      if (m == null) return;
      title(name);
      if (sectionNote != null) note(sectionNote);
      header([l.dailyReportCsvMethod, l.dailyReportCsvCount, l.xReportAmount]);
      for (final r in m.byMethod) {
        rows.add([x(r.method), r.count.toString(), n(r.total)]);
      }
      rows.add([x(l.dailyReportCash), '', n(m.cash)]);
      rows.add([x(l.dailyReportNonCash), '', n(m.nonCash)]);
      rows.add([x(l.dailyReportTotal), '', n(m.total)]);
      blank();
    }

    moneySection(l.dailyReportPayments, t.payments);
    moneySection(l.dailyReportRefunds, t.refunds, sectionNote: l.dailyReportRefundsHint);
    moneySection(l.dailyReportRepayments, t.repayments, sectionNote: l.dailyReportRepaymentsHint);

    // ── cash movement ────────────────────────────────────────────────────────────────────────────────────────────
    final cm = t.cashMovement;
    if (cm != null) {
      title(l.dailyReportCashMovement);
      if (sem?['cashMovement'] == 'PAYMENT_EVENTS_ONLY') note(l.dailyReportCashMovementPaymentOnly);
      if (sem?['cashMovement'] == 'EMPTY_FOR_METHOD') note(l.dailyReportCashMovementEmpty);
      header([l.dailyReportCsvMetric, l.xReportAmount]);
      kv(l.dailyReportSaleCash, n(cm.saleCash));
      kv(l.dailyReportCashRepayments, n(cm.cashRepayments));
      kv(l.dailyReportCashRefunds, n(cm.cashRefunds));
      kv(l.dailyReportCashIn, n(cm.cashIn));
      kv(l.dailyReportPaidIn, n(cm.paidIn));
      kv(l.dailyReportCashOut, n(cm.cashOut));
      kv(l.dailyReportPaidOut, n(cm.paidOut));
      kv(l.dailyReportNetMovement, n(cm.netMovement));
      blank();
    }

    // ── credit returns ───────────────────────────────────────────────────────────────────────────────────────────
    final cr = t.creditReturns;
    if (cr != null) {
      title(l.dailyReportCreditReturns);
      if (sem?['creditReturns'] == 'NOT_ATTRIBUTABLE') note(l.dailyReportCreditReturnsNotFiltered);
      header([l.dailyReportCsvMetric, l.xReportAmount]);
      kv(l.dailyReportCsvCount, cr.count.toString());
      kv(l.dailyReportReturned, n(cr.returnedAmount));
      kv(l.dailyReportReturnedTax, n(cr.returnedTax));
      // The server's own statement about this figure: it is already inside Refunds - not a further outflow.
      kv(l.dailyReportCashRefunded, n(cr.cashRefunded));
      if (cr.includedInRefunds != null) kv(l.dailyReportCsvIncludedInRefundsFlag, b(cr.includedInRefunds));
      if (cr.additionalCashOutflow != null) kv(l.dailyReportCsvAdditionalOutflowFlag, b(cr.additionalCashOutflow));
      if (cr.includedInRefunds == true && cr.additionalCashOutflow != true) {
        kv(l.dailyReportCsvAccountingNote, x(l.dailyReportIncludedInRefunds));
      }
      if (cr.bySource.isNotEmpty) {
        blank();
        header([l.dailyReportCsvSource, l.dailyReportCsvDatePrecision, l.dailyReportCsvCount, l.dailyReportReturned, l.dailyReportReturnedTax, l.dailyReportCashRefunded]);
        for (final s in cr.bySource) {
          rows.add([x(s.source), x(s.datePrecision), s.count.toString(), n(s.returnedAmount), n(s.returnedTax), n(s.cashRefunded)]);
        }
      }
      blank();
    }

    // ── late completions ─────────────────────────────────────────────────────────────────────────────────────────
    if (sa != null && sa.lateCompletionCount > 0) {
      title(l.dailyReportLateCompletions);
      note(l.dailyReportLateHint);
      header([l.dailyReportCsvMetric, l.dailyReportCsvValue]);
      kv(l.dailyReportCsvCompletedAfterClose, b(sa.completedAfterShiftClose));
      kv(l.dailyReportCsvCount, sa.lateCompletionCount.toString());
      kv(l.dailyReportTotal, n(sa.lateCompletionTotal));
      blank();
    }

    // ── unassigned ───────────────────────────────────────────────────────────────────────────────────────────────
    final un = report.unassigned;
    if (un != null && (un.shifts.isNotEmpty || (un.totals != null && _hasTotals(un.totals!)))) {
      title(l.dailyReportUnassigned);
      note(un.scope == 'OUTSIDE_SELECTED_SCOPE' ? l.dailyReportUnassignedOutside : l.dailyReportUnassignedIncluded);
      header([l.dailyReportCsvMetric, l.dailyReportCsvValue]);
      kv(l.dailyReportCsvScope, x(un.scope));
      kv(l.dailyReportCsvIncludedInTotals, b(un.includedInTotals));
      final u = un.totals;
      if (u?.sales != null) kv(l.dailyReportTotalSales, n(u!.sales!.totalSales));
      if (u?.payments != null) kv(l.dailyReportPayments, n(u!.payments!.total));
      if (u?.refunds != null) kv(l.dailyReportRefunds, n(u!.refunds!.total));
      if (u?.repayments != null) kv(l.dailyReportRepayments, n(u!.repayments!.total));
      if (u?.cashMovement != null) kv(l.dailyReportCashMovement, n(u!.cashMovement!.netMovement));
      if (u?.creditReturns != null) kv(l.dailyReportCreditReturns, n(u!.creditReturns!.returnedAmount));
      blank();
    }

    // ── shifts: the backend's figures for THIS date (a slice stays a slice) ───────────────────────────────────────
    if (shiftNodes.isNotEmpty) {
      title(l.dailyReportShifts);
      header([
        l.dailyReportFilterShift,
        l.dailyReportFilterStore,
        l.dailyReportFilterRegister,
        l.dailyReportCsvStatus,
        l.dailyReportCsvOpenedBy,
        l.dailyReportCsvAppearsBecause,
        l.dailyReportCsvSpansDates,
        l.dailyReportCsvDateSlice,
        l.dailyReportTotalSales,
        l.dailyReportPayments,
        l.dailyReportRefunds,
        l.dailyReportRepayments,
        l.dailyReportCashMovement,
        l.dailyReportCreditReturns,
        l.dailyReportLateCompletions,
        '${l.dailyReportLateCompletions} (${l.dailyReportTotal})',
      ]);
      for (final e in shiftNodes) {
        final s = e.shift;
        final st = s.totals;
        rows.add([
          '${s.shiftId ?? ''}',
          x(e.store),
          x(e.register),
          x(s.status),
          x(s.openedBy),
          x(s.appearsBecause.join('|')),
          b(s.spansDates),
          b(s.dateSlice),
          st?.sales == null ? '' : n(st!.sales!.totalSales),
          st?.payments == null ? '' : n(st!.payments!.total),
          st?.refunds == null ? '' : n(st!.refunds!.total),
          st?.repayments == null ? '' : n(st!.repayments!.total),
          st?.cashMovement == null ? '' : n(st!.cashMovement!.netMovement),
          st?.creditReturns == null ? '' : n(st!.creditReturns!.returnedAmount),
          st?.sales == null ? '' : st!.sales!.lateCompletionCount.toString(),
          st?.sales == null ? '' : n(st!.sales!.lateCompletionTotal),
        ]);
      }
      blank();

      // ── reconciliation: its own section, never mixed into the totals above ────────────────────────────────────
      final withRecon = shiftNodes.where((e) => e.shift.reconciliation != null).toList();
      if (withRecon.isNotEmpty) {
        title(l.dailyReportReconciliation);
        note(l.dailyReportCsvNotPartOfTotals);
        header([
          l.dailyReportFilterShift,
          l.dailyReportCsvBasis,
          l.dailyReportOpeningCash,
          l.dailyReportExpectedCash,
          l.dailyReportCountedCash,
          l.dailyReportVariance,
          l.dailyReportCountedAt,
          l.dailyReportZReport,
        ]);
        for (final e in withRecon) {
          final r = e.shift.reconciliation!;
          rows.add([
            '${e.shift.shiftId ?? ''}',
            x(r.source),
            r.openingCash == null ? '' : n(r.openingCash!),
            r.expectedCash == null ? '' : n(r.expectedCash!),
            r.countedCash == null ? '' : n(r.countedCash!),
            r.variance == null ? '' : n(r.variance!),
            dt(r.countedAt),
            x(r.zReportNumber),
          ]);
        }
        blank();
      }
    }

    return rows.map((r) => r.map(_quote).join(',')).join('\r\n');
  }

  /// UTF-8 with a byte-order mark: spreadsheets open Khmer text and the riel sign correctly.
  static List<int> encode(String csv) => [0xEF, 0xBB, 0xBF, ...utf8.encode(csv)];

  static bool _hasTotals(DailyTotals t) =>
      (t.sales?.salesCount ?? 0) != 0 ||
      (t.payments?.byMethod.isNotEmpty ?? false) ||
      (t.refunds?.byMethod.isNotEmpty ?? false) ||
      (t.repayments?.byMethod.isNotEmpty ?? false) ||
      (t.creditReturns?.count ?? 0) != 0 ||
      (t.cashMovement?.netMovement ?? 0) != 0;

  /// A plain number as the backend sent it: whole numbers without a decimal point, everything else as Dart prints it.
  static String _number(double v) {
    if (!v.isFinite) return '';
    if (v == v.truncateToDouble() && v.abs() < 1e15) return v.toInt().toString();
    final s = v.toString();
    return s.contains('e') ? v.toStringAsFixed(4) : s;
  }

  static String _quote(String c) => c.contains(RegExp(r'[",\r\n]')) ? '"${c.replaceAll('"', '""')}"' : c;
}

class _ShiftRow {
  const _ShiftRow(this.shift, this.store, this.register);
  final DailyShiftNode shift;
  final String store;
  final String register;
}
