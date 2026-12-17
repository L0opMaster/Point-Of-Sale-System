import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/l10n_extensions.dart';
import '../providers/inventory_store_filter_provider.dart';
import '../providers/inventory_store_provider.dart';

/// "Store: <name>" - which store a report / receipt list / purchasing list is for. Nothing while no store is known.
class CurrentStoreLine extends ConsumerWidget {
  const CurrentStoreLine({super.key, this.readsAllStores = false});

  /// A read-only screen that can show every store: in "All stores" mode the line says so (and that nothing can be changed) instead of
  /// naming a store. Never set it on a screen that cannot show every store.
  final bool readsAllStores;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (readsAllStores && ref.watch(inventoryAllStoresActiveProvider)) {
      return Container(
        key: const ValueKey('inventory-all-stores-banner'),
        width: double.infinity,
        color: Colors.black.withValues(alpha: 0.04),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Text(context.l10n.inventoryAllStoresReadOnly, style: const TextStyle(fontSize: 12, color: Colors.black54)),
      );
    }
    final store = ref.watch(inventoryStoreProvider);
    final name = store is InventoryStoreReady ? store.storeName?.trim() : null;
    if (name == null || name.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('current-store-line'),
      width: double.infinity,
      color: Colors.black.withValues(alpha: 0.04),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Text(
        context.l10n.inventoryStoreBanner(name),
        style: const TextStyle(fontSize: 12, color: Colors.black54),
      ),
    );
  }
}
