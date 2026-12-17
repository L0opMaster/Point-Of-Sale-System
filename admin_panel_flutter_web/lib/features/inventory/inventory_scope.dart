// The store an Inventory / Catalog page reads and writes, on top of the panel's store selection (core/stores/store_scope.dart).
//
// READS (stock levels, purchase orders, transfers):
//   * top management: the store picked in the App Bar (`storeId`), or every store together ("All stores": `allStores=true` where the
//     endpoint knows it, else no store - an all-stores caller who names none gets every store);
//   * everyone else: nothing is sent - the server answers with the caller's own store and checks it again, so a branch manager can never
//     read another store's stock or purchases.
// WRITES that belong to ONE store (a stock count, a new purchase order, the source of a transfer, the opening stock of a new item):
//   * top management: the store picked in the App Bar; on "All stores" the page asks them to pick one;
//   * a branch manager: their own store - their only one, or, with several, the one they pick among THEIR stores (never another).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/stores/store_scope.dart';

/// What a store-scoped inventory read asks for (see the file comment).
class InventoryReadScope {
  const InventoryReadScope._(this.storeId, this.allStores);

  /// A branch manager: nothing is sent, the server answers with their own store.
  static const InventoryReadScope own = InventoryReadScope._(null, false);
  static const InventoryReadScope every = InventoryReadScope._(null, true);
  const InventoryReadScope.store(int id) : this._(id, false);

  final int? storeId;
  final bool allStores;

  /// The query: `storeId`, `allStores=true` (when the endpoint knows the flag; [allStoresFlag] false sends nothing for every store), or none.
  Map<String, dynamic> query({bool allStoresFlag = true}) => storeId != null
      ? {'storeId': storeId}
      : (allStores && allStoresFlag ? const {'allStores': true} : const {});

  @override
  bool operator ==(Object other) => other is InventoryReadScope && other.storeId == storeId && other.allStores == allStores;

  @override
  int get hashCode => Object.hash(storeId, allStores);
}

final Provider<InventoryReadScope> inventoryReadScopeProvider = Provider<InventoryReadScope>((ref) {
  if (!ref.watch(canSwitchStoreProvider)) return InventoryReadScope.own;
  final StoreSelection s = ref.watch(storeSelectionProvider);
  return s.allStores || s.storeId == null ? InventoryReadScope.every : InventoryReadScope.store(s.storeId!);
});

/// The store a branch manager with several stores picked on an inventory page (never offered to top management, who use the App Bar).
final StateProvider<int?> pickedOwnStoreProvider = StateProvider<int?>((ref) {
  ref.watch(myStoresProvider.select((s) => s.valueOrNull?.length));
  return null;
});

/// The ONE store an inventory write goes to, or null when it is not decided yet (top management on "All stores", a branch manager with
/// several stores who has not picked one).
final Provider<int?> inventoryStoreIdProvider = Provider<int?>((ref) {
  if (ref.watch(canSwitchStoreProvider)) {
    final StoreSelection s = ref.watch(storeSelectionProvider);
    return s.allStores ? null : s.storeId;
  }
  final List<StoreRef> mine = ref.watch(myStoresProvider).valueOrNull ?? const [];
  if (mine.length == 1) return mine.single.id;
  final int? picked = ref.watch(pickedOwnStoreProvider);
  return mine.any((s) => s.id == picked) ? picked : null;
});

/// The name of [inventoryStoreIdProvider]'s store.
final Provider<String?> inventoryStoreNameProvider = Provider<String?>((ref) {
  final int? id = ref.watch(inventoryStoreIdProvider);
  if (id == null) return null;
  return (ref.watch(myStoresProvider).valueOrNull ?? const []).where((s) => s.id == id).map((s) => s.name).firstOrNull;
});

/// Where a one-store page says which store it works on, or asks for one: top management on "All stores" are told to pick a store in the
/// App Bar; a branch manager with several stores picks among theirs here; with one store it just names it.
class InventoryStoreBar extends ConsumerWidget {
  const InventoryStoreBar({super.key});

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final int? id = ref.watch(inventoryStoreIdProvider);
    final List<StoreRef> mine = ref.watch(myStoresProvider).valueOrNull ?? const [];
    if (ref.watch(canSwitchStoreProvider)) {
      if (id != null) return _line(context, Icons.store_outlined, 'Store: ${ref.watch(inventoryStoreNameProvider) ?? '#$id'}', 'inventory-store-line');
      return _line(context, Icons.info_outline, 'This page works on one store: pick a store in the bar above.', 'inventory-pick-store',
          color: scheme.error);
    }
    if (mine.length <= 1) {
      return _line(context, Icons.lock_outline, 'Store: ${mine.isEmpty ? 'yours' : mine.single.name}', 'inventory-store-line');
    }
    return SizedBox(
      width: 280,
      child: DropdownButtonFormField<int>(
        key: const ValueKey('inventory-own-store'),
        initialValue: id,
        isExpanded: true,
        decoration: const InputDecoration(isDense: true, labelText: 'Your store', border: OutlineInputBorder()),
        items: [for (final s in mine) DropdownMenuItem(value: s.id, child: Text(s.name))],
        onChanged: (v) => ref.read(pickedOwnStoreProvider.notifier).state = v,
      ),
    );
  }

  // the text wraps: the bar also sits in a form's narrow side pane
  static Widget _line(final BuildContext context, final IconData icon, final String text, final String key, {Color? color}) => Row(
        key: ValueKey(key),
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color ?? Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Flexible(child: Text(text, style: TextStyle(color: color))),
        ],
      );
}
