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

Widget _pagerBar(final int page, final int size, final int count, final int totalElements, final int totalPages, final ValueChanged<int> onPage) {
  if (totalPages <= 1 && page == 0) return const SizedBox.shrink();
  final int first = totalElements == 0 ? 0 : page * size + 1;
  final int last = (page * size + count).clamp(0, totalElements);
  return Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text('$first–$last of $totalElements'),
        const SizedBox(width: 8),
        IconButton(tooltip: 'Previous page', onPressed: page > 0 ? () => onPage(page - 1) : null, icon: const Icon(Icons.chevron_left)),
        IconButton(tooltip: 'Next page', onPressed: page + 1 < totalPages ? () => onPage(page + 1) : null, icon: const Icon(Icons.chevron_right)),
      ],
    ),
  );
}

// ── Sales by Item ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class SalesByItemScreen extends ConsumerStatefulWidget {
  const SalesByItemScreen({super.key});

  @override
  ConsumerState<SalesByItemScreen> createState() => _SalesByItemScreenState();
}

class _SalesByItemScreenState extends ConsumerState<SalesByItemScreen> {
  DateSpan _span = PeriodPicker.presets()['month']!;
  int _page = 0;

  @override
  Widget build(final BuildContext context) {
    ref.listen<StoreSelection>(storeSelectionProvider, (prev, next) {
      if (prev != next && _page != 0) setState(() => _page = 0);
    });
    final ReportPageQuery q = (span: _span, page: _page);
    final AsyncValue<PagedList<SalesByItemRow>> async = ref.watch(salesByItemProvider(q));
    final String cur = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final String scope = reportScopeLabel(ref);
    return DataView(
      filters: [
        PeriodPicker(span: _span, onChanged: (s) => setState(() { _span = s; _page = 0; })),
        Chip(key: const ValueKey('report-scope'), avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
      ],
      actions: [
        ExcelExportButton(
          enabled: async.valueOrNull != null,
          onExport: () async {
            final rows = await fetchAllAdminPages<SalesByItemRow>(
              auth: ref.read(authServiceProvider),
              path: '/api/reports/sales-by-item',
              query: {..._span.query, ...ref.read(storeQueryProvider), 'sort': 'revenue'},
              parse: SalesByItemRow.fromJson,
            );
            if (!context.mounted) return;
            await saveAdminWorkbook(
              context,
              ref,
              'sales_by_item_${AdminReportExcelBuilder.spanFileToken(_span)}.xlsx',
              AdminReportExcelBuilder.salesByItem(rows: rows, span: _span, scopeLabel: scope, currency: cur),
            );
          },
        ),
        IconButton(tooltip: 'Refresh', onPressed: () => ref.invalidate(salesByItemProvider(q)), icon: const Icon(Icons.refresh)),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load sales by item', body: apiErrorText(e), onRetry: () => ref.invalidate(salesByItemProvider(q))),
        data: (p) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ReportCard(
              title: 'Sales by Item (${p.totalElements})',
              child: p.rows.isEmpty
                  ? const ReportEmpty('No item sales in this period.')
                  : DataTable(
                      key: const ValueKey('sales-by-item-table'),
                      columns: const [
                        DataColumn(label: Text('Item')),
                        DataColumn(label: Text('Category')),
                        DataColumn(label: Text('Qty'), numeric: true),
                        DataColumn(label: Text('Net Sales'), numeric: true),
                        DataColumn(label: Text('COGS'), numeric: true),
                        DataColumn(label: Text('Gross Profit'), numeric: true),
                        DataColumn(label: Text('Margin'), numeric: true),
                      ],
                      rows: [
                        for (final r in p.rows)
                          DataRow(cells: [
                            DataCell(Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text(r.category ?? '—')),
                            DataCell(Text(_qty(r.quantitySold))),
                            DataCell(Text(formatAmount(r.netSales, cur))),
                            DataCell(Text(formatAmount(r.cogs, cur))),
                            DataCell(Text(formatAmount(r.grossProfit, cur))),
                            DataCell(Text('${r.grossMarginPercent.toStringAsFixed(1)}%')),
                          ]),
                      ],
                    ),
            ),
            _pagerBar(p.page, p.size, p.rows.length, p.totalElements, p.totalPages, (n) => setState(() => _page = n)),
          ],
        ),
      ),
    );
  }
}

