import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/models/daily_report_model.dart';
import '../../../core/models/x_report_model.dart';
import '../../../core/models/z_report_model.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/utils/bilingual.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../finance/models/finance_models.dart';
import '../../finance/services/owner_eod_service.dart';
import '../../pos/models/cash_event_model.dart';
import '../../pos/models/shift_model.dart';
import '../models/report_models.dart';
import 'daily_report_csv.dart';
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
      SnackBar(content: Text(l10n.dailyReportExportFailed(e.toString()))),
    );
    return null;
  }
}

/// Builds `.xlsx` workbooks for every POS Reports & Finance sub-feature using
/// the exact loaded/filtered data already displayed to the user.
class PosReportExcelBuilder {
  const PosReportExcelBuilder._();

  static String safeDateToken(String raw) =>
      raw.replaceAll(RegExp(r'[^0-9A-Za-z_-]+'), '_');

  static ExcelWorkbook salesSummary({
    required AppLocalizations l10n,
    required String currency,
    required String periodLabel,
    required List<SalesSummaryRow> rows,
    SalesSummaryTotals? totals,
    List<CashierPerformance> cashiers = const [],
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.reportsSalesSummary);
    sheet.addTitle(l10n.reportsSalesSummary, '$periodLabel ($currency)');
    sheet.addBlankRow();
    if (totals != null) {
      sheet.addKeyValueSection('Summary', [
        MapEntry(l10n.salesSummaryPdfGrossSalesLabel, totals.gross),
        MapEntry(l10n.salesSummaryPdfDiscountsLabel, totals.discount),
        MapEntry(l10n.salesSummaryPdfColTax, totals.tax),
        MapEntry(l10n.salesSummaryPdfNetSalesLabel, totals.net),
        MapEntry(l10n.salesSummaryPdfTransactionsLabel, totals.orders),
        MapEntry(l10n.salesSummaryPdfItemsSoldLabel, totals.quantity),
      ]);
      sheet.addBlankRow();
    }
    sheet.addTable(
      [
        l10n.receiptDate,
        l10n.salesSummaryPdfColOrders,
        l10n.salesSummaryPdfItemsSoldLabel,
        l10n.salesSummaryPdfColGross,
        l10n.salesSummaryPdfColDiscount,
        l10n.salesSummaryPdfColTax,
        l10n.salesSummaryPdfColNet,
      ],
      [
        for (final r in rows)
          [r.date, r.orders, r.quantity, r.gross, r.discount, r.tax, r.net],
      ],
      totals: totals == null
          ? null
          : [
              l10n.receiptTotal,
              totals.orders,
              totals.quantity,
              totals.gross,
              totals.discount,
              totals.tax,
              totals.net,
            ],
    );
    if (cashiers.isNotEmpty) {
      final cSheet = wb.addSheet(l10n.cashierPerformanceTitle);
      cSheet.addTitle(l10n.cashierPerformanceTitle, '$periodLabel ($currency)');
      cSheet.addBlankRow();
      cSheet.addTable(
        [l10n.receiptCashier, l10n.reportsTransactions, l10n.receiptTotal],
        [
          for (final c in cashiers) [c.cashierName, c.salesCount, c.salesTotal],
        ],
      );
    }
    return wb;
  }

