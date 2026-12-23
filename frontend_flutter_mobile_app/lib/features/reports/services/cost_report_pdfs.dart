import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;

import '../../../core/config/currency_utils.dart';
import '../../../core/services/printing/a4_report_pdf.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/report_models.dart';
import '../screens/income_report_screen.dart' show channelLabel;

String _pct(double v) => '${v.toStringAsFixed(2)}%';

/// A4 PDF of the Profit & Loss report: the headline figures above a day-by-day
/// table, with a note when some sales have no recorded cost.
Future<Uint8List> buildProfitLossPdf({
  required AppLocalizations l10n,
  required String currency,
  required ProfitLossReport report,
  required String periodLabel,
  required Map<String, dynamic> company,
  required DateTime generatedAt,
  double fontScaleOffset = 0,
}) {
  String money(double v) => formatAmount(v, currency);
  // Days with nothing in them (a long range has many) are left out.
  final days = report.daily.where((d) => d.hasActivity).toList();
  return A4ReportPdf.build(
    title: l10n.reportsProfitLossTitle,
    subtitle: periodLabel,
    businessName: '${company['businessName'] ?? ''}',
    businessAddress: '${company['address'] ?? ''}',
    businessPhone: '${company['phone'] ?? ''}',
    details: [
      MapEntry(l10n.profitModeLabel, report.profitMode),
      MapEntry(l10n.profitSalesRevenue, money(report.salesRevenue)),
      MapEntry(l10n.profitOtherIncome, money(report.otherIncome)),
      MapEntry(l10n.profitTotalIncome, money(report.totalIncome)),
      MapEntry(l10n.profitCogs, money(report.cogs)),
      MapEntry(
        l10n.profitGrossProfit,
        '${money(report.grossProfit)}  (${l10n.profitGrossMargin} ${_pct(report.grossMarginPercent)})',
      ),
      if (report.isPurchasesMode || report.supplierPurchases != 0)
        MapEntry(l10n.profitSupplierPurchases, money(report.supplierPurchases)),
      MapEntry(l10n.profitExpenses, money(report.operatingExpenses)),
      MapEntry(
        l10n.profitDailyPurchases,
        report.dailyPurchasesIncluded
            ? l10n.profitDailyPurchasesIncluded
            : l10n.profitDailyPurchasesExcluded,
      ),
      MapEntry(l10n.profitTaxMemo, money(report.taxCollected)),
      if (report.inventoryContext != null)
        MapEntry(
          l10n.profitInventoryContextTitle,
          '${l10n.profitInventoryReceived}: ${money(report.inventoryContext!.receivedValue)} · ${l10n.profitInventoryStockValuation}: ${money(report.inventoryContext!.stockValuation)}',
        ),
      if (!report.costComplete)
        MapEntry(
          l10n.profitCogs,
          l10n.profitCostIncomplete(
            report.uncostedLines,
            money(report.uncostedRevenue),
          ),
        ),
    ],
    columns: [
      l10n.dailyPurchasesDate,
      l10n.profitSalesRevenue,
      l10n.profitCogs,
      l10n.profitExpenses,
      l10n.profitNetProfit,
    ],
    rows: [
      for (final d in days)
        [
          d.date,
          money(d.salesRevenue + d.otherIncome),
          money(d.cogs),
          money(d.operatingExpenses),
          money(d.netProfit),
        ],
    ],
    columnAlignments: const {
      1: pw.Alignment.centerRight,
      2: pw.Alignment.centerRight,
      3: pw.Alignment.centerRight,
      4: pw.Alignment.centerRight,
    },
    summary: [
      MapEntry(
        l10n.profitNetProfit,
        '${money(report.netProfit)}  (${l10n.profitNetMargin} ${_pct(report.netMarginPercent)})',
      ),
    ],
    generatedAt: generatedAt,
    generatedLabel: l10n.reportPdfGeneratedLabel,
    pageLabel: l10n.reportPdfPageLabel,
    fontScaleOffset: fontScaleOffset,
  );
}

