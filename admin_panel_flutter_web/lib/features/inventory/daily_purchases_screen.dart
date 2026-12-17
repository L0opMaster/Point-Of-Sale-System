import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/currency.dart';
import '../../core/widgets/data_view.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'inventory_insights_api.dart';
import 'inventory_scope.dart';
import '../../core/widgets/period_picker.dart';

/// Daily Purchases (INV_DAILY_PURCHASE_VIEW), ported from the POS's `DailyPurchasesScreen` as a wide, read-only table: what was bought
/// without a supplier order in the period - date, item, quantity, unit price, total, note, who entered it - with the period's total.
/// Entering a purchase stays on the POS for now.
///
/// Store scope (inventory_scope.dart): the App Bar's store (`storeId`), every store with a Store column on "All stores" (no store: an
/// all-stores caller gets every one), a branch manager's own. A purchase made for the whole company shows as "Company-wide".
class DailyPurchasesScreen extends ConsumerStatefulWidget {
  const DailyPurchasesScreen({super.key});

  @override
  ConsumerState<DailyPurchasesScreen> createState() => _DailyPurchasesScreenState();
}

class _DailyPurchasesScreenState extends ConsumerState<DailyPurchasesScreen> {
  final TextEditingController _search = TextEditingController();
  DateSpan _span = PeriodPicker.presets()['month']!;
  static const List<int> _pageSizes = [25, 50, 100];
  int _rowsPerPage = _pageSizes.first;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<List<DailyPurchase>> purchases = ref.watch(dailyPurchasesProvider(_span));
    final InventoryReadScope scope = ref.watch(inventoryReadScopeProvider);
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final filters = <Widget>[
      PeriodPicker(span: _span, onChanged: (s) => setState(() => _span = s)),
      SizedBox(
        width: 260,
        child: TextField(
          key: const ValueKey('daily-search'),
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), prefixIcon: Icon(Icons.search), hintText: 'Item or note...'),
        ),
      ),
    ];
    final actions = [
      IconButton(key: const ValueKey('daily-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(dailyPurchasesProvider(_span)), icon: const Icon(Icons.refresh)),
    ];
    return purchases.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        actions: actions,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the daily purchases', body: apiErrorText(e), onRetry: () => ref.invalidate(dailyPurchasesProvider(_span))),
      ),
      data: (all) {
        final String needle = _search.text.trim().toLowerCase();
        final visible = [
          for (final p in all)
            if (needle.isEmpty || p.itemName.toLowerCase().contains(needle) || (p.note ?? '').toLowerCase().contains(needle)) p,
        ]..sort((a, b) => b.date.compareTo(a.date));
        final double total = visible.fold(0, (s, p) => s + p.total);
        if (visible.isEmpty) {
          return DataView(filters: filters, actions: actions, child: DataViewMessage(key: const ValueKey('daily-empty'), icon: Icons.shopping_basket_outlined, title: all.isEmpty ? 'No daily purchase in this period' : 'No purchase matches'));
        }
        return DataView(
          filters: filters,
          actions: actions,
          child: PaginatedDataTable(
            key: const ValueKey('daily-table'),
            header: Text('${visible.length} purchases · total ${formatAmount(total, currency)}', key: const ValueKey('daily-total')),
            rowsPerPage: visible.length <= _pageSizes.first ? visible.length : _rowsPerPage,
            availableRowsPerPage: _pageSizes,
            onRowsPerPageChanged: visible.length <= _pageSizes.first ? null : (n) => setState(() => _rowsPerPage = n ?? _rowsPerPage),
            showFirstLastButtons: true,
            columns: [
              const DataColumn(label: Text('Date')),
              const DataColumn(label: Text('Item')),
              if (scope.allStores) const DataColumn(label: Text('Store')),
              const DataColumn(label: Text('Quantity'), numeric: true),
              const DataColumn(label: Text('Unit price'), numeric: true),
              const DataColumn(label: Text('Total'), numeric: true),
              const DataColumn(label: Text('Note')),
              const DataColumn(label: Text('Entered by')),
            ],
            source: _Source(visible, scope.allStores, currency),
          ),
        );
      },
    );
  }
}

class _Source extends DataTableSource {
  _Source(this.rows, this.storeColumn, this.currency);

  final List<DailyPurchase> rows;
  final bool storeColumn;
  final String currency;

  static String _q(final double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  @override
  DataRow? getRow(final int index) {
    if (index >= rows.length) return null;
    final DailyPurchase p = rows[index];
    return DataRow.byIndex(index: index, cells: [
      DataCell(Text(p.date)),
      DataCell(Text(p.itemName, style: const TextStyle(fontWeight: FontWeight.w600))),
      if (storeColumn) DataCell(Text(p.companyWide ? 'Company-wide' : (p.storeName ?? '—'))),
      DataCell(Text('${_q(p.quantity)}${p.unit == null || p.unit!.isEmpty ? '' : ' ${p.unit}'}')),
      DataCell(Text(formatAmount(p.unitPrice, currency))),
      DataCell(Text(formatAmount(p.total, currency), key: ValueKey('daily-row-total-${p.id}'))),
      DataCell(Text(p.note ?? '')),
      DataCell(Text(p.createdBy ?? '')),
    ]);
  }

  @override
  bool get isRowCountApproximate => false;

  @override
  int get rowCount => rows.length;

  @override
  int get selectedRowCount => 0;
}
