// The stock movement log, manual adjustments and the read-only inventory insights (history, valuation, daily purchases, summary): the
// endpoints the POS's screens of the same names use, ported for the web panel.
//
//   GET  /api/inventory/movements?storeId=|allStores=        every stock movement (INV_HISTORY_VIEW, INV_ADJUSTMENTS_VIEW or a report view)
//   POST /api/inventory/stocks/adjust                        a manual adjustment: a signed change for one product in one store
//                                                            (INV_ADJUSTMENTS_CREATE)
//   GET  /api/inventory/valuation?storeId=|allStores=        the stock rows with their value and the total (INV_VALUATION_VIEW, ...)
//   GET  /api/daily-purchases?from=&to=&storeId=, /summary   purchases made without a supplier (INV_DAILY_PURCHASE_VIEW / INV_SUMMARY_VIEW)
//   GET  /api/reports/purchase-summary?from=&to=&storeId=    orders and goods receipts per day (the report scope interceptor reads storeId)
//   GET  /api/reports/stock-movements?from=&to=&storeId=     the movements of a period, for the summary's in / out totals
//
// Store scope: every read follows inventoryReadScopeProvider (the App Bar's store, every store, or a branch manager's own); an endpoint that
// has no allStores flag gets no store on "All stores" - an all-stores caller who names none gets every store. The server checks it again.
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/widgets/period_picker.dart';
import 'inventory_api.dart';
import 'inventory_scope.dart';

export '../../core/widgets/period_picker.dart' show DateSpan;