  static ExcelWorkbook detailedSales({
    required AppLocalizations l10n,
    required String currency,
    required String periodLabel,
    required List<SalesDetail> sales,
    SalesReportSummary? summary,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.navReceipts);
    sheet.addTitle(l10n.navReceipts, '$periodLabel ($currency)');
    sheet.addBlankRow();
    if (summary != null) {
      sheet.addKeyValueSection('Summary', [
        MapEntry(l10n.salesSummaryPdfTransactionsLabel, summary.totalSalesCount),
        MapEntry(l10n.salesSummaryPdfItemsSoldLabel, summary.totalItemsSold),
        MapEntry(l10n.salesSummaryPdfGrossSalesLabel, summary.totalGrossSales),
        MapEntry(l10n.salesSummaryPdfDiscountsLabel, summary.totalDiscount),
        MapEntry(l10n.salesSummaryPdfColTax, summary.totalTax),
        MapEntry(l10n.salesSummaryPdfNetSalesLabel, summary.totalNetSales),
        MapEntry('Paid', summary.totalPaidAmount),
        MapEntry('Balance', summary.totalBalance),
      ]);
      sheet.addBlankRow();
    }
    sheet.addTable(
      [
        l10n.salesReportPdfColReceiptNo,
        l10n.receiptDate,
        l10n.receiptCashier,
        'Customer',
        'Table',
        l10n.receiptPaymentMethod,
        'Status',
        l10n.salesSummaryPdfColGross,
        l10n.salesSummaryPdfColDiscount,
        l10n.salesSummaryPdfColTax,
        l10n.salesSummaryPdfColNet,
        'Paid',
        'Balance',
      ],
      [
        for (final s in sales)
          [
            s.saleNumber ?? '#${s.saleId}',
            s.saleDate ?? '',
            s.cashierName ?? '',
            s.customerName ?? '',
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
      totals: [
        l10n.receiptTotal,
        '',
        '',
        '',
        '',
        '',
        '',
        sales.fold<double>(0, (sum, s) => sum + s.grossAmount),
        sales.fold<double>(0, (sum, s) => sum + s.discountAmount),
        sales.fold<double>(0, (sum, s) => sum + s.taxAmount),
        sales.fold<double>(0, (sum, s) => sum + s.netAmount),
        sales.fold<double>(0, (sum, s) => sum + s.paidAmount),
        sales.fold<double>(0, (sum, s) => sum + s.balance),
      ],
    );

    final linesSheet = wb.addSheet('Line Items');
    linesSheet.addTitle('${l10n.navReceipts} - Line Items', '$periodLabel ($currency)');
    linesSheet.addBlankRow();
    linesSheet.addTable(
      [
        l10n.salesReportPdfColReceiptNo,
        l10n.receiptDate,
        l10n.inventoryValuationColProduct,
        'SKU',
        l10n.cartQty,
        'Unit Price',
        'Discount',
        'Total Price',
        'Unit Cost',
        'Total Cost',
        'Refunded Qty',
      ],
      [
        for (final s in sales)
          for (final item in s.items)
            [
              s.saleNumber ?? '#${s.saleId}',
              s.saleDate ?? '',
              item.productNameEn,
              item.sku ?? '',
              item.quantity,
              item.unitPrice,
              item.discount,
              item.totalPrice,
              item.unitCost,
              item.totalCost,
              item.refundedQuantity,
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
        l10n.inventoryValuationColProduct,
        'SKU',
        'Category',
        l10n.cartQty,
        l10n.salesSummaryPdfColGross,
        l10n.salesSummaryPdfColDiscount,
        l10n.salesSummaryPdfColNet,
        l10n.profitCogs,
        l10n.profitGrossProfit,
        '${l10n.profitGrossMargin} %',
      ],
      [
        for (final r in rows)
          [
            resolveBilingual(en: r.nameEn, km: r.nameKm, language: language),
            r.sku ?? '',
            resolveBilingual(
              en: r.categoryNameEn ?? '',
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
      [l10n.reportsSalesByCategory, l10n.cartQty, l10n.receiptTotal],
      [
        for (final c in rows)
          [
            resolveBilingual(
              en: c.categoryNameEn ?? '',
              km: c.categoryNameKm,
              language: language,
            ),
            c.quantity,
            c.total,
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
    final sheet = wb.addSheet(l10n.cashierPerformanceTitle);
    sheet.addTitle(l10n.cashierPerformanceTitle, '$periodLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      [l10n.receiptCashier, l10n.reportsTransactions, l10n.receiptTotal],
      [
        for (final c in rows) [c.cashierName, c.salesCount, c.salesTotal],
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
      [l10n.receiptPaymentMethod, l10n.reportsTransactions, l10n.receiptTotal],
      [
        for (final p in rows) [p.method, p.count, p.total],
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
    final sheet = wb.addSheet(l10n.reportsSalesByModifier);
    sheet.addTitle(l10n.reportsSalesByModifier, '$periodLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      [
        l10n.salesByModifierPdfColGroup,
        l10n.salesByModifierPdfColOption,
        l10n.cartQty,
        l10n.reportsRevenue,
      ],
      [
        for (final m in rows) [m.groupName, m.optionName, m.quantity, m.revenue],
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
    required List<DiscountRow> rows,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.reportsDiscounts);
    sheet.addTitle(l10n.reportsDiscounts, '$periodLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      [
        l10n.salesReportPdfColReceiptNo,
        l10n.receiptDate,
        l10n.receiptCashier,
        l10n.stockMovementPdfColType,
        l10n.receiptAmount,
        'Reason',
      ],
      [
        for (final r in rows)
          [
            r.saleNumber ?? '#${r.saleId}',
            r.date ?? '',
            r.employeeName ?? '',
            r.discountType ?? '',
            r.amount,
            r.reason ?? '',
          ],
      ],
      totals: [
        l10n.receiptTotal,
        '',
        '',
        '',
        rows.fold<double>(0, (s, r) => s + r.amount),
        '',
      ],
    );
    return wb;
  }

  static ExcelWorkbook taxes({
    required AppLocalizations l10n,
    required String currency,
    required String periodLabel,
    required List<TaxReportRow> rows,
    double? totalTaxCollected,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.reportsTaxes);
    sheet.addTitle(l10n.reportsTaxes, '$periodLabel ($currency)');
    sheet.addBlankRow();
    sheet.addTable(
      [
        l10n.receiptDate,
        l10n.reportsTransactions,
        'Taxable Sales',
        l10n.salesSummaryPdfColTax,
      ],
      [
        for (final r in rows)
          [r.date, r.salesCount, r.taxableSales, r.taxCollected],
      ],
      totals: [
        l10n.receiptTotal,
        rows.fold<int>(0, (s, r) => s + r.salesCount),
        rows.fold<double>(0, (s, r) => s + r.taxableSales),
        totalTaxCollected ??
            rows.fold<double>(0, (s, r) => s + r.taxCollected),
      ],
    );
    return wb;
  }

  static ExcelWorkbook dailyReport({
    required DailyReport report,
    required String currency,
    required AppLocalizations l10n,
  }) {
    final wb = ExcelWorkbook();
    final summary = wb.addSheet(l10n.reportsHubDailyReportTitle);
    final f = report.filters;
    final scopeParts = <String>[
      if (f?.storeId != null) 'Store #${f!.storeId}',
      if (f?.registerId != null) 'Register #${f!.registerId}',
      if (f?.shiftId != null) 'Shift #${f!.shiftId}',
      if (f?.paymentMethod != null && f!.paymentMethod!.isNotEmpty)
        f.paymentMethod!,
    ];
    final scope = scopeParts.join(' · ');
    summary.addTitle(
      l10n.reportsHubDailyReportTitle,
      '${report.date}${scope.isEmpty ? '' : ' · $scope'} ($currency)',
    );
    summary.addBlankRow();

    final sa = report.totals.sales;
    if (sa != null) {
      summary.addKeyValueSection(l10n.dailyReportSalesSection, [
        MapEntry(l10n.dailyReportSalesCount, sa.salesCount),
        MapEntry(l10n.dailyReportGrossSales, sa.subtotal),
        MapEntry(l10n.dailyReportDiscounts, sa.discounts),
        MapEntry(l10n.dailyReportCharges, sa.charges),
        MapEntry(l10n.dailyReportBeforeTax, sa.salesBeforeTax),
        MapEntry(l10n.xReportTax, sa.tax),
        MapEntry(l10n.dailyReportTotalSales, sa.totalSales),
        MapEntry(
          l10n.xReportCreditSales(sa.creditSalesCount.toString()),
          sa.creditSales,
        ),
      ]);
      summary.addBlankRow();
    }
    final pay = report.totals.payments;
    if (pay != null) {
      summary.addKeyValueSection(l10n.xReportPayments, [
        MapEntry(l10n.dailyReportCash, pay.cash),
        MapEntry(l10n.dailyReportNonCash, pay.nonCash),
        MapEntry(l10n.xReportTotal, pay.total),
      ]);
      summary.addBlankRow();
    }
    final ref = report.totals.refunds;
    if (ref != null) {
      summary.addKeyValueSection(l10n.xReportRefunds, [
        MapEntry(l10n.dailyReportCash, ref.cash),
        MapEntry(l10n.dailyReportNonCash, ref.nonCash),
        MapEntry(l10n.xReportTotal, ref.total),
        if (report.totals.creditReturns != null)
          MapEntry(
            l10n.xReportCreditReturns,
            report.totals.creditReturns!.returnedAmount,
          ),
      ]);
      summary.addBlankRow();
    }
    final rep = report.totals.repayments;
    if (rep != null) {
      summary.addKeyValueSection(l10n.xReportRepayments, [
        MapEntry(l10n.dailyReportCash, rep.cash),
        MapEntry(l10n.dailyReportNonCash, rep.nonCash),
        MapEntry(l10n.xReportTotal, rep.total),
      ]);
      summary.addBlankRow();
    }
    final cm = report.totals.cashMovement;
    if (cm != null) {
      summary.addKeyValueSection(l10n.dailyReportCashMovement, [
        MapEntry(l10n.xReportCashSales, cm.saleCash),
        MapEntry(l10n.xReportCashRepayments, cm.cashRepayments),
        MapEntry(l10n.xReportCashRefunds, cm.cashRefunds),
        MapEntry(l10n.xReportCashIn, cm.cashIn),
        MapEntry(l10n.xReportPaidIn, cm.paidIn),
        MapEntry(l10n.xReportCashOut, cm.cashOut),
        MapEntry(l10n.xReportPaidOut, cm.paidOut),
        MapEntry(l10n.dailyReportCashMovement, cm.netMovement),
      ]);
    }

    if (pay != null && pay.byMethod.isNotEmpty) {
      final pSheet = wb.addSheet(l10n.xReportPayments);
      pSheet.addTitle(l10n.xReportPayments, '${report.date} ($currency)');
      pSheet.addBlankRow();
      pSheet.addTable(
        [l10n.receiptPaymentMethod, l10n.reportsTransactions, l10n.receiptTotal],
        [
          for (final m in pay.byMethod) [m.method, m.count, m.total],
        ],
        totals: [l10n.receiptTotal, '', pay.total],
      );
    }

    final shiftRows = <List<Object?>>[];
    void addShift(DailyShiftNode sh, String storeName, String regLabel) {
      shiftRows.add([
        sh.shiftId,
        storeName,
        regLabel,
        sh.openedBy ?? '',
        sh.status ?? '',
        sh.reconciliation?.openingCash,
        sh.reconciliation?.expectedCash,
        sh.reconciliation?.countedCash,
        sh.reconciliation?.variance,
        sh.totals?.sales?.salesCount,
        sh.totals?.sales?.totalSales,
      ]);
    }

    for (final s in report.stores) {
      for (final r in s.registers) {
        for (final sh in r.shifts) {
          addShift(sh, s.storeName ?? '', r.label);
        }
      }
      for (final sh in s.shiftsWithoutRegister) {
        addShift(sh, s.storeName ?? '', '');
      }
    }
    for (final sh in report.unassigned?.shifts ?? const <DailyShiftNode>[]) {
      addShift(sh, l10n.dailyReportUnassigned, '');
    }

    if (shiftRows.isNotEmpty) {
      final sSheet = wb.addSheet('Shifts');
      sSheet.addTitle('Shifts', '${report.date} ($currency)');
      sSheet.addBlankRow();
      sSheet.addTable(
        [
          'Shift ID',
          'Store',
          'Register',
          l10n.receiptCashier,
          'Status',
          l10n.xReportOpeningCash,
          l10n.xReportExpectedCash,
          l10n.xReportCountedCash,
          l10n.xReportVariance,
          l10n.xReportSalesCount,
          l10n.dailyReportTotalSales,
        ],
        shiftRows,
      );
    }
    return wb;
  }

  static String dailyReportFileName(DailyReport report) =>
      DailyReportCsv.fileName(report, 'xlsx');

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
      ['#', l10n.inventoryValuationColProduct, l10n.cartQty, l10n.receiptTotal],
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
    final sheet = wb.addSheet(l10n.reportsHubMonthlySalesTitle);
    sheet.addTitle(l10n.monthlySalesTitle('$year'), currency);
    sheet.addBlankRow();
    sheet.addTable(
      ['Month', l10n.reportsTransactions, l10n.receiptTotal],
      [
        for (final m in rows) [m.month, m.count, m.total],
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
    required String periodLabel,
    required List<StockMovementRow> rows,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.reportsStockMovements);
    sheet.addTitle(l10n.reportsStockMovements, periodLabel);
    sheet.addBlankRow();
    sheet.addTable(
      [
        l10n.inventoryValuationColProduct,
        l10n.stockMovementPdfColType,
        l10n.receiptQty,
        l10n.receiptDate,
      ],
      [
        for (final m in rows)
          [
            m.productNameEn ?? l10n.reportsProductFallback(m.productId),
            m.movementType ?? '',
            m.quantity,
            m.createdAt ?? '',
          ],
      ],
      totals: [
        l10n.receiptTotal,
        '${rows.length}',
        rows.fold<double>(0, (s, r) => s + r.quantity),
        '',
      ],
    );
    return wb;
  }

  static ExcelWorkbook xReport({
    required AppLocalizations l10n,
    required XReport report,
    required String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.xReportTitle);
    sheet.addTitle(
      l10n.xReportTitle,
      'Shift #${report.shift.shiftId} · ${report.shift.storeName ?? ''} ($currency)',
    );
    sheet.addBlankRow();
    sheet.addKeyValueSection(l10n.xReportShiftNumber('${report.shift.shiftId}'), [
      MapEntry(l10n.xReportStore, report.shift.storeName ?? ''),
      MapEntry(l10n.xReportRegister,
          [report.shift.registerCode, report.shift.registerName].whereType<String>().where((s) => s.isNotEmpty).join(' · ')),
      MapEntry(l10n.xReportCashier, report.shift.openedBy ?? ''),
      MapEntry(l10n.xReportStatus, report.shift.status),
    ]);
    sheet.addBlankRow();
    _appendShiftMoneySections(sheet, l10n, report.sales, report.payments,
        report.refunds, report.repayments, report.cashDrawer);
    if (report.payments.byMethod.isNotEmpty) {
      final mSheet = wb.addSheet(l10n.xReportPayments);
      mSheet.addTable(
        [l10n.receiptPaymentMethod, l10n.reportsTransactions, l10n.receiptTotal],
        [
          for (final m in report.payments.byMethod)
            [m.method, m.count, m.total],
        ],
      );
    }
    return wb;
  }

  static ExcelWorkbook zReport({
    required AppLocalizations l10n,
    required ZReport report,
    required String currency,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.zReportTitle);
    sheet.addTitle(
      '${l10n.zReportTitle} ${report.reportNumber}',
      'Shift #${report.shift.shiftId} · ${report.shift.storeName ?? ''} ($currency)',
    );
    sheet.addBlankRow();
    sheet.addKeyValueSection(l10n.xReportShiftNumber('${report.shift.shiftId}'), [
      MapEntry('Report Number', report.reportNumber),
      MapEntry(l10n.xReportStore, report.shift.storeName ?? ''),
      MapEntry(l10n.xReportRegister,
          [report.shift.registerCode, report.shift.registerName].whereType<String>().where((s) => s.isNotEmpty).join(' · ')),
      MapEntry(l10n.xReportCashier, report.shift.openedBy ?? ''),
      MapEntry('Closed By', report.shift.closedBy ?? ''),
      MapEntry(l10n.xReportStatus, report.shift.status),
      MapEntry('Cash Reconciled', report.cashReconciled),
    ]);
    sheet.addBlankRow();
    _appendShiftMoneySections(sheet, l10n, report.sales, report.payments,
        report.refunds, report.repayments, report.cashDrawer);
    if (report.payments.byMethod.isNotEmpty) {
      final mSheet = wb.addSheet(l10n.xReportPayments);
      mSheet.addTable(
        [l10n.receiptPaymentMethod, l10n.reportsTransactions, l10n.receiptTotal],
        [
          for (final m in report.payments.byMethod)
            [m.method, m.count, m.total],
        ],
      );
    }
    return wb;
  }

  static void _appendShiftMoneySections(
    ExcelSheet sheet,
    AppLocalizations l10n,
    XReportSales sales,
    XReportPayments payments,
    XReportRefunds refunds,
    XReportRepayments repayments,
    XReportCashDrawer drawer,
  ) {
    sheet.addKeyValueSection(l10n.xReportCashDrawer, [
      MapEntry(l10n.xReportOpeningCash, drawer.openingCash),
      MapEntry(l10n.xReportCashSales, drawer.cashSales),
      MapEntry(l10n.xReportCashRepayments, drawer.cashRepayments),
      MapEntry(l10n.xReportCashRefunds, drawer.cashRefunds),
      MapEntry(l10n.xReportCashIn, drawer.cashIn),
      MapEntry(l10n.xReportPaidIn, drawer.paidIn),
      MapEntry(l10n.xReportCashOut, drawer.cashOut),
      MapEntry(l10n.xReportPaidOut, drawer.paidOut),
      MapEntry(l10n.xReportExpectedCash, drawer.expectedCash),
      if (drawer.closingCash != null) MapEntry(l10n.xReportCountedCash, drawer.closingCash),
      if (drawer.variance != null) MapEntry(l10n.xReportVariance, drawer.variance),
    ]);
    sheet.addBlankRow();
    sheet.addKeyValueSection(l10n.xReportSales, [
      MapEntry(l10n.xReportSalesCount, sales.salesCount),
      MapEntry(l10n.xReportGrossSales, sales.grossSales),
      MapEntry(l10n.xReportDiscounts, sales.discounts),
      MapEntry(l10n.xReportTax, sales.tax),
      MapEntry(l10n.xReportNetSales, sales.netSales),
      MapEntry(l10n.xReportCreditSales(sales.creditSalesCount.toString()), sales.creditSales),
    ]);
    sheet.addBlankRow();
    sheet.addKeyValueSection(l10n.xReportPayments, [
      MapEntry(l10n.dailyReportCash, payments.cash),
      MapEntry(l10n.dailyReportNonCash, payments.nonCash),
      MapEntry(l10n.xReportTotal, payments.total),
    ]);
    sheet.addBlankRow();
    sheet.addKeyValueSection(l10n.xReportRefunds, [
      MapEntry(l10n.dailyReportCash, refunds.cashRefunds),
      MapEntry(l10n.dailyReportNonCash, refunds.nonCashRefunds),
      MapEntry(l10n.xReportTotal, refunds.totalRefunds),
    ]);
    sheet.addBlankRow();
    sheet.addKeyValueSection(l10n.xReportRepayments, [
      MapEntry(l10n.dailyReportCash, repayments.cashRepayments),
      MapEntry(l10n.dailyReportNonCash, repayments.nonCashRepayments),
      MapEntry(l10n.xReportTotal, repayments.totalRepayments),
    ]);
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
      '${report.storeName ?? ''} · $periodLabel ($currency)',
    );
    sheet.addBlankRow();
    sheet.addKeyValueSection('Summary', [
      MapEntry(l10n.profitModeLabel, report.profitMode),
      MapEntry(l10n.profitSalesRevenue, report.salesRevenue),
      MapEntry(l10n.profitOtherIncome, report.otherIncome),
      MapEntry(l10n.profitTotalIncome, report.totalIncome),
      MapEntry(l10n.profitCogs, report.cogs),
      MapEntry(l10n.profitGrossProfit, report.grossProfit),
      MapEntry('${l10n.profitGrossMargin} %', report.grossMarginPercent),
      MapEntry(l10n.profitExpenses, report.expenses),
      MapEntry('Payroll', report.payroll),
      MapEntry('Employee Expenses', report.employeeExpenses),
      MapEntry(l10n.profitDailyPurchases, report.dailyPurchases),
      MapEntry(l10n.profitSupplierPurchases, report.supplierPurchases),
      MapEntry(l10n.profitExpenses, report.operatingExpenses),
      MapEntry(l10n.profitNetProfit, report.netProfit),
      MapEntry('${l10n.profitNetMargin} %', report.netMarginPercent),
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
    if (report.byStore.isNotEmpty) {
      final storeSheet = wb.addSheet('By Store');
      storeSheet.addTable(
        [
          'Store',
          l10n.profitSalesRevenue,
          l10n.profitCogs,
          l10n.profitOtherIncome,
          l10n.profitExpenses,
          l10n.profitNetProfit,
        ],
        [
          for (final s in report.byStore)
            [
              s.storeName,
              s.salesRevenue,
              s.cogs,
              s.otherIncome,
              s.operatingExpenses,
              s.netProfit,
            ],
          if (report.companyWide != null)
            [
              l10n.reportCompanyWideTitle,
              report.companyWide!.salesRevenue,
              report.companyWide!.cogs,
              report.companyWide!.otherIncome,
              report.companyWide!.operatingExpenses,
              report.companyWide!.netProfit,
            ],
        ],
      );
    }
    final activeDays = report.daily.where((d) => d.hasActivity).toList();
    if (activeDays.isNotEmpty) {
      final daySheet = wb.addSheet('Daily Breakdown');
      daySheet.addTable(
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
          for (final d in activeDays)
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
    if (report.expenseByCategory.isNotEmpty) {
      final expSheet = wb.addSheet('Expenses by Category');
      expSheet.addTable(
        ['Category', 'Count', l10n.receiptAmount],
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
    return wb;
  }

  static ExcelWorkbook incomeReport({
    required AppLocalizations l10n,
    required String currency,
    required String periodLabel,
    required IncomeReport report,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.reportsIncomeTitle);
    sheet.addTitle(l10n.reportsIncomeTitle, '$periodLabel ($currency)');
    sheet.addBlankRow();
    sheet.addKeyValueSection('Summary', [
      MapEntry(l10n.profitSalesRevenue, report.salesRevenue),
      MapEntry(l10n.profitOtherIncome, report.otherIncome),
      MapEntry(l10n.profitTotalIncome, report.totalIncome),
      MapEntry(l10n.incomeCashReceived, report.cashReceivedOnSales),
      MapEntry(l10n.incomeOwed, report.receivableOutstanding),
      MapEntry(l10n.profitTaxMemo, report.taxCollected),
    ]);
    sheet.addBlankRow();
    sheet.addTable(
      [
        l10n.receiptDate,
        'Source',
        'Document #',
        'Channel',
        'Counterparty',
        'Category',
        'Status',
        l10n.receiptPaymentMethod,
        l10n.receiptAmount,
        'Cash Received',
        'Outstanding',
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
      MapEntry(l10n.cogsRevenue, report.revenue),
      MapEntry(l10n.profitCogs, report.cogs),
      MapEntry(l10n.profitGrossProfit, report.grossProfit),
      MapEntry('${l10n.profitGrossMargin} %', report.grossMarginPercent),
    ]);
    sheet.addBlankRow();
    sheet.addTable(
      [
        l10n.receiptDate,
        l10n.salesReportPdfColReceiptNo,
        'Channel',
        l10n.inventoryValuationColProduct,
        'Qty Sold',
        'Qty Returned',
        'Unit Cost',
        l10n.cogsRevenue,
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
    final sheet = wb.addSheet(l10n.reportsPurchaseCostTitle);
    sheet.addTitle(
      l10n.reportsPurchaseCostTitle,
      '$periodLabel · $basisLabel ($currency)',
    );
    sheet.addBlankRow();
    sheet.addKeyValueSection('Summary', [
      MapEntry(l10n.purchaseCostTotal, report.totalCost),
      MapEntry(l10n.profitSupplierCost, report.supplierCost),
      MapEntry(l10n.profitDailyPurchases, report.dailyPurchases),
      MapEntry('Ordered', report.ordered),
      MapEntry('Received', report.received),
      MapEntry('Billed', report.billed),
      MapEntry('Paid', report.paid),
      MapEntry('Outstanding', report.outstanding),
    ]);
    if (report.suppliers.isNotEmpty) {
      final sSheet = wb.addSheet('Suppliers');
      sSheet.addTable(
        [
          l10n.purchaseCostSupplier,
          'POs',
          'GRNs',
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
      final dSheet = wb.addSheet('Daily');
      dSheet.addTable(
        [
          l10n.receiptDate,
          l10n.profitSupplierCost,
          'Daily Count',
          l10n.profitDailyPurchases,
          l10n.purchaseCostTotal,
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
    required FinanceKind kind,
    required String currency,
    required String periodLabel,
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
        'Category',
        'Description',
        if (kind.hasPayer) 'Payer',
        l10n.receiptAmount,
        l10n.receiptPaymentMethod,
        'Store',
        'Reference',
        'Note',
        'Status',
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

  static ExcelWorkbook ownerEod({
    required AppLocalizations l10n,
    required String currency,
    required OwnerEodReport report,
  }) {
    final wb = ExcelWorkbook();
    final sheet = wb.addSheet(l10n.ownerEodTitle);
    sheet.addTitle(
      l10n.ownerEodTitle,
      '${report.summary.eodDate} · ${report.summary.storeName ?? ''} ($currency)',
    );
    sheet.addBlankRow();
    sheet.addKeyValueSection('Summary', [
      MapEntry('Date', report.summary.eodDate),
      MapEntry('Status', report.summary.status ?? ''),
      MapEntry('Net Sales Today', report.summary.netSalesToday),
      MapEntry('Cash Collected Today', report.summary.cashCollectedToday),
      MapEntry('New Credit Today', report.summary.newCreditToday),
      MapEntry('Total AR Balance', report.summary.totalArBalance),
      MapEntry('Overdue > 30 Days', report.summary.overdueGt30Days),
      MapEntry('Total Sales Count', report.summary.totalSalesCount),
      MapEntry('Total Payments Count', report.summary.totalPaymentsCount),
    ]);
    if (report.collections.isNotEmpty) {
      final cSheet = wb.addSheet('Collections');
      cSheet.addTable(
        [l10n.receiptPaymentMethod, l10n.reportsTransactions, l10n.receiptAmount],
        [
          for (final c in report.collections)
            [c.paymentMethod, c.transactionCount, c.totalAmount],
        ],
      );
    }
    if (report.aging.isNotEmpty) {
      final aSheet = wb.addSheet('AR Aging');
      aSheet.addTable(
        ['Aging Bucket', 'Invoices', 'Balance'],
        [
          for (final a in report.aging)
            [a.bucket, a.invoiceCount, a.totalBalance],
        ],
      );
    }
    if (report.customerCredits.isNotEmpty) {
      final dSheet = wb.addSheet('Customer Credits');
      dSheet.addTable(
        ['Customer', 'Credit Limit', 'Current Balance', 'Status'],
        [
          for (final d in report.customerCredits)
            [d.customerName, d.creditLimit, d.currentBalance, d.status ?? ''],
        ],
      );
    }
    if (report.invoices.isNotEmpty) {
      final iSheet = wb.addSheet('Open Invoices');
      iSheet.addTable(
        [
          'Invoice #',
          'Customer',
          'Total Sale',
          'Paid',
          'Balance',
          'Days Outstanding',
          'Aging Bucket',
        ],
        [
          for (final inv in report.invoices)
            [
              inv.invoiceNo,
              inv.customerName,
              inv.totalSale,
              inv.paidAmount,
              inv.balance,
              inv.daysOutstanding,
              inv.agingBucket ?? '',
            ],
        ],
      );
    }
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
      '${shift.storeName ?? ''} · ${shift.registerName ?? shift.registerCode ?? ''} ($currency)',
    );
    summary.addBlankRow();
    summary.addKeyValueSection('Shift', [
      MapEntry('Shift ID', shift.id),
      MapEntry('Status', shift.status),
      MapEntry('Store', shift.storeName ?? ''),
      MapEntry('Register', shift.registerName ?? shift.registerCode ?? ''),
      MapEntry(l10n.receiptCashier, shift.openedByName ?? ''),
      MapEntry('Opened At', shift.startTime),
      if (shift.closedAt != null) MapEntry('Closed At', shift.closedAt),
      MapEntry(l10n.xReportOpeningCash, shift.openingFloat),
      if (shift.expectedCash != null)
        MapEntry(l10n.xReportExpectedCash, shift.expectedCash),
      if (shift.closingCash != null)
        MapEntry(l10n.xReportCountedCash, shift.closingCash),
      if (shift.variance != null) MapEntry(l10n.xReportVariance, shift.variance),
      if (shift.salesTotal != null)
        MapEntry(l10n.dailyReportTotalSales, shift.salesTotal),
    ]);

    final events = wb.addSheet('Cash Events');
    events.addTitle(l10n.shiftScreenCashEvents, 'Shift #${shift.id} ($currency)');
    events.addBlankRow();
    events.addTable(
      ['Event ID', 'Type', l10n.receiptAmount, 'Reason', 'Time'],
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
        'Status',
        'Store',
        'Register',
        'Opened By',
        'Opened At',
        'Closed By',
        'Closed At',
        'Approved By',
        l10n.xReportOpeningCash,
        l10n.xReportExpectedCash,
        l10n.xReportCountedCash,
        l10n.xReportVariance,
        l10n.dailyReportTotalSales,
        'Note',
      ],
      [
        for (final s in shifts)
          [
            s.id,
            s.status,
            s.storeName ?? '',
            s.registerName ?? s.registerCode ?? '',
            s.openedByName ?? '',
            s.startTime,
            s.closedByName ?? '',
            s.closedAt,
            s.approvedByName ?? '',
            s.openingFloat,
            s.expectedCash,
            s.closingCash,
            s.variance,
            s.salesTotal,
            s.approvalNote ?? '',
          ],
      ],
    );
    return wb;
  }
}
