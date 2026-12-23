import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/models/daily_report_model.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../pos/services/print_service.dart';
import '../../pos/services/printing/daily_report_print_document.dart';
import '../../pos/services/settings_service.dart';
import '../../../core/providers/currency_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../providers/daily_report_provider.dart';
import '../services/daily_report_export_service.dart';
import '../widgets/report_skeleton.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/utils/reports_access.dart';

/// The Daily Report: ONE business day (not the X Report - the current shift - and not a Z Report - one finalized shift).
///
/// Display only. Every figure is the server's value from `GET /api/reports/daily`; the screen adds, subtracts and
/// derives nothing. Refunds keep the server's sign, `creditReturns.cashRefunded` is shown as "included in Refunds" and
/// never added to anything, and the shift drawer counts (reconciliation) are kept apart from the day's totals.
class DailyReportScreen extends ConsumerStatefulWidget {
  const DailyReportScreen({super.key});

  @override
  ConsumerState<DailyReportScreen> createState() => _DailyReportScreenState();
}

class _DailyReportScreenState extends ConsumerState<DailyReportScreen> {
  /// True while a print job runs: both print buttons are off, so one tap is one job.
  bool _printing = false;

  /// Prints the report the screen is showing - the very object in [dailyReportProvider], never a second query.
  /// Printing is output only: a failure leaves the report, its filters and every ledger exactly as they were.
  Future<void> _print({required bool thermal}) async {
    final report = ref.read(dailyReportProvider).report;
    if (report == null || _printing) return;
    setState(() => _printing = true);
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final printer = ref.read(printServiceProvider);
      if (thermal) {
        await printer.printDailyReportThermal(context, report);
      } else {
        await printer.printDailyReportA4(context, report);
      }
      messenger.showSnackBar(SnackBar(content: Text(l10n.printerPrintSuccess)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.xReportPrintFailed(e.toString()))));
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  /// True while an export runs; both export buttons are off, so one tap is one file.
  bool _exporting = false;

