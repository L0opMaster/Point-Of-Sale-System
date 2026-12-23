import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/currency.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/period_picker.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'report_api.dart';
import 'report_excel_export.dart';
import 'report_widgets.dart';

/// Profit & Loss (REPORTS_PROFIT_VIEW), ported from the POS's `ProfitLossScreen` for the desktop: the statement - income, cost of goods,
/// gross profit, operating expenses, net profit - next to the expenses by category, over the profit per day; on "All stores" also every
/// store's own figures. Day-to-day purchases can be counted or left out (the POS's switch). Store: the App Bar (report_api.dart).
class ProfitLossScreen extends ConsumerStatefulWidget {
  const ProfitLossScreen({super.key});

  @override
  ConsumerState<ProfitLossScreen> createState() => _ProfitLossScreenState();
}

class _ProfitLossScreenState extends ConsumerState<ProfitLossScreen> {
  DateSpan _span = PeriodPicker.presets()['month']!;
  bool _daily = true;
  String? _profitMode;

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<ProfitLoss> pl = ref.watch(profitLossProvider((_span, _daily, _profitMode)));
    final String activeMode = (_profitMode ?? pl.valueOrNull?.profitMode ?? 'COGS').toUpperCase();
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final ColorScheme scheme = Theme.of(context).colorScheme;
    String money(final Object? v) => formatAmount(v is num ? v.toDouble() : double.tryParse('${v ?? 0}') ?? 0, currency);
    final String scope = reportScopeLabel(ref);
    final filters = <Widget>[
      PeriodPicker(span: _span, onChanged: (s) => setState(() => _span = s)),
      Chip(key: const ValueKey('report-scope'), avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
      FilterChip(
        key: const ValueKey('pl-daily-purchases'),
        label: const Text('Count day-to-day purchases'),
        selected: _daily,
        onSelected: (v) => setState(() => _daily = v),
      ),
      FilterChip(
        key: const ValueKey('pl-mode-cogs'),
        label: const Text('COGS (Item cost)'),
        selected: activeMode != 'PURCHASES',
        onSelected: (_) => setState(() => _profitMode = 'COGS'),
      ),
      FilterChip(
        key: const ValueKey('pl-mode-purchases'),
        label: const Text('Purchases (Spend)'),
        selected: activeMode == 'PURCHASES',
        onSelected: (_) => setState(() => _profitMode = 'PURCHASES'),
      ),
    ];
    final actions = [
      ExcelExportButton(
        enabled: pl.valueOrNull != null,
        onExport: () => saveAdminWorkbook(
          context,
          ref,
          'profit_loss_${AdminReportExcelBuilder.spanFileToken(_span)}.xlsx',
          AdminReportExcelBuilder.profitLoss(
            pl: pl.valueOrNull!,
            span: _span,
            scopeLabel: scope,
            currency: currency,
          ),
        ),
      ),
      IconButton(key: const ValueKey('report-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(profitLossProvider((_span, _daily, _profitMode))), icon: const Icon(Icons.refresh)),
    ];
    return pl.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(filters: filters, actions: actions,
          child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the profit & loss', body: apiErrorText(e), onRetry: () => ref.invalidate(profitLossProvider((_span, _daily, _profitMode))))),
      data: (p) {
        final double net = p.of('netProfit');
        final Color netColor = net < 0 ? scheme.error : Colors.green.shade700;
        String pct(final String f) => p.totals[f] == null ? '—' : '${p.of(f).toStringAsFixed(1)}%';
        // the statement, line by line: (label, field, emphasis, sign shown)
        final List<(String, String, bool, String)> lines = [
          ('Sales revenue', 'salesRevenue', false, ''),
          ('Other income', 'otherIncome', false, '+'),
          ('Total income', 'totalIncome', true, ''),
          ('Cost of goods sold', 'cogs', false, '−'),
          ('Gross profit', 'grossProfit', true, ''),
          ('Expenses', 'expenses', false, '−'),
          ('Payroll', 'payroll', false, '−'),
          ('Employee expenses', 'employeeExpenses', false, '−'),
          if (p.totals['dailyPurchasesIncluded'] == true) ('Day-to-day purchases', 'dailyPurchases', false, '−'),
          if (p.isPurchasesMode || p.of('supplierPurchases') != 0) ('Supplier purchases', 'supplierPurchases', false, '−'),
          ('Operating expenses', 'operatingExpenses', true, '−'),
        ];
        final Widget statement = ReportCard(
          title: 'Statement',
          scrollable: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (label, field, bold, sign) in lines)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Expanded(child: Text(label, style: TextStyle(fontWeight: bold ? FontWeight.w600 : null))),
                    Text('$sign ${money(p.totals[field])}'.trim(), key: ValueKey('pl-$field'), style: TextStyle(fontWeight: bold ? FontWeight.w600 : null)),
                  ]),
                ),
              const Divider(),
              Row(children: [
                Expanded(child: Text('Net profit', style: Theme.of(context).textTheme.titleMedium)),
                Text(money(net), key: const ValueKey('pl-netProfit'), style: Theme.of(context).textTheme.titleMedium?.copyWith(color: netColor)),
              ]),
              if (p.isPurchasesMode) ...[
                const SizedBox(height: 8),
                Text(
                  'Purchases mode: COGS is 0 and supplier goods received (net of returns) subtract in Operating expenses.',
                  key: const ValueKey('pl-mode-purchases-hint'),
                  style: TextStyle(color: scheme.primary),
                ),
              ],
              if (p.totals['costComplete'] == false) ...[
                const SizedBox(height: 8),
                Text('${p.totals['uncostedLines'] ?? 0} sold lines have no cost yet: the cost of goods (and so the profit) is incomplete.',
                    key: const ValueKey('pl-uncosted'), style: TextStyle(color: scheme.error)),
              ],
            ]),
          ),
        );
        final Widget byCategory = ReportCard(
          title: 'Expenses by category',
          child: p.expenseByCategory.isEmpty
              ? const ReportEmpty('No expense in this period')
              : DataTable(
                  columns: const [DataColumn(label: Text('Category')), DataColumn(label: Text('Entries'), numeric: true), DataColumn(label: Text('Amount'), numeric: true)],
                  rows: [
                    for (final c in p.expenseByCategory)
                      DataRow(cells: [DataCell(Text('${c['nameEn'] ?? c['key'] ?? '—'}')), DataCell(Text('${c['count'] ?? 0}')), DataCell(Text(money(c['amount'])))]),
                  ],
                ),
        );
        return DataView(
          filters: filters,
          actions: actions,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 12, runSpacing: 12, children: [
              ReportFigure('pl-fig-income', 'Total income', money(p.totals['totalIncome']), Icons.trending_up),
              ReportFigure('pl-fig-gross', 'Gross profit · ${pct('grossMarginPercent')}', money(p.totals['grossProfit']), Icons.inventory_2_outlined),
              ReportFigure('pl-fig-opex', 'Operating expenses', money(p.totals['operatingExpenses']), Icons.receipt_long_outlined),
              ReportFigure('pl-fig-net', 'Net profit · ${pct('netMarginPercent')}', money(net), Icons.account_balance_wallet_outlined, color: netColor),
            ]),
            const SizedBox(height: 20),
            LayoutBuilder(
              builder: (context, c) => c.maxWidth < 1000
                  ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [statement, const SizedBox(height: 16), byCategory])
                  : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(flex: 3, child: statement),
                      const SizedBox(width: 16),
                      Expanded(flex: 2, child: byCategory),
                    ]),
            ),
            const SizedBox(height: 16),
            if (p.inventoryContext != null) ...[
              ReportCard(
                title: 'Inventory & supplier activity (informational)',
                scrollable: false,
                child: Padding(
                  key: const ValueKey('pl-inventory-context'),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Wrap(spacing: 24, runSpacing: 8, children: [
                    Text('Ordered: ${money(p.inventoryContext!['orderedValue'])}'),
                    Text('Received: ${money(p.inventoryContext!['receivedValue'])}'),
                    Text('Billed: ${money(p.inventoryContext!['billedValue'])}'),
                    Text('Paid: ${money(p.inventoryContext!['paidValue'])}'),
                    Text('Outstanding: ${money(p.inventoryContext!['outstandingValue'])}'),
                    Text('Stock valuation: ${money(p.inventoryContext!['stockValuation'])}',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (p.byStore.isNotEmpty) ...[
              ReportCard(
                title: 'By store',
                child: DataTable(
                  key: const ValueKey('pl-by-store'),
                  columns: const [
                    DataColumn(label: Text('Store')),
                    DataColumn(label: Text('Sales'), numeric: true),
                    DataColumn(label: Text('Revenue'), numeric: true),
                    DataColumn(label: Text('Cost of goods'), numeric: true),
                    DataColumn(label: Text('Gross profit'), numeric: true),
                    DataColumn(label: Text('Operating expenses'), numeric: true),
                    DataColumn(label: Text('Net profit'), numeric: true),
                  ],
                  rows: [
                    for (final s in p.byStore)
                      DataRow(cells: [
                        DataCell(Text('${s['storeName'] ?? '—'}')),
                        DataCell(Text('${s['saleCount'] ?? 0}')),
                        DataCell(Text(money(s['salesRevenue']))),
                        DataCell(Text(money(s['cogs']))),
                        DataCell(Text(money(s['grossProfit']))),
                        DataCell(Text(money(s['operatingExpenses']))),
                        DataCell(Text(money(s['netProfit']))),
                      ]),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            ReportCard(
              title: 'Per day',
              child: p.daily.isEmpty
                  ? const ReportEmpty('Nothing in this period')
                  : DataTable(
                      key: const ValueKey('pl-daily'),
                      columns: const [
                        DataColumn(label: Text('Date')),
                        DataColumn(label: Text('Sales'), numeric: true),
                        DataColumn(label: Text('Revenue'), numeric: true),
                        DataColumn(label: Text('Other income'), numeric: true),
                        DataColumn(label: Text('Cost of goods'), numeric: true),
                        DataColumn(label: Text('Gross profit'), numeric: true),
                        DataColumn(label: Text('Operating expenses'), numeric: true),
                        DataColumn(label: Text('Net profit'), numeric: true),
                      ],
                      rows: [
                        for (final d in p.daily)
                          DataRow(cells: [
                            DataCell(Text('${d['date'] ?? ''}')),
                            DataCell(Text('${d['saleCount'] ?? 0}')),
                            DataCell(Text(money(d['salesRevenue']))),
                            DataCell(Text(money(d['otherIncome']))),
                            DataCell(Text(money(d['cogs']))),
                            DataCell(Text(money(d['grossProfit']))),
                            DataCell(Text(money(d['operatingExpenses']))),
                            DataCell(Text(money(d['netProfit']))),
                          ]),
                      ],
                    ),
            ),
          ]),
        );
      },
    );
  }
}
