import 'package:flutter/material.dart';

import 'inventory_insights_api.dart';

/// A wide, paged table of stock movements (Inventory History, Stock Adjustments): when, product, store (on "All stores"), type, the signed
/// quantity coloured in / out, the reason and who posted it.
class MovementsTable extends StatefulWidget {
  const MovementsTable({super.key, required this.rows, required this.total, required this.storeColumn, required this.noun});

  final List<StockMovement> rows;

  /// How many rows there are before the page's filters.
  final int total;
  final bool storeColumn;

  /// "movements", "adjustments".
  final String noun;

  @override
  State<MovementsTable> createState() => _MovementsTableState();
}

class _MovementsTableState extends State<MovementsTable> {
  static const List<int> _pageSizes = [25, 50, 100];
  int _rowsPerPage = _pageSizes.first;

  @override
  Widget build(final BuildContext context) {
    final int n = widget.rows.length;
    return PaginatedDataTable(
      key: const ValueKey('movements-table'),
      header: Text('$n of ${widget.total} ${widget.noun}', key: const ValueKey('movements-count')),
      rowsPerPage: n <= _pageSizes.first ? n : _rowsPerPage,
      availableRowsPerPage: _pageSizes,
      onRowsPerPageChanged: n <= _pageSizes.first ? null : (v) => setState(() => _rowsPerPage = v ?? _rowsPerPage),
      showFirstLastButtons: true,
      columns: [
        const DataColumn(label: Text('Date')),
        const DataColumn(label: Text('Product')),
        if (widget.storeColumn) const DataColumn(label: Text('Store')),
        const DataColumn(label: Text('Type')),
        const DataColumn(label: Text('Quantity'), numeric: true),
        const DataColumn(label: Text('Reason')),
        const DataColumn(label: Text('By')),
      ],
      source: _Source(widget.rows, widget.storeColumn, Theme.of(context).colorScheme),
    );
  }
}

String movementTypeLabel(final String type) => type.isEmpty ? '—' : type.replaceAll('_', ' ');

String _when(final DateTime? t) => t == null
    ? '—'
    : '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} '
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String signedQty(final double v) {
  final String abs = v.abs() == v.abs().roundToDouble() ? v.abs().toStringAsFixed(0) : v.abs().toStringAsFixed(2);
  return v > 0 ? '+$abs' : (v < 0 ? '−$abs' : abs);
}

class _Source extends DataTableSource {
  _Source(this.rows, this.storeColumn, this.scheme);

  final List<StockMovement> rows;
  final bool storeColumn;
  final ColorScheme scheme;

  @override
  DataRow? getRow(final int index) {
    if (index >= rows.length) return null;
    final StockMovement m = rows[index];
    return DataRow.byIndex(index: index, cells: [
      DataCell(Text(_when(m.createdAt))),
      DataCell(Text(m.productName, style: const TextStyle(fontWeight: FontWeight.w600))),
      if (storeColumn) DataCell(Text(m.storeName ?? '—')),
      DataCell(Text(movementTypeLabel(m.type))),
      DataCell(Text(
        signedQty(m.quantity),
        key: ValueKey('movement-qty-${m.id}'),
        style: TextStyle(color: m.quantity < 0 ? scheme.error : Colors.green.shade700, fontWeight: FontWeight.w600),
      )),
      DataCell(Text(m.reason ?? '')),
      DataCell(Text(m.createdBy ?? '')),
    ]);
  }

  @override
  bool get isRowCountApproximate => false;

  @override
  int get rowCount => rows.length;

  @override
  int get selectedRowCount => 0;
}