double _d(final Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
int? _i(final Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
DateTime? _t(final Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();

// ── Movements and adjustments ──────────────────────────────────────────────────────────────────────────────────────────────────────

/// The movement types a person posts by hand: what the Stock Adjustments page lists.
const Set<String> manualMovementTypes = {'ADJUSTMENT', 'STOCK_IN'};

/// The reasons an adjustment offers (the POS's list).
const List<String> adjustmentReasons = ['Received', 'Damaged', 'Lost', 'Found', 'Returned', 'Manual Count', 'Other'];

class StockMovement {
  const StockMovement({
    required this.id,
    required this.productId,
    this.productName = '',
    this.storeId,
    this.storeName,
    this.type = '',
    this.quantity = 0,
    this.reason,
    this.createdBy,
    this.createdAt,
  });

  factory StockMovement.fromJson(final Map<String, dynamic> j) => StockMovement(
        id: _i(j['id']) ?? 0,
        productId: _i(j['productId']) ?? 0,
        productName: '${j['productNameEn'] ?? ''}',
        storeId: _i(j['storeId']),
        storeName: j['storeName'] as String?,
        type: '${j['movementType'] ?? ''}',
        quantity: _d(j['quantity']),
        reason: j['reason'] as String?,
        createdBy: j['createdBy'] as String?,
        createdAt: _t(j['createdAt']),
      );

  final int id;
  final int productId;
  final String productName;
  final int? storeId;
  final String? storeName;

  /// SALE, GRN, ADJUSTMENT, STOCK_IN, COUNT, TRANSFER_IN / _OUT, PRODUCTION_IN / _OUT / _CANCEL, PURCHASE_RETURN, ...
  final String type;

  /// Signed: positive into stock, negative out of it.
  final double quantity;
  final String? reason;
  final String? createdBy;
  final DateTime? createdAt;
}

/// Every stock movement of the panel's store (or of every store), newest first.
final movementsProvider = FutureProvider.autoDispose<List<StockMovement>>((ref) async {
  final InventoryReadScope scope = ref.watch(inventoryReadScopeProvider);
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>('/api/inventory/movements', queryParameters: scope.query());
  final rows = [for (final m in response.data ?? const []) StockMovement.fromJson(m as Map<String, dynamic>)];
  rows.sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
  return rows;
});

/// One manual adjustment: [delta] is signed (more than zero adds stock, less removes it); the server refuses stock below zero.
Future<void> postAdjustment(final AuthService auth, {required int storeId, required int productId, required double delta, required String reason}) =>
    auth.client.post<Map<String, dynamic>>('/api/inventory/stocks/adjust',
        data: {'storeId': storeId, 'productId': productId, 'quantity': delta, 'reason': reason});

/// Adjusting stock by hand: INV_ADJUSTMENTS_CREATE.
bool canAdjustStock(final AdminUser? u) => u?.can('INV_ADJUSTMENTS_CREATE') ?? false;

// ── Valuation ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class Valuation {
  const Valuation({this.totalValue = 0, this.valuedAt, this.items = const []});

  factory Valuation.fromJson(final Map<String, dynamic> j) => Valuation(
        totalValue: _d(j['totalValue']),
        valuedAt: j['valuedAt'] as String?,
        items: [for (final r in (j['items'] as List<dynamic>?) ?? const []) StockRow.fromJson(r as Map<String, dynamic>)],
      );

  final double totalValue;
  final String? valuedAt;
  final List<StockRow> items;
}

final valuationProvider = FutureProvider.autoDispose<Valuation>((ref) async {
  final InventoryReadScope scope = ref.watch(inventoryReadScopeProvider);
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>('/api/inventory/valuation', queryParameters: scope.query());
  return Valuation.fromJson(response.data ?? const {});
});

// ── Daily purchases ────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class DailyPurchase {
  const DailyPurchase({
    required this.id,
    this.date = '',
    this.itemName = '',
    this.quantity = 0,
    this.unit,
    this.unitPrice = 0,
    this.total = 0,
    this.note,
    this.storeName,
    this.companyWide = false,
    this.createdBy,
  });

  factory DailyPurchase.fromJson(final Map<String, dynamic> j) => DailyPurchase(
        id: _i(j['id']) ?? 0,
        date: '${j['purchaseDate'] ?? ''}',
        itemName: '${j['itemName'] ?? ''}',
        quantity: _d(j['quantity']),
        unit: j['unit'] as String?,
        unitPrice: _d(j['unitPrice']),
        total: _d(j['totalPrice']),
        note: j['note'] as String?,
        storeName: j['storeName'] as String?,
        companyWide: j['companyWide'] == true,
        createdBy: j['createdByName'] as String?,
      );

  final int id;
  final String date;
  final String itemName;
  final double quantity;
  final String? unit;
  final double unitPrice;
  final double total;
  final String? note;
  final String? storeName;

  /// Bought for the whole company, not for one store.
  final bool companyWide;
  final String? createdBy;
}

final dailyPurchasesProvider = FutureProvider.autoDispose.family<List<DailyPurchase>, DateSpan>((ref, span) async {
  final InventoryReadScope scope = ref.watch(inventoryReadScopeProvider);
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>('/api/daily-purchases',
      queryParameters: {...span.query, ...scope.query(allStoresFlag: false)});
  return [for (final p in response.data ?? const []) DailyPurchase.fromJson(p as Map<String, dynamic>)];
});

// ── Inventory summary ──────────────────────────────────────────────────────────────────────────────────────────────────────────────

class PurchaseDay {
  const PurchaseDay({required this.date, this.orders = 0, this.receipts = 0, this.orderedValue = 0, this.receivedValue = 0});

  factory PurchaseDay.fromJson(final Map<String, dynamic> j) => PurchaseDay(
        date: '${j['date'] ?? ''}',
        orders: _i(j['purchaseOrders']) ?? 0,
        receipts: _i(j['goodsReceipts']) ?? 0,
        orderedValue: _d(j['orderedValue']),
        receivedValue: _d(j['receivedValue']),
      );

  final String date;
  final int orders;
  final int receipts;
  final double orderedValue;
  final double receivedValue;
}

/// What a period added up to: the purchase orders and goods receipts (totals and per day), and the stock that moved in and out.
class InventorySummary {
  const InventorySummary({required this.totals, this.days = const [], this.stockIn = 0, this.stockOut = 0, this.movements = 0, this.byType = const []});

  final PurchaseDay totals;
  final List<PurchaseDay> days;
  final double stockIn;

  /// What left stock, as a positive number.
  final double stockOut;
  final int movements;

  /// Net quantity per movement type, biggest change first.
  final List<MapEntry<String, double>> byType;

  double get net => stockIn - stockOut;
}

final inventorySummaryProvider = FutureProvider.autoDispose.family<InventorySummary, DateSpan>((ref, span) async {
  final InventoryReadScope scope = ref.watch(inventoryReadScopeProvider);
  final client = ref.watch(authServiceProvider).client;
  final Map<String, dynamic> query = {...span.query, ...scope.query(allStoresFlag: false)};
  final Future<Response<Map<String, dynamic>>?> purchasesFuture = client
      .get<Map<String, dynamic>>('/api/reports/purchase-summary', queryParameters: query)
      .then<Response<Map<String, dynamic>>?>((r) => r)
      .catchError((Object e) {
    if (e is DioException && e.response?.statusCode == 403) return null;
    throw e;
  });
  final (purchases, moves) = await (
    purchasesFuture,
    client.get<List<dynamic>>('/api/reports/stock-movements', queryParameters: query),
  ).wait;
  final Map<String, dynamic> p = purchases?.data ?? const {};
  double stockIn = 0, stockOut = 0;
  final Map<String, double> byType = {};
  final List<dynamic> rows = moves.data ?? const [];
  for (final r in rows.cast<Map<String, dynamic>>()) {
    final double q = _d(r['quantity']);
    if (q >= 0) {
      stockIn += q;
    } else {
      stockOut -= q;
    }
    final String type = '${r['movementType'] ?? ''}';
    byType[type] = (byType[type] ?? 0) + q;
  }
  return InventorySummary(
    totals: PurchaseDay.fromJson({'date': '', ...((p['totals'] as Map<String, dynamic>?) ?? const {})}),
    days: [for (final d in (p['rows'] as List<dynamic>?) ?? const []) PurchaseDay.fromJson(d as Map<String, dynamic>)],
    stockIn: stockIn,
    stockOut: stockOut,
    movements: rows.length,
    byType: byType.entries.toList()..sort((a, b) => b.value.abs().compareTo(a.value.abs())),
  );
});