// ── Sales by Category ──────────────────────────────────────────────────────────────────────────────────────────────────────────────

class SalesByCategoryScreen extends ConsumerStatefulWidget {
  const SalesByCategoryScreen({super.key});

  @override
  ConsumerState<SalesByCategoryScreen> createState() => _SalesByCategoryScreenState();
}

class _SalesByCategoryScreenState extends ConsumerState<SalesByCategoryScreen> {
  DateSpan _span = PeriodPicker.presets()['month']!;
  int _page = 0;

  @override
  Widget build(final BuildContext context) {
    ref.listen<StoreSelection>(storeSelectionProvider, (prev, next) {
      if (prev != next && _page != 0) setState(() => _page = 0);
    });
    final ReportPageQuery q = (span: _span, page: _page);
    final AsyncValue<PagedList<CategorySalesRow>> async = ref.watch(salesByCategoryProvider(q));
    final String cur = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final String scope = reportScopeLabel(ref);
    return DataView(
      filters: [
        PeriodPicker(span: _span, onChanged: (s) => setState(() { _span = s; _page = 0; })),
        Chip(key: const ValueKey('report-scope'), avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
      ],
      actions: [
        ExcelExportButton(
          enabled: async.valueOrNull != null,
          onExport: () async {
            final rows = await fetchAllAdminPages<CategorySalesRow>(
              auth: ref.read(authServiceProvider),
              path: '/api/reports/category-performance',
              query: {..._span.query, ...ref.read(storeQueryProvider)},
              parse: CategorySalesRow.fromJson,
            );
            if (!context.mounted) return;
            await saveAdminWorkbook(
              context,
              ref,
              'sales_by_category_${AdminReportExcelBuilder.spanFileToken(_span)}.xlsx',
              AdminReportExcelBuilder.salesByCategory(rows: rows, span: _span, scopeLabel: scope, currency: cur),
            );
          },
        ),
        IconButton(tooltip: 'Refresh', onPressed: () => ref.invalidate(salesByCategoryProvider(q)), icon: const Icon(Icons.refresh)),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load sales by category', body: apiErrorText(e), onRetry: () => ref.invalidate(salesByCategoryProvider(q))),
        data: (p) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ReportCard(
              title: 'Sales by Category (${p.totalElements})',
              child: p.rows.isEmpty
                  ? const ReportEmpty('No category sales in this period.')
                  : DataTable(
                      key: const ValueKey('sales-by-category-table'),
                      columns: const [
                        DataColumn(label: Text('Category')),
                        DataColumn(label: Text('Items Sold'), numeric: true),
                        DataColumn(label: Text('Total Sales'), numeric: true),
                      ],
                      rows: [
                        for (final r in p.rows)
                          DataRow(cells: [
                            DataCell(Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text(_qty(r.quantity))),
                            DataCell(Text(formatAmount(r.total, cur))),
                          ]),
                      ],
                    ),
            ),
            _pagerBar(p.page, p.size, p.rows.length, p.totalElements, p.totalPages, (n) => setState(() => _page = n)),
          ],
        ),
      ),
    );
  }
}

// ── Sales by Cashier ───────────────────────────────────────────────────────────────────────────────────────────────────────────────

class SalesByCashierScreen extends ConsumerStatefulWidget {
  const SalesByCashierScreen({super.key});

  @override
  ConsumerState<SalesByCashierScreen> createState() => _SalesByCashierScreenState();
}

class _SalesByCashierScreenState extends ConsumerState<SalesByCashierScreen> {
  DateSpan _span = PeriodPicker.presets()['month']!;
  int _page = 0;

