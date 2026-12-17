// The store every inventory request of this POS is made for.
//
// It comes from ONE place: the register this device is bound to
// (deviceRegisterProvider -> GET /api/devices/current -> device -> register -> store). That is the same chain the
// backend trusts (it rejects any inventory request naming another store), so the app never picks a store itself:
// no default store 1, no first store from a list, nothing typed in by the user.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/permitted_store.dart';
import '../../../core/providers/device_register_provider.dart';
import '../../../core/providers/my_stores_provider.dart';
import '../../../core/providers/store_context_provider.dart';

/// Where the device's store stands. Inventory screens render and request ONLY in [InventoryStoreReady].
sealed class InventoryStoreContext {
  const InventoryStoreContext();
}

/// The device context has not been fetched yet (or the user is signed out): no request may be made.
class InventoryStoreLoading extends InventoryStoreContext {
  const InventoryStoreLoading();
}

/// The backend answered, but this device has no active register and therefore no store.
class InventoryStoreUnbound extends InventoryStoreContext {
  const InventoryStoreUnbound();
}

/// This device has no store of its own and the user may use several: they pick one (see [pickedStoreIdProvider]).
class InventoryStorePick extends InventoryStoreContext {
  const InventoryStorePick(this.stores);
  final List<PermittedStore> stores;
}

/// The device context could not be loaded.
class InventoryStoreFailed extends InventoryStoreContext {
  const InventoryStoreFailed(this.error);
  final Object error;
}

class InventoryStoreReady extends InventoryStoreContext {
  const InventoryStoreReady({required this.storeId, this.storeName});
  final int storeId;
  final String? storeName;
}

/// Thrown by an inventory action that was asked to run without a trusted store. Nothing was sent.
class InventoryStoreUnavailableException implements Exception {
  const InventoryStoreUnavailableException();

  @override
  String toString() =>
      "This device's store is not available - assign it to a register, or retry";
}

final Provider<InventoryStoreContext> inventoryStoreProvider =
    Provider<InventoryStoreContext>((ref) {
  // Top management works in the store chosen in the top-bar switcher, whatever register this device is bound to.
  final switched = ref.watch(storeContextProvider.select((c) => c.selectedId));
  if (switched != null && ref.watch(canSwitchStoreProvider)) {
    final stores = ref.watch(myStoresProvider).valueOrNull;
    final match = stores?.where((s) => s.id == switched).firstOrNull;
    if (match != null) return InventoryStoreReady(storeId: match.id, storeName: match.name);
  }
  final device = ref.watch(deviceRegisterProvider);
  return device.when(
    loading: () => const InventoryStoreLoading(),
    error: (error, _) => InventoryStoreFailed(error),
    data: (context) {
      if (context == null) return const InventoryStoreLoading();
      final storeId = context.storeId;
      if (!context.deviceBound || !context.registerActive || storeId == null) {
        // No device store: the user's own store - their only one (or, in a one-store shop, the only store), else the one they pick.
        final mine = ref.watch(myStoresProvider);
        return mine.when(
          loading: () => const InventoryStoreLoading(),
          error: (_, __) => const InventoryStoreUnbound(),
          data: (stores) {
            if (stores.isEmpty) return const InventoryStoreUnbound();
            if (stores.length == 1) {
              return InventoryStoreReady(storeId: stores.single.id, storeName: stores.single.name);
            }
            final picked = ref.watch(pickedStoreIdProvider);
            for (final s in stores) {
              if (s.id == picked) return InventoryStoreReady(storeId: s.id, storeName: s.name);
            }
            return InventoryStorePick(stores);
          },
        );
      }
      return InventoryStoreReady(storeId: storeId, storeName: context.storeName);
    },
  );
});

/// The trusted store id, or null while loading / unbound / failed. Providers that hold store-dependent data watch this,
/// so a change of store rebuilds them empty instead of leaving the previous store's data on screen.
final Provider<int?> inventoryStoreIdProvider = Provider<int?>((ref) {
  final store = ref.watch(inventoryStoreProvider);
  return store is InventoryStoreReady ? store.storeId : null;
});
