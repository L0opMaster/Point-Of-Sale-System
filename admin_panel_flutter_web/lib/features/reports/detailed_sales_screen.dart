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

/// Detailed Sales - the POS's "Receipts" report (`SalesReportScreen`, REPORTS_SALES_VIEW): every sale of the period in a wide table - bill,
/// date, customer, cashier, payment, gross, discount, tax, net, paid, balance, status - with the period's figures over it. The server pages
/// it ([salesPageSize] a page), so the pager asks for the next page instead of holding every sale. Store: the App Bar (report_api.dart).
class DetailedSalesScreen extends ConsumerStatefulWidget {
  const DetailedSalesScreen({super.key});

  @override
  ConsumerState<DetailedSalesScreen> createState() => _DetailedSalesScreenState();
}

class _DetailedSalesScreenState extends ConsumerState<DetailedSalesScreen> {
  DateSpan _span = DateSpan.today();
  int _page = 0;

  @override
  Widget build(final BuildContext context) {
    ref.listen<StoreSelection>(storeSelectionProvider, (prev, next) {
      if (prev != next && _page != 0) {
        setState(() => _page = 0);
      }
    });
    final AsyncValue<SalesPage> sales = ref.watch(salesPageProvider((_span, _page)));
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    String money(final double v) => formatAmount(v, currency);
    final String scope = reportScopeLabel(ref);
    final filters = <Widget>[
      PeriodPicker(span: _span, onChanged: (s) => setState(() {
            _span = s;
            _page = 0;
          })),
      Chip(key: const ValueKey('report-scope'), avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
    ];
    final actions = [
      ExcelExportButton(
        enabled: sales.valueOrNull != null,
        onExport: () async {
          final allRows = await fetchAllAdminPages<SaleRow>(
            auth: ref.read(authServiceProvider),
            path: '/api/reports/sales',
            query: {..._span.query, ...ref.read(storeQueryProvider)},
            parse: SaleRow.fromJson,
            extractPage: (body) => (body['sales'] as Map<String, dynamic>?) ?? const {},
          );
          if (!context.mounted) return;
          await saveAdminWorkbook(
            context,
            ref,
            'detailed_sales_${AdminReportExcelBuilder.spanFileToken(_span)}.xlsx',
            AdminReportExcelBuilder.detailedSales(
              rows: allRows,
              summary: sales.valueOrNull!,
              span: _span,
              scopeLabel: scope,
              currency: currency,
            ),
          );
        },
      ),
      IconButton(key: const ValueKey('report-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(salesPageProvider((_span, _page))), icon: const Icon(Icons.refresh)),
    ];
    return sales.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(filters: filters, actions: actions,
          child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the sales', body: apiErrorText(e), onRetry: () => ref.invalidate(salesPageProvider((_span, _page))))),
      data: (p) {
        final int pages = p.total == 0 ? 1 : ((p.total + salesPageSize - 1) ~/ salesPageSize);
        final int first = p.total == 0 ? 0 : _page * salesPageSize + 1;
        final int last = _page * salesPageSize + p.rows.length;
        return DataView(
          filters: filters,
          actions: actions,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 12, runSpacing: 12, children: [
              ReportFigure('detail-count', 'Sales', '${p.count}', Icons.receipt_long_outlined),
              ReportFigure('detail-net', 'Net sales', money(p.netSales), Icons.point_of_sale),
              ReportFigure('detail-gross', 'Gross sales', money(p.grossSales), Icons.payments_outlined),
              ReportFigure('detail-average', 'Average sale', money(p.average), Icons.functions),
            ]),
            const SizedBox(height: 20),
            ReportCard(
              title: 'Sales',
              child: p.rows.isEmpty
                  ? const ReportEmpty('No sale in this period')
                  : DataTable(
                      key: const ValueKey('detailed-sales-table'),
                      columnSpacing: 28,
                      columns: const [
                        DataColumn(label: Text('Bill')),
                        DataColumn(label: Text('Date')),
                        DataColumn(label: Text('Customer')),
                        DataColumn(label: Text('Cashier')),
                        DataColumn(label: Text('Payment')),
                        DataColumn(label: Text('Items'), numeric: true),
                        DataColumn(label: Text('Gross'), numeric: true),
                        DataColumn(label: Text('Discount'), numeric: true),
                        DataColumn(label: Text('Tax'), numeric: true),
                        DataColumn(label: Text('Net'), numeric: true),
                        DataColumn(label: Text('Paid'), numeric: true),
                        DataColumn(label: Text('Balance'), numeric: true),
                        DataColumn(label: Text('Status')),
                      ],
                      rows: [
                        for (final r in p.rows)
                          DataRow(cells: [
                            DataCell(Text(r.number ?? '#${r.id}', style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text(r.date)),
                            DataCell(Text(r.customer ?? 'Walk-in')),
                            DataCell(Text(r.cashier ?? '—')),
                            DataCell(Text(r.payment ?? '—')),
                            DataCell(Text('${r.items}')),
                            DataCell(Text(money(r.gross))),
                            DataCell(Text(money(r.discount))),
                            DataCell(Text(money(r.tax))),
                            DataCell(Text(money(r.net), key: ValueKey('sale-net-${r.id}'))),
                            DataCell(Text(money(r.paid))),
                            DataCell(Text(money(r.balance), style: TextStyle(color: r.balance > 0 ? Theme.of(context).colorScheme.error : null))),
                            DataCell(Text(r.status)),
                          ]),
                      ],
                    ),
            ),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              Text('$first–$last of ${p.total}', key: const ValueKey('sales-pager')),
              IconButton(key: const ValueKey('sales-prev'), tooltip: 'Previous page', onPressed: _page == 0 ? null : () => setState(() => _page--), icon: const Icon(Icons.chevron_left)),
              IconButton(key: const ValueKey('sales-next'), tooltip: 'Next page', onPressed: _page + 1 >= pages ? null : () => setState(() => _page++), icon: const Icon(Icons.chevron_right)),
            ]),
          ]),
        );
      },
    );
  }
}