  /// Exports the report the screen is showing (never a second query). Exporting is output only: a failure leaves the
  /// report, its filters and every ledger exactly as they were, and a retry is safe.
  Future<void> _export({required bool pdf, bool excel = false}) async {
    final report = ref.read(dailyReportProvider).report;
    if (report == null || _exporting) return;
    setState(() => _exporting = true);
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final labels = DailyReportPrintLabels.fromL10n(l10n);
    final currency = ref.read(currencyCodeProvider).valueOrNull ?? 'KHR';
    try {
      final exporter = ref.read(dailyReportExportServiceProvider);
      if (pdf) {
        final done = await exporter.exportPdf(report, labels, currency: currency, businessName: await _businessName());
        messenger.showSnackBar(SnackBar(content: Text(done ? l10n.dailyReportExportPdfDone : l10n.dailyReportExportNotCompleted)));
      } else if (excel) {
        final path = await exporter.exportExcel(report, l10n, currency: currency);
        messenger.showSnackBar(SnackBar(content: Text(l10n.dailyReportExportSaved(path))));
      } else {
        final path = await exporter.exportCsv(report, labels, currency: currency);
        messenger.showSnackBar(SnackBar(content: Text(l10n.dailyReportExportSaved(path))));
      }
    } on UnsupportedError {
      messenger.showSnackBar(SnackBar(content: Text(l10n.dailyReportExportUnsupported)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.dailyReportExportFailed(e.toString()))));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  /// The store name for the PDF header; the plain brand name is used when settings cannot be read.
  Future<String?> _businessName() async {
    try {
      final company = await ref.read(settingsServiceProvider).getCompanyProfile();
      final name = company['businessName'];
      return name is String && name.trim().isNotEmpty ? name : null;
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) ref.read(dailyReportProvider.notifier).load();
    });
  }

  Future<void> _pickDate() async {
    final notifier = ref.read(dailyReportProvider.notifier);
    final current = DateTime.tryParse(ref.read(dailyReportProvider).filters.date) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked == null) return;
    final ds =
        '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    await notifier.setDate(ds);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dailyReportProvider);
    final l10n = context.l10n;
    // The store comes from the shell store bar (top management): another store, or "All stores", starts the report over for that scope.
    final canSwitch = ref.watch(canSwitchStoreProvider);
    void storeChanged(Object? prev, Object? next) {
      if (prev != next) ref.read(dailyReportProvider.notifier).storeChanged();
    }

    if (canSwitch) {
      ref.listen<int?>(activeStoreIdProvider, storeChanged);
      ref.listen<bool>(storeContextProvider.select((c) => c.allStores), storeChanged);
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.reportsHubDailyReportTitle),
        backgroundColor: PosTheme.primaryGreen,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            key: const ValueKey('daily-report-pick-date'),
            icon: const Icon(Icons.calendar_today),
            tooltip: l10n.dailyReportPickDate,
            onPressed: _pickDate,
          ),
          IconButton(
            key: const ValueKey('daily-report-refresh'),
            icon: const Icon(Icons.refresh),
            tooltip: l10n.commonRefresh,
            onPressed: state.loading ? null : () => ref.read(dailyReportProvider.notifier).load(keepReport: true),
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1400),
          child: ListView(
            key: const ValueKey('daily-report-list'),
            padding: const EdgeInsets.all(16),
            children: [
              _header(context, state),
              const SizedBox(height: 12),
              _filterBar(context, state),
              if (state.report != null) _printBar(context, state),
              const SizedBox(height: 12),
              ..._body(context, state),
            ],
          ),
        ),
      ),
    );
  }

  // ── header and filters ─────────────────────────────────────────────────────────────────────────────────────

  Widget _header(BuildContext context, DailyReportState state) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.reportsHubDailyReportTitle, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(l10n.dailyReportBusinessDay(state.filters.date),
            key: const ValueKey('daily-report-business-day'),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: PosTheme.textSecondary)),
        const SizedBox(height: 2),
        Text(l10n.dailyReportLiveNote, style: const TextStyle(fontSize: 12, color: PosTheme.textHint)),
      ],
    );
  }

  Widget _filterBar(BuildContext context, DailyReportState state) {
    final l10n = context.l10n;
    final n = ref.read(dailyReportProvider.notifier);
    final f = state.filters;
    final registers = state.registers.where((r) => f.storeId == null || r.parentId == f.storeId).toList();
    final registerIdsOfStore = registers.map((r) => r.id).toSet();
    final shifts = state.shifts.where((s) {
      if (f.registerId != null) return s.parentId == f.registerId;
      if (f.storeId != null) return s.parentId == null || registerIdsOfStore.contains(s.parentId);
      return true;
    }).toList();
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          key: const ValueKey('daily-filter-date'),
          onPressed: _pickDate,
          icon: const Icon(Icons.event, size: 18),
          label: Text('${l10n.dailyReportFilterDate}: ${f.date}'),
        ),
        // Top management picks the store with the shell store bar, so the on-screen filter is gone for them. Everyone else has no such bar
        // and keeps this filter exactly as it was.
        if (!ref.watch(canSwitchStoreProvider))
          _dropdown<int?>(
            key: 'daily-filter-store',
            label: l10n.dailyReportFilterStore,
            value: f.storeId,
            allLabel: l10n.dailyReportFilterAll,
            options: [for (final s in state.stores) MapEntry<int?, String>(s.id, s.label)],
            onChanged: n.setStore,
          ),
        _dropdown<int?>(
          key: 'daily-filter-register',
          label: l10n.dailyReportFilterRegister,
          value: f.registerId,
          allLabel: l10n.dailyReportFilterAll,
          options: [for (final r in registers) MapEntry<int?, String>(r.id, r.label)],
          onChanged: n.setRegister,
        ),
        _dropdown<int?>(
          key: 'daily-filter-shift',
          label: l10n.dailyReportFilterShift,
          value: f.shiftId,
          allLabel: l10n.dailyReportFilterAll,
          options: [for (final s in shifts) MapEntry<int?, String>(s.id, s.label)],
          onChanged: n.setShift,
        ),
        _dropdown<String?>(
          key: 'daily-filter-method',
          label: l10n.dailyReportFilterMethod,
          value: f.paymentMethod,
          allLabel: l10n.dailyReportFilterAll,
          options: [
            for (final m in {...state.methods, if (f.paymentMethod != null) f.paymentMethod!}) MapEntry<String?, String>(m, m)
          ],
          onChanged: n.setPaymentMethod,
        ),
      ],
    );
  }

  /// Print 80mm / Print A4 - the loaded report to the two renderers. Off while a job runs or a reload is in flight.
  Widget _printBar(BuildContext context, DailyReportState state) {
    final l10n = context.l10n;
    // Print 80 mm / A4 and the CSV / PDF files are exports: REPORTS_DAILY_EXPORT. Without it the bar is not offered.
    if (!ReportsAccess.canExportDaily(ref.watch(currentUserProvider))) return const SizedBox.shrink(key: ValueKey('daily-report-no-export'));
    final busy = _printing || _exporting || state.loading;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        OutlinedButton.icon(
          key: const ValueKey('daily-report-print-80mm'),
          onPressed: busy ? null : () => _print(thermal: true),
          icon: const Icon(Icons.receipt_long),
          label: Text(l10n.xReportPrint80),
        ),
        OutlinedButton.icon(
          key: const ValueKey('daily-report-print-a4'),
          onPressed: busy ? null : () => _print(thermal: false),
          icon: const Icon(Icons.picture_as_pdf),
          label: Text(l10n.xReportPrintA4),
        ),
        // Exporting is separate from printing: it saves a file, it never opens the print dialog.
        OutlinedButton.icon(
          key: const ValueKey('daily-report-export-csv'),
          onPressed: busy ? null : () => _export(pdf: false),
          icon: const Icon(Icons.table_chart_outlined),
          label: Text(l10n.dailyReportExportCsv),
        ),
        OutlinedButton.icon(
          key: const ValueKey('daily-report-export-excel'),
          onPressed: busy ? null : () => _export(pdf: false, excel: true),
          icon: const Icon(Icons.table_view_outlined),
          label: Text(l10n.commonExportExcel),
        ),
        OutlinedButton.icon(
          key: const ValueKey('daily-report-export-pdf'),
          onPressed: busy ? null : () => _export(pdf: true),
          icon: const Icon(Icons.download),
          label: Text(l10n.dailyReportExportPdf),
        ),
        if (_printing) ...[
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, key: ValueKey('daily-report-printing'))),
          Text(l10n.xReportPrinting),
        ],
        if (_exporting) ...[
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, key: ValueKey('daily-report-exporting'))),
          Text(l10n.dailyReportExporting),
        ],
      ]),
    );
  }

  Widget _dropdown<T>({
    required String key,
    required String label,
    required T? value,
    required String allLabel,
    required List<MapEntry<T?, String>> options,
    required void Function(T?) onChanged,
  }) {
    final known = options.any((o) => o.key == value);
    return SizedBox(
      width: 200,
      child: InputDecorator(
        decoration: InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder()),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T?>(
            key: ValueKey(key),
            isDense: true,
            isExpanded: true,
            value: known ? value : null,
            items: [
              DropdownMenuItem<T?>(value: null, child: Text(allLabel)),
              for (final o in options) DropdownMenuItem<T?>(value: o.key, child: Text(o.value, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }

  // ── body states ────────────────────────────────────────────────────────────────────────────────────────────

  List<Widget> _body(BuildContext context, DailyReportState state) {
    final l10n = context.l10n;
    final report = state.report;
    if (report == null) {
      if (state.failure != null) return [_failureView(context, state)];
      return [
        KeyedSubtree(
          key: const ValueKey('daily-report-loading'),
          child: Column(children: [
            Text(l10n.dailyReportLoading, style: const TextStyle(color: PosTheme.textHint)),
            const SizedBox(height: 8),
            const SizedBox(height: 360, child: ReportSkeletonBody()),
          ]),
        ),
      ];
    }
    final cur = watchCurrency(ref);
    String money(double v) => formatAmount(v, cur);
    final empty = _hasNoActivity(report);
    return [
      if (state.loading)
        const Padding(padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator(key: ValueKey('daily-report-refreshing'))),
      if (empty)
        Container(
          key: const ValueKey('daily-report-empty'),
          padding: const EdgeInsets.all(32),
          alignment: Alignment.center,
          child: Column(children: [
            const Icon(Icons.inbox_outlined, size: 48, color: PosTheme.textHint),
            const SizedBox(height: 8),
            Text(l10n.dailyReportEmpty, style: const TextStyle(fontSize: 15)),
          ]),
        )
      else
        ..._content(context, state, report, money),
      if (report.unassigned != null && _unassignedHasData(report.unassigned!)) _unassignedCard(context, report.unassigned!, money),
    ];
  }

  Widget _failureView(BuildContext context, DailyReportState state) {
    final l10n = context.l10n;
    final text = switch (state.failure) {
      DailyReportFailure.permissionDenied => l10n.dailyReportPermissionDenied,
      DailyReportFailure.malformed => l10n.dailyReportMalformed,
      _ => l10n.dailyReportLoadFailed,
    };
    return Center(
      key: ValueKey('daily-report-failure-${state.failure!.name}'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.error_outline, size: 48, color: PosTheme.errorRed),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          ElevatedButton(
            key: const ValueKey('daily-report-retry'),
            onPressed: state.loading ? null : () => ref.read(dailyReportProvider.notifier).load(),
            child: Text(l10n.commonRetry),
          ),
        ]),
      ),
    );
  }

  /// True when the server reported nothing at all for the day: no sales, no money, no shifts. A display decision only.
  bool _hasNoActivity(DailyReport r) {
    final unassigned = r.unassigned;
    return _totalsEmpty(r.totals) && r.stores.isEmpty && (unassigned == null || unassigned.shifts.isEmpty);
  }

  bool _totalsEmpty(DailyTotals t) {
    final s = t.sales;
    final cr = t.creditReturns;
    final cm = t.cashMovement;
    return (s == null || (s.salesCount == 0 && s.totalSales == 0)) &&
        (t.payments == null || (t.payments!.byMethod.isEmpty && t.payments!.total == 0)) &&
        (t.refunds == null || (t.refunds!.byMethod.isEmpty && t.refunds!.total == 0)) &&
        (t.repayments == null || (t.repayments!.byMethod.isEmpty && t.repayments!.total == 0)) &&
        (cr == null || cr.count == 0) &&
        (cm == null || (cm.netMovement == 0 && cm.saleCash == 0 && cm.cashIn == 0 && cm.paidIn == 0 && cm.cashOut == 0 && cm.paidOut == 0 && cm.cashRepayments == 0 && cm.cashRefunds == 0));
  }

  bool _unassignedHasData(DailyUnassigned u) => u.shifts.isNotEmpty || (u.totals != null && !_totalsEmpty(u.totals!));

  // ── content ────────────────────────────────────────────────────────────────────────────────────────────────

  List<Widget> _content(BuildContext context, DailyReportState state, DailyReport r, String Function(double) money) {
    final l10n = context.l10n;
    final t = r.totals;
    final sem = r.filterSemantics;
    return [
      _summaryCards(context, t, money),
      const SizedBox(height: 16),
      LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= 1000 ? 2 : 1;
        final w = (c.maxWidth - 16 * (cols - 1)) / cols;
        Widget cell(Widget child) => SizedBox(width: w, child: child);
        return Wrap(spacing: 16, runSpacing: 16, crossAxisAlignment: WrapCrossAlignment.start, children: [
          if (t.sales != null) cell(_salesCard(context, t.sales!, sem, money)),
          if (t.payments != null) cell(_methodCard(context, 'daily-payments', l10n.dailyReportPayments, null, t.payments!, money, sem?['payments'])),
          if (t.refunds != null) cell(_methodCard(context, 'daily-refunds', l10n.dailyReportRefunds, l10n.dailyReportRefundsHint, t.refunds!, money, sem?['refunds'])),
          if (t.repayments != null)
            cell(_methodCard(context, 'daily-repayments', l10n.dailyReportRepayments, l10n.dailyReportRepaymentsHint, t.repayments!, money, sem?['repayments'])),
          if (t.cashMovement != null) cell(_cashCard(context, t.cashMovement!, sem?['cashMovement'], money)),
          if (t.creditReturns != null) cell(_creditReturnsCard(context, t.creditReturns!, sem?['creditReturns'], money)),
          if ((t.sales?.lateCompletionCount ?? 0) > 0) cell(_lateCard(context, t.sales!, money)),
        ]);
      }),
      if (r.stores.isNotEmpty) ...[
        const SizedBox(height: 20),
        Text(l10n.dailyReportShifts, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        for (final s in r.stores) _storeBlock(context, s, money),
      ],
    ];
  }

  Widget _summaryCards(BuildContext context, DailyTotals t, String Function(double) money) {
    final l10n = context.l10n;
    Widget tile(String key, String label, double? v, {String? hint}) => _SummaryTile(
          key: ValueKey(key),
          label: label,
          value: v == null ? '-' : money(v),
          hint: hint,
        );
    return Wrap(spacing: 12, runSpacing: 12, children: [
      tile('daily-summary-sales', l10n.dailyReportTotalSales, t.sales?.totalSales),
      tile('daily-summary-payments', l10n.dailyReportPayments, t.payments?.total),
      tile('daily-summary-refunds', l10n.dailyReportRefunds, t.refunds?.total, hint: l10n.dailyReportRefundsHint),
      tile('daily-summary-repayments', l10n.dailyReportRepayments, t.repayments?.total),
      tile('daily-summary-cash', l10n.dailyReportCashMovement, t.cashMovement?.netMovement),
    ]);
  }

  Widget _salesCard(BuildContext context, DailySalesTotals s, Map<String, String>? sem, String Function(double) money) {
    final l10n = context.l10n;
    return _Section(
      key: const ValueKey('daily-sales'),
      title: l10n.dailyReportSalesSection,
      note: sem?['sales'] == 'NOT_ATTRIBUTABLE' ? l10n.dailyReportSalesNotFiltered : null,
      noteKey: 'daily-sales-not-filtered',
      children: [
        _Row(l10n.dailyReportSalesCount, s.salesCount.toString()),
        _Row(l10n.dailyReportGrossSales, money(s.subtotal)),
        _Row(l10n.dailyReportDiscounts, money(s.discounts)),
        if (s.charges != 0) _Row(l10n.dailyReportCharges, money(s.charges)),
        _Row(l10n.dailyReportTax, money(s.tax)),
        _Row(l10n.dailyReportBeforeTax, money(s.salesBeforeTax)),
        const Divider(height: 16),
        _Row(l10n.dailyReportTotalSales, money(s.totalSales), bold: true, valueKey: 'daily-sales-total'),
        if (s.creditSalesCount > 0) _Row('${l10n.dailyReportCreditSales} (${s.creditSalesCount})', money(s.creditSales)),
      ],
    );
  }

  Widget _methodCard(BuildContext context, String key, String title, String? hint, DailyMoneySection m,
      String Function(double) money, String? semantic) {
    final l10n = context.l10n;
    return _Section(
      key: ValueKey(key),
      title: title,
      note: hint,
      children: [
        if (m.byMethod.isEmpty) Text(l10n.dailyReportNoneRecorded, style: const TextStyle(color: PosTheme.textHint)),
        for (final x in m.byMethod) _Row('${x.method} (${x.count})', money(x.total), valueKey: '$key-${x.method}'),
        if (m.byMethod.isNotEmpty) ...[
          const Divider(height: 16),
          _Row(l10n.dailyReportCash, money(m.cash)),
          _Row(l10n.dailyReportNonCash, money(m.nonCash)),
          _Row(l10n.dailyReportTotal, money(m.total), bold: true, valueKey: '$key-total'),
        ],
      ],
    );
  }

  Widget _cashCard(BuildContext context, DailyCashMovement c, String? semantic, String Function(double) money) {
    final l10n = context.l10n;
    final note = switch (semantic) {
      'PAYMENT_EVENTS_ONLY' => l10n.dailyReportCashMovementPaymentOnly,
      'EMPTY_FOR_METHOD' => l10n.dailyReportCashMovementEmpty,
      _ => null,
    };
    return _Section(
      key: const ValueKey('daily-cash'),
      title: l10n.dailyReportCashMovement,
      note: note,
      children: [
        _Row(l10n.dailyReportSaleCash, money(c.saleCash)),
        _Row(l10n.dailyReportCashRepayments, money(c.cashRepayments)),
        _Row(l10n.dailyReportCashRefunds, money(c.cashRefunds)),
        _Row(l10n.dailyReportCashIn, money(c.cashIn)),
        _Row(l10n.dailyReportPaidIn, money(c.paidIn)),
        _Row(l10n.dailyReportCashOut, money(c.cashOut)),
        _Row(l10n.dailyReportPaidOut, money(c.paidOut)),
        const Divider(height: 16),
        _Row(l10n.dailyReportNetMovement, money(c.netMovement), bold: true, valueKey: 'daily-cash-net'),
      ],
    );
  }

  String _sourceLabel(BuildContext context, String source) {
    final l10n = context.l10n;
    switch (source) {
      case 'LIVE':
        return l10n.dailyReportSourceLive;
      case 'BACKFILL_AUDIT':
        return l10n.dailyReportSourceAudit;
      case 'BACKFILL_UNDATED':
        return l10n.dailyReportSourceUndated;
      default:
        return l10n.dailyReportSourceOther(source);
    }
  }

  String _precisionLabel(BuildContext context, String p) {
    final l10n = context.l10n;
    switch (p) {
      case 'EXACT':
        return l10n.dailyReportPrecisionExact;
      case 'SALE_DAY_FALLBACK':
        return l10n.dailyReportPrecisionFallback;
      default:
        return l10n.dailyReportPrecisionUnknown;
    }
  }

  Widget _creditReturnsCard(BuildContext context, DailyCreditReturns c, String? semantic, String Function(double) money) {
    final l10n = context.l10n;
    return _Section(
      key: const ValueKey('daily-credit-returns'),
      title: l10n.dailyReportCreditReturns,
      note: semantic == 'NOT_ATTRIBUTABLE' ? l10n.dailyReportCreditReturnsNotFiltered : null,
      noteKey: 'daily-credit-returns-not-filtered',
      children: [
        _Row('${l10n.dailyReportReturned} (${c.count})', money(c.returnedAmount), valueKey: 'daily-cr-returned'),
        _Row(l10n.dailyReportReturnedTax, money(c.returnedTax)),
        _Row(l10n.dailyReportCashRefunded, money(c.cashRefunded), valueKey: 'daily-cr-cash-refunded'),
        // The server says this money is already in Refunds: say so, never present it as a further outflow.
        if (c.includedInRefunds == true && c.additionalCashOutflow != true)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 4),
            child: Text(l10n.dailyReportIncludedInRefunds,
                key: const ValueKey('daily-cr-included'),
                style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: PosTheme.textSecondary)),
          ),
        for (final s in c.bySource) ...[
          const Divider(height: 16),
          Text('${_sourceLabel(context, s.source)} (${s.count})',
              key: ValueKey('daily-cr-source-${s.source}'), style: const TextStyle(fontWeight: FontWeight.w600)),
          Text(_precisionLabel(context, s.datePrecision),
              key: ValueKey('daily-cr-precision-${s.source}'),
              style: const TextStyle(fontSize: 12, color: PosTheme.textSecondary)),
          _Row(l10n.dailyReportReturned, money(s.returnedAmount)),
        ],
      ],
    );
  }

  Widget _lateCard(BuildContext context, DailySalesTotals s, String Function(double) money) {
    final l10n = context.l10n;
    return _Section(
      key: const ValueKey('daily-late'),
      title: l10n.dailyReportLateCompletions,
      note: l10n.dailyReportLateHint,
      children: [
        _Row(l10n.dailyReportLateCount(s.lateCompletionCount), money(s.lateCompletionTotal)),
      ],
    );
  }

  Widget _unassignedCard(BuildContext context, DailyUnassigned u, String Function(double) money) {
    final l10n = context.l10n;
    final outside = u.scope == 'OUTSIDE_SELECTED_SCOPE';
    final t = u.totals;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: _Section(
        key: ValueKey('daily-unassigned-${u.scope}'),
        title: l10n.dailyReportUnassigned,
        note: outside ? l10n.dailyReportUnassignedOutside : l10n.dailyReportUnassignedIncluded,
        children: [
          if (t?.sales != null) _Row(l10n.dailyReportTotalSales, money(t!.sales!.totalSales)),
          if (t?.payments != null) _Row(l10n.dailyReportPayments, money(t!.payments!.total)),
          if (t?.refunds != null) _Row(l10n.dailyReportRefunds, money(t!.refunds!.total)),
          if (t?.repayments != null) _Row(l10n.dailyReportRepayments, money(t!.repayments!.total)),
          if (t?.creditReturns != null && t!.creditReturns!.count > 0)
            _Row('${l10n.dailyReportCreditReturns} (${t.creditReturns!.count})', money(t.creditReturns!.returnedAmount)),
          for (final s in u.shifts) _shiftTile(context, s, money),
        ],
      ),
    );
  }

  // ── stores / registers / shifts ────────────────────────────────────────────────────────────────────────────

  Widget _storeBlock(BuildContext context, DailyStoreNode s, String Function(double) money) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(s.storeName ?? '#${s.storeId}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
        for (final r in s.registers) ...[
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 8),
            child: Text('${l10n.dailyReportFilterRegister}: ${r.label}',
                style: const TextStyle(fontWeight: FontWeight.w600, color: PosTheme.textSecondary)),
          ),
          for (final sh in r.shifts) _shiftTile(context, sh, money),
        ],
        if (s.shiftsWithoutRegister.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 8),
            child: Text(l10n.dailyReportShiftsNoRegister,
                style: const TextStyle(fontWeight: FontWeight.w600, color: PosTheme.textSecondary)),
          ),
          for (final sh in s.shiftsWithoutRegister) _shiftTile(context, sh, money),
        ],
      ]),
    );
  }

  String _becauseLabel(BuildContext context, String reason) {
    final l10n = context.l10n;
    switch (reason) {
      case 'ACTIVITY':
        return l10n.dailyReportAppearsActivity;
      case 'OPENED':
        return l10n.dailyReportAppearsOpened;
      case 'CLOSED':
        return l10n.dailyReportAppearsClosed;
      case 'APPROVED':
        return l10n.dailyReportAppearsApproved;
      case 'COUNTED':
        return l10n.dailyReportAppearsCounted;
      default:
        return reason;
    }
  }

  String _dateTime(DateTime t) => '${formatReceiptDate(t)} ${formatReceiptTime(t)}';

  Widget _shiftTile(BuildContext context, DailyShiftNode s, String Function(double) money) {
    final l10n = context.l10n;
    final t = s.totals;
    return Card(
      key: ValueKey('daily-shift-${s.shiftId}'),
      elevation: 0,
      margin: const EdgeInsets.only(top: 8, left: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: PosTheme.dividerColor)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(l10n.dailyReportShiftTitle(s.shiftId.toString()), style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(width: 8),
            if (s.status != null) Text(s.status!, style: const TextStyle(fontSize: 12, color: PosTheme.textSecondary)),
            const Spacer(),
            if ((s.openedBy ?? '').isNotEmpty)
              Text(l10n.dailyReportOpenedBy(s.openedBy!), style: const TextStyle(fontSize: 12, color: PosTheme.textSecondary)),
          ]),
          const SizedBox(height: 6),
          // Why the shift is on this date, and whether its figures are this date's slice (the server decides, not the UI).
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final b in s.appearsBecause) _Chip(_becauseLabel(context, b)),
            if (s.spansDates) _Chip(l10n.dailyReportSpansDates, key: ValueKey('daily-shift-spans-${s.shiftId}')),
            if (s.dateSlice) _Chip(l10n.dailyReportDateSlice, key: ValueKey('daily-shift-slice-${s.shiftId}')),
          ]),
          if (t != null) ...[
            const SizedBox(height: 6),
            if (t.sales != null) _Row(l10n.dailyReportTotalSales, money(t.sales!.totalSales)),
            if (t.payments != null) _Row(l10n.dailyReportPayments, money(t.payments!.total)),
            if (t.refunds != null) _Row(l10n.dailyReportRefunds, money(t.refunds!.total)),
            if (t.repayments != null) _Row(l10n.dailyReportRepayments, money(t.repayments!.total)),
            if (t.cashMovement != null) _Row(l10n.dailyReportCashMovement, money(t.cashMovement!.netMovement)),
            if ((t.sales?.lateCompletionCount ?? 0) > 0)
              _Row('${l10n.dailyReportLateCompletions} (${l10n.dailyReportLateCount(t.sales!.lateCompletionCount)})',
                  money(t.sales!.lateCompletionTotal)),
          ],
          if (s.reconciliation != null) _reconciliation(context, s, s.reconciliation!, money),
        ]),
      ),
    );
  }

  /// Drawer count facts of one shift - visibly separate from the business totals above, never summed with them.
  Widget _reconciliation(BuildContext context, DailyShiftNode s, DailyReconciliation r, String Function(double) money) {
    final l10n = context.l10n;
    final basis = switch (r.source) {
      'LIVE' => l10n.dailyReportReconLive,
      'PENDING_SNAPSHOT' => l10n.dailyReportReconPending,
      'Z_FINAL' => l10n.dailyReportReconFinal,
      'STORED_SHIFT' => l10n.dailyReportReconStored,
      final other => other ?? '',
    };
    return Container(
      key: ValueKey('daily-recon-${s.shiftId}'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: PosTheme.textHint.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: PosTheme.dividerColor),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(l10n.dailyReportReconciliation, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
        Text('${l10n.dailyReportReconciliationHint}  $basis', style: const TextStyle(fontSize: 11, color: PosTheme.textSecondary)),
        const SizedBox(height: 4),
        if (r.openingCash != null) _Row(l10n.dailyReportOpeningCash, money(r.openingCash!)),
        if (r.expectedCash != null) _Row(l10n.dailyReportExpectedCash, money(r.expectedCash!)),
        if (r.countedCash != null) _Row(l10n.dailyReportCountedCash, money(r.countedCash!)),
        if (r.variance != null) _Row(l10n.dailyReportVariance, money(r.variance!)),
        if (r.countedAt != null) _Row(l10n.dailyReportCountedAt, _dateTime(r.countedAt!)),
        if ((r.zReportNumber ?? '').isNotEmpty) _Row(l10n.dailyReportZReport, r.zReportNumber!),
      ]),
    );
  }
}

