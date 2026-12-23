import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/providers/language_provider.dart';
import '../../../core/utils/bilingual.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../finance/models/finance_models.dart';
import '../../pos/models/cash_event_model.dart';
import '../../pos/models/shift_model.dart';
import '../models/report_models.dart';
import 'report_file_saver.dart';

/// Saves a built [ExcelWorkbook] as `<baseFilename>.xlsx` via
/// [reportFileSaverProvider] and shows consistent user feedback.
Future<String?> saveExcelWorkbook({
  required BuildContext context,
  required WidgetRef ref,
  required String filename,
  required ExcelWorkbook workbook,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final safeName = filename.toLowerCase().endsWith('.xlsx')
        ? filename
        : '$filename.xlsx';
    final path = await ref
        .read(reportFileSaverProvider)
        .save(safeName, workbook.encode());
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.dailyReportExportSaved(path))),
    );
    return path;
  } on UnsupportedError {
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.dailyReportExportUnsupported)),
    );
    return null;
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.dailyReportExportFailed('$e'))),
    );
    return null;
  }
}

/// Builds OOXML `.xlsx` workbooks for Mobile Reports, Finance, and Shifts.
class MobileReportExcelBuilder {
  const MobileReportExcelBuilder._();

  static ExcelWorkbook salesSummary({
    required AppLocalizations l10n,
    required String currency,
    required String periodLabel,
    required SalesSummaryReportResponse report,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.reportsSalesSummary);
    sheet.addTitle(l10n.reportsSalesSummary, '$periodLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      [
        l10n.receiptDate,
        l10n.reportsOrders,
        l10n.receiptQty,
        l10n.reportsGross,
        l10n.receiptDiscount,
        l10n.receiptTax,
        l10n.reportsNet,
      ],
      [
        for (final r in report.rows)
          [r.date, r.orders, r.quantity, r.gross, r.discount, r.tax, r.net],
      ],
      totals: report.totals == null
          ? null
          : [
              l10n.receiptTotal,
              report.totals!.orders,
              report.totals!.quantity,
              report.totals!.gross,
              report.totals!.discount,
              report.totals!.tax,
              report.totals!.net,
            ],
    );
    return wb;
  }

  static ExcelWorkbook detailedSales({
    required AppLocalizations l10n,
    required String currency,
    required String periodLabel,
    required SalesReportResponse report,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Detailed Sales');
    sheet.addTitle('Detailed Sales', '$periodLabel ($currency)');
    sheet.addBlankRow();
    final summary = report.summary;
    if (summary != null) {
      sheet.addKeyValueSection('Summary', [
        MapEntry(l10n.reportsTransactions, summary.totalSalesCount),
        MapEntry('Items Sold', summary.totalItemsSold),
        MapEntry(l10n.reportsGross, summary.totalGrossSales),
        MapEntry(l10n.receiptDiscount, summary.totalDiscount),
        MapEntry(l10n.receiptTax, summary.totalTax),
        MapEntry(l10n.reportsNet, summary.totalNetSales),
        MapEntry(l10n.receiptPaid, summary.totalPaidAmount),
        MapEntry(l10n.reportsBalance, summary.totalBalance),
      ]);
      sheet.addBlankRow();
    }
    sheet.addTable(
      [
        l10n.receiptInvoiceNumber,
        l10n.receiptDate,
        l10n.receiptCustomer,
        l10n.receiptCashier,
        l10n.receiptTable,
        l10n.receiptPaymentMethod,
        l10n.financeStatus,
        l10n.reportsGross,
        l10n.receiptDiscount,
        l10n.receiptTax,
        l10n.reportsNet,
        l10n.receiptPaid,
        l10n.reportsBalance,
      ],
      [
        for (final s in report.sales)
          [
            s.saleNumber ?? '#${s.saleId}',
            s.saleDate ?? '',
            s.customerName ?? '',
            s.cashierName ?? '',
            s.tableNumber ?? '',
            s.paymentMethod ?? '',
            s.status ?? '',
            s.grossAmount,
            s.discountAmount,
            s.taxAmount,
            s.netAmount,
            s.paidAmount,
            s.balance,
          ],
      ],
    );
    return wb;
  }

  static ExcelWorkbook salesByItem({
    required AppLocalizations l10n,
    required AppLanguage language,
    required String currency,
    required String periodLabel,
    required List<SalesByItemRow> rows,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.reportsSalesByItem);
    sheet.addTitle(l10n.reportsSalesByItem, '$periodLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      [
        l10n.commonName,
        'SKU',
        l10n.financeCategory,
        l10n.receiptQty,
        l10n.reportsGross,
        l10n.receiptDiscount,
        l10n.reportsNet,
        l10n.profitCogs,
        l10n.profitGrossProfit,
        l10n.profitGrossMargin,
      ],
      [
        for (final r in rows)
          [
            resolveBilingual(en: r.nameEn, km: r.nameKm, language: language),
            r.sku ?? '',
            r.categoryNameEn == null
                ? ''
                : resolveBilingual(
                    en: r.categoryNameEn!,
                    km: r.categoryNameKm,
                    language: language,
                  ),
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
        l10n.receiptTotal,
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
    required AppLocalizations l10n,
    required AppLanguage language,
    required String currency,
    required String periodLabel,
    required List<CategoryPerformance> rows,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.reportsSalesByCategory);
    sheet.addTitle(l10n.reportsSalesByCategory, '$periodLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      [l10n.financeCategory, l10n.receiptQty, l10n.receiptTotal],
      [
        for (final r in rows)
          [
            resolveBilingual(
              en: r.categoryNameEn ?? '',
              km: r.categoryNameKm,
              language: language,
            ),
            r.quantity,
            r.total,
          ],
      ],
      totals: [
        l10n.receiptTotal,
        rows.fold<double>(0, (s, r) => s + r.quantity),
        rows.fold<double>(0, (s, r) => s + r.total),
      ],
    );
    return wb;
  }

  static ExcelWorkbook salesByCashier({
    required AppLocalizations l10n,
    required String currency,
    required String periodLabel,
    required List<CashierPerformance> rows,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.reportsSalesByCashier);
    sheet.addTitle(l10n.reportsSalesByCashier, '$periodLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      [
        l10n.receiptCashier,
        l10n.reportsTransactions,
        l10n.receiptTotal,
      ],
      [
        for (final r in rows) [r.cashierName, r.salesCount, r.salesTotal],
      ],
      totals: [
        l10n.receiptTotal,
        rows.fold<int>(0, (s, r) => s + r.salesCount),
        rows.fold<double>(0, (s, r) => s + r.salesTotal),
      ],
    );
    return wb;
  }

  static ExcelWorkbook paymentMix({
    required AppLocalizations l10n,
    required String currency,
    required String periodLabel,
    required List<PaymentBreakdown> rows,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.reportsSalesByPaymentType);
    sheet.addTitle(l10n.reportsSalesByPaymentType, '$periodLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      [
        l10n.receiptPaymentMethod,
        l10n.reportsTransactions,
        l10n.receiptTotal,
      ],
      [
        for (final r in rows) [r.method, r.count, r.total],
      ],
      totals: [
        l10n.receiptTotal,
        rows.fold<int>(0, (s, r) => s + r.count),
        rows.fold<double>(0, (s, r) => s + r.total),
      ],
    );
    return wb;
  }

  static ExcelWorkbook salesByModifier({
    required AppLocalizations l10n,
    required String currency,
    required String periodLabel,
    required List<ModifierPerformance> rows,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Sales by Modifier');
    sheet.addTitle('Sales by Modifier', '$periodLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      [
        'Modifier Group',
        'Option',
        l10n.receiptQty,
        l10n.receiptTotal,
      ],
      [
        for (final r in rows)
          [r.groupName, r.optionName, r.quantity, r.revenue],
      ],
      totals: [
        l10n.receiptTotal,
        '',
        rows.fold<double>(0, (s, r) => s + r.quantity),
        rows.fold<double>(0, (s, r) => s + r.revenue),
      ],
    );
    return wb;
  }

  static ExcelWorkbook discounts({
    required AppLocalizations l10n,
    required String currency,
    required String periodLabel,
    required DiscountsResponse report,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.reportsDiscounts);
    sheet.addTitle(l10n.reportsDiscounts, '$periodLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      [
        l10n.receiptInvoiceNumber,
        l10n.receiptDate,
        l10n.receiptCashier,
        'Type',
        'Reason',
        l10n.receiptDiscount,
      ],
      [
        for (final r in report.rows)
          [
            r.saleNumber ?? '#${r.saleId}',
            r.date ?? '',
            r.employeeName ?? '',
            r.discountType ?? '',
            r.reason ?? '',
            r.amount,
          ],
      ],
      totals: [
        l10n.receiptTotal,
        '',
        '',
        '',
        '',
        report.totals.totalAmount,
      ],
    );
    return wb;
  }

  static ExcelWorkbook taxes({
    required AppLocalizations l10n,
    required String currency,
    required String periodLabel,
    required TaxRangeReportResponse report,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.reportsTaxes);
    sheet.addTitle(l10n.reportsTaxes, '$periodLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      [
        l10n.receiptDate,
        l10n.reportsTransactions,
        l10n.reportsTaxableSales,
        l10n.reportsTaxCollected,
      ],
      [
        for (final r in report.rows)
          [r.date, r.salesCount, r.taxableSales, r.taxCollected],
      ],
      totals: [
        l10n.receiptTotal,
        report.rows.fold<int>(0, (s, r) => s + r.salesCount),
        report.rows.fold<double>(0, (s, r) => s + r.taxableSales),
        report.totalTaxCollected,
      ],
    );
    return wb;
  }

  static ExcelWorkbook dailyReport({
    required AppLocalizations l10n,
    required AppLanguage language,
    required String currency,
    required DailyReportResponse report,
  }) {
    final wb = ExcelWorkbook();
    final summarySheet = wb.addSheet('Summary');
    final date = report.summary?.date ?? '';
    summarySheet.addTitle('Daily Report', '$date ($currency)');
    summarySheet.addBlankRow();
    if (report.summary != null) {
      summarySheet.addKeyValueSection('Summary', [
        MapEntry(l10n.receiptDate, report.summary!.date),
        MapEntry(l10n.reportsTransactions, report.summary!.salesCount),
        MapEntry(l10n.reportsGross, report.summary!.grossSales),
        MapEntry(l10n.reportsNet, report.summary!.netSales),
      ]);
    }
    if (report.payments.isNotEmpty) {
      final pSheet = wb.addSheet(l10n.reportsPaymentMethods);
      pSheet.addTable(
        [
          l10n.receiptPaymentMethod,
          l10n.reportsTransactions,
          l10n.receiptTotal,
        ],
        [
          for (final p in report.payments) [p.method, p.count, p.total],
        ],
      );
    }
    if (report.topProducts.isNotEmpty) {
      final tSheet = wb.addSheet(l10n.reportsTopProducts);
      tSheet.addTable(
        [l10n.commonName, l10n.receiptQty, l10n.receiptTotal],
        [
          for (final tp in report.topProducts)
            [
              resolveBilingual(en: tp.nameEn, km: tp.nameKm, language: language),
              tp.quantity,
              tp.total,
            ],
        ],
      );
    }
    if (report.cashiers.isNotEmpty) {
      final cSheet = wb.addSheet(l10n.reportsSalesByCashier);
      cSheet.addTable(
        [l10n.receiptCashier, l10n.reportsTransactions, l10n.receiptTotal],
        [
          for (final c in report.cashiers)
            [c.cashierName, c.salesCount, c.salesTotal],
        ],
      );
    }
    if (report.shifts.isNotEmpty) {
      final sSheet = wb.addSheet(l10n.shiftHistoryScreenTitle);
      sSheet.addTable(
        [
          'Shift ID',
          l10n.receiptCashier,
          l10n.financeStatus,
          'Opening Cash',
          'Expected Cash',
          'Counted Cash',
          'Variance',
          l10n.reportsTransactions,
          l10n.receiptTotal,
        ],
        [
          for (final sh in report.shifts)
            [
              sh.shiftId,
              sh.openedBy ?? '',
              sh.status ?? '',
              sh.openingCash,
              sh.expectedCash,
              sh.closingCash,
              sh.variance,
              sh.salesCount,
              sh.salesTotal,
            ],
        ],
      );
    }
    return wb;
  }

  static ExcelWorkbook topProducts({
    required AppLocalizations l10n,
    required AppLanguage language,
    required String currency,
    required String periodLabel,
    required List<TopProduct> rows,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.reportsTopProducts);
    sheet.addTitle(l10n.reportsTopProducts, '$periodLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      ['#', l10n.commonName, l10n.receiptQty, l10n.receiptTotal],
      [
        for (var i = 0; i < rows.length; i++)
          [
            i + 1,
            resolveBilingual(
              en: rows[i].nameEn,
              km: rows[i].nameKm,
              language: language,
            ),
            rows[i].quantity,
            rows[i].total,
          ],
      ],
      totals: [
        l10n.receiptTotal,
        '',
        rows.fold<double>(0, (s, r) => s + r.quantity),
        rows.fold<double>(0, (s, r) => s + r.total),
      ],
    );
    return wb;
  }

  static ExcelWorkbook monthlySales({
    required AppLocalizations l10n,
    required String currency,
    required int year,
    required List<MonthlySales> rows,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet('Monthly Sales');
    sheet.addTitle('Monthly Sales', '$year ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      ['Month', l10n.reportsTransactions, l10n.receiptTotal],
      [
        for (final r in rows) [r.month, r.count, r.total],
      ],
      totals: [
        l10n.receiptTotal,
        rows.fold<int>(0, (s, r) => s + r.count),
        rows.fold<double>(0, (s, r) => s + r.total),
      ],
    );
    return wb;
  }

  static ExcelWorkbook stockMovements({
    required AppLocalizations l10n,
    required List<StockMovementRow> rows,
    String periodLabel = '',
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.reportsStockMovements);
    sheet.addTitle(l10n.reportsStockMovements, periodLabel);
    sheet.addBlankRow();
    sheet.addTable(
      [l10n.receiptDate, l10n.commonName, 'Type', 'Quantity', 'Store ID'],
      [
        for (final r in rows)
          [
            r.createdAt ?? '',
            r.productNameEn ?? '',
            r.movementType ?? '',
            r.quantity,
            r.storeId,
          ],
      ],
    );
    return wb;
  }

  static ExcelWorkbook profitLoss({
    required AppLocalizations l10n,
    required AppLanguage language,
    required String currency,
    required String periodLabel,
    required ProfitLossReport report,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.reportsProfitLossTitle);
    sheet.addTitle(
      l10n.reportsProfitLossTitle,
      '$periodLabel${report.storeName != null ? ' · ${report.storeName}' : ''} ($currency)',
    );
    sheet.addBlankRow();
    sheet.addKeyValueSection('Summary', [
      MapEntry(l10n.profitModeLabel, report.profitMode),
      MapEntry(l10n.profitSalesRevenue, report.salesRevenue),
      MapEntry(l10n.profitOtherIncome, report.otherIncome),
      MapEntry(l10n.profitTotalIncome, report.totalIncome),
      MapEntry(l10n.profitCogs, report.cogs),
      MapEntry(l10n.profitGrossProfit, report.grossProfit),
      MapEntry(l10n.profitGrossMargin, report.grossMarginPercent),
      MapEntry(l10n.profitExpensesRecorded, report.expenses),
      MapEntry(l10n.profitPayroll, report.payroll),
      MapEntry(l10n.profitEmployeeExpenses, report.employeeExpenses),
      if (report.dailyPurchasesIncluded)
        MapEntry(l10n.profitDailyPurchases, report.dailyPurchases),
      MapEntry(l10n.profitSupplierPurchases, report.supplierPurchases),
      MapEntry(l10n.profitExpenses, report.operatingExpenses),
      MapEntry(l10n.profitNetProfit, report.netProfit),
      MapEntry(l10n.profitNetMargin, report.netMarginPercent),
      MapEntry(l10n.profitRefunds, report.refundedRevenue),
      MapEntry(l10n.profitTaxMemo, report.taxCollected),
    ]);
    if (report.inventoryContext != null) {
      final ctx = report.inventoryContext!;
      sheet.addBlankRow();
      sheet.addKeyValueSection(l10n.profitInventoryContextTitle, [
        MapEntry(l10n.profitInventoryOrdered, ctx.orderedValue),
        MapEntry(l10n.profitInventoryReceived, ctx.receivedValue),
        MapEntry(l10n.profitInventoryBilled, ctx.billedValue),
        MapEntry(l10n.profitInventoryPaid, ctx.paidValue),
        MapEntry(l10n.profitInventoryOutstanding, ctx.outstandingValue),
        MapEntry(l10n.profitInventoryStockValuation, ctx.stockValuation),
      ]);
    }
    if (report.expenseByCategory.isNotEmpty) {
      final exp = wb.addSheet(l10n.profitExpensesByCategory);
      exp.addTable(
        [l10n.financeCategory, 'Count', l10n.receiptAmount],
        [
          for (final b in report.expenseByCategory)
            [
              resolveBilingual(en: b.nameEn, km: b.nameKm, language: language),
              b.count,
              b.amount,
            ],
        ],
      );
    }
    if (report.daily.isNotEmpty) {
      final dSheet = wb.addSheet(l10n.profitByDay);
      dSheet.addTable(
        [
          l10n.receiptDate,
          l10n.profitSalesRevenue,
          l10n.profitOtherIncome,
          l10n.profitCogs,
          l10n.profitGrossProfit,
          l10n.profitSupplierPurchases,
          l10n.profitExpenses,
          l10n.profitNetProfit,
        ],
        [
          for (final d in report.daily)
            [
              d.date,
              d.salesRevenue,
              d.otherIncome,
              d.cogs,
              d.grossProfit,
              d.supplierPurchases,
              d.operatingExpenses,
              d.netProfit,
            ],
        ],
      );
    }
    if (report.byStore.isNotEmpty) {
      final sSheet = wb.addSheet('By Store');
      sSheet.addTable(
        [
          l10n.financeStoreField,
          l10n.profitSalesRevenue,
          l10n.profitCogs,
          l10n.profitOtherIncome,
          l10n.profitExpenses,
          l10n.profitNetProfit,
        ],
        [
          for (final st in report.byStore)
            [
              st.storeName,
              st.salesRevenue,
              st.cogs,
              st.otherIncome,
              st.operatingExpenses,
              st.netProfit,
            ],
        ],
      );
    }
    return wb;
  }

  static ExcelWorkbook incomeReport({
    required AppLocalizations l10n,
    required String currency,
    required String periodLabel,
    required IncomeReport report,
  }) {
    final wb = ExcelWorkbook();
    final summary = wb.addSheet(l10n.reportsIncomeTitle);
    summary.addTitle(
      l10n.reportsIncomeTitle,
      '$periodLabel${report.storeName != null ? ' · ${report.storeName}' : ''} ($currency)',
    );
    summary.addBlankRow();
    summary.addKeyValueSection('Summary', [
      MapEntry(l10n.profitSalesRevenue, report.salesRevenue),
      MapEntry(l10n.profitOtherIncome, report.otherIncome),
      MapEntry(l10n.profitTotalIncome, report.totalIncome),
      MapEntry(l10n.incomeCashReceived, report.cashReceivedOnSales),
      MapEntry(l10n.incomeOwed, report.receivableOutstanding),
      MapEntry(l10n.profitTaxMemo, report.taxCollected),
      MapEntry(l10n.incomeImmediatePayments, report.immediatePayments),
      MapEntry(l10n.incomeCreditRepayments, report.creditRepayments),
      MapEntry(l10n.incomeRefundsPaid, report.refundsPaid),
      MapEntry(l10n.incomeNetCash, report.netCashFromCustomers),
      MapEntry('Cash', report.netPhysicalCash),
      MapEntry(l10n.financeNonCash, report.netNonCash),
    ]);
    if (report.rows.isNotEmpty) {
      final rowsSheet = wb.addSheet(l10n.incomeEntries);
      rowsSheet.addTable(
        [
          l10n.receiptDate,
          'Source',
          'Document',
          'Channel',
          'Counterparty',
          l10n.financeCategory,
          l10n.financeStatus,
          l10n.receiptPaymentMethod,
          l10n.receiptAmount,
          l10n.incomeCashReceived,
          l10n.incomeOwed,
        ],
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
    }
    return wb;
  }

  static ExcelWorkbook cogsReport({
    required AppLocalizations l10n,
    required AppLanguage language,
    required String currency,
    required String periodLabel,
    required CogsReport report,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.reportsCogsTitle);
    sheet.addTitle(l10n.reportsCogsTitle, '$periodLabel ($currency)');
    sheet.addBlankRow();
    sheet.addKeyValueSection('Summary', [
      MapEntry(l10n.profitSalesRevenue, report.revenue),
      MapEntry(l10n.profitCogs, report.cogs),
      MapEntry(l10n.profitGrossProfit, report.grossProfit),
      MapEntry(l10n.profitGrossMargin, report.grossMarginPercent),
      MapEntry('Uncosted lines', report.uncostedLines),
    ]);
    if (report.rows.isNotEmpty) {
      final linesSheet = wb.addSheet('Lines');
      linesSheet.addTable(
        [
          l10n.receiptDate,
          'Sale #',
          'Channel',
          l10n.commonName,
          l10n.receiptQty,
          'Returned',
          'Unit Cost',
          l10n.profitSalesRevenue,
          l10n.profitCogs,
          l10n.profitGrossProfit,
        ],
        [
          for (final r in report.rows)
            [
              r.date,
              r.saleNumber,
              r.channel,
              resolveBilingual(
                en: r.productNameEn,
                km: r.productNameKm,
                language: language,
              ),
              r.quantitySold,
              r.quantityReturned,
              r.unitCost,
              r.revenue,
              r.cogs,
              r.grossProfit,
            ],
        ],
      );
    }
    return wb;
  }

  static ExcelWorkbook purchaseCost({
    required AppLocalizations l10n,
    required String currency,
    required String periodLabel,
    required String basisLabel,
    required PurchaseCostReport report,
  }) {
    final wb = ExcelWorkbook();
    final summary = wb.addSheet(l10n.reportsPurchaseCostTitle);
    summary.addTitle(
      l10n.reportsPurchaseCostTitle,
      '$periodLabel · $basisLabel ($currency)',
    );
    summary.addBlankRow();
    summary.addKeyValueSection('Summary', [
      MapEntry('Ordered', report.ordered),
      MapEntry('Received', report.received),
      MapEntry('Billed', report.billed),
      MapEntry('Paid', report.paid),
      MapEntry('Outstanding', report.outstanding),
      MapEntry('Supplier Cost (${report.costBasis})', report.supplierCost),
      MapEntry(l10n.profitDailyPurchases, report.dailyPurchases),
      MapEntry(l10n.receiptTotal, report.totalCost),
    ]);
    if (report.suppliers.isNotEmpty) {
      final sSheet = wb.addSheet('By Supplier');
      sSheet.addTable(
        [
          'Supplier',
          'POs',
          'Receipts',
          'Bills',
          'Ordered',
          'Received',
          'Billed',
          'Paid',
          'Outstanding',
          'Cost',
        ],
        [
          for (final s in report.suppliers)
            [
              s.name,
              s.purchaseOrders,
              s.goodsReceipts,
              s.bills,
              s.ordered,
              s.received,
              s.billed,
              s.paid,
              s.outstanding,
              s.cost,
            ],
        ],
      );
    }
    if (report.daily.isNotEmpty) {
      final dSheet = wb.addSheet(l10n.profitByDay);
      dSheet.addTable(
        [
          l10n.receiptDate,
          l10n.profitSupplierCost,
          'Daily Count',
          l10n.profitDailyPurchases,
          l10n.receiptTotal,
        ],
        [
          for (final d in report.daily)
            [
              d.date,
              d.supplierCost,
              d.dailyCount,
              d.dailyPurchases,
              d.totalCost,
            ],
        ],
      );
    }
    return wb;
  }

  static ExcelWorkbook financeEntries({
    required AppLocalizations l10n,
    required AppLanguage language,
    required String currency,
    required String periodLabel,
    required FinanceKind kind,
    required List<FinanceEntry> rows,
  }) {
    final wb = ExcelWorkbook();
    final title = kind == FinanceKind.expense
        ? l10n.financeExpensesTitle
        : l10n.financeOtherIncomeTitle;
    final sheet = wb.addSheet(title);
    sheet.addTitle(title, '$periodLabel ($currency)');
    sheet.addBlankRow();
    final km = language == AppLanguage.km;
    sheet.addTable(
      [
        l10n.receiptDate,
        'Number',
        l10n.financeCategory,
        l10n.financeDescription,
        if (kind.hasPayer) l10n.financePayer,
        l10n.receiptAmount,
        l10n.receiptPaymentMethod,
        l10n.financeStoreField,
        l10n.financeReference,
        l10n.financeNote,
        l10n.financeStatus,
      ],
      [
        for (final r in rows)
          [
            r.date,
            r.number.isNotEmpty ? r.number : '#${r.id ?? ''}',
            r.categoryName(khmer: km),
            r.description,
            if (kind.hasPayer) r.payerName,
            r.amount,
            r.paymentMethod,
            r.companyWide ? l10n.reportCompanyWideTitle : r.storeName,
            r.reference,
            r.note,
            r.status,
          ],
      ],
      totals: [
        l10n.receiptTotal,
        '',
        '',
        '',
        if (kind.hasPayer) '',
        rows.fold<double>(0, (s, r) => s + r.amount),
        '',
        '',
        '',
        '',
        '',
      ],
    );
    return wb;
  }

  static ExcelWorkbook shiftCash({
    required AppLocalizations l10n,
    required String currency,
    required Shift shift,
    required List<CashEvent> cashEvents,
  }) {
    final wb = ExcelWorkbook();
    final summary = wb.addSheet('Shift Summary');
    summary.addTitle(
      '${l10n.shiftScreenTitle} #${shift.id}',
      '${shift.storeName ?? ''} · ${shift.registerName ?? ''} ($currency)',
    );
    summary.addBlankRow();
    summary.addKeyValueSection('Shift', [
      MapEntry('Shift ID', shift.id),
      MapEntry(l10n.financeStatus, shift.status),
      MapEntry(l10n.financeStoreField, shift.storeName ?? ''),
      MapEntry('Register', shift.registerName ?? ''),
      MapEntry('Opened At', shift.startTime),
      if (shift.closedAt != null) MapEntry('Closed At', shift.closedAt),
      MapEntry('Opening Cash', shift.openingFloat),
      if (shift.expectedCash != null)
        MapEntry('Expected Cash', shift.expectedCash),
      if (shift.closingCash != null)
        MapEntry('Counted Cash', shift.closingCash),
      if (shift.variance != null) MapEntry('Variance', shift.variance),
      if (shift.salesTotal != null) MapEntry('Total Sales', shift.salesTotal),
    ]);

    final events = wb.addSheet('Cash Events');
    events.addTitle(l10n.shiftScreenCashEvents, 'Shift #${shift.id} ($currency)');
    events.addBlankRow();
    events.addTable(
      ['Event ID', 'Type', l10n.receiptAmount, 'Reason', l10n.receiptTime],
      [
        for (final e in cashEvents)
          [e.id, e.type.label, e.amount, e.reason, e.createdAt],
      ],
      totals: [
        l10n.receiptTotal,
        '',
        cashEvents.fold<double>(0, (s, e) => s + e.amount),
        '',
        '',
      ],
    );
    return wb;
  }

  static ExcelWorkbook shiftHistory({
    required AppLocalizations l10n,
    required String currency,
    required List<Shift> shifts,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.shiftHistoryScreenTitle);
    sheet.addTitle(l10n.shiftHistoryScreenTitle, currency);
    sheet.addBlankRow();
    sheet.addTable(
      [
        'Shift ID',
        l10n.financeStatus,
        l10n.financeStoreField,
        'Register',
        'Opened At',
        'Closed At',
        'Opening Cash',
        'Expected Cash',
        'Counted Cash',
        'Variance',
        'Total Sales',
      ],
      [
        for (final s in shifts)
          [
            s.id,
            s.status,
            s.storeName ?? '',
            s.registerName ?? '',
            s.startTime,
            s.closedAt,
            s.openingFloat,
            s.expectedCash,
            s.closingCash,
            s.variance,
            s.salesTotal,
          ],
      ],
    );
    return wb;
  }
}
