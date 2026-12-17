import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/my_stores_provider.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../providers/inventory_store_provider.dart';

/// A store picker for a screen that needs a store, shown ONLY when this device has no store of its own and the user may use
/// several. Nothing is shown for a device bound to a register, for a user with one store, or while the stores load.
class StorePickerField extends ConsumerWidget {
  const StorePickerField({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(inventoryStoreProvider);
    if (store is! InventoryStorePick) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: DropdownButtonFormField<int>(
        key: const ValueKey('store-picker-field'),
        initialValue: null,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: context.l10n.storePickerTitle,
          border: const OutlineInputBorder(),
        ),
        items: [
          for (final s in store.stores) DropdownMenuItem(value: s.id, child: Text(s.name)),
        ],
        onChanged: (id) {
          if (id != null) ref.read(pickedStoreIdProvider.notifier).pick(id);
        },
      ),
    );
  }
}