  @override
  Widget build(final BuildContext context) {
    ref.listen<StoreSelection>(storeSelectionProvider, (prev, next) {
      if (prev != next && _page != 0) setState(() => _page = 0);
    });
    final ReportPageQuery q = (span: _span, page: _page);
    final AsyncValue<PagedList<CashierSalesRow>> async = ref.watch(salesByCashierProvider(q));
    final String cur = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final String scope = reportScopeLabel(ref);
    return DataView(
      filters: [
        PeriodPicker(span: _span, onChanged: (s) => setState(() { _span = s; _page = 0; })),
        Chip(key: const ValueKey('report-scope'), avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
      ],
      actions: [
        ExcelExportButton(
          enabled: async.valueOrNull != null,
          onExport: () async {
            final rows = await fetchAllAdminPages<CashierSalesRow>(
              auth: ref.read(authServiceProvider),
              path: '/api/reports/cashier-performance',
              query: {..._span.query, ...ref.read(storeQueryProvider)},
              parse: CashierSalesRow.fromJson,
            );
            if (!context.mounted) return;
            await saveAdminWorkbook(
              context,
              ref,
              'sales_by_cashier_${AdminReportExcelBuilder.spanFileToken(_span)}.xlsx',
              AdminReportExcelBuilder.salesByCashier(rows: rows, span: _span, scopeLabel: scope, currency: cur),
            );
          },
        ),
        IconButton(tooltip: 'Refresh', onPressed: () => ref.invalidate(salesByCashierProvider(q)), icon: const Icon(Icons.refresh)),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load sales by cashier', body: apiErrorText(e), onRetry: () => ref.invalidate(salesByCashierProvider(q))),
        data: (p) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ReportCard(
              title: 'Sales by Cashier (${p.totalElements})',
              child: p.rows.isEmpty
                  ? const ReportEmpty('No cashier sales in this period.')
                  : DataTable(
                      key: const ValueKey('sales-by-cashier-table'),
                      columns: const [
                        DataColumn(label: Text('Cashier')),
                        DataColumn(label: Text('Orders'), numeric: true),
                        DataColumn(label: Text('Total Sales'), numeric: true),
                      ],
                      rows: [
                        for (final r in p.rows)
                          DataRow(cells: [
                            DataCell(Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text('${r.salesCount}')),
                            DataCell(Text(formatAmount(r.salesTotal, cur))),
                          ]),
                      ],
                    ),
            ),
            _pagerBar(p.page, p.size, p.rows.length, p.totalElements, p.totalPages, (n) => setState(() => _page = n)),
          ],
        ),
      ),
    );
  }
}

// ── Sales by Payment Type ──────────────────────────────────────────────────────────────────────────────────────────────────────────

class SalesByPaymentScreen extends ConsumerStatefulWidget {
  const SalesByPaymentScreen({super.key});

  @override
  ConsumerState<SalesByPaymentScreen> createState() => _SalesByPaymentScreenState();
}

class _SalesByPaymentScreenState extends ConsumerState<SalesByPaymentScreen> {
  DateSpan _span = PeriodPicker.presets()['month']!;
  int _page = 0;

  @override
  Widget build(final BuildContext context) {
    ref.listen<StoreSelection>(storeSelectionProvider, (prev, next) {
      if (prev != next && _page != 0) setState(() => _page = 0);
    });
    final ReportPageQuery q = (span: _span, page: _page);
    final AsyncValue<PagedList<PaymentMixRow>> async = ref.watch(salesByPaymentProvider(q));
    final String cur = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final String scope = reportScopeLabel(ref);
    return DataView(
      filters: [
        PeriodPicker(span: _span, onChanged: (s) => setState(() { _span = s; _page = 0; })),
        Chip(key: const ValueKey('report-scope'), avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
      ],
      actions: [
        ExcelExportButton(
          enabled: async.valueOrNull != null,
          onExport: () async {
            final rows = await fetchAllAdminPages<PaymentMixRow>(
              auth: ref.read(authServiceProvider),
              path: '/api/reports/payment-mix',
              query: {..._span.query, ...ref.read(storeQueryProvider)},
              parse: PaymentMixRow.fromJson,
            );
            if (!context.mounted) return;
            await saveAdminWorkbook(
              context,
              ref,
              'sales_by_payment_${AdminReportExcelBuilder.spanFileToken(_span)}.xlsx',
              AdminReportExcelBuilder.salesByPayment(rows: rows, span: _span, scopeLabel: scope, currency: cur),
            );
          },
        ),
        IconButton(tooltip: 'Refresh', onPressed: () => ref.invalidate(salesByPaymentProvider(q)), icon: const Icon(Icons.refresh)),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load payment mix', body: apiErrorText(e), onRetry: () => ref.invalidate(salesByPaymentProvider(q))),
        data: (p) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ReportCard(
              title: 'Sales by Payment Type (${p.totalElements})',
              child: p.rows.isEmpty
                  ? const ReportEmpty('No payments in this period.')
                  : DataTable(
                      key: const ValueKey('sales-by-payment-table'),
                      columns: const [
                        DataColumn(label: Text('Payment Method')),
                        DataColumn(label: Text('Transactions'), numeric: true),
                        DataColumn(label: Text('Total'), numeric: true),
                      ],
                      rows: [
                        for (final r in p.rows)
                          DataRow(cells: [
                            DataCell(Text(r.method.replaceAll('_', ' '), style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text('${r.count}')),
                            DataCell(Text(formatAmount(r.total, cur))),
                          ]),
                      ],
                    ),
            ),
            _pagerBar(p.page, p.size, p.rows.length, p.totalElements, p.totalPages, (n) => setState(() => _page = n)),
          ],
        ),
      ),
    );
  }
}

