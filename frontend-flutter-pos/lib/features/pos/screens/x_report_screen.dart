import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/models/x_report_model.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../reports/services/report_excel_export_service.dart';
import '../../reports/widgets/report_skeleton.dart';
import '../providers/x_report_provider.dart';
import '../services/print_service.dart';

/// The X Report: a READ-ONLY snapshot of the current shift on this register.
///
/// It only ever calls `GET /api/shifts/x-report/current` (through [xReportProvider]); there is no close, approve,
/// refund, payment or cash-event action here. Every figure shown is the server's - the screen does no arithmetic.
class XReportScreen extends ConsumerStatefulWidget {
  const XReportScreen({super.key});

  @override
  ConsumerState<XReportScreen> createState() => _XReportScreenState();
}

class _XReportScreenState extends ConsumerState<XReportScreen> {
  /// True while a print job is running: both print buttons are off, so one tap is one job.
  bool _printing = false;

  /// Prints the report the screen is showing - the very object in [xReportProvider], never a second fetch. Printing
  /// is output only: it changes nothing about the shift or the report, and a failure leaves the report on screen.
  Future<void> _print({required bool thermal}) async {
    final report = ref.read(xReportProvider).report;
    if (report == null || _printing) return;
    setState(() => _printing = true);
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final printer = ref.read(printServiceProvider);
      if (thermal) {
        await printer.printXReportThermal(context, report);
      } else {
        await printer.printXReportA4(context, report);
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
      if (mounted) ref.read(xReportProvider.notifier).load();
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(storeContextProvider.select((c) => c.epoch), (_, __) {
      Future.microtask(() {
        if (mounted) ref.read(xReportProvider.notifier).load();
      });
    });
    final state = ref.watch(xReportProvider);
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.xReportTitle),
        backgroundColor: PosTheme.primaryGreen,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            key: const ValueKey('x-report-refresh'),
            icon: const Icon(Icons.refresh),
            tooltip: l10n.commonRefresh,
            // One request at a time: the button is off while one is running.
            onPressed: state.loading ? null : () => ref.read(xReportProvider.notifier).load(),
          ),
        ],
      ),
      body: _body(context, state),
    );
  }

  Widget _body(BuildContext context, XReportState state) {
    final report = state.report;
    if (report == null) {
      if (state.failure != null) return _failureView(context, state);
      return const KeyedSubtree(key: ValueKey('x-report-loading'), child: ReportSkeletonBody());
    }
    return _content(context, state, report);
  }

  String _failureText(BuildContext context, XReportState state) {
    final l10n = context.l10n;
    switch (state.failure) {
      case XReportFailure.noActiveShift:
        return l10n.xReportNoActiveShift;
      case XReportFailure.permissionDenied:
        return l10n.xReportPermissionDenied;
      case XReportFailure.malformed:
        return l10n.xReportMalformed;
      case XReportFailure.other:
      case null:
        return l10n.xReportLoadFailed(state.failureDetail ?? '');
    }
  }

  /// No report to show: say why, with a retry. Never an empty report of zeros.
  Widget _failureView(BuildContext context, XReportState state) {
    return Center(
      key: ValueKey('x-report-failure-${state.failure!.name}'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              state.failure == XReportFailure.noActiveShift ? Icons.lock_clock : Icons.error_outline,
              size: 48,
              color: state.failure == XReportFailure.noActiveShift ? PosTheme.warningAmber : PosTheme.errorRed,
            ),
            const SizedBox(height: 12),
            Text(_failureText(context, state), textAlign: TextAlign.center),
            const SizedBox(height: 16),
            ElevatedButton(
              key: const ValueKey('x-report-retry'),
              onPressed: state.loading ? null : () => ref.read(xReportProvider.notifier).load(),
              child: Text(context.l10n.commonRetry),
            ),
          ],
        ),
      ),
    );
  }

  Widget _content(BuildContext context, XReportState state, XReport r) {
    final l10n = context.l10n;
    final cur = watchCurrency(ref);
    String money(double v) => formatAmount(v, cur);
    return ListView(
      key: const ValueKey('x-report-content'),
      padding: const EdgeInsets.all(16),
      children: [
        if (state.loading) const Padding(padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator(key: ValueKey('x-report-refreshing'))),
        if (state.failure != null)
          Container(
            key: const ValueKey('x-report-refresh-failed'),
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: PosTheme.errorRed.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: PosTheme.errorRed),
            ),
            child: Text('${_failureText(context, state)}\n${l10n.xReportShowingPrevious}'),
          ),
        _readOnlyBanner(context),
        const SizedBox(height: 12),
        _printBar(context, state),
        _shiftCard(context, r),
        _cashDrawerCard(context, r.cashDrawer, money),
        _salesCard(context, r.sales, money),
        _paymentsCard(context, r.payments, money),
        _refundsCard(context, r.refunds, money),
        _repaymentsCard(context, r.repayments, money),
      ],
    );
  }

  Widget _readOnlyBanner(BuildContext context) {
    final l10n = context.l10n;
    return Container(
      key: const ValueKey('x-report-read-only'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: PosTheme.primaryGreen.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(color: PosTheme.primaryGreen, borderRadius: BorderRadius.circular(6)),
            child: Text(l10n.xReportReadOnlyBadge,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(l10n.xReportReadOnlyNote, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }

  Future<void> _exportExcel() async {
    final report = ref.read(xReportProvider).report;
    if (report == null) return;
    final wb = PosReportExcelBuilder.xReport(
      l10n: context.l10n,
      report: report,
      currency: readCurrency(ref),
    );
    await saveExcelWorkbook(
      context: context,
      ref: ref,
      filename: 'x_report_shift_${report.shift.shiftId}.xlsx',
      workbook: wb,
    );
  }

  /// Print 80mm / Print A4 - the same snapshot to two renderers. Off while a job runs or a refresh is in flight.
  Widget _printBar(BuildContext context, XReportState state) {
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
            key: const ValueKey('x-report-print-80mm'),
            onPressed: busy ? null : () => _print(thermal: true),
            icon: const Icon(Icons.receipt_long),
            label: Text(l10n.xReportPrint80),
          ),
          OutlinedButton.icon(
            key: const ValueKey('x-report-print-a4'),
            onPressed: busy ? null : () => _print(thermal: false),
            icon: const Icon(Icons.picture_as_pdf),
            label: Text(l10n.xReportPrintA4),
          ),
          OutlinedButton.icon(
            key: const ValueKey('x-report-export-excel'),
            onPressed: busy ? null : _exportExcel,
            icon: const Icon(Icons.table_view_outlined),
            label: Text(l10n.commonExportExcel),
          ),
          if (_printing) ...[
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, key: ValueKey('x-report-printing'))),
            Text(l10n.xReportPrinting),
          ],
        ],
      ),
    );
  }

  String _statusLabel(BuildContext context, String status) {
    final l10n = context.l10n;
    switch (status.toUpperCase()) {
      case 'OPEN':
        return l10n.xReportStatusOpen;
      case 'PENDING_APPROVAL':
        return l10n.xReportStatusPending;
      case 'CLOSED':
        return l10n.xReportStatusClosed;
      default:
        return status;
    }
  }

  String _dateTime(DateTime t) => '${formatReceiptDate(t)} ${formatReceiptTime(t)}';

  Widget _shiftCard(BuildContext context, XReport r) {
    final l10n = context.l10n;
    final s = r.shift;
    final register = [s.registerCode, s.registerName].where((e) => e != null && e.isNotEmpty).join(' · ');
    return _card(
      key: const ValueKey('x-report-shift'),
      title: l10n.xReportShiftNumber(s.shiftId.toString()),
      children: [
        if ((s.storeName ?? '').isNotEmpty) _row(l10n.xReportStore, s.storeName!),
        if (register.isNotEmpty) _row(l10n.xReportRegister, register),
        if ((s.openedBy ?? '').isNotEmpty) _row(l10n.xReportCashier, s.openedBy!),
        if (s.openedAt != null) _row(l10n.xReportOpenedAt, _dateTime(s.openedAt!)),
        _row(l10n.xReportStatus, _statusLabel(context, s.status), key: 'x-report-status'),
        if (r.generatedAt != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(l10n.xReportUpdatedAt(_dateTime(r.generatedAt!)),
                style: TextStyle(fontSize: 12, color: PosTheme.textSecondaryOf(context))),
          ),
      ],
    );
  }

  Widget _cashDrawerCard(BuildContext context, XReportCashDrawer d, String Function(double) money) {
    final l10n = context.l10n;
    return _card(
      key: const ValueKey('x-report-cash-drawer'),
      title: l10n.xReportCashDrawer,
      children: [
        _row(l10n.xReportOpeningCash, money(d.openingCash), key: 'xr-opening'),
        _row(l10n.xReportCashSales, money(d.cashSales), key: 'xr-cash-sales'),
        _row(l10n.xReportCashRepayments, money(d.cashRepayments), key: 'xr-cash-repayments'),
        _row(l10n.xReportCashRefunds, money(d.cashRefunds), key: 'xr-cash-refunds'),
        _row(l10n.xReportCashIn, money(d.cashIn), key: 'xr-cash-in'),
        _row(l10n.xReportPaidIn, money(d.paidIn), key: 'xr-paid-in'),
        _row(l10n.xReportCashOut, money(d.cashOut), key: 'xr-cash-out'),
        _row(l10n.xReportPaidOut, money(d.paidOut), key: 'xr-paid-out'),
        const Divider(),
        // The server's number, shown as is.
        _row(l10n.xReportExpectedCash, money(d.expectedCash), key: 'xr-expected', strong: true),
        if (d.closingCash != null) _row(l10n.xReportCountedCash, money(d.closingCash!), key: 'xr-counted'),
        if (d.variance != null) _row(l10n.xReportVariance, money(d.variance!), key: 'xr-variance'),
      ],
    );
  }

  Widget _salesCard(BuildContext context, XReportSales s, String Function(double) money) {
    final l10n = context.l10n;
    return _card(
      key: const ValueKey('x-report-sales'),
      title: l10n.xReportSales,
      children: [
        _row(l10n.xReportSalesCount, s.salesCount.toString(), key: 'xr-sales-count'),
        _row(l10n.xReportGrossSales, money(s.grossSales), key: 'xr-gross'),
        _row(l10n.xReportDiscounts, money(s.discounts), key: 'xr-discounts'),
        _row(l10n.xReportTax, money(s.tax), key: 'xr-tax'),
        _row(l10n.xReportNetSales, money(s.netSales), key: 'xr-net', strong: true),
        if (s.creditSalesCount > 0)
          _row(l10n.xReportCreditSales(s.creditSalesCount.toString()), money(s.creditSales), key: 'xr-credit-sales'),
        if (s.refundedSalesCount > 0)
          _row(l10n.xReportRefundedSales, s.refundedSalesCount.toString(), key: 'xr-refunded-sales'),
        if (s.creditReturns != 0) _row(l10n.xReportCreditReturns, money(s.creditReturns), key: 'xr-credit-returns'),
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
      key: const ValueKey('x-report-payments'),
      title: l10n.xReportPayments,
      note: l10n.xReportPaymentsNote,
      children: [
        if (p.byMethod.isEmpty) Text(l10n.xReportNoPayments, key: const ValueKey('x-report-no-payments')),
        if (p.byMethod.isNotEmpty) ...[
          _row(l10n.dailyReportCash, money(p.cash), key: 'xr-pay-cash-source'),
          _row(l10n.dailyReportNonCash, money(p.nonCash), key: 'xr-pay-noncash-source'),
          const Divider(),
        ],
        ..._methodRows(p.byMethod, money, 'xr-pay'),
        if (p.byMethod.isNotEmpty) ...[
          const Divider(),
          _row(l10n.xReportTotal, money(p.total), key: 'xr-pay-total', strong: true),
        ],
      ],
    );
  }

  Widget _refundsCard(BuildContext context, XReportRefunds f, String Function(double) money) {
    final l10n = context.l10n;
    return _card(
      key: const ValueKey('x-report-refunds'),
      title: l10n.xReportRefunds,
      note: l10n.xReportRefundsNote,
      children: [
        _row(l10n.xReportCashRefunds, money(f.cashRefunds), key: 'xr-refund-cash'),
        _row(l10n.xReportNonCashRefunds, money(f.nonCashRefunds), key: 'xr-refund-noncash'),
        _row(l10n.xReportTotalRefunds, money(f.totalRefunds), key: 'xr-refund-total', strong: true),
        if (f.byMethod.isNotEmpty) const Divider(),
        ..._methodRows(f.byMethod, money, 'xr-refund'),
      ],
    );
  }

  Widget _repaymentsCard(BuildContext context, XReportRepayments p, String Function(double) money) {
    final l10n = context.l10n;
    return _card(
      key: const ValueKey('x-report-repayments'),
      title: l10n.xReportRepayments,
      note: l10n.xReportRepaymentsNote,
      children: [
        _row(l10n.xReportCashRepayments, money(p.cashRepayments), key: 'xr-repay-cash'),
        _row(l10n.xReportNonCashRepayments, money(p.nonCashRepayments), key: 'xr-repay-noncash'),
        _row(l10n.xReportTotalRepayments, money(p.totalRepayments), key: 'xr-repay-total', strong: true),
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
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, key: key == null ? null : ValueKey(key), style: style),
        ],
      ),
    );
  }
}
