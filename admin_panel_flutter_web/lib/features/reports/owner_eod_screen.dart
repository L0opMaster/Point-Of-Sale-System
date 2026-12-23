import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/session_provider.dart';
import '../../core/format/currency.dart';
import '../../core/stores/store_scope.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/period_picker.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'report_api.dart';
import 'report_excel_export.dart';
import 'report_widgets.dart';

/// Owner End-of-Day (`OWNER_REPORT_VIEW`), ported from POS:
/// single-day executive snapshot covering Net Sales, Cash Collected, New Credit, AR Aging, Collections, Invoices & Customer Credits.
class OwnerEodScreen extends ConsumerStatefulWidget {
  const OwnerEodScreen({super.key});

  @override
  ConsumerState<OwnerEodScreen> createState() => _OwnerEodScreenState();
}

class _OwnerEodScreenState extends ConsumerState<OwnerEodScreen> {
  DateTime _date = DateTime.now();
  bool _running = false;

  String get _iso => isoDate(_date);

  Future<void> _pickDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked != null && mounted) {
      setState(() => _date = picked);
    }
  }

  Future<void> _runSnapshot() async {
    setState(() => _running = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final msg = await runOwnerEodSnapshot(
        ref.read(authServiceProvider),
        _iso,
        ref.read(storeQueryProvider),
      );
      ref.invalidate(ownerEodProvider(_iso));
      messenger.showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<OwnerEodReport> async = ref.watch(ownerEodProvider(_iso));
    final String cur = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';

    final String scope = reportScopeLabel(ref);
    return DataView(
      filters: [
        ActionChip(
          key: const ValueKey('eod-date-picker'),
          avatar: const Icon(Icons.calendar_today, size: 16),
          label: Text(_iso),
          onPressed: _pickDate,
        ),
        Chip(key: const ValueKey('report-scope'), avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
      ],
      actions: [
        ExcelExportButton(
          enabled: async.valueOrNull != null,
          onExport: () => saveAdminWorkbook(
            context,
            ref,
            'owner_eod_$_iso.xlsx',
            AdminReportExcelBuilder.ownerEod(
              report: async.valueOrNull!,
              iso: _iso,
              scopeLabel: scope,
              currency: cur,
            ),
          ),
        ),
        FilledButton.icon(
          key: const ValueKey('eod-run-snapshot'),
          onPressed: _running ? null : _runSnapshot,
          icon: _running
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.play_arrow, size: 18),
          label: const Text('Run EOD snapshot'),
        ),
        IconButton(tooltip: 'Refresh', onPressed: () => ref.invalidate(ownerEodProvider(_iso)), icon: const Icon(Icons.refresh)),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(
          icon: Icons.cloud_off_outlined,
          title: 'Could not load Owner EOD report',
          body: apiErrorText(e),
          onRetry: () => ref.invalidate(ownerEodProvider(_iso)),
        ),
        data: (r) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(spacing: 12, runSpacing: 12, children: [
              ReportFigure('eod-net-sales', 'Net sales (${r.totalSalesCount})', formatAmount(r.netSalesToday, cur), Icons.point_of_sale_outlined),
              ReportFigure('eod-cash', 'Cash collected (${r.totalPaymentsCount})', formatAmount(r.cashCollectedToday, cur), Icons.payments_outlined),
              ReportFigure('eod-new-credit', 'New credit', formatAmount(r.newCreditToday, cur), Icons.credit_score_outlined),
              ReportFigure('eod-ar-total', 'Total AR balance', formatAmount(r.totalArBalance, cur), Icons.account_balance_wallet_outlined),
              ReportFigure(
                'eod-overdue',
                'Overdue > 30d',
                formatAmount(r.overdueGt30Days, cur),
                Icons.warning_amber_outlined,
                color: r.overdueGt30Days > 0 ? Theme.of(context).colorScheme.error : null,
              ),
            ]),
            const SizedBox(height: 16),
            ReportCard(
              title: 'Collections by Method',
              child: r.collections.isEmpty
                  ? const ReportEmpty('No collections recorded for this date.')
                  : DataTable(
                      key: const ValueKey('eod-collections-table'),
                      columns: const [
                        DataColumn(label: Text('Method')),
                        DataColumn(label: Text('Transactions'), numeric: true),
                        DataColumn(label: Text('Amount'), numeric: true),
                      ],
                      rows: [
                        for (final c in r.collections)
                          DataRow(cells: [
                            DataCell(Text(c.paymentMethod.replaceAll('_', ' '), style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text('${c.transactionCount}')),
                            DataCell(Text(formatAmount(c.totalAmount, cur))),
                          ]),
                      ],
                    ),
            ),
            const SizedBox(height: 16),
            ReportCard(
              title: 'AR Aging Summary',
              child: r.aging.isEmpty
                  ? const ReportEmpty('No outstanding receivables.')
                  : DataTable(
                      key: const ValueKey('eod-aging-table'),
                      columns: const [
                        DataColumn(label: Text('Bucket')),
                        DataColumn(label: Text('Invoices'), numeric: true),
                        DataColumn(label: Text('Balance'), numeric: true),
                      ],
                      rows: [
                        for (final a in r.aging)
                          DataRow(cells: [
                            DataCell(Text(a.agingBucket, style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text('${a.invoiceCount}')),
                            DataCell(Text(formatAmount(a.totalBalance, cur))),
                          ]),
                      ],
                    ),
            ),
            const SizedBox(height: 16),
            ReportCard(
              title: 'Invoices (${r.invoices.length})',
              child: r.invoices.isEmpty
                  ? const ReportEmpty('No invoices for this date.')
                  : DataTable(
                      key: const ValueKey('eod-invoices-table'),
                      columns: const [
                        DataColumn(label: Text('Invoice')),
                        DataColumn(label: Text('Customer')),
                        DataColumn(label: Text('Status')),
                        DataColumn(label: Text('Total'), numeric: true),
                        DataColumn(label: Text('Paid'), numeric: true),
                        DataColumn(label: Text('Balance'), numeric: true),
                      ],
                      rows: [
                        for (final i in r.invoices)
                          DataRow(cells: [
                            DataCell(Text(i.invoiceNo, style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text(i.customerName ?? 'Walk-in')),
                            DataCell(Text(i.paymentStatus)),
                            DataCell(Text(formatAmount(i.totalSale, cur))),
                            DataCell(Text(formatAmount(i.paidAmount, cur))),
                            DataCell(Text(formatAmount(i.balance, cur))),
                          ]),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
