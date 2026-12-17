import 'package:flutter/material.dart';

import '../config/pos_theme.dart';
import '../utils/l10n_extensions.dart';
import 'pos_filter_dropdown.dart';

/// Narrowing an administration list (employees, user accounts, devices) to one store, on the client.
///
/// Top management only: they read every store's rows, and pick one here. A branch manager's rows are already the server's choice of their
/// own store, so they get neither this filter nor the store column. The value is a store id, [noStore] for the rows that belong to no
/// store, or null for every store.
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

  /// The stores named by [rows] (id -> name), sorted by name: the choices of a filter built from the list itself, so it never offers a
  /// store with nothing to show.
  static Map<int, String> storesOf<T>(final Iterable<T> rows, final int? Function(T) id, final String? Function(T) name) {
    final found = <int, String>{};
    for (final r in rows) {
      final i = id(r);
      if (i == null) continue;
      final n = name(r)?.trim();
      found.putIfAbsent(i, () => n == null || n.isEmpty ? '#$i' : n);
    }
    final sorted = found.entries.toList()..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    return {for (final e in sorted) e.key: e.value};
  }
}

/// The toolbar dropdown of [StoreFilter]: "All stores", the given [stores] (id -> name, as the list itself names them), and optionally
/// "No store".
class StoreFilterDropdown extends StatelessWidget {
  const StoreFilterDropdown({
    super.key,
    required this.stores,
    required this.value,
    required this.onChanged,
    this.includeNoStore = true,
  });

  /// The stores to offer, in order: build it with [StoreFilter.storesOf] from the rows on screen (or pass the store list the screen has).
  final Map<int, String> stores;
  final int? value;
  final ValueChanged<int?> onChanged;
  final bool includeNoStore;

  @override
  Widget build(BuildContext context) {
    if (stores.length < 2) return const SizedBox.shrink();
    final l10n = context.l10n;
    return PosFilterDropdown<int>(
      key: const ValueKey('store-filter'),
      // a store that is no longer offered (its last row went away) falls back to every store
      value: value == null || value == StoreFilter.noStore || stores.containsKey(value) ? value : null,
      allLabel: l10n.storeSwitcherAllStores,
      allIcon: Icons.store_outlined,
      options: [
        for (final e in stores.entries) PosFilterOption(value: e.key, label: e.value),
        if (includeNoStore) PosFilterOption(value: StoreFilter.noStore, label: l10n.storeAssignmentNone, color: PosTheme.textHint),
      ],
      onChanged: onChanged,
    );
  }
}
