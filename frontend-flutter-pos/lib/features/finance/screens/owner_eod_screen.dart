import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/services/store_scoped_reads.dart';
import '../../../core/utils/api_error_text.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../reports/services/report_excel_export_service.dart';
import '../services/owner_eod_service.dart';
import '../../../core/widgets/dialog_header.dart';

/// The owner's end of day: pick a business day, see the sales / cash / receivables figures for the store selected in the top
/// bar (or every store together under "All stores"), and run the end of day to save them.
///
/// `GET /api/owner/eod` and `POST /api/owner/eod/run` both need PERM_OWNER_REPORT_VIEW; the drawer hides this page without it
/// (DrawerPermissions `owner-eod`) and the server refuses anyway.
class OwnerEodScreen extends ConsumerStatefulWidget {
  const OwnerEodScreen({super.key});

  @override
  ConsumerState<OwnerEodScreen> createState() => _OwnerEodScreenState();
}

class _OwnerEodScreenState extends ConsumerState<OwnerEodScreen> {
  late DateTime _date = _yesterday();
  OwnerEodReport? _report;
  bool _loading = true;
  bool _running = false;
  Object? _error;

  /// Only the newest request may write its result.
  int _requestId = 0;

  static DateTime _yesterday() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day).subtract(const Duration(days: 1));
  }

  /// The store to ask for: always the selected one. The end of day is a store's close, so "All stores" is not offered here (the shell
  /// store bar has no such choice on this page) and is ignored even if it was left on.
  int? get _storeId => StoreScopedReads.currentStoreId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final report = await ref.read(ownerEodServiceProvider).fetch(_date, storeId: _storeId);
      if (!mounted || id != _requestId) return;
      setState(() {
        _report = report;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || id != _requestId) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked == null || !mounted) return;
    setState(() => _date = picked);
    _load();
  }

  Future<void> _run() async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => HeaderedAlertDialog(
        title: Text(l10n.ownerEodRun),
        content: Text(l10n.ownerEodRunConfirm(DateFormat.yMMMd().format(_date))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.commonCancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.ownerEodRun)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _running = true);
    try {
      final result = await ref.read(ownerEodServiceProvider).run(_date, storeId: _storeId);
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(result.message?.isNotEmpty == true ? result.message! : l10n.ownerEodRunDone)));
      await _load();
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(apiErrorText(context, e)), backgroundColor: PosTheme.errorRed));
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _exportExcel() async {
    final report = _report;
    if (report == null) return;
    final wb = PosReportExcelBuilder.ownerEod(
      l10n: context.l10n,
      currency: readCurrency(ref),
      report: report,
    );
    await saveExcelWorkbook(
      context: context,
      ref: ref,
      filename: 'owner_eod_${report.summary.eodDate}.xlsx',
      workbook: wb,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // A store switch reloads the figures (the shell also rebuilds this page; this covers use outside the shell).
    ref.listen<int>(storeContextProvider.select((c) => c.epoch), (_, __) => _load());
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.ownerEodTitle),
        actions: [
          IconButton(
            key: const ValueKey('owner-eod-export-excel'),
            onPressed: _loading || _report == null ? null : _exportExcel,
            icon: const Icon(Icons.table_view_outlined),
            tooltip: l10n.commonExportExcel,
          ),
          IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh), tooltip: l10n.commonRefresh),
        ],
      ),
      body: _body(context),
    );
  }

  Widget _body(BuildContext context) {
    final l10n = context.l10n;
    final currency = readCurrency(ref);
    String money(double v) => formatAmount(v, currency);
    final report = _report;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(PosTheme.spacingLg),
        children: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('eod-date'),
                  onPressed: _pickDate,
                  icon: const Icon(Icons.calendar_today_outlined, size: 18),
                  label: Text('${l10n.ownerEodDate}: ${DateFormat.yMMMd().format(_date)}'),
                ),
              ),
              const SizedBox(width: PosTheme.spacingMd),
              FilledButton.icon(
                key: const ValueKey('eod-run'),
                onPressed: _running || _loading ? null : _run,
                icon: _running
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.play_arrow_rounded, size: 20),
                label: Text(l10n.ownerEodRun),
              ),
            ],
          ),
          const SizedBox(height: PosTheme.spacingLg),
          if (_loading)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Text(apiErrorText(context, _error!), textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _load, child: Text(l10n.commonRetry)),
                ],
              ),
            )
          else if (report == null)
            Text(l10n.ownerEodNoData)
          else ...[
            _scopeLine(context, report.summary),
            _summaryGrid(context, report.summary, money),
            if (report.collections.isNotEmpty)
              _section(context, l10n.ownerEodCollections, [
                for (final c in report.collections)
                  _row(c.paymentMethod, money(c.totalAmount), sub: '${c.transactionCount}'),
              ]),
            if (report.aging.isNotEmpty)
              _section(context, l10n.ownerEodAging, [
                for (final a in report.aging)
                  _row(a.bucket, money(a.totalBalance), sub: l10n.ownerEodInvoiceCount('${a.invoiceCount}')),
              ]),
            if (report.customerCredits.isNotEmpty)
              _section(context, l10n.ownerEodCustomerCredit, [
                for (final c in report.customerCredits)
                  _row(c.customerName, money(c.currentBalance), sub: c.creditLimit > 0 ? '/ ${money(c.creditLimit)}' : null),
              ]),
            if (report.invoices.isNotEmpty)
              _section(context, l10n.ownerEodInvoices, [
                for (final i in report.invoices)
                  _row('${i.invoiceNo} · ${i.customerName}', money(i.balance),
                      sub: l10n.ownerEodDaysOutstanding('${i.daysOutstanding}')),
              ]),
          ],
        ],
      ),
    );
  }

  Widget _scopeLine(BuildContext context, EodSummary s) {
    final l10n = context.l10n;
    final scope = s.companyWide
        ? l10n.storeSwitcherAllStores
        : (s.storeName != null && s.storeName!.isNotEmpty ? l10n.reportStoreLine(s.storeName!) : null);
    final source = s.snapshotBacked ? l10n.ownerEodSnapshot : l10n.ownerEodLive;
    return Padding(
      padding: const EdgeInsets.only(bottom: PosTheme.spacingMd),
      child: Text(
        [if (scope != null) scope, source].join(' · '),
        style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
      ),
    );
  }

  Widget _summaryGrid(BuildContext context, EodSummary s, String Function(double) money) {
    final l10n = context.l10n;
    final tiles = <(String, String)>[
      (l10n.ownerEodNetSales, money(s.netSalesToday)),
      (l10n.ownerEodCashCollected, money(s.cashCollectedToday)),
      (l10n.ownerEodNewCredit, money(s.newCreditToday)),
      (l10n.ownerEodArBalance, money(s.totalArBalance)),
      (l10n.ownerEodOverdue, money(s.overdueGt30Days)),
      (l10n.ownerEodSalesCount, '${s.totalSalesCount}'),
      (l10n.ownerEodPaymentsCount, '${s.totalPaymentsCount}'),
    ];
    return Wrap(
      spacing: PosTheme.spacingMd,
      runSpacing: PosTheme.spacingMd,
      children: [
        for (final (label, value) in tiles)
          Container(
            width: 220,
            padding: const EdgeInsets.all(PosTheme.spacingMd),
            decoration: BoxDecoration(
              color: PosTheme.backgroundCardOf(context),
              borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
              border: Border.all(color: PosTheme.borderColorOf(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: 12, color: PosTheme.textSecondaryOf(context))),
                const SizedBox(height: 4),
                Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _section(BuildContext context, String title, List<Widget> rows) {
    return Container(
      margin: const EdgeInsets.only(top: PosTheme.spacingLg),
      padding: const EdgeInsets.all(PosTheme.spacingLg),
      decoration: BoxDecoration(
        color: PosTheme.backgroundCardOf(context),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        border: Border.all(color: PosTheme.borderColorOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(fontSize: PosTheme.fontSizeLg, fontWeight: FontWeight.w700)),
          const SizedBox(height: PosTheme.spacingSm),
          ...rows,
        ],
      ),
    );
  }

  Widget _row(String label, String value, {String? sub}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, overflow: TextOverflow.ellipsis)),
          if (sub != null) Padding(padding: const EdgeInsets.only(right: 12), child: Text(sub, style: const TextStyle(fontSize: 12))),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
