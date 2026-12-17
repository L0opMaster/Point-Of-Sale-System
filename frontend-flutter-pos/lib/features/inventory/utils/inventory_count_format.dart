// Formatting of inventory-count figures, shared by the count screen and its
// PDFs. A value the backend does not have is shown as a dash - never as 0 and
// never as "null": 0 is a real count / variance, a dash means "not recorded".
import '../../../core/utils/receipt_date_format.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/inventory_models.dart';
import 'package:frontend_flutter_pos/core/utils/quantity_format.dart';

/// 5 -> "5", 2.5 -> "2.50".
String countFmt(double v) => formatQuantity(v);

/// "+3", "-2", "0"; [empty] for no value.
String countSigned(double? v, {String empty = '—'}) {
  if (v == null) return empty;
  return '${v > 0 ? '+' : ''}${countFmt(v)}';
}

/// A plain quantity, or [empty] for no value.
String countQty(double? v, {String empty = '—'}) => v == null ? empty : countFmt(v);

String countText(String? v, {String empty = '—'}) =>
    (v == null || v.trim().isEmpty) ? empty : v;

/// Local "dd/MM/yyyy HH:mm" using the shared receipt date format; [empty] when unknown.
String countWhen(DateTime? t, {String empty = '—'}) {
  if (t == null) return empty;
  final local = t.toLocal();
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '${formatReceiptDate(local)} $hh:$mm';
}

/// Count sheet (filled in by hand): the system quantity at the start of the count, blank counted and notes.
List<String> countSheetColumns(AppLocalizations l10n) => [
      l10n.receiptItem,
      l10n.inventoryCountSystemAtStart,
      l10n.inventoryCountPdfCountedLabel,
      l10n.inventoryNotesLabel,
    ];

List<List<String>> countSheetRows(InventoryCount count) => [
      for (final i in count.items) [i.productName, countFmt(i.snapshotStock), '', ''],
    ];

/// Count report: both system quantities, the count, the variance, the variance applied to stock, the status and who
/// counted / posted it and when. Everything comes from the backend; a missing value is "-".
List<String> countReportColumns(AppLocalizations l10n) => [
      l10n.receiptItem,
      l10n.inventoryCountSystemAtStart,
      l10n.inventoryCountExpectedAtCount,
      l10n.inventoryCountPdfCountedLabel,
      l10n.inventoryCountPdfVarianceLabel,
      l10n.inventoryCountAppliedVariance,
      l10n.commonStatus,
      '${l10n.inventoryCountCountedBy} / ${l10n.inventoryCountPostedBy}',
    ];

List<List<String>> countReportRows(InventoryCount count, AppLocalizations l10n) => [
      for (final i in count.items)
        [
          i.productName,
          countFmt(i.snapshotStock),
          countQty(i.expectedAtCount, empty: '-'),
          countQty(i.countedStock, empty: '-'),
          countSigned(i.discrepancy, empty: '-'),
          countSigned(i.appliedVariance, empty: '-'),
          i.countStatus ?? '-',
          '${l10n.inventoryCountCountedBy}: ${countText(i.countedBy, empty: '-')}, ${countWhen(i.countedAt, empty: '-')}\n'
              '${l10n.inventoryCountPostedBy}: ${countText(i.postedBy, empty: '-')}, ${countWhen(i.postedAt, empty: '-')}',
        ],
    ];

/// Whole hundredths as a quantity: 25 -> "0.25", 600 -> "6", -200 -> "-2"; [signed] adds "+" to positives.
/// Exact - no floating point is involved, so no "0.30000000000000004" can reach a screen or a PDF.
String countHundredths(int hundredths, {bool signed = false}) {
  final sign = hundredths < 0 ? '-' : (signed && hundredths > 0 ? '+' : '');
  final abs = hundredths.abs();
  final whole = abs ~/ 100;
  final fraction = abs % 100;
  return '$sign$whole${fraction == 0 ? '' : '.${fraction.toString().padLeft(2, '0')}'}';
}

/// "5 products • 3 counted" - the header's first line.
String countSummaryCountsLine(InventoryCount count, AppLocalizations l10n) =>
    l10n.inventoryCountSummaryProductsCounted(
      '${count.itemCount}',
      '${count.varianceSummary.countedLineCount}',
    );

/// "Net variance: +0.25 • Gross variance: 0.75" - the header's second line.
String countSummaryVarianceLine(InventoryCount count, AppLocalizations l10n) {
  final s = count.varianceSummary;
  return l10n.inventoryCountSummaryNetGross(
    countHundredths(s.netHundredths, signed: true),
    countHundredths(s.grossHundredths),
  );
}

/// The count report PDF's summary block - the same figures as the screen header.
List<MapEntry<String, String>> countReportSummary(InventoryCount count, AppLocalizations l10n) {
  final s = count.varianceSummary;
  return [
    MapEntry(l10n.inventoryValuationProductsLabel, '${count.itemCount}'),
    MapEntry(l10n.inventoryCountCountedLines, '${s.countedLineCount}'),
    MapEntry(l10n.inventoryCountNetVariance, countHundredths(s.netHundredths, signed: true)),
    MapEntry(l10n.inventoryCountGrossVariance, countHundredths(s.grossHundredths)),
  ];
}