// ── small presentation widgets ──────────────────────────────────────────────────────────────────────────────

class _SummaryTile extends StatelessWidget {
  const _SummaryTile({super.key, required this.label, required this.value, this.hint});
  final String label;
  final String value;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 220,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PosTheme.dividerColor),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 12, color: PosTheme.textSecondary)),
        const SizedBox(height: 4),
        Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        if (hint != null) Text(hint!, style: const TextStyle(fontSize: 11, color: PosTheme.textHint)),
      ]),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({super.key, required this.title, required this.children, this.note, this.noteKey});
  final String title;
  final String? note;
  final String? noteKey;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PosTheme.dividerColor),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(note!,
                key: noteKey == null ? null : ValueKey(noteKey!),
                style: const TextStyle(fontSize: 12, color: PosTheme.warningAmber, fontWeight: FontWeight.w600)),
          ),
        const SizedBox(height: 8),
        ...children,
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value, {this.bold = false, this.valueKey});
  final String label;
  final String value;
  final bool bold;
  final String? valueKey;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Expanded(child: Text(label, style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.w700 : FontWeight.w400))),
        const SizedBox(width: 8),
        Text(value,
            key: valueKey == null ? null : ValueKey(valueKey!),
            style: TextStyle(fontSize: 14, fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
      ]),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: PosTheme.primaryGreen.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: const TextStyle(fontSize: 11)),
      );
}
