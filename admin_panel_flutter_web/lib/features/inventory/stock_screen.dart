import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/session_provider.dart';
import '../../core/format/currency.dart';
import '../../core/widgets/data_view.dart';
import '../catalog/catalog_api.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'inventory_api.dart';
import 'inventory_scope.dart';

/// Stock Lookup / Stock Management (INV_STOCK_LEVELS_VIEW), ported from the POS's inventory hub as a wide table: one row per product and
/// store with its quantity, low-stock line and (with the cost view) unit cost and value.
///
/// Store scope (inventory_scope.dart): top management see the store picked in the App Bar, or every store with a Store column on "All
/// stores"; a branch manager sees their own store only - the panel sends no store and the server answers with theirs.
class StockScreen extends ConsumerStatefulWidget {
  const StockScreen({super.key});

  @override
  ConsumerState<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends ConsumerState<StockScreen> {
  final TextEditingController _search = TextEditingController();
  String _level = 'ALL';
  static const List<int> _pageSizes = [25, 50, 100];
  int _rowsPerPage = _pageSizes.first;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<List<StockRow>> rows = ref.watch(stockRowsProvider);
    final InventoryReadScope scope = ref.watch(inventoryReadScopeProvider);
    final bool showCost = CatalogAccess.canSeeCost(ref.watch(currentUserProvider));
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final filters = <Widget>[
      SizedBox(
        width: 320,
        child: TextField(
          key: const ValueKey('stock-search'),
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), prefixIcon: Icon(Icons.search), hintText: 'Search by product or SKU...'),
        ),
      ),
      SegmentedButton<String>(
        key: const ValueKey('stock-level'),
        segments: const [
          ButtonSegment(value: 'ALL', label: Text('All')),
          ButtonSegment(value: 'LOW', label: Text('Low')),
          ButtonSegment(value: 'OUT', label: Text('Out of stock')),
        ],
        selected: {_level},
        onSelectionChanged: (s) => setState(() => _level = s.first),
      ),
    ];
    final actions = [
      IconButton(key: const ValueKey('stock-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(stockRowsProvider), icon: const Icon(Icons.refresh)),
    ];
    return rows.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        actions: actions,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the stock', body: apiErrorText(e), onRetry: () => ref.invalidate(stockRowsProvider)),
      ),
      data: (all) {
        final String needle = _search.text.trim().toLowerCase();
        final List<StockRow> visible = [
          for (final r in all)
            if ((needle.isEmpty || r.productName.toLowerCase().contains(needle) || r.sku.toLowerCase().contains(needle)) &&
                (_level == 'ALL' || (_level == 'LOW' && r.isLow) || (_level == 'OUT' && r.isOut)))
              r,
        ]..sort((a, b) => a.productName.toLowerCase().compareTo(b.productName.toLowerCase()));
        final bool storeColumn = scope.allStores;
        final int low = all.where((r) => r.isLow).length;
        final int out = all.where((r) => r.isOut).length;
        final double value = all.fold(0, (s, r) => s + (r.totalValue ?? 0));
        final header = [
          '${visible.length} of ${all.length} stock lines',
          '$low low',
          '$out out',
          if (showCost) 'value ${formatAmount(value, currency)}',
          scope.allStores ? 'every store' : (scope.storeId == null ? 'your store' : 'the selected store'),
        ].join(' · ');
        if (visible.isEmpty) {
          return DataView(filters: filters, actions: actions, child: DataViewMessage(key: const ValueKey('stock-empty'), icon: Icons.inventory_2_outlined, title: all.isEmpty ? 'No stock yet' : 'No line matches'));
        }
        return DataView(
          filters: filters,
          actions: actions,
          child: PaginatedDataTable(
            key: const ValueKey('stock-table'),
            header: Text(header, key: const ValueKey('stock-count')),
            rowsPerPage: visible.length <= _pageSizes.first ? visible.length : _rowsPerPage,
            availableRowsPerPage: _pageSizes,
            onRowsPerPageChanged: visible.length <= _pageSizes.first ? null : (v) => setState(() => _rowsPerPage = v ?? _rowsPerPage),
            showFirstLastButtons: true,
            columns: [
              const DataColumn(label: Text('#'), numeric: true),
              const DataColumn(label: Text('Product')),
              const DataColumn(label: Text('SKU')),
              if (storeColumn) const DataColumn(label: Text('Store')),
              const DataColumn(label: Text('Quantity'), numeric: true),
              const DataColumn(label: Text('Low stock at'), numeric: true),
              if (showCost) const DataColumn(label: Text('Unit cost'), numeric: true),
              if (showCost) const DataColumn(label: Text('Value'), numeric: true),
              const DataColumn(label: Text('Level')),
            ],
            source: _StockSource(visible, storeColumn, showCost, currency, Theme.of(context).colorScheme),
          ),
        );
      },
    );
  }
}

class _StockSource extends DataTableSource {
  _StockSource(this.rows, this.storeColumn, this.showCost, this.currency, this.scheme);

  final List<StockRow> rows;
  final bool storeColumn;
  final bool showCost;
  final String currency;
  final ColorScheme scheme;

  static String _q(final double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  @override
  DataRow? getRow(final int index) {
    if (index >= rows.length) return null;
    final StockRow r = rows[index];
    final (String level, Color color) = r.isOut ? ('Out', scheme.error) : (r.isLow ? ('Low', Colors.orange.shade800) : ('OK', Colors.green.shade700));
    return DataRow.byIndex(index: index, cells: [
      DataCell(Text('${index + 1}', style: TextStyle(color: scheme.onSurfaceVariant))),
      DataCell(Text(r.productName, style: const TextStyle(fontWeight: FontWeight.w600))),
      DataCell(Text(r.sku)),
      if (storeColumn) DataCell(Text(r.storeName ?? '—')),
      DataCell(Text('${_q(r.quantity)}${r.unit == null ? '' : ' ${r.unit}'}', key: ValueKey('stock-qty-${r.productId}-${r.storeId}'))),
      DataCell(Text(r.lowStockThreshold == null ? '—' : _q(r.lowStockThreshold!))),
      if (showCost) DataCell(Text(r.unitCost == null ? '—' : formatAmount(r.unitCost!, currency))),
      if (showCost) DataCell(Text(r.totalValue == null ? '—' : formatAmount(r.totalValue!, currency))),
      DataCell(Text(level, style: TextStyle(color: color, fontWeight: FontWeight.w600))),
    ]);
  }

  @override
  bool get isRowCountApproximate => false;

  @override
  int get rowCount => rows.length;

  @override
  int get selectedRowCount => 0;
}