/// A4 PDF of the Income report: sales revenue and other income kept apart, the
/// customer cash received (by payment date, not income) and the sale-by-sale list.
Future<Uint8List> buildIncomePdf({
  required AppLocalizations l10n,
  required String currency,
  required IncomeReport report,
  required String periodLabel,
  required Map<String, dynamic> company,
  required DateTime generatedAt,
  double fontScaleOffset = 0,
}) {
  String money(double v) => formatAmount(v, currency);
  return A4ReportPdf.build(
    title: l10n.reportsIncomeTitle,
    subtitle: periodLabel,
    businessName: '${company['businessName'] ?? ''}',
    businessAddress: '${company['address'] ?? ''}',
    businessPhone: '${company['phone'] ?? ''}',
    details: [
      MapEntry(l10n.profitSalesRevenue, money(report.salesRevenue)),
      MapEntry(l10n.profitOtherIncome, money(report.otherIncome)),
      MapEntry(l10n.profitTotalIncome, money(report.totalIncome)),
      MapEntry(l10n.incomeImmediatePayments, money(report.immediatePayments)),
      MapEntry(l10n.incomeCreditRepayments, money(report.creditRepayments)),
      MapEntry(l10n.incomeRefundsPaid, money(report.refundsPaid)),
      MapEntry(l10n.incomeNetCash, money(report.netCashFromCustomers)),
      if (report.collectionByMethod.isNotEmpty ||
          report.cashPayments > 0 ||
          report.nonCashPayments > 0) ...[
        MapEntry(l10n.cartCash, money(report.netPhysicalCash)),
        MapEntry(l10n.financeNonCash, money(report.netNonCash)),
        for (final m in report.collectionByMethod)
          MapEntry(
            '  · ${l10n.localeName == 'km' && m.nameKm.isNotEmpty ? m.nameKm : (m.nameEn.isNotEmpty ? m.nameEn : m.key)}',
            money(m.amount),
          ),
      ],
      MapEntry(
        l10n.incomeReceivableNow,
        money(report.receivableOutstandingNow),
      ),
      MapEntry(l10n.profitTaxMemo, money(report.taxCollected)),
    ],
    columns: [
      l10n.dailyPurchasesDate,
      l10n.incomeEntries,
      l10n.incomeByChannel,
      l10n.financeStatus,
      l10n.profitSalesRevenue,
    ],
    rows: [
      for (final r in report.rows)
        [
          r.date,
          r.documentNumber,
          r.isSale ? channelLabel(l10n, r.channel) : l10n.incomeChannelOther,
          r.status,
          money(r.amount),
        ],
    ],
    columnAlignments: const {4: pw.Alignment.centerRight},
    summary: [MapEntry(l10n.profitTotalIncome, money(report.totalIncome))],
    generatedAt: generatedAt,
    generatedLabel: l10n.reportPdfGeneratedLabel,
    pageLabel: l10n.reportPdfPageLabel,
    fontScaleOffset: fontScaleOffset,
  );
}

