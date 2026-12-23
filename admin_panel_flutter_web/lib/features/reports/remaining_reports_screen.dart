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

String _qty(final double q) => q == q.roundToDouble() ? q.toInt().toString() : q.toStringAsFixed(2);
double _num(final Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

String _isoDate(final DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

// ── Sales by Modifier ──────────────────────────────────────────────────────────────────────────────────────────────────────────────

class SalesByModifierScreen extends ConsumerStatefulWidget {
  const SalesByModifierScreen({super.key});

  @override
  ConsumerState<SalesByModifierScreen> createState() => _SalesByModifierScreenState();
}

class _SalesByModifierScreenState extends ConsumerState<SalesByModifierScreen> {
  DateSpan _span = PeriodPicker.presets()['month']!;
  int _page = 0;

  @override
  Widget build(final BuildContext context) {
    final ReportPageQuery q = (span: _span, page: _page);
    final AsyncValue<PagedList<ModifierSalesRow>> async = ref.watch(salesByModifierProvider(q));
    final String cur = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final String scope = reportScopeLabel(ref);
    return DataView(
      filters: [
        PeriodPicker(span: _span, onChanged: (s) => setState(() { _span = s; _page = 0; })),
        Chip(avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
      ],
      actions: [
        ExcelExportButton(
          enabled: async.valueOrNull != null,
          onExport: () async {
            final rows = await fetchAllAdminPages<ModifierSalesRow>(
              auth: ref.read(authServiceProvider),
              path: '/api/reports/sales-by-modifier',
              query: {..._span.query, ...ref.read(storeQueryProvider)},
              parse: ModifierSalesRow.fromJson,
            );
            if (!context.mounted) return;
            await saveAdminWorkbook(
              context,
              ref,
              'sales_by_modifier_${AdminReportExcelBuilder.spanFileToken(_span)}.xlsx',
              AdminReportExcelBuilder.salesByModifier(rows: rows, span: _span, scopeLabel: scope, currency: cur),
            );
          },
        ),
        IconButton(tooltip: 'Refresh', onPressed: () => ref.invalidate(salesByModifierProvider(q)), icon: const Icon(Icons.refresh)),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load sales by modifier', body: apiErrorText(e), onRetry: () => ref.invalidate(salesByModifierProvider(q))),
        data: (p) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ReportCard(
              title: 'Sales by Modifier (${p.totalElements})',
              child: p.rows.isEmpty
                  ? const ReportEmpty('No modifier sales in this period.')
                  : DataTable(
                      key: const ValueKey('sales-by-modifier-table'),
                      columns: const [
                        DataColumn(label: Text('Modifier Group')),
                        DataColumn(label: Text('Option')),
                        DataColumn(label: Text('Qty'), numeric: true),
                        DataColumn(label: Text('Revenue'), numeric: true),
                      ],
                      rows: [
                        for (final r in p.rows)
                          DataRow(cells: [
                            DataCell(Text(r.groupName)),
                            DataCell(Text(r.optionName, style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text(_qty(r.quantity))),
                            DataCell(Text(formatAmount(r.revenue, cur))),
                          ]),
                      ],
                    ),
            ),
            if (p.totalPages > 1)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text('Page ${p.page + 1} of ${p.totalPages}'),
                    IconButton(onPressed: _page > 0 ? () => setState(() => _page -= 1) : null, icon: const Icon(Icons.chevron_left)),
                    IconButton(onPressed: _page + 1 < p.totalPages ? () => setState(() => _page += 1) : null, icon: const Icon(Icons.chevron_right)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Income Report ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class IncomeReportScreen extends ConsumerStatefulWidget {
  const IncomeReportScreen({super.key});

  @override
  ConsumerState<IncomeReportScreen> createState() => _IncomeReportScreenState();
}

class _IncomeReportScreenState extends ConsumerState<IncomeReportScreen> {
  DateSpan _span = PeriodPicker.presets()['month']!;
  String? _channel;

  @override
  Widget build(final BuildContext context) {
    final IncomeQuery q = (span: _span, channel: _channel);
    final AsyncValue<IncomeReport> async = ref.watch(incomeReportProvider(q));
    final String cur = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final String scope = reportScopeLabel(ref);
    return DataView(
      filters: [
        PeriodPicker(span: _span, onChanged: (s) => setState(() => _span = s)),
        DropdownButton<String?>(
          value: _channel,
          hint: const Text('All channels'),
          items: const [
            DropdownMenuItem(value: null, child: Text('All channels')),
            DropdownMenuItem(value: 'POS', child: Text('POS')),
            DropdownMenuItem(value: 'QR', child: Text('QR Menu')),
            DropdownMenuItem(value: 'WAITER', child: Text('Waiter')),
          ],
          onChanged: (v) => setState(() => _channel = v),
        ),
        Chip(avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
      ],
      actions: [
        ExcelExportButton(
          enabled: async.valueOrNull != null,
          onExport: () => saveAdminWorkbook(
            context,
            ref,
            'income_${AdminReportExcelBuilder.spanFileToken(_span)}.xlsx',
            AdminReportExcelBuilder.incomeReport(report: async.valueOrNull!, span: _span, scopeLabel: scope, currency: cur),
          ),
        ),
        IconButton(tooltip: 'Refresh', onPressed: () => ref.invalidate(incomeReportProvider(q)), icon: const Icon(Icons.refresh)),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load income report', body: apiErrorText(e), onRetry: () => ref.invalidate(incomeReportProvider(q))),
        data: (r) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                ReportFigure('inc-total', 'Total Income', formatAmount(r.totalIncome, cur), Icons.account_balance_wallet_outlined),
                ReportFigure('inc-sales', 'Sales Revenue', formatAmount(r.salesRevenue, cur), Icons.point_of_sale_outlined),
                ReportFigure('inc-other', 'Other Income', formatAmount(r.otherIncome, cur), Icons.savings_outlined),
                ReportFigure('inc-cash', 'Cash Received', formatAmount(r.cashReceivedOnSales, cur), Icons.payments_outlined),
                ReportFigure('inc-ar', 'Receivable', formatAmount(r.receivableOutstanding, cur), Icons.schedule_outlined),
              ],
            ),
            const SizedBox(height: 16),
            if (r.byChannel.isNotEmpty) ...[
              ReportCard(
                title: 'By Channel',
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Channel')),
                    DataColumn(label: Text('Entries'), numeric: true),
                    DataColumn(label: Text('Amount'), numeric: true),
                  ],
                  rows: [
                    for (final c in r.byChannel)
                      DataRow(cells: [
                        DataCell(Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                        DataCell(Text('${c.count}')),
                        DataCell(Text(formatAmount(c.amount, cur))),
                      ]),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            ReportCard(
              title: 'Income Entries (${r.rows.length})',
              child: r.rows.isEmpty
                  ? const ReportEmpty('No income entries in this period.')
                  : DataTable(
                      key: const ValueKey('income-report-table'),
                      columns: const [
                        DataColumn(label: Text('Date')),
                        DataColumn(label: Text('Document')),
                        DataColumn(label: Text('Channel')),
                        DataColumn(label: Text('Counterparty')),
                        DataColumn(label: Text('Amount'), numeric: true),
                        DataColumn(label: Text('Received'), numeric: true),
                        DataColumn(label: Text('Outstanding'), numeric: true),
                      ],
                      rows: [
                        for (final row in r.rows)
                          DataRow(cells: [
                            DataCell(Text(row.date)),
                            DataCell(Text(row.documentNumber.isEmpty ? row.source : row.documentNumber)),
                            DataCell(Text(row.channel)),
                            DataCell(Text(row.counterparty.isEmpty ? '—' : row.counterparty)),
                            DataCell(Text(formatAmount(row.amount, cur))),
                            DataCell(Text(formatAmount(row.cashReceived, cur))),
                            DataCell(Text(formatAmount(row.outstanding, cur))),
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

// ── Cost of Goods Sold (COGS) ──────────────────────────────────────────────────────────────────────────────────────────────────────

class CogsReportScreen extends ConsumerStatefulWidget {
  const CogsReportScreen({super.key});

  @override
  ConsumerState<CogsReportScreen> createState() => _CogsReportScreenState();
}

class _CogsReportScreenState extends ConsumerState<CogsReportScreen> {
  DateSpan _span = PeriodPicker.presets()['month']!;

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<CogsReport> async = ref.watch(cogsReportProvider(_span));
    final String cur = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final String scope = reportScopeLabel(ref);
    return DataView(
      filters: [
        PeriodPicker(span: _span, onChanged: (s) => setState(() => _span = s)),
        Chip(avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
      ],
      actions: [
        ExcelExportButton(
          enabled: async.valueOrNull != null,
          onExport: () => saveAdminWorkbook(
            context,
            ref,
            'cogs_${AdminReportExcelBuilder.spanFileToken(_span)}.xlsx',
            AdminReportExcelBuilder.cogsReport(report: async.valueOrNull!, span: _span, scopeLabel: scope, currency: cur),
          ),
        ),
        IconButton(tooltip: 'Refresh', onPressed: () => ref.invalidate(cogsReportProvider(_span)), icon: const Icon(Icons.refresh)),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load COGS report', body: apiErrorText(e), onRetry: () => ref.invalidate(cogsReportProvider(_span))),
        data: (r) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!r.costComplete || r.uncostedLines > 0) ...[
              Card(
                key: const ValueKey('cogs-incomplete-warning'),
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    Icon(Icons.warning_amber_rounded, color: Theme.of(context).colorScheme.onErrorContainer),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${r.uncostedLines} sold lines (${formatAmount(r.uncostedRevenue, cur)}) have no recorded cost; COGS is incomplete and gross profit may be overstated.',
                        style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
                      ),
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 12),
            ],
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                ReportFigure('cogs-rev', 'Revenue', formatAmount(r.revenue, cur), Icons.trending_up),
                ReportFigure('cogs-cost', 'COGS', formatAmount(r.cogs, cur), Icons.inventory_2_outlined),
                ReportFigure('cogs-gp', 'Gross Profit', formatAmount(r.grossProfit, cur), Icons.attach_money),
                ReportFigure('cogs-margin', 'Gross Margin', '${r.grossMarginPercent.toStringAsFixed(1)}%', Icons.percent),
              ],
            ),
            const SizedBox(height: 16),
            ReportCard(
              title: 'COGS Lines (${r.rows.length})${r.costMethod.isEmpty ? '' : ' · ${r.costMethod}'}',
              child: r.rows.isEmpty
                  ? const ReportEmpty('No costed sales lines in this period.')
                  : DataTable(
                      key: const ValueKey('cogs-report-table'),
                      columns: const [
                        DataColumn(label: Text('Date')),
                        DataColumn(label: Text('Sale')),
                        DataColumn(label: Text('Product')),
                        DataColumn(label: Text('Qty'), numeric: true),
                        DataColumn(label: Text('Unit Cost'), numeric: true),
                        DataColumn(label: Text('Revenue'), numeric: true),
                        DataColumn(label: Text('COGS'), numeric: true),
                        DataColumn(label: Text('Gross Profit'), numeric: true),
                      ],
                      rows: [
                        for (final row in r.rows)
                          DataRow(cells: [
                            DataCell(Text(row.date)),
                            DataCell(Text(row.saleNumber)),
                            DataCell(Text(row.productName, style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text(_qty(row.quantitySold))),
                            DataCell(Text(row.costKnown ? formatAmount(row.unitCost, cur) : 'Not recorded')),
                            DataCell(Text(formatAmount(row.revenue, cur))),
                            DataCell(Text(formatAmount(row.cogs, cur))),
                            DataCell(Text(row.costKnown ? formatAmount(row.grossProfit, cur) : '—')),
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

// ── Purchase Cost Report ───────────────────────────────────────────────────────────────────────────────────────────────────────────

class PurchaseCostReportScreen extends ConsumerStatefulWidget {
  const PurchaseCostReportScreen({super.key});

  @override
  ConsumerState<PurchaseCostReportScreen> createState() => _PurchaseCostReportScreenState();
}

class _PurchaseCostReportScreenState extends ConsumerState<PurchaseCostReportScreen> {
  DateSpan _span = PeriodPicker.presets()['month']!;
  String _costBasis = 'RECEIVED';

  @override
  Widget build(final BuildContext context) {
    final PurchaseCostQuery q = (span: _span, costBasis: _costBasis);
    final AsyncValue<PurchaseCostReport> async = ref.watch(purchaseCostReportProvider(q));
    final String cur = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final String scope = reportScopeLabel(ref);
    return DataView(
      filters: [
        PeriodPicker(span: _span, onChanged: (s) => setState(() => _span = s)),
        DropdownButton<String>(
          value: _costBasis,
          items: const [
            DropdownMenuItem(value: 'RECEIVED', child: Text('Basis: Received')),
            DropdownMenuItem(value: 'BILLED', child: Text('Basis: Billed')),
          ],
          onChanged: (v) => setState(() => _costBasis = v ?? 'RECEIVED'),
        ),
        Chip(avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
      ],
      actions: [
        ExcelExportButton(
          enabled: async.valueOrNull != null,
          onExport: () => saveAdminWorkbook(
            context,
            ref,
            'purchase_cost_${AdminReportExcelBuilder.spanFileToken(_span)}.xlsx',
            AdminReportExcelBuilder.purchaseCost(report: async.valueOrNull!, span: _span, scopeLabel: scope, currency: cur),
          ),
        ),
        IconButton(tooltip: 'Refresh', onPressed: () => ref.invalidate(purchaseCostReportProvider(q)), icon: const Icon(Icons.refresh)),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load purchase cost report', body: apiErrorText(e), onRetry: () => ref.invalidate(purchaseCostReportProvider(q))),
        data: (r) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                ReportFigure('pc-total', 'Total Purchase Cost', formatAmount(r.totalPurchaseCost, cur), Icons.local_shipping_outlined),
                ReportFigure('pc-net', 'Net Purchase Cost', formatAmount(r.netPurchaseCost, cur), Icons.receipt_long_outlined),
                ReportFigure('pc-daily', 'Daily Purchases', formatAmount(r.dailyPurchases, cur), Icons.shopping_basket_outlined),
                ReportFigure('pc-out', 'Outstanding', formatAmount(r.outstandingValue, cur), Icons.schedule_outlined),
              ],
            ),
            const SizedBox(height: 16),
            ReportCard(
              title: 'By Supplier (${r.suppliers.length})',
              child: r.suppliers.isEmpty
                  ? const ReportEmpty('No supplier purchase costs in this period.')
                  : DataTable(
                      key: const ValueKey('purchase-cost-table'),
                      columns: const [
                        DataColumn(label: Text('Supplier')),
                        DataColumn(label: Text('POs'), numeric: true),
                        DataColumn(label: Text('Billed'), numeric: true),
                        DataColumn(label: Text('Paid'), numeric: true),
                        DataColumn(label: Text('Outstanding'), numeric: true),
                        DataColumn(label: Text('Cost Value'), numeric: true),
                      ],
                      rows: [
                        for (final s in r.suppliers)
                          DataRow(cells: [
                            DataCell(Text(s.supplierName, style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text('${s.purchaseOrders}')),
                            DataCell(Text(formatAmount(s.billedValue, cur))),
                            DataCell(Text(formatAmount(s.paidValue, cur))),
                            DataCell(Text(formatAmount(s.outstandingValue, cur))),
                            DataCell(Text(formatAmount(s.costValue, cur))),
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

// ── Daily Report ───────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class DailyReportScreen extends ConsumerStatefulWidget {
  const DailyReportScreen({super.key});

  @override
  ConsumerState<DailyReportScreen> createState() => _DailyReportScreenState();
}

class _DailyReportScreenState extends ConsumerState<DailyReportScreen> {
  DateTime _date = DateTime.now();

  Future<void> _pickDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  @override
  Widget build(final BuildContext context) {
    final String iso = _isoDate(_date);
    final AsyncValue<DailyReport> async = ref.watch(dailyReportProvider(iso));
    final String cur = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final String scope = reportScopeLabel(ref);
    return DataView(
      filters: [
        OutlinedButton.icon(onPressed: _pickDate, icon: const Icon(Icons.calendar_today, size: 16), label: Text(iso)),
        Chip(avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
      ],
      actions: [
        ExcelExportButton(
          enabled: async.valueOrNull != null,
          onExport: () => saveAdminWorkbook(
            context,
            ref,
            'daily_report_$iso.xlsx',
            AdminReportExcelBuilder.dailyReport(report: async.valueOrNull!, iso: iso, scopeLabel: scope, currency: cur),
          ),
        ),
        IconButton(tooltip: 'Refresh', onPressed: () => ref.invalidate(dailyReportProvider(iso)), icon: const Icon(Icons.refresh)),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load daily report', body: apiErrorText(e), onRetry: () => ref.invalidate(dailyReportProvider(iso))),
        data: (r) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                ReportFigure('daily-net', 'Net Sales', formatAmount(r.netSales, cur), Icons.point_of_sale_outlined),
                ReportFigure('daily-gross', 'Gross Sales', formatAmount(r.grossSales, cur), Icons.trending_up),
                ReportFigure('daily-count', 'Orders', '${r.salesCount}', Icons.receipt_outlined),
                ReportFigure('daily-disc', 'Discounts', formatAmount(r.discounts, cur), Icons.discount_outlined),
                ReportFigure('daily-tax', 'Tax', formatAmount(r.tax, cur), Icons.request_quote_outlined),
              ],
            ),
            const SizedBox(height: 16),
            ReportCard(
              title: 'Payments (${r.payments.length})',
              child: r.payments.isEmpty
                  ? const ReportEmpty('No payments recorded on this date.')
                  : DataTable(
                      key: const ValueKey('daily-payments-table'),
                      columns: const [
                        DataColumn(label: Text('Method')),
                        DataColumn(label: Text('Count'), numeric: true),
                        DataColumn(label: Text('Total'), numeric: true),
                      ],
                      rows: [
                        for (final p in r.payments)
                          DataRow(cells: [
                            DataCell(Text('${p['method'] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text('${p['count'] ?? 0}')),
                            DataCell(Text(formatAmount(_num(p['total']), cur))),
                          ]),
                      ],
                    ),
            ),
            const SizedBox(height: 16),
            ReportCard(
              title: 'Top Products (${r.topProducts.length})',
              child: r.topProducts.isEmpty
                  ? const ReportEmpty('No products sold on this date.')
                  : DataTable(
                      columns: const [
                        DataColumn(label: Text('Product')),
                        DataColumn(label: Text('Qty'), numeric: true),
                        DataColumn(label: Text('Total'), numeric: true),
                      ],
                      rows: [
                        for (final p in r.topProducts)
                          DataRow(cells: [
                            DataCell(Text('${p['nameEn'] ?? '—'}')),
                            DataCell(Text(_qty(_num(p['quantity'])))),
                            DataCell(Text(formatAmount(_num(p['total']), cur))),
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

// ── Top Products Report ────────────────────────────────────────────────────────────────────────────────────────────────────────────

class TopProductsReportScreen extends ConsumerStatefulWidget {
  const TopProductsReportScreen({super.key});

  @override
  ConsumerState<TopProductsReportScreen> createState() => _TopProductsReportScreenState();
}

class _TopProductsReportScreenState extends ConsumerState<TopProductsReportScreen> {
  DateSpan _span = PeriodPicker.presets()['month']!;

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<List<TopProductRow>> async = ref.watch(topProductsReportProvider(_span));
    final String cur = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final String scope = reportScopeLabel(ref);
    return DataView(
      filters: [
        PeriodPicker(span: _span, onChanged: (s) => setState(() => _span = s)),
        Chip(avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
      ],
      actions: [
        ExcelExportButton(
          enabled: async.valueOrNull != null,
          onExport: () => saveAdminWorkbook(
            context,
            ref,
            'top_products_${AdminReportExcelBuilder.spanFileToken(_span)}.xlsx',
            AdminReportExcelBuilder.topProducts(rows: async.valueOrNull!, span: _span, scopeLabel: scope, currency: cur),
          ),
        ),
        IconButton(tooltip: 'Refresh', onPressed: () => ref.invalidate(topProductsReportProvider(_span)), icon: const Icon(Icons.refresh)),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load top products', body: apiErrorText(e), onRetry: () => ref.invalidate(topProductsReportProvider(_span))),
        data: (rows) => ReportCard(
          title: 'Top Products (${rows.length})',
          child: rows.isEmpty
              ? const ReportEmpty('No product sales in this period.')
              : DataTable(
                  key: const ValueKey('top-products-table'),
                  columns: const [
                    DataColumn(label: Text('#'), numeric: true),
                    DataColumn(label: Text('Product')),
                    DataColumn(label: Text('Qty'), numeric: true),
                    DataColumn(label: Text('Total'), numeric: true),
                  ],
                  rows: [
                    for (int i = 0; i < rows.length; i++)
                      DataRow(cells: [
                        DataCell(Text('${i + 1}')),
                        DataCell(Text(rows[i].nameEn, style: const TextStyle(fontWeight: FontWeight.w600))),
                        DataCell(Text(_qty(rows[i].quantity))),
                        DataCell(Text(formatAmount(rows[i].total, cur))),
                      ]),
                  ],
                ),
        ),
      ),
    );
  }
}

// ── Monthly Sales Report ───────────────────────────────────────────────────────────────────────────────────────────────────────────

class MonthlySalesReportScreen extends ConsumerStatefulWidget {
  const MonthlySalesReportScreen({super.key});

  @override
  ConsumerState<MonthlySalesReportScreen> createState() => _MonthlySalesReportScreenState();
}

class _MonthlySalesReportScreenState extends ConsumerState<MonthlySalesReportScreen> {
  int _year = DateTime.now().year;

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<List<MonthlySalesRow>> async = ref.watch(monthlySalesReportProvider(_year));
    final String cur = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final int currentYear = DateTime.now().year;
    final String scope = reportScopeLabel(ref);
    return DataView(
      filters: [
        DropdownButton<int>(
          value: _year,
          items: [
            for (int y = currentYear; y >= currentYear - 5; y--) DropdownMenuItem(value: y, child: Text('$y')),
          ],
          onChanged: (v) => setState(() => _year = v ?? currentYear),
        ),
        Chip(avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
      ],
      actions: [
        ExcelExportButton(
          enabled: async.valueOrNull != null,
          onExport: () => saveAdminWorkbook(
            context,
            ref,
            'monthly_sales_$_year.xlsx',
            AdminReportExcelBuilder.monthlySales(rows: async.valueOrNull!, year: _year, scopeLabel: scope, currency: cur),
          ),
        ),
        IconButton(tooltip: 'Refresh', onPressed: () => ref.invalidate(monthlySalesReportProvider(_year)), icon: const Icon(Icons.refresh)),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load monthly sales', body: apiErrorText(e), onRetry: () => ref.invalidate(monthlySalesReportProvider(_year))),
        data: (rows) => ReportCard(
          title: 'Monthly Sales — $_year',
          child: rows.isEmpty
              ? const ReportEmpty('No sales recorded in this year.')
              : DataTable(
                  key: const ValueKey('monthly-sales-table'),
                  columns: const [
                    DataColumn(label: Text('Month')),
                    DataColumn(label: Text('Orders'), numeric: true),
                    DataColumn(label: Text('Total Sales'), numeric: true),
                  ],
                  rows: [
                    for (final r in rows)
                      DataRow(cells: [
                        DataCell(Text(r.month, style: const TextStyle(fontWeight: FontWeight.w600))),
                        DataCell(Text('${r.count}')),
                        DataCell(Text(formatAmount(r.total, cur))),
                      ]),
                  ],
                ),
        ),
      ),
    );
  }
}

// ── Stock Movements Report ─────────────────────────────────────────────────────────────────────────────────────────────────────────

class StockMovementsReportScreen extends ConsumerStatefulWidget {
  const StockMovementsReportScreen({super.key});

  @override
  ConsumerState<StockMovementsReportScreen> createState() => _StockMovementsReportScreenState();
}

class _StockMovementsReportScreenState extends ConsumerState<StockMovementsReportScreen> {
  DateSpan _span = PeriodPicker.presets()['month']!;

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<List<StockMovementRow>> async = ref.watch(stockMovementsReportProvider(_span));
    final String scope = reportScopeLabel(ref);
    return DataView(
      filters: [
        PeriodPicker(span: _span, onChanged: (s) => setState(() => _span = s)),
        Chip(avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
      ],
      actions: [
        ExcelExportButton(
          enabled: async.valueOrNull != null,
          onExport: () => saveAdminWorkbook(
            context,
            ref,
            'stock_movements_${AdminReportExcelBuilder.spanFileToken(_span)}.xlsx',
            AdminReportExcelBuilder.stockMovements(rows: async.valueOrNull!, span: _span, scopeLabel: scope),
          ),
        ),
        IconButton(tooltip: 'Refresh', onPressed: () => ref.invalidate(stockMovementsReportProvider(_span)), icon: const Icon(Icons.refresh)),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load stock movements', body: apiErrorText(e), onRetry: () => ref.invalidate(stockMovementsReportProvider(_span))),
        data: (rows) => ReportCard(
          title: 'Stock Movements (${rows.length})',
          child: rows.isEmpty
              ? const ReportEmpty('No stock movements in this period.')
              : DataTable(
                  key: const ValueKey('stock-movements-table'),
                  columns: const [
                    DataColumn(label: Text('Product')),
                    DataColumn(label: Text('Type')),
                    DataColumn(label: Text('Quantity'), numeric: true),
                    DataColumn(label: Text('Date')),
                  ],
                  rows: [
                    for (final r in rows)
                      DataRow(cells: [
                        DataCell(Text(r.productName, style: const TextStyle(fontWeight: FontWeight.w600))),
                        DataCell(Chip(label: Text(r.movementType), visualDensity: VisualDensity.compact)),
                        DataCell(Text(_qty(r.quantity))),
                        DataCell(Text(r.createdAt == null ? '—' : _isoDate(r.createdAt!))),
                      ]),
                  ],
                ),
        ),
      ),
    );
  }
}
