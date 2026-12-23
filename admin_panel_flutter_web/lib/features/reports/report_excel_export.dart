import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/widgets/period_picker.dart';
import '../finance/finance_api.dart';
import 'report_api.dart';

/// Seam for saving/downloading `.xlsx` files in Web Admin (browser download in
/// production, replaceable in widget tests).
abstract class AdminExcelExporter {
  Future<void> save(final String filename, final Uint8List bytes);
}

class BrowserExcelExporter implements AdminExcelExporter {
  const BrowserExcelExporter();

  @override
  Future<void> save(final String filename, final Uint8List bytes) async {
    await downloadFileOnWeb(filename, bytes);
  }
}

final adminExcelExporterProvider =
    Provider<AdminExcelExporter>((ref) => const BrowserExcelExporter());

/// Reusable "Export Excel" button for Web Admin Reports & Finance toolbars.
class ExcelExportButton extends StatefulWidget {
  const ExcelExportButton({
    super.key,
    required this.onExport,
    this.enabled = true,
  });

  final Future<void> Function() onExport;
  final bool enabled;

  @override
  State<ExcelExportButton> createState() => _ExcelExportButtonState();
}

class _ExcelExportButtonState extends State<ExcelExportButton> {
  bool _busy = false;

  Future<void> _run() async {
    if (_busy || !widget.enabled) return;
    setState(() => _busy = true);
    try {
      await widget.onExport();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Excel export failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(final BuildContext context) => OutlinedButton.icon(
        key: const ValueKey('report-export-excel'),
        onPressed: (widget.enabled && !_busy) ? _run : null,
        icon: _busy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.table_view_outlined, size: 18),
        label: Text(_busy ? 'Exporting...' : 'Export Excel'),
      );
}

Future<void> saveAdminWorkbook(
  final BuildContext context,
  final WidgetRef ref,
  final String filename,
  final ExcelWorkbook workbook,
) async {
  final safeName =
      filename.toLowerCase().endsWith('.xlsx') ? filename : '$filename.xlsx';
  await ref.read(adminExcelExporterProvider).save(safeName, workbook.encode());
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Exported $safeName')),
    );
  }
}

Future<List<T>> fetchAllAdminPages<T>({
  required final AuthService auth,
  required final String path,
  required final Map<String, dynamic> query,
  required final T Function(Map<String, dynamic>) parse,
  final Map<String, dynamic> Function(Map<String, dynamic>)? extractPage,
}) async {
  final all = <T>[];
  var page = 0;
  var totalPages = 1;
  while (page < totalPages && page < 200) {
    final res = await auth.client.get<Map<String, dynamic>>(
      path,
      queryParameters: {...query, 'page': page, 'size': 200},
    );
    final body = res.data ?? const <String, dynamic>{};
    final pageMap = extractPage != null ? extractPage(body) : body;
    final rawContent = pageMap['content'];
    if (rawContent is List) {
      for (final item in rawContent) {
        if (item is Map<String, dynamic>) {
          all.add(parse(item));
        }
      }
    }
    final tp = pageMap['totalPages'];
    totalPages = tp is num ? tp.toInt() : 1;
    if (rawContent is! List || rawContent.isEmpty) break;
    page++;
  }
  return all;
}

class AdminReportExcelBuilder {
  const AdminReportExcelBuilder._();

  static String spanLabel(final DateSpan span) =>
      '${isoDate(span.from)} - ${isoDate(span.to)}';

  static String spanFileToken(final DateSpan span) =>
      '${isoDate(span.from)}_${isoDate(span.to)}';

