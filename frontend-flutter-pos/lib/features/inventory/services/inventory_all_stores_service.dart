import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../../reports/models/report_models.dart';
import '../models/daily_purchase_models.dart';
import '../models/inventory_models.dart';
import '../models/production_models.dart';

/// The inventory reads that can span stores (top management only): stock rows and the valuation, for ONE store or for EVERY store
/// (`allStores=true`; the server answers 403 to anyone without global access and 400 when a store is named as well).
///
/// A separate class on purpose: [InventoryService] is single-store by design (every write, count and adjustment names its store) and
/// many tests implement it, so the "all stores" reads stay out of it. Nothing here writes.
class InventoryAllStoresService {
  InventoryAllStoresService(this._api);

  final ApiService _api;

  /// `GET /api/inventory/stocks`: one row per product and store.
  Future<List<InventoryValuationItem>> stockRows({int? storeId, bool allStores = false}) async {
    final resp = await _api.get<List<dynamic>>('/api/inventory/stocks', queryParameters: _query(storeId, allStores));
    return resp.cast<Map<String, dynamic>>().map(InventoryValuationItem.fromJson).toList();
  }

  /// `GET /api/inventory/valuation`: the same rows plus the total value.
  Future<InventoryValuationReport> valuation({int? storeId, bool allStores = false}) async {
    final resp = await _api.get<Map<String, dynamic>>('/api/inventory/valuation', queryParameters: _query(storeId, allStores));
    return InventoryValuationReport.fromJson(resp);
  }

  // ── Phase 2: the other read-only lists, every store together. Each sends `allStores=true`, which the request interceptor takes as
  // "do not add a store"; a list the server does not know the flag for (purchases, reports) then answers for every store because an
  // all-stores caller who names none gets everything.

  static const Map<String, dynamic> _all = {'allStores': true};

  Future<List<StockMovementEntry>> allMovements() async {
    final resp = await _api.get<List<dynamic>>('/api/inventory/movements', queryParameters: _all);
    return resp.cast<Map<String, dynamic>>().map(StockMovementEntry.fromJson).toList();
  }

  Future<List<PurchaseOrder>> allPurchaseOrders() async {
    final resp = await _api.get<List<dynamic>>('/api/purchase-orders', queryParameters: _all);
    return resp.cast<Map<String, dynamic>>().map(PurchaseOrder.fromJson).toList();
  }

  Future<List<TransferOrder>> allTransfers() async {
    final resp = await _api.get<List<dynamic>>('/api/inventory/transfers', queryParameters: _all);
    return resp.cast<Map<String, dynamic>>().map(TransferOrder.fromJson).toList();
  }

  /// The transfers that touch one store (as sender or receiver) - a store picked in the filter bar.
  Future<List<TransferOrder>> transfersOfStore(int storeId) async {
    final resp = await _api.get<List<dynamic>>('/api/inventory/transfers', queryParameters: {'storeId': storeId});
    return resp.cast<Map<String, dynamic>>().map(TransferOrder.fromJson).toList();
  }

  /// One store's production orders - a store picked in the filter bar.
  Future<List<ProductionOrder>> productionOrdersOfStore(int storeId) async {
    final resp = await _api.get<List<dynamic>>('/api/production/orders', queryParameters: {'storeId': storeId});
    return resp.cast<Map<String, dynamic>>().map(ProductionOrder.fromJson).toList();
  }

  Future<List<ProductionOrder>> allProductionOrders() async {
    final resp = await _api.get<List<dynamic>>('/api/production/orders', queryParameters: _all);
    return resp.cast<Map<String, dynamic>>().map(ProductionOrder.fromJson).toList();
  }

  Future<List<DailyPurchase>> allDailyPurchases({required String from, required String to}) async {
    final resp = await _api.get<List<dynamic>>('/api/daily-purchases', queryParameters: {'from': from, 'to': to, ..._all});
    return resp.cast<Map<String, dynamic>>().map(DailyPurchase.fromJson).toList();
  }

  /// One store's daily purchases - a store picked in the filter bar.
  Future<List<DailyPurchase>> dailyPurchasesOfStore({required String from, required String to, required int storeId}) async {
    final resp = await _api.get<List<dynamic>>('/api/daily-purchases', queryParameters: {'from': from, 'to': to, 'storeId': storeId});
    return resp.cast<Map<String, dynamic>>().map(DailyPurchase.fromJson).toList();
  }

  Future<DailyPurchaseSummary> allDailyPurchaseSummary({required String from, required String to}) async {
    final resp = await _api.get<Map<String, dynamic>>('/api/daily-purchases/summary', queryParameters: {'from': from, 'to': to, ..._all});
    return DailyPurchaseSummary.fromJson(resp);
  }

  Future<PurchaseSummaryReport> allPurchaseSummary({required String from, required String to}) async {
    final resp = await _api.get<Map<String, dynamic>>('/api/reports/purchase-summary', queryParameters: {'from': from, 'to': to, ..._all});
    return PurchaseSummaryReport.fromJson(resp);
  }

  Future<List<StockMovementRow>> allStockMovementRows({required String from, required String to}) async {
    final resp = await _api.get<List<dynamic>>('/api/reports/stock-movements', queryParameters: {'from': from, 'to': to, ..._all});
    return resp.cast<Map<String, dynamic>>().map(StockMovementRow.fromJson).toList();
  }

  static Map<String, dynamic> _query(int? storeId, bool allStores) =>
      allStores ? {'allStores': true} : {if (storeId != null) 'storeId': storeId};
}

final Provider<InventoryAllStoresService> inventoryAllStoresServiceProvider =
    Provider<InventoryAllStoresService>((ref) => InventoryAllStoresService(ref.watch(apiServiceProvider)));
