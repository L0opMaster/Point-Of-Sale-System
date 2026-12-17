import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/data_view.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'inventory_insights_api.dart';
import 'inventory_scope.dart';
import 'movements_table.dart';

/// Inventory History (INV_HISTORY_VIEW), ported from the POS's `InventoryHistoryScreen` as a wide table: every stock movement of the panel's
/// store - sales, receipts, transfers, counts, productions, adjustments - newest first, with search, a type filter and in / out.
///
/// Store scope (inventory_scope.dart): the App Bar's store, every store with a Store column on "All stores", a branch manager's own.
class InventoryHistoryScreen extends ConsumerStatefulWidget {
  const InventoryHistoryScreen({super.key});

  @override
  ConsumerState<InventoryHistoryScreen> createState() => _InventoryHistoryScreenState();
}

class _InventoryHistoryScreenState extends ConsumerState<InventoryHistoryScreen> {
  final TextEditingController _search = TextEditingController();
  String? _type;
  String _direction = 'ALL';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<List<StockMovement>> movements = ref.watch(movementsProvider);
    final InventoryReadScope scope = ref.watch(inventoryReadScopeProvider);
    final List<String> types = {...?movements.valueOrNull?.map((m) => m.type)}.where((t) => t.isNotEmpty).toList()..sort();
    final filters = <Widget>[
      SizedBox(
        width: 300,
        child: TextField(
          key: const ValueKey('history-search'),
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), prefixIcon: Icon(Icons.search), hintText: 'Product, reason or person...'),
        ),
      ),
      SizedBox(
        width: 220,
        child: DropdownButtonFormField<String>(
          key: ValueKey('history-type-${types.length}'),
          initialValue: types.contains(_type) ? _type : '',
          isExpanded: true,
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), prefixIcon: Icon(Icons.filter_list, size: 18)),
          items: [
            const DropdownMenuItem(value: '', child: Text('Every type')),
            for (final t in types) DropdownMenuItem(value: t, child: Text(movementTypeLabel(t))),
          ],
          onChanged: (v) => setState(() => _type = (v == null || v.isEmpty) ? null : v),
        ),
      ),
      SegmentedButton<String>(
        key: const ValueKey('history-direction'),
        segments: const [
          ButtonSegment(value: 'ALL', label: Text('All')),
          ButtonSegment(value: 'IN', label: Text('In')),
          ButtonSegment(value: 'OUT', label: Text('Out')),
        ],
        selected: {_direction},
        onSelectionChanged: (s) => setState(() => _direction = s.first),
      ),
    ];
    final actions = [
      IconButton(key: const ValueKey('history-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(movementsProvider), icon: const Icon(Icons.refresh)),
    ];
    return movements.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        actions: actions,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the history', body: apiErrorText(e), onRetry: () => ref.invalidate(movementsProvider)),
      ),
      data: (all) {
        final String needle = _search.text.trim().toLowerCase();
        final visible = [
          for (final m in all)
            if ((_type == null || m.type == _type) &&
                (_direction == 'ALL' || (_direction == 'IN' ? m.quantity > 0 : m.quantity < 0)) &&
                (needle.isEmpty || [m.productName, m.reason, m.createdBy].any((v) => (v ?? '').toLowerCase().contains(needle))))
              m,
        ];
        if (visible.isEmpty) {
          return DataView(filters: filters, actions: actions, child: DataViewMessage(key: const ValueKey('history-empty'), icon: Icons.history, title: all.isEmpty ? 'No stock movement yet' : 'No movement matches'));
        }
        return DataView(filters: filters, actions: actions, child: MovementsTable(rows: visible, total: all.length, storeColumn: scope.allStores, noun: 'movements'));
      },
    );
  }
}
