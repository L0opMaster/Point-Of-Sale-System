import '../../reports/models/report_models.dart';
import 'daily_purchase_models.dart';

/// One day of the "Supplier + Daily purchases" view: what was ordered from and
/// received from suppliers that day, plus what was bought day to day (no
/// supplier).
class CombinedPurchaseDay {
  final String date;
  final int purchaseOrders;
  final double orderedValue;
  final int goodsReceipts;
  final double receivedValue;
  final int dailyCount;
  final double dailyAmount;

  const CombinedPurchaseDay({
    required this.date,
    this.purchaseOrders = 0,
    this.orderedValue = 0,
    this.goodsReceipts = 0,
    this.receivedValue = 0,
    this.dailyCount = 0,
    this.dailyAmount = 0,
  });
}

/// Merges the supplier report's daily rows with the daily purchases, one entry
/// per date that has either, newest first.
List<CombinedPurchaseDay> combinePurchaseDays(
  List<PurchaseSummaryRow> supplierRows,
  List<DailyPurchase> daily,
) {
  final byDate = <String, CombinedPurchaseDay>{};
  for (final r in supplierRows) {
    byDate[r.date] = CombinedPurchaseDay(
      date: r.date,
      purchaseOrders: r.purchaseOrders,
      orderedValue: r.orderedValue,
      goodsReceipts: r.goodsReceipts,
      receivedValue: r.receivedValue,
    );
  }
  final dailyCount = <String, int>{};
  final dailyAmount = <String, double>{};
  for (final d in daily) {
    dailyCount[d.purchaseDate] = (dailyCount[d.purchaseDate] ?? 0) + 1;
    dailyAmount[d.purchaseDate] =
        (dailyAmount[d.purchaseDate] ?? 0) + d.totalPrice;
  }
  for (final date in dailyCount.keys) {
    final s = byDate[date];
    byDate[date] = CombinedPurchaseDay(
      date: date,
      purchaseOrders: s?.purchaseOrders ?? 0,
      orderedValue: s?.orderedValue ?? 0,
      goodsReceipts: s?.goodsReceipts ?? 0,
      receivedValue: s?.receivedValue ?? 0,
      dailyCount: dailyCount[date]!,
      dailyAmount: dailyAmount[date]!,
    );
  }
  final days = byDate.values.toList()
    ..sort((a, b) => b.date.compareTo(a.date));
  return days;
}

/// Total spent on purchases: goods actually received from suppliers plus
/// everything bought day to day.
double totalPurchases({
  required double supplierReceivedValue,
  required List<DailyPurchase> daily,
}) =>
    supplierReceivedValue + daily.fold<double>(0, (sum, d) => sum + d.totalPrice);
