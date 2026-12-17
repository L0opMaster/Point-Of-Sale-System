// The read-only lists of "All stores" mode (top management): one provider per list, loaded only while a screen in All mode watches it.
// Specific-store mode never uses these - each screen keeps its own store-bound provider there - so nothing here can leak into a screen
// that writes.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../reports/models/report_models.dart';
import '../models/daily_purchase_models.dart';
import '../models/inventory_models.dart';
import '../models/production_models.dart';
import '../services/inventory_all_stores_service.dart';
import 'inventory_store_filter_provider.dart';
import 'inventory_store_provider.dart';

final AutoDisposeFutureProvider<List<StockMovementEntry>> allStoresMovementsProvider =
    FutureProvider.autoDispose<List<StockMovementEntry>>((ref) => ref.watch(inventoryAllStoresServiceProvider).allMovements());

final AutoDisposeFutureProvider<List<PurchaseOrder>> allStoresPurchaseOrdersProvider =
    FutureProvider.autoDispose<List<PurchaseOrder>>((ref) => ref.watch(inventoryAllStoresServiceProvider).allPurchaseOrders());

final AutoDisposeFutureProvider<List<TransferOrder>> allStoresTransfersProvider =
    FutureProvider.autoDispose<List<TransferOrder>>((ref) => ref.watch(inventoryAllStoresServiceProvider).allTransfers());

final AutoDisposeFutureProvider<List<ProductionOrder>> allStoresProductionOrdersProvider =
    FutureProvider.autoDispose<List<ProductionOrder>>((ref) => ref.watch(inventoryAllStoresServiceProvider).allProductionOrders());

/// A date range, `(from, to)` as the API takes it (yyyy-MM-dd).
typedef DateRangeKey = (String, String);

final AutoDisposeFutureProviderFamily<List<DailyPurchase>, DateRangeKey> allStoresDailyPurchasesProvider =
    FutureProvider.autoDispose.family<List<DailyPurchase>, DateRangeKey>(
        (ref, range) => ref.watch(inventoryAllStoresServiceProvider).allDailyPurchases(from: range.$1, to: range.$2));

final AutoDisposeFutureProviderFamily<DailyPurchaseSummary, DateRangeKey> allStoresDailyPurchaseSummaryProvider =
    FutureProvider.autoDispose.family<DailyPurchaseSummary, DateRangeKey>(
        (ref, range) => ref.watch(inventoryAllStoresServiceProvider).allDailyPurchaseSummary(from: range.$1, to: range.$2));

final AutoDisposeFutureProviderFamily<PurchaseSummaryReport, DateRangeKey> allStoresPurchaseSummaryProvider =
    FutureProvider.autoDispose.family<PurchaseSummaryReport, DateRangeKey>(
        (ref, range) => ref.watch(inventoryAllStoresServiceProvider).allPurchaseSummary(from: range.$1, to: range.$2));

final AutoDisposeFutureProviderFamily<List<StockMovementRow>, DateRangeKey> allStoresStockMovementRowsProvider =
    FutureProvider.autoDispose.family<List<StockMovementRow>, DateRangeKey>(
        (ref, range) => ref.watch(inventoryAllStoresServiceProvider).allStockMovementRows(from: range.$1, to: range.$2));

/// The transfers a user who can switch stores sees, following the filter bar: every store, or the transfers touching the picked store.
final AutoDisposeFutureProvider<List<TransferOrder>> barTransfersProvider =
    FutureProvider.autoDispose<List<TransferOrder>>((ref) async {
  final all = ref.watch(inventoryAllStoresActiveProvider);
  final storeId = ref.watch(inventoryStoreIdProvider);
  final service = ref.watch(inventoryAllStoresServiceProvider);
  if (all) return service.allTransfers();
  if (storeId == null) return const <TransferOrder>[];
  return service.transfersOfStore(storeId);
});

/// The production orders a user who can switch stores sees, following the filter bar: every store, or the picked store's.
final AutoDisposeFutureProvider<List<ProductionOrder>> barProductionOrdersProvider =
    FutureProvider.autoDispose<List<ProductionOrder>>((ref) async {
  final all = ref.watch(inventoryAllStoresActiveProvider);
  final storeId = ref.watch(inventoryStoreIdProvider);
  final service = ref.watch(inventoryAllStoresServiceProvider);
  if (all) return service.allProductionOrders();
  if (storeId == null) return const <ProductionOrder>[];
  return service.productionOrdersOfStore(storeId);
});
