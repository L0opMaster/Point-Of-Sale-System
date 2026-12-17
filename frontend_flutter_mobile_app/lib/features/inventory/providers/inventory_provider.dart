import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/services/api_service.dart';
import '../models/inventory_models.dart';
import '../models/transfer_destination.dart';
import '../services/inventory_service.dart';

/// Called when a store-dependent LOAD comes back 403: re-reads the user's stores once (see
/// StoreContextNotifier.revalidateAfterForbidden) so a revoked store is dropped from the selection.
typedef ForbiddenHandler = Future<void> Function();

bool _isForbidden(Object error) =>
    error is ApiException && error.statusCode == 403;

// ─────────────────────────────────────────────────────────────
// Stock Adjustments / Movements Provider
// (Stock Adjustments and Inventory History screens both use this — the
// backend has one movement log; the two screens just query/filter it
// differently.)
// ─────────────────────────────────────────────────────────────
final movementsProvider =
    StateNotifierProvider<
      MovementsNotifier,
      AsyncValue<List<StockMovementEntry>>
    >((ref) {
      final service = ref.watch(inventoryServiceProvider);
      // Rebuilt (empty) when the store changes and on logout / account switch.
      ref.watch(sessionUserIdProvider);
      final storeId = ref.watch(selectedStoreIdProvider);
      // Captured now: the handler may run after this provider has been rebuilt, when `ref` can no longer be used.
      final storeContext = ref.read(storeContextProvider.notifier);
      return MovementsNotifier(
        service,
        storeId,
        storeContext.revalidateAfterForbidden,
      );
    });

