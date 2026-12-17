import 'package:flutter/material.dart';

/// Narrowing an administration list (employees, user accounts, devices) to one store, on the client - ported from the POS
/// (`core/widgets/store_filter_dropdown.dart`).
///
/// Top management only: the server gives them every store's rows, and they pick one here. A branch manager's rows are already the server's
/// choice of their own store, so they get neither this filter nor the store column. The value is a store id, [noStore] for the rows that
/// belong to no store, or null for every store.
class StoreFilter {
  const StoreFilter._();

  /// The "No store" choice (store ids are positive).
  static const int noStore = -1;

  /// Does a row of [storeIds] (the store(s) it belongs to; empty = none) pass [filter]? [everyStore] marks a row that belongs to every
  /// store (an all-stores account): it passes any store, never "No store".
  static bool matches(final int? filter, final Iterable<int> storeIds, {final bool everyStore = false}) {
    if (filter == null) return true;
    if (filter == noStore) return !everyStore && storeIds.isEmpty;
    return everyStore || storeIds.contains(filter);
  }
}

/// The toolbar dropdown of [StoreFilter]: "All stores", the given [stores] (id -> name), and optionally "No store".
class StoreFilterDropdown extends StatelessWidget {
  const StoreFilterDropdown({
    super.key,
    required this.stores,
    required this.value,
    required this.onChanged,
    this.includeNoStore = true,
  });

  final Map<int, String> stores;
  final int? value;
  final ValueChanged<int?> onChanged;
  final bool includeNoStore;

  // DropdownButton cannot hold a null value next to real ones and tell them apart: "All stores" is this sentinel
  static const int _all = -1000;

  @override
  Widget build(final BuildContext context) {
    // a store that is not offered (yet) shows as every store
    final int shown = value == null ? _all : (value == StoreFilter.noStore || stores.containsKey(value) ? value! : _all);
    return InputDecorator(
      decoration: const InputDecoration(
        isDense: true,
        border: OutlineInputBorder(),
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        prefixIcon: Icon(Icons.store_outlined, size: 18),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          key: const ValueKey('store-filter'),
          isDense: true,
          // fills the width the toolbar gives it (an unexpanded dropdown takes its widest item's width and overflows a fixed box)
          isExpanded: true,
          value: shown,
          items: [
            const DropdownMenuItem(value: _all, child: Text('All stores')),
            for (final MapEntry<int, String> e in stores.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
            if (includeNoStore) const DropdownMenuItem(value: StoreFilter.noStore, child: Text('No store')),
          ],
          onChanged: (v) => onChanged(v == null || v == _all ? null : v),
        ),
      ),
    );
  }
}
