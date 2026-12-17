import 'package:flutter/material.dart';

import '../models/permitted_store.dart';
import '../utils/l10n_extensions.dart';

/// The store filter strip used across the app: a light full-width bar with a store icon and a dropdown of "All stores" (optional) and
/// each store. One look for the inventory screens and for the reports / expenses / register pages, so the filter is the same everywhere.
/// It only draws; what a choice does is up to [onChanged] (it receives [allValue] for "All stores", else a store id).
class StoreDropdownBar extends StatelessWidget {
  const StoreDropdownBar({
    super.key,
    required this.stores,
    required this.value,
    required this.showAll,
    required this.onChanged,
    this.dropdownKey,
    this.allItemKey,
  });

  /// What [onChanged] gets, and what [value] is, for "All stores".
  static const int allValue = -1;

  final List<PermittedStore> stores;

  /// [allValue], a store id, or null while nothing is chosen yet.
  final int? value;

  /// Offer "All stores" (a read-only combined view). False on pages that work in one store.
  final bool showAll;
  final ValueChanged<int> onChanged;
  final Key? dropdownKey;
  final Key? allItemKey;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Container(
      width: double.infinity,
      color: Colors.black.withValues(alpha: 0.04),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          const Icon(Icons.store_outlined, size: 18, color: Colors.black54),
          const SizedBox(width: 8),
          DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              key: dropdownKey,
              value: value,
              hint: Text(l10n.storeContextSelectTitle),
              isDense: true,
              items: [
                if (showAll) DropdownMenuItem(key: allItemKey, value: allValue, child: Text(l10n.storeSwitcherAllStores)),
                for (final s in stores) DropdownMenuItem(value: s.id, child: Text(s.name)),
              ],
              onChanged: (id) {
                if (id != null) onChanged(id);
              },
            ),
          ),
        ],
      ),
    );
  }
}
