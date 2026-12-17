import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/inventory_models.dart';
import '../services/inventory_all_stores_service.dart';
import '../services/inventory_service.dart';
import 'inventory_store_filter_provider.dart';
import 'inventory_store_provider.dart';

// ─────────────────────────────────────────────────────────────
// Stock Adjustments / Movements Provider
// (Stock Adjustments and Inventory History screens both use this — the
// backend has one movement log; the two screens just query/filter it
// differently.)
// ─────────────────────────────────────────────────────────────
final movementsProvider = StateNotifierProvider<MovementsNotifier,
    AsyncValue<List<StockMovementEntry>>>(
  (ref) {
    final service = ref.watch(inventoryServiceProvider);
    // Watching the store id rebuilds this (empty) when the device's store changes or goes away, so one
    // store's movements are never shown as another's.
    final storeId = ref.watch(inventoryStoreIdProvider);
    return MovementsNotifier(service, storeId);
  },
);

class MovementsNotifier
    extends StateNotifier<AsyncValue<List<StockMovementEntry>>> {
  final InventoryService _service;
  final int? _storeId;

  MovementsNotifier(this._service, this._storeId) : super(const AsyncValue.loading());

  /// Without a trusted store nothing is requested (the screens do not even build then).
  Future<void> load({int? productId}) async {
    final storeId = _storeId;
    if (storeId == null) return;
    try {
      state = const AsyncValue.loading();
      final list = await _service.getMovements(productId: productId, storeId: storeId);
      state = AsyncValue.data(list);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  /// Adjusts the stock of [productId] in the device's store. The store is not an argument: it is always the trusted one.
  Future<void> createAdjustment({
    required int productId,
    required double quantity,
    String? reason,
  }) async {
    final storeId = _storeId;
    if (storeId == null) throw const InventoryStoreUnavailableException();
    await _service.createAdjustment(StockAdjustmentRequest(
      productId: productId,
      quantity: quantity,
      storeId: storeId,
      reason: reason,
    ));
    await load();
  }
}

// ─────────────────────────────────────────────────────────────
// Inventory Count Provider — one count (today's, by default) at a time.
// ─────────────────────────────────────────────────────────────
final inventoryCountProvider =
    StateNotifierProvider<InventoryCountNotifier, AsyncValue<InventoryCount?>>(
  (ref) {
    final service = ref.watch(inventoryServiceProvider);
    final storeId = ref.watch(inventoryStoreIdProvider); // rebuilt (empty) when the store changes
    return InventoryCountNotifier(service, storeId);
  },
);

class InventoryCountNotifier extends StateNotifier<AsyncValue<InventoryCount?>> {
  final InventoryService _service;
  String _snapshotDate = _today();
  final int? _storeId;

  InventoryCountNotifier(this._service, this._storeId) : super(const AsyncValue.data(null));

  static String _today() => DateTime.now().toIso8601String().split('T').first;

  String get snapshotDate => _snapshotDate;

  /// The trusted store, or an error BEFORE any request is made.
  int _requireStore() => _storeId ?? (throw const InventoryStoreUnavailableException());

  Future<void> load({String? snapshotDate}) async {
    _snapshotDate = snapshotDate ?? _snapshotDate;
    final storeId = _storeId;
    if (storeId == null) return; // no trusted store: nothing is requested
    try {
      state = const AsyncValue.loading();
      final count = await _service.getCount(_snapshotDate, storeId: storeId);
      state = AsyncValue.data(count);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  // The three actions below let a failure propagate: the screen catches it and
  // shows the backend's message, and the lines already loaded stay exactly as
  // they were (nothing is marked posted/counted locally before the server
  // confirms). Only a successful call reloads the count from the backend.
  Future<void> startCount() async {
    await _service.startCount(_snapshotDate, storeId: _requireStore());
    await load();
  }

  Future<void> recordEntry({
    required int snapshotId,
    required double countedQuantity,
    String? notes,
  }) async {
    await _service.recordCountEntry(
      snapshotDate: _snapshotDate,
      storeId: _requireStore(),
      snapshotId: snapshotId,
      countedQuantity: countedQuantity,
      notes: notes,
    );
    await load();
  }

  Future<void> post() async {
    await _service.postCount(_snapshotDate, storeId: _requireStore());
    await load();
  }
}

// ─────────────────────────────────────────────────────────────
// Suppliers Provider
// ─────────────────────────────────────────────────────────────
final suppliersProvider =
    StateNotifierProvider<SuppliersNotifier, AsyncValue<List<Supplier>>>(
  (ref) {
    final service = ref.watch(inventoryServiceProvider);
    return SuppliersNotifier(service);
  },
);

class SuppliersNotifier extends StateNotifier<AsyncValue<List<Supplier>>> {
  final InventoryService _service;

  SuppliersNotifier(this._service) : super(const AsyncValue.loading());

  Future<void> loadSuppliers() async {
    try {
      state = const AsyncValue.loading();
      final list = await _service.getSuppliers();
      state = AsyncValue.data(list);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> createSupplier(Supplier supplier) async {
    await _service.createSupplier(supplier);
    await loadSuppliers();
  }

  Future<void> updateSupplier(Supplier supplier) async {
    await _service.updateSupplier(supplier);
    await loadSuppliers();
  }

  Future<void> deleteSupplier(int id) async {
    await _service.deleteSupplier(id);
    await loadSuppliers();
  }
}

// ─────────────────────────────────────────────────────────────
// Purchase Orders Provider
// ─────────────────────────────────────────────────────────────
final purchaseOrdersProvider = StateNotifierProvider<PurchaseOrdersNotifier,
    AsyncValue<List<PurchaseOrder>>>(
  (ref) {
    final service = ref.watch(inventoryServiceProvider);
    return PurchaseOrdersNotifier(service);
  },
);

class PurchaseOrdersNotifier
    extends StateNotifier<AsyncValue<List<PurchaseOrder>>> {
  final InventoryService _service;

  PurchaseOrdersNotifier(this._service) : super(const AsyncValue.loading());

  Future<void> loadOrders() async {
    try {
      state = const AsyncValue.loading();
      final list = await _service.getPurchaseOrders();
      state = AsyncValue.data(list);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> createOrder(PurchaseOrder order) async {
    await _service.createPurchaseOrder(order);
    await loadOrders();
  }

  Future<void> updateOrder(PurchaseOrder order) async {
    await _service.updatePurchaseOrder(order);
    await loadOrders();
  }

  Future<void> transition(int id, String action) async {
    await _service.transitionPurchaseOrder(id, action);
    await loadOrders();
  }

  /// Receives goods against [order] and reloads the list so its status
  /// (PARTIALLY_RECEIVED / RECEIVED) and received quantities are current.
  /// Returns the goods receipt's reference number.
  Future<String?> receiveGoods(
    PurchaseOrder order,
    List<GoodsReceiptLineInput> lines, {
    String? notes,
  }) async {
    final reference = await _service.receiveGoods(
      purchaseOrderId: order.id!,
      storeId: order.storeId,
      notes: notes,
      lines: lines,
    );
    await loadOrders();
    return reference;
  }
}

// ─────────────────────────────────────────────────────────────
// Transfer Orders Provider
// ─────────────────────────────────────────────────────────────
final transferOrdersProvider = StateNotifierProvider<TransferOrdersNotifier,
    AsyncValue<List<TransferOrder>>>(
  (ref) {
    final service = ref.watch(inventoryServiceProvider);
    return TransferOrdersNotifier(service);
  },
);

class TransferOrdersNotifier
    extends StateNotifier<AsyncValue<List<TransferOrder>>> {
  final InventoryService _service;

  TransferOrdersNotifier(this._service) : super(const AsyncValue.loading());

  Future<void> loadOrders() async {
    try {
      state = const AsyncValue.loading();
      final list = await _service.getTransferOrders();
      state = AsyncValue.data(list);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> createOrder(TransferOrder order) async {
    await _service.createTransferOrder(order);
    await loadOrders();
  }

  Future<void> completeOrder(int id) async {
    await _service.completeTransferOrder(id);
    await loadOrders();
  }

  Future<void> cancelOrder(int id) async {
    await _service.cancelTransferOrder(id);
    await loadOrders();
  }
}

// ─────────────────────────────────────────────────────────────
// Inventory Valuation Provider
// ─────────────────────────────────────────────────────────────
final inventoryValuationProvider = StateNotifierProvider<
    InventoryValuationNotifier, AsyncValue<InventoryValuationReport?>>(
  (ref) {
    final service = ref.watch(inventoryServiceProvider);
    final storeId = ref.watch(inventoryStoreIdProvider); // rebuilt (empty) when the store changes
    // "All stores" (top management, chosen in the filter bar): rebuilt (empty) when it is switched on or off. Valuation only reads.
    final all = ref.watch(inventoryAllStoresActiveProvider);
    return InventoryValuationNotifier(service, storeId, allStores: all, allStoresService: ref.watch(inventoryAllStoresServiceProvider));
  },
);

class InventoryValuationNotifier
    extends StateNotifier<AsyncValue<InventoryValuationReport?>> {
  final InventoryService _service;
  final int? _storeId;
  final bool _allStores;
  final InventoryAllStoresService? _allStoresService;

  InventoryValuationNotifier(this._service, this._storeId, {bool allStores = false, InventoryAllStoresService? allStoresService})
      : _allStores = allStores,
        _allStoresService = allStoresService,
        super(const AsyncValue.data(null));

  Future<void> loadReport() async {
    final storeId = _storeId;
    final allService = _allStoresService;
    final all = _allStores && allService != null;
    if (storeId == null && !all) return; // no trusted store: nothing is requested
    try {
      state = const AsyncValue.loading();
      final report = all ? await allService.valuation(allStores: true) : await _service.getValuationReport(storeId: storeId!);
      if (!mounted) return; // the scope changed while this was loading: a newer notifier owns the screen now
      state = AsyncValue.data(report);
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }
}

// ─────────────────────────────────────────────────────────────
// Locations Provider
// ─────────────────────────────────────────────────────────────
final locationsProvider =
    StateNotifierProvider<LocationsNotifier, AsyncValue<List<StoreLocation>>>(
  (ref) {
    final service = ref.watch(inventoryServiceProvider);
    return LocationsNotifier(service);
  },
);

class LocationsNotifier extends StateNotifier<AsyncValue<List<StoreLocation>>> {
  final InventoryService _service;

  LocationsNotifier(this._service) : super(const AsyncValue.loading());

  Future<void> loadLocations() async {
    try {
      state = const AsyncValue.loading();
      final list = await _service.getLocations();
      state = AsyncValue.data(list);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }
}