class MovementsNotifier
    extends StateNotifier<AsyncValue<List<StockMovementEntry>>> {
  final InventoryService _service;
  final int? _storeId;
  final ForbiddenHandler? _onForbidden;

  MovementsNotifier(this._service, this._storeId, [this._onForbidden])
    : super(const AsyncValue.loading());

  /// Loads the selected store's movements. With no selected store nothing is requested.
  Future<void> load({int? productId}) async {
    final storeId = _storeId;
    if (storeId == null) return;
    try {
      state = const AsyncValue.loading();
      final list = await _service.getMovements(
        productId: productId,
        storeId: storeId,
      );
      if (!mounted) return;
      state = AsyncValue.data(list);
    } catch (e, st) {
      if (_isForbidden(e)) await _onForbidden?.call();
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  /// Records a manual adjustment in the selected store.
  Future<void> createAdjustment({
    required int productId,
    required double quantity,
    String? reason,
  }) async {
    final storeId = _storeId;
    if (storeId == null) throw const StoreNotSelectedException();
    await _service.createAdjustment(
      StockAdjustmentRequest(
        productId: productId,
        quantity: quantity,
        storeId: storeId,
        reason: reason,
      ),
    );
    await load();
  }
}

// ─────────────────────────────────────────────────────────────
// Inventory Count Provider — one count (today's, by default) at a time.
// ─────────────────────────────────────────────────────────────
final inventoryCountProvider =
    StateNotifierProvider<InventoryCountNotifier, AsyncValue<InventoryCount?>>((
      ref,
    ) {
      final service = ref.watch(inventoryServiceProvider);
      // Rebuilt (empty) when the store changes and on logout / account switch.
      ref.watch(sessionUserIdProvider);
      final storeId = ref.watch(selectedStoreIdProvider);
      // Captured now: the handler may run after this provider has been rebuilt, when `ref` can no longer be used.
      final storeContext = ref.read(storeContextProvider.notifier);
      return InventoryCountNotifier(
        service,
        storeId,
        storeContext.revalidateAfterForbidden,
      );
    });

class InventoryCountNotifier
    extends StateNotifier<AsyncValue<InventoryCount?>> {
  final InventoryService _service;
  final int? _storeId;
  final ForbiddenHandler? _onForbidden;
  String _snapshotDate = _today();

  InventoryCountNotifier(this._service, this._storeId, [this._onForbidden])
    : super(const AsyncValue.data(null));

  /// The selected store, or [StoreNotSelectedException]: no count request is ever made without one.
  int _requireStore() => _storeId ?? (throw const StoreNotSelectedException());

  static String _today() => DateTime.now().toIso8601String().split('T').first;

  String get snapshotDate => _snapshotDate;

  Future<void> load({String? snapshotDate}) async {
    _snapshotDate = snapshotDate ?? _snapshotDate;
    final storeId = _storeId;
    if (storeId == null) return; // no selected store: nothing is requested
    try {
      state = const AsyncValue.loading();
      final count = await _service.getCount(_snapshotDate, storeId: storeId);
      if (!mounted) return;
      state = AsyncValue.data(count);
    } catch (e, st) {
      if (_isForbidden(e)) await _onForbidden?.call();
      if (!mounted) return;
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
    StateNotifierProvider<SuppliersNotifier, AsyncValue<List<Supplier>>>((ref) {
      final service = ref.watch(inventoryServiceProvider);
      ref.watch(sessionUserIdProvider); // reset on logout / account switch
      return SuppliersNotifier(service);
    });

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
final purchaseOrdersProvider =
    StateNotifierProvider<
      PurchaseOrdersNotifier,
      AsyncValue<List<PurchaseOrder>>
    >((ref) {
      final service = ref.watch(inventoryServiceProvider);
      ref.watch(sessionUserIdProvider); // reset on logout / account switch
      return PurchaseOrdersNotifier(service);
    });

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
// Transfer destinations (the "To store" picker of a new transfer)
// ─────────────────────────────────────────────────────────────
/// Every store a transfer can send to - id + name from `GET /api/stores/destinations`. It is its own list because the
/// destination does not have to be one of the user's stores (a warehouse sends to branches it has no membership in);
/// choosing one here grants nothing, and the SOURCE store is still checked against the user's memberships.
///
/// Loading, an empty list, a refusal (403) and any other failure are the states of the [AsyncValue]; `invalidate` re-asks.
/// Dropped on logout / account switch and when nothing watches it, so a previous user's list is never shown.
final transferDestinationsProvider =
    FutureProvider.autoDispose<List<TransferDestination>>((ref) {
      ref.watch(sessionUserIdProvider);
      return ref.watch(inventoryServiceProvider).getTransferDestinations();
    });

// ─────────────────────────────────────────────────────────────
// Transfer Orders Provider
// ─────────────────────────────────────────────────────────────
final transferOrdersProvider =
    StateNotifierProvider<
      TransferOrdersNotifier,
      AsyncValue<List<TransferOrder>>
    >((ref) {
      final service = ref.watch(inventoryServiceProvider);
      ref.watch(sessionUserIdProvider); // reset on logout / account switch
      return TransferOrdersNotifier(service);
    });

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
final inventoryValuationProvider =
    StateNotifierProvider<
      InventoryValuationNotifier,
      AsyncValue<InventoryValuationReport?>
    >((ref) {
      final service = ref.watch(inventoryServiceProvider);
      // Rebuilt (empty) when the store changes and on logout / account switch.
      ref.watch(sessionUserIdProvider);
      final storeId = ref.watch(selectedStoreIdProvider);
      // Captured now: the handler may run after this provider has been rebuilt, when `ref` can no longer be used.
      final storeContext = ref.read(storeContextProvider.notifier);
      return InventoryValuationNotifier(
        service,
        storeId,
        storeContext.revalidateAfterForbidden,
      );
    });

class InventoryValuationNotifier
    extends StateNotifier<AsyncValue<InventoryValuationReport?>> {
  final InventoryService _service;
  final int? _storeId;
  final ForbiddenHandler? _onForbidden;

  InventoryValuationNotifier(this._service, this._storeId, [this._onForbidden])
    : super(const AsyncValue.data(null));

  Future<void> loadReport() async {
    final storeId = _storeId;
    if (storeId == null) return; // no selected store: nothing is requested
    try {
      state = const AsyncValue.loading();
      final report = await _service.getValuationReport(storeId: storeId);
      if (!mounted) return;
      state = AsyncValue.data(report);
    } catch (e, st) {
      if (_isForbidden(e)) await _onForbidden?.call();
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }
}