// ── Discounts Report ───────────────────────────────────────────────────────────────────────────────────────────────────────────────

class DiscountsReportScreen extends ConsumerStatefulWidget {
  const DiscountsReportScreen({super.key});

  @override
  ConsumerState<DiscountsReportScreen> createState() => _DiscountsReportScreenState();
}

class _DiscountsReportScreenState extends ConsumerState<DiscountsReportScreen> {
  DateSpan _span = PeriodPicker.presets()['month']!;
  int _page = 0;

  @override
  Widget build(final BuildContext context) {
    ref.listen<StoreSelection>(storeSelectionProvider, (prev, next) {
      if (prev != next && _page != 0) setState(() => _page = 0);
    });
    final ReportPageQuery q = (span: _span, page: _page);
    final AsyncValue<DiscountReportView> async = ref.watch(discountReportProvider(q));
    final String cur = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final String scope = reportScopeLabel(ref);
    return DataView(
      filters: [
        PeriodPicker(span: _span, onChanged: (s) => setState(() { _span = s; _page = 0; })),
        Chip(key: const ValueKey('report-scope'), avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
      ],
      actions: [
        ExcelExportButton(
          enabled: async.valueOrNull != null,
          onExport: () async {
            final rows = await fetchAllAdminPages<DiscountReportRow>(
              auth: ref.read(authServiceProvider),
              path: '/api/reports/discounts',
              query: {..._span.query, ...ref.read(storeQueryProvider)},
              parse: DiscountReportRow.fromJson,
              extractPage: (b) => (b['rows'] as Map<String, dynamic>?) ?? const {},
            );
            if (!context.mounted) return;
            await saveAdminWorkbook(
              context,
              ref,
              'discounts_${AdminReportExcelBuilder.spanFileToken(_span)}.xlsx',
              AdminReportExcelBuilder.discounts(rows: rows, span: _span, scopeLabel: scope, currency: cur),
            );
          },
        ),
        IconButton(tooltip: 'Refresh', onPressed: () => ref.invalidate(discountReportProvider(q)), icon: const Icon(Icons.refresh)),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load discounts report', body: apiErrorText(e), onRetry: () => ref.invalidate(discountReportProvider(q))),
        data: (v) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(spacing: 12, runSpacing: 12, children: [
              ReportFigure('discounts-count', 'Discounts applied', '${v.totalCount}', Icons.discount_outlined),
              ReportFigure('discounts-total', 'Total discounted', formatAmount(v.totalAmount, cur), Icons.money_off_outlined),
            ]),
            const SizedBox(height: 16),
            ReportCard(
              title: 'Discounted Sales (${v.page.totalElements})',
              child: v.page.rows.isEmpty
                  ? const ReportEmpty('No discounts applied in this period.')
                  : DataTable(
                      key: const ValueKey('discounts-report-table'),
                      columns: const [
                        DataColumn(label: Text('Sale #')),
                        DataColumn(label: Text('Date')),
                        DataColumn(label: Text('Staff')),
                        DataColumn(label: Text('Type')),
                        DataColumn(label: Text('Reason')),
                        DataColumn(label: Text('Amount'), numeric: true),
                      ],
                      rows: [
                        for (final r in v.page.rows)
                          DataRow(cells: [
                            DataCell(Text(r.saleNumber, style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text(r.date)),
                            DataCell(Text(r.employeeName ?? '—')),
                            DataCell(Text(r.discountType ?? '—')),
                            DataCell(Text(r.reason ?? '—')),
                            DataCell(Text(formatAmount(r.amount, cur))),
                          ]),
                      ],
                    ),
            ),
            _pagerBar(v.page.page, v.page.size, v.page.rows.length, v.page.totalElements, v.page.totalPages, (n) => setState(() => _page = n)),
          ],
        ),
      ),
    );
  }
}

