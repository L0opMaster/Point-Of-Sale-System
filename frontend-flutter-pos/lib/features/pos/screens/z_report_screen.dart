import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/models/x_report_model.dart';
import '../../../core/models/z_report_model.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../reports/services/report_excel_export_service.dart';
import '../../reports/widgets/report_skeleton.dart';
import '../providers/z_report_provider.dart';
import '../services/print_service.dart';

/// The Z Report: the FINAL, immutable report of one finalized shift.
///
/// It only ever calls `GET /api/shifts/{id}/z-report` (through [zReportProvider]); there is no edit, save,
/// recalculate, close or approve action here. Every figure shown is the server's stored value - the screen
/// does no arithmetic, so it reads the same however the live data has moved since. Refresh only re-reads the stored
/// report; Print 80mm / Print A4 output that same stored report and change nothing.
class ZReportScreen extends ConsumerStatefulWidget {
  const ZReportScreen({super.key, required this.shiftId});

  final int shiftId;

  @override
  ConsumerState<ZReportScreen> createState() => _ZReportScreenState();
}

class _ZReportScreenState extends ConsumerState<ZReportScreen> {
  /// True while a print job is running: both print buttons are off, so one tap is one job.
  bool _printing = false;

  /// Prints the report the screen is showing - the very object in [zReportProvider], never a second fetch. Printing is
  /// output only: it changes nothing about the shift or the report, and a failure leaves the report on screen.
  Future<void> _print({required bool thermal}) async {
    final report = ref.read(zReportProvider(widget.shiftId)).report;
    if (report == null || _printing) return;
    setState(() => _printing = true);
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final printer = ref.read(printServiceProvider);
      if (thermal) {
        await printer.printZReportThermal(context, report);
      } else {
        await printer.printZReportA4(context, report);
      }
      messenger.showSnackBar(SnackBar(content: Text(l10n.printerPrintSuccess)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.xReportPrintFailed(e.toString()))));
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) ref.read(zReportProvider(widget.shiftId).notifier).load();
    });
  }

  void _reload() => ref.read(zReportProvider(widget.shiftId).notifier).load();

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(zReportProvider(widget.shiftId));
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.zReportTitle),
        backgroundColor: PosTheme.primaryGreen,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            key: const ValueKey('z-report-refresh'),
            icon: const Icon(Icons.refresh),
            tooltip: l10n.commonRefresh,
            // One request at a time: the button is off while one is running.
            onPressed: state.loading ? null : _reload,
          ),
        ],
      ),
      body: _body(context, state),
    );
  }

  Widget _body(BuildContext context, ZReportState state) {
    final report = state.report;
    if (report == null) {
      if (state.failure != null) return _failureView(context, state);
      return const KeyedSubtree(key: ValueKey('z-report-loading'), child: ReportSkeletonBody());
    }
    return _content(context, state, report);
  }

  String _failureText(BuildContext context, ZReportState state) {
    final l10n = context.l10n;
    switch (state.failure) {
      case ZReportFailure.notFinalized:
        return l10n.zReportNotFinalized;
      case ZReportFailure.notFound:
        return l10n.zReportNotFound;
      case ZReportFailure.permissionDenied:
        return l10n.zReportPermissionDenied;
      case ZReportFailure.malformed:
        return l10n.zReportMalformed;
      case ZReportFailure.other:
      case null:
        return l10n.zReportLoadFailed;
    }
  }

  /// No report to show: say why, with a retry. Never an empty report of zeros, never a generated replacement.
  Widget _failureView(BuildContext context, ZReportState state) {
    final l10n = context.l10n;
    final notFinalized = state.failure == ZReportFailure.notFinalized;
    return Center(
      key: ValueKey('z-report-failure-${state.failure!.name}'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              notFinalized ? Icons.lock_clock : Icons.error_outline,
              size: 48,
              color: notFinalized ? PosTheme.warningAmber : PosTheme.errorRed,
            ),
            const SizedBox(height: 12),
            if (notFinalized || state.failure == ZReportFailure.notFound) ...[
              Text(l10n.zReportNotFinalizedTitle,
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
            ],
            Text(_failureText(context, state), textAlign: TextAlign.center),
            const SizedBox(height: 16),
            ElevatedButton(
              key: const ValueKey('z-report-retry'),
              onPressed: state.loading ? null : _reload,
              child: Text(l10n.commonRetry),
            ),
          ],
        ),
      ),
    );
  }

  Widget _content(BuildContext context, ZReportState state, ZReport r) {
    final l10n = context.l10n;
    // The currency frozen into the report wins; the live setting is only the fallback for a report without one.
    final cur = (r.currency != null && r.currency!.isNotEmpty) ? r.currency! : watchCurrency(ref);
    String money(double v) => formatAmount(v, cur);
    return ListView(
      key: const ValueKey('z-report-content'),
      padding: const EdgeInsets.all(16),
      children: [
        if (state.loading)
          const Padding(
              padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator(key: ValueKey('z-report-refreshing'))),
        if (state.failure != null)
          Container(
            key: const ValueKey('z-report-refresh-failed'),
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: PosTheme.errorRed.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: PosTheme.errorRed),
            ),
            child: Text('${_failureText(context, state)}\n${l10n.zReportShowingPrevious}'),
          ),
        _finalBanner(context, r),
        const SizedBox(height: 12),
        _printBar(context, state),
        _shiftCard(context, r),
        _closureCard(context, r),
        _cashDrawerCard(context, r, money),
        _salesCard(context, r.sales, money),
        _paymentsCard(context, r.payments, money),
        _refundsCard(context, r.refunds, money),
        _repaymentsCard(context, r.repayments, money),
        if (r.openItemsAtClose != null) _openItemsCard(context, r.openItemsAtClose!, money),
      ],
    );
  }

  /// "Z REPORT / FINAL SHIFT REPORT" with the server's report number - visibly not an X Report.
  Widget _finalBanner(BuildContext context, ZReport r) {
    final l10n = context.l10n;
    return Container(
      key: const ValueKey('z-report-final'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PosTheme.primaryGreen.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: PosTheme.primaryGreen),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(l10n.zReportTitle.toUpperCase(),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 1)),
              ),
              Container(
                key: const ValueKey('z-report-final-badge'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: PosTheme.primaryGreen, borderRadius: BorderRadius.circular(6)),
                child: Text(l10n.zReportFinalBadge,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(l10n.zReportFinalTitle, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          // The server's number, shown as is.
          Text(r.reportNumber,
              key: const ValueKey('z-report-number'), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text(l10n.zReportFinalNote, style: const TextStyle(fontSize: 13)),
        ],
      ),
    );
  }

  Future<void> _exportExcel() async {
    final report = ref.read(zReportProvider(widget.shiftId)).report;
    if (report == null) return;
    final cur = (report.currency != null && report.currency!.isNotEmpty)
        ? report.currency!
        : readCurrency(ref);
    final wb = PosReportExcelBuilder.zReport(
      l10n: context.l10n,
      report: report,
      currency: cur,
    );
    await saveExcelWorkbook(
      context: context,
      ref: ref,
      filename: 'z_report_${report.reportNumber}.xlsx',
      workbook: wb,
    );
  }

  /// Print 80mm / Print A4 - the stored snapshot to two renderers. Off while a job runs or a refresh is in flight.
  Widget _printBar(BuildContext context, ZReportState state) {
    final l10n = context.l10n;
    final busy = _printing || state.loading;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          OutlinedButton.icon(
            key: const ValueKey('z-report-print-80mm'),
            onPressed: busy ? null : () => _print(thermal: true),
            icon: const Icon(Icons.receipt_long),
            label: Text(l10n.xReportPrint80),
          ),
          OutlinedButton.icon(
            key: const ValueKey('z-report-print-a4'),
            onPressed: busy ? null : () => _print(thermal: false),
            icon: const Icon(Icons.picture_as_pdf),
            label: Text(l10n.xReportPrintA4),
          ),
          OutlinedButton.icon(
            key: const ValueKey('z-report-export-excel'),
            onPressed: busy ? null : _exportExcel,
            icon: const Icon(Icons.table_view_outlined),
            label: Text(l10n.commonExportExcel),
          ),
          if (_printing) ...[
            const SizedBox(
                width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, key: ValueKey('z-report-printing'))),
            Text(l10n.xReportPrinting),
          ],
        ],
      ),
    );
  }

  String _dateTime(DateTime t) => '${formatReceiptDate(t)} ${formatReceiptTime(t)}';

  Widget _shiftCard(BuildContext context, ZReport r) {
    final l10n = context.l10n;
    final s = r.shift;
    final register = [s.registerCode, s.registerName].where((e) => e != null && e.isNotEmpty).join(' · ');
    return _card(
      key: const ValueKey('z-report-shift'),
      title: l10n.xReportShiftNumber(s.shiftId.toString()),
      children: [
        if ((s.storeName ?? '').isNotEmpty) _row(l10n.xReportStore, s.storeName!),
        // the store's address and phone as frozen into the report (the same lines the print carries); older reports have none
        if ((r.storeHeader?.address ?? '').isNotEmpty) _row(l10n.dailyCloseAddress, r.storeHeader!.address!, key: 'zr-store-address'),
        if ((r.storeHeader?.phone ?? '').isNotEmpty) _row(l10n.dailyClosePhone, r.storeHeader!.phone!, key: 'zr-store-phone'),
        if (register.isNotEmpty) _row(l10n.xReportRegister, register, key: 'zr-register'),
        if ((s.openedBy ?? '').isNotEmpty) _row(l10n.xReportCashier, s.openedBy!, key: 'zr-cashier'),
        if (s.openedAt != null) _row(l10n.xReportOpenedAt, _dateTime(s.openedAt!)),
        if (s.closedAt != null) _row(l10n.zReportClosedAt, _dateTime(s.closedAt!)),
        if (r.finalizedAt != null) _row(l10n.zReportFinalizedAt, _dateTime(r.finalizedAt!), key: 'zr-finalized-at'),
        const Divider(),
        _row(l10n.zReportFiguresBasis, _basisLabel(context, r.figuresBasis), key: 'zr-figures-basis'),
      ],
    );
  }

  String _basisLabel(BuildContext context, String basis) {
    final l10n = context.l10n;
    switch (basis) {
      case 'CASHIER_COUNT':
        return l10n.zReportBasisCashierCount;
      case 'CLOSE':
        return l10n.zReportBasisClose;
      case 'APPROVAL_FALLBACK':
        return l10n.zReportBasisFallback;
      default:
        return basis; // an unknown basis is shown as the server sent it, never hidden
    }
  }

  String _pathLabel(BuildContext context, String path) {
    final l10n = context.l10n;
    switch (path) {
      case 'CASHIER_CLOSE':
        return l10n.zReportPathCashierClose;
      case 'MANAGER_CLOSE':
        return l10n.zReportPathManagerClose;
      case 'APPROVED_AFTER_PENDING':
        return l10n.zReportPathApprovedAfterPending;
      case 'FORCE_CLOSE':
        return l10n.zReportPathForceClose;
      default:
        return path;
    }
  }

  /// Closure / approval metadata: only fields the response actually carries.
  Widget _closureCard(BuildContext context, ZReport r) {
    final l10n = context.l10n;
    final a = r.approval;
    final f = r.forceClose;
    bool has(String? v) => v != null && v.isNotEmpty;
    return _card(
      key: const ValueKey('z-report-closure'),
      title: l10n.zReportClosure,
      children: [
        if (has(r.shift.closedBy)) _row(l10n.zReportClosedBy, r.shift.closedBy!, key: 'zr-closed-by'),
        if (a != null && has(a.approvedBy)) _row(l10n.zReportApprovedBy, a.approvedBy!, key: 'zr-approved-by'),
        if (a?.approvedAt != null) _row(l10n.zReportApprovedAt, _dateTime(a!.approvedAt!), key: 'zr-approved-at'),
        if (a != null && has(a.closePath)) _row(l10n.zReportClosePath, _pathLabel(context, a.closePath!), key: 'zr-close-path'),
        if (r.shift.countedAt != null) _row(l10n.zReportCountedAt, _dateTime(r.shift.countedAt!), key: 'zr-counted-at'),
        if (r.finalizedAt != null) _row(l10n.zReportFinalizedAt, _dateTime(r.finalizedAt!)),
        if (a != null && has(a.approvalNote)) _row(l10n.zReportApprovalNote, a.approvalNote!, key: 'zr-approval-note'),
        if (a != null && a.varianceOverThreshold)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(l10n.zReportVarianceOverThreshold,
                key: const ValueKey('zr-over-threshold'), style: const TextStyle(color: PosTheme.warningAmber)),
          ),
        if (f != null) ...[
          const Divider(),
          Text(l10n.zReportPathForceClose, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (has(f.forceClosedBy)) _row(l10n.zReportForceClosedBy, f.forceClosedBy!, key: 'zr-force-closed-by'),
          if (has(f.authorisedBy)) _row(l10n.zReportAuthorisedBy, f.authorisedBy!, key: 'zr-authorised-by'),
          if (has(f.reason)) _row(l10n.zReportForceReason, f.reason!, key: 'zr-force-reason'),
        ],
      ],
    );
  }

  Widget _cashDrawerCard(BuildContext context, ZReport r, String Function(double) money) {
    final l10n = context.l10n;
    final d = r.cashDrawer;
    // The drawer section carries the count; the shift block is the server's same figure if the section has none.
    final counted = d.closingCash ?? r.shift.closingCash;
    final variance = d.variance ?? r.shift.variance;
    return _card(
      key: const ValueKey('z-report-cash-drawer'),
      title: l10n.xReportCashDrawer,
      children: [
        _row(l10n.xReportOpeningCash, money(d.openingCash), key: 'zr-opening'),
        _row(l10n.xReportCashSales, money(d.cashSales), key: 'zr-cash-sales'),
        _row(l10n.xReportCashRepayments, money(d.cashRepayments), key: 'zr-cash-repayments'),
        _row(l10n.xReportCashRefunds, money(d.cashRefunds), key: 'zr-cash-refunds'),
        _row(l10n.xReportCashIn, money(d.cashIn), key: 'zr-cash-in'),
        _row(l10n.xReportPaidIn, money(d.paidIn), key: 'zr-paid-in'),
        _row(l10n.xReportCashOut, money(d.cashOut), key: 'zr-cash-out'),
        _row(l10n.xReportPaidOut, money(d.paidOut), key: 'zr-paid-out'),
        const Divider(),
        // The server's numbers, shown as they are: expected cash is never rebuilt from the lines above.
        _row(l10n.xReportExpectedCash, money(d.expectedCash), key: 'zr-expected', strong: true),
        if (counted != null) _row(l10n.xReportCountedCash, money(counted), key: 'zr-counted', strong: true),
        if (variance != null) _row(l10n.xReportVariance, money(variance), key: 'zr-variance', strong: true),
        const Divider(),
        Row(
          key: const ValueKey('zr-reconciliation'),
          children: [
            Expanded(child: Text(l10n.zReportCashReconciliation)),
            Icon(r.cashReconciled ? Icons.check_circle : Icons.warning_amber_rounded,
                size: 18, color: r.cashReconciled ? PosTheme.primaryGreen : PosTheme.warningAmber),
            const SizedBox(width: 4),
            Text(r.cashReconciled ? l10n.zReportReconciled : l10n.zReportNotReconciled,
                key: const ValueKey('zr-reconciled-text'),
                style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: r.cashReconciled ? PosTheme.primaryGreen : PosTheme.warningAmber)),
          ],
        ),
      ],
    );
  }

  Widget _salesCard(BuildContext context, XReportSales s, String Function(double) money) {
    final l10n = context.l10n;
    return _card(
      key: const ValueKey('z-report-sales'),
      title: l10n.xReportSales,
      children: [
        _row(l10n.xReportSalesCount, s.salesCount.toString(), key: 'zr-sales-count'),
        _row(l10n.xReportGrossSales, money(s.grossSales), key: 'zr-gross'),
        _row(l10n.xReportDiscounts, money(s.discounts), key: 'zr-discounts'),
        _row(l10n.xReportTax, money(s.tax), key: 'zr-tax'),
        _row(l10n.xReportNetSales, money(s.netSales), key: 'zr-net', strong: true),
        if (s.creditSalesCount > 0)
          _row(l10n.xReportCreditSales(s.creditSalesCount.toString()), money(s.creditSales), key: 'zr-credit-sales'),
        if (s.refundedSalesCount > 0)
          _row(l10n.xReportRefundedSales, s.refundedSalesCount.toString(), key: 'zr-refunded-sales'),
        if (s.creditReturns != 0) _row(l10n.xReportCreditReturns, money(s.creditReturns), key: 'zr-credit-returns'),
      ],
    );
  }

  List<Widget> _methodRows(List<XReportMethodTotal> methods, String Function(double) money, String keyPrefix) => [
        for (final m in methods)
          _row('${m.method}${m.count > 0 ? ' (${m.count})' : ''}', money(m.total), key: '$keyPrefix-${m.method}'),
      ];

  Widget _paymentsCard(BuildContext context, XReportPayments p, String Function(double) money) {
    final l10n = context.l10n;
    return _card(
      key: const ValueKey('z-report-payments'),
      title: l10n.xReportPayments,
      note: l10n.xReportPaymentsNote,
      children: [
        if (p.byMethod.isEmpty) Text(l10n.xReportNoPayments, key: const ValueKey('z-report-no-payments')),
        if (p.byMethod.isNotEmpty) ...[
          _row(l10n.dailyReportCash, money(p.cash), key: 'zr-pay-cash-source'),
          _row(l10n.dailyReportNonCash, money(p.nonCash), key: 'zr-pay-noncash-source'),
          const Divider(),
        ],
        ..._methodRows(p.byMethod, money, 'zr-pay'),
        if (p.byMethod.isNotEmpty) ...[
          const Divider(),
          _row(l10n.xReportTotal, money(p.total), key: 'zr-pay-total', strong: true),
        ],
      ],
    );
  }

  Widget _refundsCard(BuildContext context, XReportRefunds f, String Function(double) money) {
    final l10n = context.l10n;
    return _card(
      key: const ValueKey('z-report-refunds'),
      title: l10n.xReportRefunds,
      note: l10n.xReportRefundsNote,
      children: [
        _row(l10n.xReportCashRefunds, money(f.cashRefunds), key: 'zr-refund-cash'),
        _row(l10n.xReportNonCashRefunds, money(f.nonCashRefunds), key: 'zr-refund-noncash'),
        if (f.byMethod.isNotEmpty) const Divider(),
        ..._methodRows(f.byMethod, money, 'zr-refund'),
        const Divider(),
        _row(l10n.xReportTotalRefunds, money(f.totalRefunds), key: 'zr-refund-total', strong: true),
      ],
    );
  }

  Widget _repaymentsCard(BuildContext context, XReportRepayments p, String Function(double) money) {
    final l10n = context.l10n;
    return _card(
      key: const ValueKey('z-report-repayments'),
      title: l10n.xReportRepayments,
      note: l10n.xReportRepaymentsNote,
      children: [
        _row(l10n.xReportCashRepayments, money(p.cashRepayments), key: 'zr-repay-cash'),
        _row(l10n.xReportNonCashRepayments, money(p.nonCashRepayments), key: 'zr-repay-noncash'),
        if (p.byMethod.isNotEmpty) const Divider(),
        ..._methodRows(p.byMethod, money, 'zr-repay'),
        const Divider(),
        _row(l10n.xReportTotalRepayments, money(p.totalRepayments), key: 'zr-repay-total', strong: true),
      ],
    );
  }

  /// Frozen at the cashier's count - labelled so it can never be read as the current state.
  Widget _openItemsCard(BuildContext context, ZReportOpenItems o, String Function(double) money) {
    final l10n = context.l10n;
    return _card(
      key: const ValueKey('z-report-open-items'),
      title: l10n.zReportOpenItems,
      note: l10n.zReportOpenItemsNote,
      children: [
        _row(l10n.zReportHeldTickets, o.heldTickets.toString(), key: 'zr-held'),
        _row(l10n.zReportInProgress, o.inProgressTickets.toString(), key: 'zr-in-progress'),
        _row(l10n.zReportOutstandingCredit, money(o.outstandingCredit), key: 'zr-outstanding-credit'),
      ],
    );
  }

  Widget _card({Key? key, required String title, String? note, required List<Widget> children}) {
    return Card(
      key: key,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: PosTheme.dividerColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(note, style: const TextStyle(fontSize: 12, color: PosTheme.textSecondary)),
              ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value, {String? key, bool strong = false}) {
    final style = TextStyle(fontSize: strong ? 16 : 14, fontWeight: strong ? FontWeight.w700 : FontWeight.w400);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: style)),
          const SizedBox(width: 12),
          Flexible(child: Text(value, key: key == null ? null : ValueKey(key), textAlign: TextAlign.end, style: style)),
        ],
      ),
    );
  }
}
