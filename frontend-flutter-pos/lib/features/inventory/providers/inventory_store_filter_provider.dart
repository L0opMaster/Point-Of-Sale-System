// "All stores" for the inventory screens that only READ (Stock Levels, Valuation) - top management only.
//
// It is a flag beside the store, not a replacement for it: the selected store (storeContextProvider -> inventoryStoreIdProvider) is
// still there for every write, count and adjustment, which never look at this flag. So "All stores" can only ever change what a
// read-only screen shows.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/store_context_provider.dart';

class _AllStoresFlag extends StateNotifier<bool> {
  _AllStoresFlag() : super(false);

  void set(final bool all) => state = all;
}

/// What the filter bar last chose. Prefer [inventoryAllStoresActiveProvider]: this flag alone says nothing about who may use it.
final StateNotifierProvider<_AllStoresFlag, bool> inventoryAllStoresProvider =
    StateNotifierProvider<_AllStoresFlag, bool>((final Ref ref) {
  final flag = _AllStoresFlag();
  // Picking a different store anywhere (the bar, the drawer switcher) leaves "All stores" behind.
  ref.listen<int?>(storeContextProvider.select((final c) => c.selectedId), (final prev, final next) {
    if (prev != null && prev != next) flag.set(false);
  });
  return flag;
});

/// True only for a user who may switch stores AND chose "All stores". A branch manager can never be in this mode, whatever the flag says.
final Provider<bool> inventoryAllStoresActiveProvider = Provider<bool>(
  (final Ref ref) => ref.watch(canSwitchStoreProvider) && ref.watch(inventoryAllStoresProvider),
);
