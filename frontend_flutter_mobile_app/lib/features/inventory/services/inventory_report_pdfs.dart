import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;

import '../../../core/config/currency_utils.dart';
import '../../../core/services/printing/a4_report_pdf.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../reports/models/report_models.dart';
import '../models/daily_purchase_models.dart';
import '../models/purchase_totals.dart';
import 'package:frontend_flutter_mobile_app/core/utils/quantity_format.dart';

/// 12 -> "12", 2.5 -> "2.5", 33.333 -> "33.33" (no trailing zeros).
String _qty(double v) => formatQuantity(v);

String _signed(double v) => '${v >= 0 ? '+' : ''}${_qty(v)}';

/// A4 PDF of the Daily Purchases list: one row per purchase, then what was
/// spent in total. [periodLabel] is the period shown in the subtitle.
Future<Uint8List> buildDailyPurchasesPdf({
  required AppLocalizations l10n,
  required String currency,
  required List<DailyPurchase> rows,
  required String periodLabel,
  required Map<String, dynamic> company,
  required DateTime generatedAt,
  double fontScaleOffset = 0,
}) {
  final total = rows.fold<double>(0, (sum, r) => sum + r.totalPrice);
  return A4ReportPdf.build(
    title: l10n.posDrawerDailyPurchases,
    subtitle: periodLabel,
    businessName: '${company['businessName'] ?? ''}',
    businessAddress: '${company['address'] ?? ''}',
    businessPhone: '${company['phone'] ?? ''}',
    columns: [
      l10n.dailyPurchasesDate,
      l10n.dailyPurchasesItemName,
      l10n.dailyPurchasesQuantity,
      l10n.dailyPurchasesUnit,
      l10n.dailyPurchasesUnitPrice,
      l10n.dailyPurchasesTotalPrice,
    ],
    rows: [
      for (final r in rows)
        [
          r.purchaseDate,
          r.itemName,
          _qty(r.quantity),
          r.unit ?? '',
          formatAmount(r.unitPrice, currency),
          formatAmount(r.totalPrice, currency),
        ],
    ],
    columnAlignments: const {
      2: pw.Alignment.centerRight,
      4: pw.Alignment.centerRight,
      5: pw.Alignment.centerRight,
    },
    summary: [
      MapEntry(l10n.dailyPurchasesCountLabel, '${rows.length}'),
      MapEntry(l10n.dailyPurchasesTotalSpent, formatAmount(total, currency)),
    ],
    generatedAt: generatedAt,
    generatedLabel: l10n.reportPdfGeneratedLabel,
    pageLabel: l10n.reportPdfPageLabel,
    fontScaleOffset: fontScaleOffset,
  );
}

/// A4 PDF of Inventory Summary: the headline numbers (purchase orders, goods
/// received, stock in/out and, in the combined view, daily purchases and the
/// total) above a day-by-day table. [withDaily] is the "Supplier + Daily
/// purchases" view.
Future<Uint8List> buildInventorySummaryPdf({
  required AppLocalizations l10n,
  required String currency,
  required PurchaseSummaryReport purchases,
  required StockMovementTotals movements,
  required List<DailyPurchase> daily,
  required bool withDaily,
  required String periodLabel,
  required Map<String, dynamic> company,
  required DateTime generatedAt,
  double fontScaleOffset = 0,
}) {
  final dailyTotal = daily.fold<double>(0, (sum, d) => sum + d.totalPrice);
  final modeLabel = withDaily
      ? l10n.inventorySummaryModeSupplierDaily
      : l10n.inventorySummaryModeSupplier;
  final grandTotal = totalPurchases(
    supplierReceivedValue: purchases.receivedValue,
    daily: daily,
  );
  final days = combinePurchaseDays(purchases.rows, daily);
  String money(double v) => formatAmount(v, currency);

  return A4ReportPdf.build(
    title: l10n.posDrawerInventorySummary,
    subtitle: '$periodLabel  ·  $modeLabel',
    businessName: '${company['businessName'] ?? ''}',
    businessAddress: '${company['address'] ?? ''}',
    businessPhone: '${company['phone'] ?? ''}',
    details: [
      MapEntry(
        l10n.inventorySummaryPurchaseOrders,
        '${purchases.purchaseOrders}  (${l10n.inventorySummaryOrderedValue}: ${money(purchases.orderedValue)})',
      ),
      MapEntry(
        l10n.inventorySummaryGoodsReceived,
        '${purchases.goodsReceipts}  (${l10n.inventorySummaryReceivedValue}: ${money(purchases.receivedValue)})',
      ),
      if (withDaily)
        MapEntry(
          l10n.inventorySummaryDailyPurchases,
          '${daily.length}  (${l10n.inventorySummaryDailyTotal}: ${money(dailyTotal)})',
        ),
      MapEntry(
        l10n.inventorySummaryStockIn,
        '${_qty(movements.stockIn)}  (${l10n.inventorySummaryMovements}: ${movements.count})',
      ),
      MapEntry(l10n.inventorySummaryStockOut, _qty(movements.stockOut)),
      MapEntry(l10n.inventorySummaryNetChange, _signed(movements.net)),
      for (final e in movements.byType)
        MapEntry(
          '${l10n.inventorySummaryByType}: ${e.key.replaceAll('_', ' ')}',
          _signed(e.value),
        ),
    ],
    columns: [
      l10n.dailyPurchasesDate,
      l10n.inventorySummaryOrders,
      l10n.inventorySummaryOrderedValue,
      l10n.inventorySummaryReceipts,
      l10n.inventorySummaryReceivedValue,
      if (withDaily) l10n.inventorySummaryDaily,
      if (withDaily) l10n.inventorySummaryDailyTotal,
    ],
    rows: [
      for (final d in days)
        [
          d.date,
          '${d.purchaseOrders}',
          money(d.orderedValue),
          '${d.goodsReceipts}',
          money(d.receivedValue),
          if (withDaily) '${d.dailyCount}',
          if (withDaily) money(d.dailyAmount),
        ],
    ],
    columnAlignments: {
      1: pw.Alignment.centerRight,
      2: pw.Alignment.centerRight,
      3: pw.Alignment.centerRight,
      4: pw.Alignment.centerRight,
      if (withDaily) 5: pw.Alignment.centerRight,
      if (withDaily) 6: pw.Alignment.centerRight,
    },
    summary: [
      if (withDaily)
        MapEntry(l10n.inventorySummaryTotalPurchases, money(grandTotal)),
    ],
    generatedAt: generatedAt,
    generatedLabel: l10n.reportPdfGeneratedLabel,
    pageLabel: l10n.reportPdfPageLabel,
    fontScaleOffset: fontScaleOffset,
    landscape: withDaily,
  );
}
