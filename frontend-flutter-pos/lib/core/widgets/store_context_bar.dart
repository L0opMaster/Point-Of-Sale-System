import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/pos/providers/cart_provider.dart';
import '../providers/my_stores_provider.dart';
import '../providers/store_context_provider.dart';
import '../utils/l10n_extensions.dart';
import 'store_dropdown_bar.dart';
import 'dialog_header.dart';

/// The store filter of the pages that follow the app's selected store (reports, expenses, the register, end of day, ...), in the same
/// look as the inventory filter ([StoreDropdownBar]). Top management only: it draws nothing for anyone else, and until the stores are known.
/// "All stores" is offered only where [allowAllStores] (a page that can show every store together); it is the combined, read-only view.
class StoreContextBar extends ConsumerWidget {
  const StoreContextBar({super.key, this.allowAllStores = true});

  final bool allowAllStores;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(canSwitchStoreProvider)) return const SizedBox.shrink();
    final stores = ref.watch(myStoresProvider).valueOrNull;
    if (stores == null || stores.isEmpty) return const SizedBox.shrink();
    final ctx = ref.watch(storeContextProvider);
    final value = ctx.allStores ? StoreDropdownBar.allValue : (stores.any((s) => s.id == ctx.selectedId) ? ctx.selectedId : null);
    return StoreDropdownBar(
      dropdownKey: const ValueKey('store-switcher'),
      allItemKey: const ValueKey('store-switcher-all'),
      stores: stores,
      value: allowAllStores || !ctx.allStores ? value : null,
      showAll: allowAllStores,
      onChanged: (id) async {
        final notifier = ref.read(storeContextProvider.notifier);
        if (id == StoreDropdownBar.allValue) {
          notifier.selectAllStores();
          return;
        }
        // A different store with items in the cart: the cart would be cleared, so ask first.
        if (id != ctx.selectedId && ref.read(cartProvider).items.isNotEmpty) {
          final l10n = context.l10n;
          final discard = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => HeaderedAlertDialog(
              title: Text(l10n.storeSwitchDiscardTitle),
              content: Text(l10n.storeSwitchDiscardMessage),
              actions: [
                TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(l10n.commonCancel)),
                FilledButton(
                  key: const ValueKey('store-switch-discard'),
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: Text(l10n.storeSwitchDiscardConfirm),
                ),
              ],
            ),
          );
          if (discard != true) return;
          await ref.read(cartProvider.notifier).clear();
        }
        notifier.select(id);
      },
    );
  }
}