// ── Taxes Report ───────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class TaxesReportScreen extends ConsumerStatefulWidget {
  const TaxesReportScreen({super.key});

  @override
  ConsumerState<TaxesReportScreen> createState() => _TaxesReportScreenState();
}

class _TaxesReportScreenState extends ConsumerState<TaxesReportScreen> {
  DateSpan _span = PeriodPicker.presets()['month']!;
  int _page = 0;

  @override
  Widget build(final BuildContext context) {
    ref.listen<StoreSelection>(storeSelectionProvider, (prev, next) {
      if (prev != next && _page != 0) setState(() => _page = 0);
    });
    final ReportPageQuery q = (span: _span, page: _page);
    final AsyncValue<TaxReportView> async = ref.watch(taxReportProvider(q));
    final String cur = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final String scope = reportScopeLabel(ref);
    return DataView(
      filters: [
        PeriodPicker(span: _span, onChanged: (s) => setState(() { _span = s; _page = 0; })),
        Chip(key: const ValueKey('report-scope'), avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
      ],
      actions: [
        ExcelExportButton(
          enabled: async.valueOrNull != null,
          onExport: () async {
            final rows = await fetchAllAdminPages<TaxReportDayRow>(
              auth: ref.read(authServiceProvider),
              path: '/api/reports/tax-report',
              query: {..._span.query, ...ref.read(storeQueryProvider)},
              parse: TaxReportDayRow.fromJson,
              extractPage: (b) => (b['rows'] as Map<String, dynamic>?) ?? const {},
            );
            if (!context.mounted) return;
            await saveAdminWorkbook(
              context,
              ref,
              'taxes_${AdminReportExcelBuilder.spanFileToken(_span)}.xlsx',
              AdminReportExcelBuilder.taxes(
                rows: rows,
                totalTax: async.valueOrNull?.totalTaxCollected ?? 0,
                span: _span,
                scopeLabel: scope,
                currency: cur,
              ),
            );
          },
        ),
        IconButton(tooltip: 'Refresh', onPressed: () => ref.invalidate(taxReportProvider(q)), icon: const Icon(Icons.refresh)),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load tax report', body: apiErrorText(e), onRetry: () => ref.invalidate(taxReportProvider(q))),
        data: (v) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(spacing: 12, runSpacing: 12, children: [
              ReportFigure('tax-total', 'Total tax collected', formatAmount(v.totalTaxCollected, cur), Icons.request_quote_outlined),
            ]),
            const SizedBox(height: 16),
            ReportCard(
              title: 'Tax by Day (${v.page.totalElements})',
              child: v.page.rows.isEmpty
                  ? const ReportEmpty('No taxable sales in this period.')
                  : DataTable(
                      key: const ValueKey('taxes-report-table'),
                      columns: const [
                        DataColumn(label: Text('Date')),
                        DataColumn(label: Text('Sales'), numeric: true),
                        DataColumn(label: Text('Taxable Sales'), numeric: true),
                        DataColumn(label: Text('Tax Collected'), numeric: true),
                      ],
                      rows: [
                        for (final r in v.page.rows)
                          DataRow(cells: [
                            DataCell(Text(r.date, style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text('${r.salesCount}')),
                            DataCell(Text(formatAmount(r.taxableSales, cur))),
                            DataCell(Text(formatAmount(r.taxCollected, cur))),
                          ]),
                      ],
                    ),
            ),
            _pagerBar(v.page.page, v.page.size, v.page.rows.length, v.page.totalElements, v.page.totalPages, (n) => setState(() => _page = n)),
          ],
        ),
      ),
    );
  }
}
