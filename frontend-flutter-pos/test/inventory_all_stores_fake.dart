// A recording stand-in for InventoryAllStoresService: every read is logged as "kind:scope" (scope = a store id or "all").
// noSuchMethod makes a method added to the service later fail loudly in the one test that uses it, not break compilation of all of them.
import 'package:frontend_flutter_pos/features/inventory/models/daily_purchase_models.dart';
import 'package:frontend_flutter_pos/features/inventory/models/inventory_models.dart';
import 'package:frontend_flutter_pos/features/inventory/models/production_models.dart';
import 'package:frontend_flutter_pos/features/inventory/services/inventory_all_stores_service.dart';
import 'package:frontend_flutter_pos/features/reports/models/report_models.dart';

InventoryValuationItem stockRowOf(int storeId, String store, double qty) => InventoryValuationItem(
      productId: 1,
      productName: 'Cola',
      sku: 'C-1',
      stock: qty,
      cost: 2,
      totalValue: qty * 2,
      storeId: storeId,
      storeName: store,
      lowStockThreshold: 1,
    );

class FakeAllStores implements InventoryAllStoresService {
  final List<String> calls = [];

  @override
  Future<List<InventoryValuationItem>> stockRows({int? storeId, bool allStores = false}) async {
    calls.add('stocks:${allStores ? 'all' : storeId}');
    return allStores ? [stockRowOf(1, 'Store 1', 3), stockRowOf(2, 'Store 2', 5)] : [stockRowOf(storeId!, 'Store $storeId', 4)];
  }

  @override
  Future<InventoryValuationReport> valuation({int? storeId, bool allStores = false}) async {
    calls.add('valuation:${allStores ? 'all' : storeId}');
    return InventoryValuationReport(
      items: allStores ? [stockRowOf(1, 'Store 1', 3), stockRowOf(2, 'Store 2', 5)] : [stockRowOf(storeId!, 'Store $storeId', 4)],
      totalValue: 16,
    );
  }

  @override
  Future<List<StockMovementEntry>> allMovements() async {
    calls.add('movements:all');
    return [
      StockMovementEntry(id: 1, productId: 1, productName: 'Cola', storeId: 1, storeName: 'Store 1', movementType: 'ADJUSTMENT', quantity: 2),
      StockMovementEntry(id: 2, productId: 1, productName: 'Cola', storeId: 2, storeName: 'Store 2', movementType: 'STOCK_IN', quantity: 7),
    ];
  }

  @override
  Future<List<PurchaseOrder>> allPurchaseOrders() async {
    calls.add('purchaseOrders:all');
    return [PurchaseOrder(id: 9, referenceNumber: 'PO-9', supplierId: 1, supplierName: 'Acme', storeId: 2, storeName: 'Store 2', status: 'APPROVED')];
  }

  @override
  Future<List<TransferOrder>> allTransfers() async {
    calls.add('transfers:all');
    return [TransferOrder(id: 5, transferNumber: 'TR-5', fromStoreId: 1, fromStoreName: 'Store 1', toStoreId: 2, toStoreName: 'Store 2', status: 'PENDING')];
  }

  @override
  Future<List<TransferOrder>> transfersOfStore(int storeId) async {
    calls.add('transfers:$storeId');
    return const [];
  }

  @override
  Future<List<ProductionOrder>> allProductionOrders() async {
    calls.add('production:all');
    return [ProductionOrder(id: 3, orderNumber: 'PRD-3', recipeId: 1, recipeName: 'Mix', storeId: 2, storeName: 'Store 2', status: 'DRAFT', plannedQuantity: 4)];
  }

  @override
  Future<List<ProductionOrder>> productionOrdersOfStore(int storeId) async {
    calls.add('production:$storeId');
    return const [];
  }

  @override
  Future<List<DailyPurchase>> allDailyPurchases({required String from, required String to}) async {
    calls.add('daily:all');
    return const [DailyPurchase(id: 4, purchaseDate: '2026-10-23', itemName: 'Ice', quantity: 2, unitPrice: 3, totalPrice: 6)];
  }

  @override
  Future<List<DailyPurchase>> dailyPurchasesOfStore({required String from, required String to, required int storeId}) async {
    calls.add('daily:$storeId');
    return const [];
  }

  @override
  Future<PurchaseSummaryReport> allPurchaseSummary({required String from, required String to}) async {
    calls.add('purchaseSummary:all');
    return const PurchaseSummaryReport();
  }

  @override
  Future<List<StockMovementRow>> allStockMovementRows({required String from, required String to}) async {
    calls.add('stockMovementRows:all');
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName} is not faked');
}