/// A4 PDF of the cost-of-goods-sold report: every sale line with the cost it was
/// sold at (frozen at the sale), and a warning when some lines have no recorded cost.
Future<Uint8List> buildCogsPdf({
  required AppLocalizations l10n,
  required String currency,
  required CogsReport report,
  required String periodLabel,
  required Map<String, dynamic> company,
  required DateTime generatedAt,
  bool khmer = false,
  double fontScaleOffset = 0,
}) {
  String money(double v) => formatAmount(v, currency);
  String qty(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
  return A4ReportPdf.build(
    title: l10n.reportsCogsTitle,
    subtitle: periodLabel,
    businessName: '${company['businessName'] ?? ''}',
    businessAddress: '${company['address'] ?? ''}',
    businessPhone: '${company['phone'] ?? ''}',
    details: [
      MapEntry(l10n.cogsRevenue, money(report.revenue)),
      MapEntry(l10n.profitCogs, money(report.cogs)),
      MapEntry(
        l10n.profitGrossProfit,
        '${money(report.grossProfit)}  (${l10n.profitGrossMargin} ${_pct(report.grossMarginPercent)})',
      ),
      if (!report.costComplete)
        MapEntry(
          l10n.cogsCostUnknown,
          l10n.profitCostIncomplete(
            report.uncostedLines,
            money(report.uncostedRevenue),
          ),
        ),
    ],
    columns: [
      l10n.dailyPurchasesDate,
      l10n.incomeEntries,
      l10n.reportsCogsTitle,
      l10n.cartQty,
      l10n.cogsUnitCost,
      l10n.cogsRevenue,
      l10n.profitCogs,
      l10n.cogsProfit,
    ],
    rows: [
      for (final r in report.rows)
        [
          r.date,
          r.saleNumber,
          khmer && r.productNameKm.isNotEmpty
              ? r.productNameKm
              : r.productNameEn,
          qty(r.quantitySold),
          r.costKnown ? money(r.unitCost!) : l10n.cogsCostUnknown,
          money(r.revenue),
          money(r.cogs),
          r.grossProfit == null ? '' : money(r.grossProfit!),
        ],
    ],
    columnAlignments: const {
      3: pw.Alignment.centerRight,
      4: pw.Alignment.centerRight,
      5: pw.Alignment.centerRight,
      6: pw.Alignment.centerRight,
      7: pw.Alignment.centerRight,
    },
    summary: [MapEntry(l10n.profitGrossProfit, money(report.grossProfit))],
    generatedAt: generatedAt,
    generatedLabel: l10n.reportPdfGeneratedLabel,
    pageLabel: l10n.reportPdfPageLabel,
    fontScaleOffset: fontScaleOffset,
    landscape: true,
  );
}

/// A4 PDF of the Purchase Cost report: one row per supplier (ordered ->
/// received -> billed -> paid -> outstanding, and what counted as cost), then
/// the daily purchases made with no supplier and the total.
Future<Uint8List> buildPurchaseCostPdf({
  required AppLocalizations l10n,
  required String currency,
  required PurchaseCostReport report,
  required String periodLabel,
  required String basisLabel,
  required Map<String, dynamic> company,
  required DateTime generatedAt,
  double fontScaleOffset = 0,
}) {
  String money(double v) => formatAmount(v, currency);
  return A4ReportPdf.build(
    title: l10n.reportsPurchaseCostTitle,
    subtitle: '$periodLabel  ·  ${l10n.costBasisLabel}: $basisLabel',
    businessName: '${company['businessName'] ?? ''}',
    businessAddress: '${company['address'] ?? ''}',
    businessPhone: '${company['phone'] ?? ''}',
    columns: [
      l10n.purchaseCostSupplier,
      l10n.inventorySummaryOrders,
      l10n.inventorySummaryOrderedValue,
      l10n.inventorySummaryReceivedValue,
      l10n.purchaseCostBilled,
      l10n.purchaseCostPaid,
      l10n.purchaseCostOutstanding,
      l10n.purchaseCostCounted,
    ],
    rows: [
      for (final s in report.suppliers)
        [
          s.name,
          '${s.purchaseOrders}',
          money(s.ordered),
          money(s.received),
          money(s.billed),
          money(s.paid),
          money(s.outstanding),
          money(s.cost),
        ],
      if (report.dailyCount > 0)
        [
          '${l10n.profitDailyPurchases} (${report.dailyCount})',
          '',
          '',
          '',
          '',
          '',
          '',
          money(report.dailyPurchases),
        ],
    ],
    columnAlignments: const {
      1: pw.Alignment.centerRight,
      2: pw.Alignment.centerRight,
      3: pw.Alignment.centerRight,
      4: pw.Alignment.centerRight,
      5: pw.Alignment.centerRight,
      6: pw.Alignment.centerRight,
      7: pw.Alignment.centerRight,
    },
    summary: [
      MapEntry(l10n.purchaseCostSupplierTotal, money(report.supplierCost)),
      MapEntry(l10n.profitDailyPurchases, money(report.dailyPurchases)),
      MapEntry(l10n.purchaseCostTotal, money(report.totalCost)),
    ],
    generatedAt: generatedAt,
    generatedLabel: l10n.reportPdfGeneratedLabel,
    pageLabel: l10n.reportPdfPageLabel,
    fontScaleOffset: fontScaleOffset,
    landscape: true,
  );
}
