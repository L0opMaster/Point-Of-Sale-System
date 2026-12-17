import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/stores/store_scope.dart';
import 'access_api.dart';

/// "Store assignment": the store an employee / a user account belongs to, ported from the POS's `StoreAssignmentField`.
///
/// The Top Management rule is enforced HERE, so no screen can get it wrong: the field reads [canAssignUserStoresProvider] itself.
/// * Top management (all-stores scope AND USERS_STORES_MANAGE): an explicit dropdown of every store, plus "All stores".
/// * Everyone else (a branch manager): a read-only field naming their own store, with a lock - never a choice. The value saved for them is
///   their store ([lockedStoreProvider]); with several stores none is sent and the server picks their default.
///
/// [value] is a store id, [kAllStores], or null for nothing chosen yet.
class StoreAssignmentField extends ConsumerWidget {
  const StoreAssignmentField({
    super.key,
    required this.value,
    required this.onChanged,
    this.errorText,
    this.fallbackLockedName,
  });

  final int? value;
  final ValueChanged<int> onChanged;
  final String? errorText;

  /// The store name to show a branch manager when their own store is not known (e.g. the employee's current store).
  final String? fallbackLockedName;

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    if (!ref.watch(canAssignUserStoresProvider)) {
      final StoreRef? mine = ref.watch(lockedStoreProvider);
      return InputDecorator(
        key: const ValueKey('store-assignment-locked'),
        decoration: const InputDecoration(
          labelText: 'Store assignment',
          border: OutlineInputBorder(),
          prefixIcon: Icon(Icons.lock_outline, size: 18),
          helperText: 'Only top management can change the store.',
        ),
        child: Text('Assigned to ${mine?.name ?? fallbackLockedName ?? 'your store'}'),
      );
    }
    final AsyncValue<List<StoreRef>> stores = ref.watch(storesForAssignmentProvider);
    final List<StoreRef> list = stores.valueOrNull ?? const [];
    final bool showAll = list.length > 1;
    final Set<int> selectable = {for (final s in list) s.id, if (showAll) kAllStores};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<int>(
          key: ValueKey('store-assignment-${value}_${list.length}_$showAll'),
          initialValue: selectable.contains(value) ? value : null,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: 'Store assignment',
            hintText: 'Choose a store',
            border: const OutlineInputBorder(),
            errorText: errorText,
          ),
          items: [
            for (final s in list) DropdownMenuItem(value: s.id, child: Text(s.name, overflow: TextOverflow.ellipsis)),
            if (showAll) const DropdownMenuItem(value: kAllStores, child: Text('All stores')),
          ],
          onChanged: stores.isLoading ? null : (id) => id == null ? null : onChanged(id),
        ),
        if (stores.isLoading) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
      ],
    );
  }
}

/// The value a save sends for the store: top management's choice, a branch manager's own store (or null: the server's default).
int? effectiveStoreSelection(final WidgetRef ref, final int? chosen) =>
    ref.read(canAssignUserStoresProvider) ? chosen : ref.read(lockedStoreProvider)?.id;

/// The store id to put on a row: "All stores" is no single store, so it is sent as none.
int? singleStoreOf(final int? selection) => selection == null || selection == kAllStores ? null : selection;