  static ExcelWorkbook salesSummary({
    required final SalesSummary summary,
    required final DateSpan span,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Sales Summary');
    sheet.addTitle('Sales Summary', '${spanLabel(span)} · $scopeLabel ($currency)');
    sheet.addBlankRow();
    sheet.addKeyValueSection('Summary', [
      MapEntry('Net sales', summary.totals.net),
      MapEntry('Gross sales', summary.totals.gross),
      MapEntry('Discounts', summary.totals.discount),
      MapEntry('Tax', summary.totals.tax),
      MapEntry('Orders', summary.totals.orders),
      MapEntry('Items sold', summary.totals.quantity),
    ]);
    sheet.addBlankRow();
    sheet.addTable(
      const ['Date', 'Orders', 'Items sold', 'Gross', 'Discount', 'Tax', 'Net'],
      [
        for (final d in summary.days)
          [d.date, d.orders, d.quantity, d.gross, d.discount, d.tax, d.net],
      ],
      totals: [
        'Total',
        summary.totals.orders,
        summary.totals.quantity,
        summary.totals.gross,
        summary.totals.discount,
        summary.totals.tax,
        summary.totals.net,
      ],
    );
    return wb;
  }

  static ExcelWorkbook detailedSales({
    required final List<SaleRow> rows,
    required final SalesPage summary,
    required final DateSpan span,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Detailed Sales');
    sheet.addTitle('Detailed Sales', '${spanLabel(span)} · $scopeLabel ($currency)');
    sheet.addBlankRow();
    sheet.addKeyValueSection('Summary', [
      MapEntry('Sales', summary.count),
      MapEntry('Net sales', summary.netSales),
      MapEntry('Gross sales', summary.grossSales),
      MapEntry('Average sale', summary.average),
    ]);
    sheet.addBlankRow();
    sheet.addTable(
      const [
        'Bill',
        'Date',
        'Customer',
        'Cashier',
        'Payment',
        'Items',
        'Gross',
        'Discount',
        'Tax',
        'Net',
        'Paid',
        'Balance',
        'Status',
      ],
      [
        for (final r in rows)
          [
            r.number ?? '#${r.id}',
            r.date,
            r.customer ?? 'Walk-in',
            r.cashier ?? '',
            r.payment ?? '',
            r.items,
            r.gross,
            r.discount,
            r.tax,
            r.net,
            r.paid,
            r.balance,
            r.status,
          ],
      ],
      totals: [
        'Total',
        '',
        '',
        '',
        '',
        rows.fold<int>(0, (s, r) => s + r.items),
        rows.fold<double>(0, (s, r) => s + r.gross),
        rows.fold<double>(0, (s, r) => s + r.discount),
        rows.fold<double>(0, (s, r) => s + r.tax),
        rows.fold<double>(0, (s, r) => s + r.net),
        rows.fold<double>(0, (s, r) => s + r.paid),
        rows.fold<double>(0, (s, r) => s + r.balance),
        '',
      ],
    );
    return wb;
  }

  static ExcelWorkbook salesByItem({
    required final List<SalesByItemRow> rows,
    required final DateSpan span,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Sales by Item');
    sheet.addTitle('Sales by Item', '${spanLabel(span)} · $scopeLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      const ['Item', 'SKU', 'Category', 'Qty', 'Gross Sales', 'Discount', 'Net Sales', 'COGS', 'Gross Profit', 'Margin %'],
      [
        for (final r in rows)
          [
            r.name,
            r.sku ?? '',
            r.category ?? '',
            r.quantitySold,
            r.grossSales,
            r.discount,
            r.netSales,
            r.cogs,
            r.grossProfit,
            r.grossMarginPercent,
          ],
      ],
      totals: [
        'Total',
        '',
        '',
        rows.fold<double>(0, (s, r) => s + r.quantitySold),
        rows.fold<double>(0, (s, r) => s + r.grossSales),
        rows.fold<double>(0, (s, r) => s + r.discount),
        rows.fold<double>(0, (s, r) => s + r.netSales),
        rows.fold<double>(0, (s, r) => s + r.cogs),
        rows.fold<double>(0, (s, r) => s + r.grossProfit),
        '',
      ],
    );
    return wb;
  }

  static ExcelWorkbook salesByCategory({
    required final List<CategorySalesRow> rows,
    required final DateSpan span,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Sales by Category');
    sheet.addTitle('Sales by Category', '${spanLabel(span)} · $scopeLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      const ['Category', 'Items Sold', 'Total Sales'],
      [
        for (final r in rows) [r.name, r.quantity, r.total],
      ],
      totals: [
        'Total',
        rows.fold<double>(0, (s, r) => s + r.quantity),
        rows.fold<double>(0, (s, r) => s + r.total),
      ],
    );
    return wb;
  }

  static ExcelWorkbook salesByCashier({
    required final List<CashierSalesRow> rows,
    required final DateSpan span,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Sales by Cashier');
    sheet.addTitle('Sales by Cashier', '${spanLabel(span)} · $scopeLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      const ['Cashier', 'Orders', 'Total Sales'],
      [
        for (final r in rows) [r.name, r.salesCount, r.salesTotal],
      ],
      totals: [
        'Total',
        rows.fold<int>(0, (s, r) => s + r.salesCount),
        rows.fold<double>(0, (s, r) => s + r.salesTotal),
      ],
    );
    return wb;
  }

  static ExcelWorkbook salesByPayment({
    required final List<PaymentMixRow> rows,
    required final DateSpan span,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Sales by Payment Type');
    sheet.addTitle('Sales by Payment Type', '${spanLabel(span)} · $scopeLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      const ['Payment Method', 'Transactions', 'Total'],
      [
        for (final r in rows) [r.method, r.count, r.total],
      ],
      totals: [
        'Total',
        rows.fold<int>(0, (s, r) => s + r.count),
        rows.fold<double>(0, (s, r) => s + r.total),
      ],
    );
    return wb;
  }

  static ExcelWorkbook salesByModifier({
    required final List<ModifierSalesRow> rows,
    required final DateSpan span,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Sales by Modifier');
    sheet.addTitle('Sales by Modifier', '${spanLabel(span)} · $scopeLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      const ['Modifier Group', 'Option', 'Qty', 'Revenue'],
      [
        for (final r in rows) [r.groupName, r.optionName, r.quantity, r.revenue],
      ],
      totals: [
        'Total',
        '',
        rows.fold<double>(0, (s, r) => s + r.quantity),
        rows.fold<double>(0, (s, r) => s + r.revenue),
      ],
    );
    return wb;
  }

  static ExcelWorkbook discounts({
    required final List<DiscountReportRow> rows,
    required final DateSpan span,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Discounts');
    sheet.addTitle('Discounts', '${spanLabel(span)} · $scopeLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      const ['Sale #', 'Date', 'Staff', 'Type', 'Reason', 'Amount'],
      [
        for (final r in rows)
          [r.saleNumber, r.date, r.employeeName ?? '', r.discountType ?? '', r.reason ?? '', r.amount],
      ],
      totals: [
        'Total',
        '',
        '',
        '',
        '',
        rows.fold<double>(0, (s, r) => s + r.amount),
      ],
    );
    return wb;
  }

  static ExcelWorkbook taxes({
    required final List<TaxReportDayRow> rows,
    required final double totalTax,
    required final DateSpan span,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Taxes');
    sheet.addTitle('Taxes', '${spanLabel(span)} · $scopeLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      const ['Date', 'Sales', 'Taxable Sales', 'Tax Collected'],
      [
        for (final r in rows) [r.date, r.salesCount, r.taxableSales, r.taxCollected],
      ],
      totals: [
        'Total',
        rows.fold<int>(0, (s, r) => s + r.salesCount),
        rows.fold<double>(0, (s, r) => s + r.taxableSales),
        totalTax,
      ],
    );
    return wb;
  }

  static ExcelWorkbook profitLoss({
    required final ProfitLoss pl,
    required final DateSpan span,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Profit & Loss');
    sheet.addTitle('Profit & Loss', '${spanLabel(span)} · ${pl.storeName ?? scopeLabel} ($currency)');
    sheet.addBlankRow();
    sheet.addKeyValueSection('Statement', [
      MapEntry('Profit mode', pl.profitMode),
      MapEntry('Sales revenue', pl.of('salesRevenue')),
      MapEntry('Other income', pl.of('otherIncome')),
      MapEntry('Total income', pl.of('totalIncome')),
      MapEntry('Cost of goods sold', pl.of('cogs')),
      MapEntry('Gross profit', pl.of('grossProfit')),
      MapEntry('Gross margin %', pl.of('grossMarginPercent')),
      MapEntry('Expenses', pl.of('expenses')),
      MapEntry('Payroll', pl.of('payroll')),
      MapEntry('Employee expenses', pl.of('employeeExpenses')),
      if (pl.totals['dailyPurchasesIncluded'] == true)
        MapEntry('Day-to-day purchases', pl.of('dailyPurchases')),
      MapEntry('Supplier purchases', pl.of('supplierPurchases')),
      MapEntry('Operating expenses', pl.of('operatingExpenses')),
      MapEntry('Net profit', pl.of('netProfit')),
      MapEntry('Net margin %', pl.of('netMarginPercent')),
    ]);
    if (pl.inventoryContext != null) {
      final ctx = pl.inventoryContext!;
      sheet.addBlankRow();
      sheet.addKeyValueSection('Inventory & Supplier Activity', [
        MapEntry('Ordered', ctx['orderedValue'] ?? 0),
        MapEntry('Received', ctx['receivedValue'] ?? 0),
        MapEntry('Billed', ctx['billedValue'] ?? 0),
        MapEntry('Paid', ctx['paidValue'] ?? 0),
        MapEntry('Outstanding', ctx['outstandingValue'] ?? 0),
        MapEntry('Stock Valuation', ctx['stockValuation'] ?? 0),
      ]);
    }
    if (pl.expenseByCategory.isNotEmpty) {
      final exp = wb.addSheet('Expenses by Category');
      exp.addTable(
        const ['Category', 'Entries', 'Amount'],
        [
          for (final c in pl.expenseByCategory)
            ['${c['nameEn'] ?? c['key'] ?? ''}', c['count'] ?? 0, c['amount'] ?? 0],
        ],
      );
    }
    if (pl.byStore.isNotEmpty) {
      final st = wb.addSheet('By Store');
      st.addTable(
        const ['Store', 'Sales Revenue', 'COGS', 'Other Income', 'Operating Expenses', 'Net Profit'],
        [
          for (final s in pl.byStore)
            [
              s['storeName'] ?? '',
              s['salesRevenue'] ?? 0,
              s['cogs'] ?? 0,
              s['otherIncome'] ?? 0,
              s['operatingExpenses'] ?? 0,
              s['netProfit'] ?? 0,
            ],
        ],
      );
    }
    if (pl.daily.isNotEmpty) {
      final day = wb.addSheet('Per Day');
      day.addTable(
        const ['Date', 'Sales Revenue', 'Other Income', 'COGS', 'Gross Profit', 'Operating Expenses', 'Net Profit'],
        [
          for (final d in pl.daily)
            [
              d['date'] ?? '',
              d['salesRevenue'] ?? 0,
              d['otherIncome'] ?? 0,
              d['cogs'] ?? 0,
              d['grossProfit'] ?? 0,
              d['operatingExpenses'] ?? 0,
              d['netProfit'] ?? 0,
            ],
        ],
      );
    }
    return wb;
  }

  static ExcelWorkbook incomeReport({
    required final IncomeReport report,
    required final DateSpan span,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Income');
    sheet.addTitle('Income Report', '${spanLabel(span)} · $scopeLabel ($currency)');
    sheet.addBlankRow();
    sheet.addKeyValueSection('Summary', [
      MapEntry('Total Income', report.totalIncome),
      MapEntry('Sales Revenue', report.salesRevenue),
      MapEntry('Other Income', report.otherIncome),
      MapEntry('Cash Received', report.cashReceivedOnSales),
      MapEntry('Receivable', report.receivableOutstanding),
      MapEntry('Tax Collected', report.taxCollected),
    ]);
    if (report.byChannel.isNotEmpty) {
      sheet.addBlankRow();
      sheet.addSection('By Channel');
      sheet.addTable(
        const ['Channel', 'Entries', 'Amount'],
        [
          for (final c in report.byChannel) [c.name, c.count, c.amount],
        ],
      );
    }
    final rowsSheet = wb.addSheet('Income Entries');
    rowsSheet.addTable(
      const ['Date', 'Source', 'Document', 'Channel', 'Counterparty', 'Category', 'Status', 'Method', 'Amount', 'Received', 'Outstanding'],
      [
        for (final r in report.rows)
          [
            r.date,
            r.source,
            r.documentNumber,
            r.channel,
            r.counterparty,
            r.category,
            r.status,
            r.paymentMethod,
            r.amount,
            r.cashReceived,
            r.outstanding,
          ],
      ],
    );
    return wb;
  }

  static ExcelWorkbook cogsReport({
    required final CogsReport report,
    required final DateSpan span,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('COGS');
    sheet.addTitle('Cost of Goods Sold', '${spanLabel(span)} · $scopeLabel ($currency)');
    sheet.addBlankRow();
    sheet.addKeyValueSection('Summary', [
      MapEntry('Revenue', report.revenue),
      MapEntry('COGS', report.cogs),
      MapEntry('Gross Profit', report.grossProfit),
      MapEntry('Gross Margin %', report.grossMarginPercent),
    ]);
    sheet.addBlankRow();
    sheet.addTable(
      const ['Date', 'Sale', 'Store', 'Product', 'SKU', 'Category', 'Qty', 'Unit Cost', 'Revenue', 'COGS', 'Gross Profit'],
      [
        for (final r in report.rows)
          [r.date, r.saleNumber, r.storeName, r.productName, r.sku, r.categoryName, r.quantitySold, r.unitCost, r.revenue, r.cogs, r.grossProfit],
      ],
    );
    return wb;
  }

  static ExcelWorkbook purchaseCost({
    required final PurchaseCostReport report,
    required final DateSpan span,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Purchase Cost');
    sheet.addTitle('Purchase Cost', '${spanLabel(span)} · ${report.costBasis} · $scopeLabel ($currency)');
    sheet.addBlankRow();
    sheet.addKeyValueSection('Summary', [
      MapEntry('Total Purchase Cost', report.totalPurchaseCost),
      MapEntry('Net Purchase Cost', report.netPurchaseCost),
      MapEntry('Daily Purchases', report.dailyPurchases),
      MapEntry('Purchase Returns', report.purchaseReturns),
      MapEntry('Ordered', report.orderedValue),
      MapEntry('Received', report.receivedValue),
      MapEntry('Billed', report.billedValue),
      MapEntry('Paid', report.paidValue),
      MapEntry('Outstanding', report.outstandingValue),
    ]);
    if (report.suppliers.isNotEmpty) {
      final sup = wb.addSheet('By Supplier');
      sup.addTable(
        const ['Supplier', 'POs', 'Ordered', 'Received', 'Billed', 'Paid', 'Outstanding', 'Cost Value'],
        [
          for (final s in report.suppliers)
            [s.supplierName, s.purchaseOrders, s.orderedValue, s.receivedValue, s.billedValue, s.paidValue, s.outstandingValue, s.costValue],
        ],
      );
    }
    if (report.daily.isNotEmpty) {
      final day = wb.addSheet('Per Day');
      day.addTable(
        const ['Date', 'Supplier Cost', 'Daily Count', 'Daily Purchases', 'Total Cost'],
        [
          for (final d in report.daily) [d.date, d.supplierCost, d.dailyPurchaseCount, d.dailyPurchases, d.totalCost],
        ],
      );
    }
    return wb;
  }

  static ExcelWorkbook dailyReport({
    required final DailyReport report,
    required final String iso,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Daily Report');
    sheet.addTitle('Daily Report', '${report.date.isNotEmpty ? report.date : iso} · $scopeLabel ($currency)');
    sheet.addBlankRow();
    sheet.addKeyValueSection('Summary', [
      MapEntry('Net Sales', report.netSales),
      MapEntry('Gross Sales', report.grossSales),
      MapEntry('Orders', report.salesCount),
      MapEntry('Discounts', report.discounts),
      MapEntry('Tax', report.tax),
      MapEntry('Total Sales', report.totalSales),
    ]);
    if (report.payments.isNotEmpty) {
      final pay = wb.addSheet('Payments');
      pay.addTable(
        const ['Method', 'Count', 'Total'],
        [
          for (final p in report.payments) [p['method'] ?? '', p['count'] ?? 0, p['total'] ?? 0],
        ],
      );
    }
    if (report.topProducts.isNotEmpty) {
      final prod = wb.addSheet('Top Products');
      prod.addTable(
        const ['Product', 'Qty', 'Total'],
        [
          for (final p in report.topProducts) [p['nameEn'] ?? '', p['quantity'] ?? 0, p['total'] ?? 0],
        ],
      );
    }
    if (report.cashiers.isNotEmpty) {
      final cash = wb.addSheet('Cashiers');
      cash.addTable(
        const ['Cashier', 'Orders', 'Total'],
        [
          for (final c in report.cashiers) [c['cashierName'] ?? '', c['salesCount'] ?? 0, c['salesTotal'] ?? 0],
        ],
      );
    }
    return wb;
  }

  static ExcelWorkbook topProducts({
    required final List<TopProductRow> rows,
    required final DateSpan span,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Top Products');
    sheet.addTitle('Top Products', '${spanLabel(span)} · $scopeLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      const ['#', 'Product', 'Qty', 'Total'],
      [
        for (var i = 0; i < rows.length; i++) [i + 1, rows[i].nameEn, rows[i].quantity, rows[i].total],
      ],
      totals: [
        'Total',
        '',
        rows.fold<double>(0, (s, r) => s + r.quantity),
        rows.fold<double>(0, (s, r) => s + r.total),
      ],
    );
    return wb;
  }

  static ExcelWorkbook monthlySales({
    required final List<MonthlySalesRow> rows,
    required final int year,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Monthly Sales');
    sheet.addTitle('Monthly Sales - $year', '$scopeLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      const ['Month', 'Orders', 'Total Sales'],
      [
        for (final r in rows) [r.month, r.count, r.total],
      ],
      totals: [
        'Total',
        rows.fold<int>(0, (s, r) => s + r.count),
        rows.fold<double>(0, (s, r) => s + r.total),
      ],
    );
    return wb;
  }

  static ExcelWorkbook stockMovements({
    required final List<StockMovementRow> rows,
    required final DateSpan span,
    required final String scopeLabel,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Stock Movements');
    sheet.addTitle('Stock Movements', '${spanLabel(span)} · $scopeLabel');
    sheet.addBlankRow();
    sheet.addTable(
      const ['Product', 'Type', 'Quantity', 'Date'],
      [
        for (final r in rows) [r.productName, r.movementType, r.quantity, r.createdAt],
      ],
      totals: [
        'Total',
        '${rows.length}',
        rows.fold<double>(0, (s, r) => s + r.quantity),
        '',
      ],
    );
    return wb;
  }

  static ExcelWorkbook ownerEod({
    required final OwnerEodReport report,
    required final String iso,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Owner EOD');
    sheet.addTitle('Owner End of Day', '${report.eodDate.isNotEmpty ? report.eodDate : iso} · $scopeLabel ($currency)');
    sheet.addBlankRow();
    sheet.addKeyValueSection('Summary', [
      MapEntry('Date', report.eodDate.isNotEmpty ? report.eodDate : iso),
      MapEntry('Status', report.status),
      MapEntry('Net sales', report.netSalesToday),
      MapEntry('Sales count', report.totalSalesCount),
      MapEntry('Cash collected', report.cashCollectedToday),
      MapEntry('Payments count', report.totalPaymentsCount),
      MapEntry('New credit', report.newCreditToday),
      MapEntry('Total AR balance', report.totalArBalance),
      MapEntry('Overdue > 30d', report.overdueGt30Days),
    ]);
    if (report.collections.isNotEmpty) {
      final col = wb.addSheet('Collections');
      col.addTable(
        const ['Method', 'Transactions', 'Amount'],
        [
          for (final c in report.collections) [c.paymentMethod, c.transactionCount, c.totalAmount],
        ],
      );
    }
    if (report.aging.isNotEmpty) {
      final ag = wb.addSheet('AR Aging');
      ag.addTable(
        const ['Bucket', 'Invoices', 'Balance'],
        [
          for (final a in report.aging) [a.agingBucket, a.invoiceCount, a.totalBalance],
        ],
      );
    }
    if (report.invoices.isNotEmpty) {
      final inv = wb.addSheet('Invoices');
      inv.addTable(
        const ['Invoice #', 'Date', 'Customer', 'Total Sale', 'Paid', 'Balance', 'Days', 'Status'],
        [
          for (final i in report.invoices)
            [i.invoiceNo, i.invoiceDate, i.customerName ?? '', i.totalSale, i.paidAmount, i.balance, i.daysOutstanding, i.paymentStatus],
        ],
      );
    }
    if (report.customerCredits.isNotEmpty) {
      final cc = wb.addSheet('Customer Credits');
      cc.addTable(
        const ['Customer', 'Credit Limit', 'Current Balance', 'Status'],
        [
          for (final c in report.customerCredits) [c.customerName, c.creditLimit, c.currentBalance, c.status],
        ],
      );
    }
    return wb;
  }

  static ExcelWorkbook shiftHistory({
    required final List<ShiftRow> rows,
    final DateSpan? span,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Shift History');
    sheet.addTitle(
      span == null ? 'Running Shifts' : 'Shift History',
      '${span == null ? '' : '${spanLabel(span)} · '}$scopeLabel ($currency)',
    );
    sheet.addBlankRow();
    sheet.addTable(
      const ['Shift ID', 'Opened', 'Closed', 'Store', 'Register', 'Opened By', 'Status', 'Opening Cash', 'Expected Cash', 'Closing Cash', 'Variance', 'Sales'],
      [
        for (final s in rows)
          [
            s.id,
            s.openedAt,
            s.closedAt,
            s.storeName ?? '',
            s.register ?? '',
            s.openedBy ?? '',
            s.status,
            s.openingCash,
            s.expectedCash,
            s.closingCash,
            s.variance,
            s.salesTotal,
          ],
      ],
    );
    return wb;
  }

  static ExcelWorkbook zReportList({
    required final List<ZListItem> rows,
    required final DateSpan span,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Z Reports');
    sheet.addTitle('Z Reports', '${spanLabel(span)} · $scopeLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      const ['Shift ID', 'Report Number', 'Finalized', 'Store', 'Register', 'Opened By', 'Closing Cash', 'Variance'],
      [
        for (final z in rows)
          [
            z.shiftId,
            z.number ?? '',
            z.finalizedAt,
            z.storeName ?? '',
            z.register ?? '',
            z.openedBy ?? '',
            z.closingCash,
            z.variance,
          ],
      ],
    );
    return wb;
  }

  static ExcelWorkbook shiftReport({
    required final ShiftReport report,
    required final String kind,
    required final int shiftId,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final label = '${kind.toUpperCase()} Report';
    final sheet = wb.addSheet(label);
    sheet.addTitle(
      '$label${report.number == null ? '' : ' ${report.number}'}',
      'Shift #$shiftId · ${report.shift['storeName'] ?? ''} ($currency)',
    );
    sheet.addBlankRow();
    sheet.addKeyValueSection('Shift', [
      if (report.number != null) MapEntry('Report Number', report.number),
      for (final entry in report.shift.entries) MapEntry(entry.key, entry.value),
    ]);
    for (final sectionEntry in report.sections.entries) {
      if (sectionEntry.value.isEmpty) continue;
      sheet.addBlankRow();
      sheet.addSection(sectionEntry.key);
      for (final field in sectionEntry.value.entries) {
        if (field.value is List) {
          for (final item in (field.value as List).whereType<Map>()) {
            sheet.addRow([
              '  ${item['method'] ?? ''} (${item['count'] ?? 0})',
              item['total'],
            ]);
          }
        } else {
          sheet.addRow([field.key, field.value]);
        }
      }
    }
    return wb;
  }

  static ExcelWorkbook financeEntries({
    required final FinanceKind kind,
    required final List<FinanceEntry> rows,
    required final DateSpan span,
    required final String scopeLabel,
    required final String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(kind.title);
    sheet.addTitle(kind.title, '${spanLabel(span)} · $scopeLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      [
        'Date',
        'Number',
        'Category',
        if (kind == FinanceKind.income) 'Payer',
        'Description',
        'Amount',
        'Method',
        'Store',
        'Note',
        'By',
      ],
      [
        for (final r in rows)
          [
            r.date,
            r.number ?? '#${r.id}',
            r.categoryName ?? '',
            if (kind == FinanceKind.income) r.payerName ?? '',
            r.description,
            r.amount,
            r.paymentMethod,
            r.companyWide ? 'Company-wide' : (r.storeName ?? ''),
            r.note ?? '',
            r.createdBy ?? '',
          ],
      ],
      totals: [
        'Total',
        '',
        '',
        if (kind == FinanceKind.income) '',
        '',
        rows.fold<double>(0, (s, r) => s + r.amount),
        '',
        '',
        '',
        '',
      ],
    );
    return wb;
  }
}
