import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/currency.dart';
import '../../core/widgets/data_view.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'inventory_api.dart';
import 'inventory_insights_api.dart';
import 'inventory_scope.dart';

/// Inventory Valuation (INV_VALUATION_VIEW or REPORTS_PROFIT_VIEW), ported from the POS's `InventoryValuationScreen` as a wide table: what
/// the stock on hand is worth - quantity, unit cost and value per product (and store on "All stores"), the most valuable first, with the
/// total over the table. Scoped like every inventory read (inventory_scope.dart).
class InventoryValuationScreen extends ConsumerStatefulWidget {
  const InventoryValuationScreen({super.key});

  @override
  ConsumerState<InventoryValuationScreen> createState() => _InventoryValuationScreenState();
}

class _InventoryValuationScreenState extends ConsumerState<InventoryValuationScreen> {
  final TextEditingController _search = TextEditingController();
  static const List<int> _pageSizes = [25, 50, 100];
  int _rowsPerPage = _pageSizes.first;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<Valuation> valuation = ref.watch(valuationProvider);
    final InventoryReadScope scope = ref.watch(inventoryReadScopeProvider);
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final filters = <Widget>[
      SizedBox(
        width: 320,
        child: TextField(
          key: const ValueKey('valuation-search'),
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), prefixIcon: Icon(Icons.search), hintText: 'Search by product or SKU...'),
        ),
      ),
    ];
    final actions = [
      IconButton(key: const ValueKey('valuation-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(valuationProvider), icon: const Icon(Icons.refresh)),
    ];
    return valuation.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        actions: actions,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the valuation', body: apiErrorText(e), onRetry: () => ref.invalidate(valuationProvider)),
      ),
      data: (v) {
        final String needle = _search.text.trim().toLowerCase();
        final List<StockRow> visible = [
          for (final r in v.items)
            if (needle.isEmpty || r.productName.toLowerCase().contains(needle) || r.sku.toLowerCase().contains(needle)) r,
        ]..sort((a, b) => (b.totalValue ?? 0).compareTo(a.totalValue ?? 0));
        final double shown = visible.fold(0, (s, r) => s + (r.totalValue ?? 0));
        final header = [
          'Total ${formatAmount(v.totalValue, currency)}',
          if (needle.isNotEmpty) 'shown ${formatAmount(shown, currency)}',
          '${visible.length} of ${v.items.length} lines',
          scope.allStores ? 'every store' : (scope.storeId == null ? 'your store' : 'the selected store'),
        ].join(' · ');
        if (visible.isEmpty) {
          return DataView(filters: filters, actions: actions, child: DataViewMessage(key: const ValueKey('valuation-empty'), icon: Icons.attach_money, title: v.items.isEmpty ? 'No stock to value yet' : 'No line matches'));
        }
        return DataView(
          filters: filters,
          actions: actions,
          child: PaginatedDataTable(
            key: const ValueKey('valuation-table'),
            header: Text(header, key: const ValueKey('valuation-total')),
            rowsPerPage: visible.length <= _pageSizes.first ? visible.length : _rowsPerPage,
            availableRowsPerPage: _pageSizes,
            onRowsPerPageChanged: visible.length <= _pageSizes.first ? null : (n) => setState(() => _rowsPerPage = n ?? _rowsPerPage),
            showFirstLastButtons: true,
            columns: [
              const DataColumn(label: Text('Product')),
              const DataColumn(label: Text('SKU')),
              if (scope.allStores) const DataColumn(label: Text('Store')),
              const DataColumn(label: Text('Quantity'), numeric: true),
              const DataColumn(label: Text('Unit cost'), numeric: true),
              const DataColumn(label: Text('Value'), numeric: true),
              const DataColumn(label: Text('Share'), numeric: true),
            ],
            source: _Source(visible, scope.allStores, currency, v.totalValue),
          ),
        );
      },
    );
  }
}

class _Source extends DataTableSource {
  _Source(this.rows, this.storeColumn, this.currency, this.total);

  final List<StockRow> rows;
  final bool storeColumn;
  final String currency;
  final double total;

  static String _q(final double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  @override
  DataRow? getRow(final int index) {
    if (index >= rows.length) return null;
    final StockRow r = rows[index];
    final double value = r.totalValue ?? 0;
    return DataRow.byIndex(index: index, cells: [
      DataCell(Text(r.productName, style: const TextStyle(fontWeight: FontWeight.w600))),
      DataCell(Text(r.sku)),
      if (storeColumn) DataCell(Text(r.storeName ?? '—')),
      DataCell(Text('${_q(r.quantity)}${r.unit == null ? '' : ' ${r.unit}'}')),
      DataCell(Text(r.unitCost == null ? '—' : formatAmount(r.unitCost!, currency))),
      DataCell(Text(formatAmount(value, currency), key: ValueKey('valuation-value-${r.productId}-${r.storeId}'))),
      DataCell(Text(total <= 0 ? '—' : '${(value / total * 100).toStringAsFixed(1)}%')),
    ]);
  }

  @override
  bool get isRowCountApproximate => false;

  @override
  int get rowCount => rows.length;

  @override
  int get selectedRowCount => 0;
}
