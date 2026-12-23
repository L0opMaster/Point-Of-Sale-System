import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/currency.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/period_picker.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'report_api.dart';
import 'report_excel_export.dart';
import 'report_widgets.dart';

String _q(final double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

/// Sales Summary (REPORTS_SALES_VIEW), ported from the POS's `SalesSummaryScreen` for the desktop: the period's net, gross, discount, tax
/// and order count over a wide table of one row per day. The period comes from the picker; the store from the App Bar (report_api.dart).
class SalesSummaryScreen extends ConsumerStatefulWidget {
  const SalesSummaryScreen({super.key});

  @override
  ConsumerState<SalesSummaryScreen> createState() => _SalesSummaryScreenState();
}

class _SalesSummaryScreenState extends ConsumerState<SalesSummaryScreen> {
  DateSpan _span = PeriodPicker.presets()['week']!;

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<SalesSummary> summary = ref.watch(salesSummaryProvider(_span));
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    String money(final double v) => formatAmount(v, currency);
    final String scope = reportScopeLabel(ref);
    final filters = <Widget>[
      PeriodPicker(span: _span, onChanged: (s) => setState(() => _span = s)),
      Chip(key: const ValueKey('report-scope'), avatar: const Icon(Icons.store_outlined, size: 18), label: Text(scope)),
    ];
    final actions = [
      ExcelExportButton(
        enabled: summary.valueOrNull != null,
        onExport: () => saveAdminWorkbook(
          context,
          ref,
          'sales_summary_${AdminReportExcelBuilder.spanFileToken(_span)}.xlsx',
          AdminReportExcelBuilder.salesSummary(
            summary: summary.valueOrNull!,
            span: _span,
            scopeLabel: scope,
            currency: currency,
          ),
        ),
      ),
      IconButton(key: const ValueKey('report-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(salesSummaryProvider(_span)), icon: const Icon(Icons.refresh)),
    ];
    return summary.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(filters: filters, actions: actions,
          child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the sales summary', body: apiErrorText(e), onRetry: () => ref.invalidate(salesSummaryProvider(_span)))),
      data: (s) => DataView(
        filters: filters,
        actions: actions,
        refreshing: summary.isRefreshing,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 12, runSpacing: 12, children: [
            ReportFigure('sales-net', 'Net sales', money(s.totals.net), Icons.point_of_sale),
            ReportFigure('sales-gross', 'Gross sales', money(s.totals.gross), Icons.receipt_long_outlined),
            ReportFigure('sales-discount', 'Discounts', money(s.totals.discount), Icons.percent),
            ReportFigure('sales-tax', 'Tax', money(s.totals.tax), Icons.request_quote_outlined),
            ReportFigure('sales-orders', 'Orders', '${s.totals.orders}', Icons.shopping_bag_outlined),
          ]),
          const SizedBox(height: 20),
          ReportCard(
            title: 'Per day',
            child: s.days.isEmpty
                ? const ReportEmpty('No sale in this period')
                : DataTable(
                    key: const ValueKey('sales-summary-table'),
                    columns: const [
                      DataColumn(label: Text('Date')),
                      DataColumn(label: Text('Orders'), numeric: true),
                      DataColumn(label: Text('Items sold'), numeric: true),
                      DataColumn(label: Text('Gross'), numeric: true),
                      DataColumn(label: Text('Discount'), numeric: true),
                      DataColumn(label: Text('Tax'), numeric: true),
                      DataColumn(label: Text('Net'), numeric: true),
                    ],
                    rows: [
                      for (final d in s.days)
                        DataRow(cells: [
                          DataCell(Text(d.date)),
                          DataCell(Text('${d.orders}')),
                          DataCell(Text(_q(d.quantity))),
                          DataCell(Text(money(d.gross))),
                          DataCell(Text(money(d.discount))),
                          DataCell(Text(money(d.tax))),
                          DataCell(Text(money(d.net), key: ValueKey('sales-day-net-${d.date}'), style: const TextStyle(fontWeight: FontWeight.w600))),
                        ]),
                    ],
                  ),
          ),
        ]),
      ),
    );
  }
}
