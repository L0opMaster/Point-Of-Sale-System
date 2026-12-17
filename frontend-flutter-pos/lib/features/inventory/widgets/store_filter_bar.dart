import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/my_stores_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/widgets/store_dropdown_bar.dart';
import '../../pos/providers/cart_provider.dart';
import '../providers/inventory_store_filter_provider.dart';
import '../../../core/widgets/dialog_header.dart';

/// The store filter at the top of a read-only inventory screen: "All stores" plus each store, for top management only. Draws nothing for
/// anyone else (a branch manager stays on their own store) and until the stores are known.
///
/// A store picked here is the selected store of the whole app (the same one the drawer switcher sets); "All stores" is only the
/// inventory read flag ([inventoryAllStoresProvider]) - writes keep using the selected store.
class StoreFilterBar extends ConsumerWidget {
  const StoreFilterBar({super.key});

  static const int _all = StoreDropdownBar.allValue;

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    if (!ref.watch(canSwitchStoreProvider)) return const SizedBox.shrink();
    final stores = ref.watch(myStoresProvider).valueOrNull;
    if (stores == null || stores.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final all = ref.watch(inventoryAllStoresActiveProvider);
    final selected = ref.watch(storeContextProvider.select((final c) => c.selectedId));
    if (selected == null) {
      // The default store is applied once, after the frame, so no state changes during build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) ref.read(storeContextProvider.notifier).ensureDefault(stores);
      });
    }
    if (stores.length <= 1) return const SizedBox.shrink();
    final value = all ? _all : (stores.any((final s) => s.id == selected) ? selected : null);

    Future<void> onChanged(final int? id) async {
      if (id == null) return;
      if (id == _all) {
        ref.read(inventoryAllStoresProvider.notifier).set(true);
        return;
      }
      // A different store with items in the cart: the cart would be cleared, so ask first (as the drawer switcher does).
      if (id != selected && ref.read(cartProvider).items.isNotEmpty) {
        final discard = await showDialog<bool>(
          context: context,
          builder: (final dialogContext) => HeaderedAlertDialog(
            title: Text(l10n.storeSwitchDiscardTitle),
            content: Text(l10n.storeSwitchDiscardMessage),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(l10n.commonCancel)),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(l10n.storeSwitchDiscardConfirm)),
            ],
          ),
        );
        if (discard != true) return;
        await ref.read(cartProvider.notifier).clear();
      }
      ref.read(inventoryAllStoresProvider.notifier).set(false);
      ref.read(storeContextProvider.notifier).select(id);
    }

    return StoreDropdownBar(
      key: const ValueKey('inventory-store-filter-bar'),
      dropdownKey: const ValueKey('inventory-store-filter'),
      allItemKey: const ValueKey('inventory-store-filter-all'),
      stores: stores,
      value: value,
      showAll: true,
      onChanged: onChanged,
    );
  }
}
