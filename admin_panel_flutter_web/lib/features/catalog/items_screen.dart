import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/format/currency.dart';
import '../../core/stores/store_scope.dart';
import '../../core/widgets/data_view.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../shell/nav_registry.dart';
import '../shell/nav_state.dart';
import 'catalog_api.dart';

/// The Item List, ported from the POS's `ItemManagementScreen` as a wide desktop table: SKU, name, category, price, cost (with the cost
/// view), the CURRENT STOCK and the status.
///
/// The stock column follows the panel's store: the store picked in the App Bar, every store added up on "All stores", a branch manager's
/// own store (the server decides that one). Search and category go to the server; the status filter and sorting work on the loaded rows.
class ItemsScreen extends ConsumerStatefulWidget {
  const ItemsScreen({super.key});

  @override
  ConsumerState<ItemsScreen> createState() => _ItemsScreenState();
}

enum ItemColumn { rowNum, sku, name, category, price, cost, stock, status, edit }

class _ItemsScreenState extends ConsumerState<ItemsScreen> {
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;
  ProductQuery _query = const ProductQuery();
  bool? _active; // null = every status
  ItemColumn _sortBy = ItemColumn.name;
  bool _ascending = true;
  final Set<int> _selected = {};
  static const List<int> _pageSizes = [25, 50, 100];
  int _rowsPerPage = _pageSizes.first;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearch(final String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _query = ProductQuery(search: text.trim(), categoryId: _query.categoryId));
    });
  }

  List<Product> _sorted(final Iterable<Product> rows) {
    int text(String? a, String? b) => (a ?? '').toLowerCase().compareTo((b ?? '').toLowerCase());
    final int Function(Product, Product) compare = switch (_sortBy) {
      ItemColumn.sku => (a, b) => text(a.sku, b.sku),
      ItemColumn.rowNum || ItemColumn.name || ItemColumn.edit => (a, b) => text(a.nameEn, b.nameEn),
      ItemColumn.category => (a, b) => text(a.categoryName, b.categoryName),
      ItemColumn.price => (a, b) => a.price.compareTo(b.price),
      ItemColumn.cost => (a, b) => a.cost.compareTo(b.cost),
      ItemColumn.stock => (a, b) => a.stock.compareTo(b.stock),
      ItemColumn.status => (a, b) => (a.active ? 0 : 1).compareTo(b.active ? 0 : 1),
    };
    return rows.toList()..sort((a, b) => _ascending ? compare(a, b) : compare(b, a));
  }

  Future<void> _deleteSelected(final List<Product> visible) async {
    final ids = [for (final p in visible) if (_selected.contains(p.id)) p.id];
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (c) => HeaderedAlertDialog(
        title: const Text('Delete items'),
        content: Text('Delete ${ids.length} selected item${ids.length == 1 ? '' : 's'}? Items with sales or stock history may be refused.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('items-delete-confirm'),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error),
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final AuthService auth = ref.read(authServiceProvider);
    var done = 0;
    try {
      for (final id in ids) {
        await auth.client.delete<void>('/api/products/$id');
        done++;
      }
      messenger.showSnackBar(SnackBar(content: Text('Deleted $done item${done == 1 ? '' : 's'}')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Deleted $done; then refused: ${apiErrorText(e)}')));
    }
    setState(_selected.clear);
    ref.invalidate(productsProvider);
  }

  @override
  Widget build(final BuildContext context) {
    final AdminUser? me = ref.watch(currentUserProvider);
    final bool canAdd = CatalogAccess.can(me, 'CATALOG_ITEMS_CREATE');
    final bool canEdit = CatalogAccess.can(me, 'CATALOG_ITEMS_EDIT');
    final bool canDelete = CatalogAccess.can(me, 'CATALOG_ITEMS_DELETE');
    final bool showCost = CatalogAccess.canSeeCost(me);
    final List<Category> categories = ref.watch(categoriesProvider).valueOrNull ?? const [];
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final bool everyStore = ref.watch(allStoresViewProvider);
    final AsyncValue<List<Product>> rows = ref.watch(productsProvider(_query));

    final filters = <Widget>[
      SizedBox(
        width: 320,
        child: TextField(
          key: const ValueKey('items-search'),
          controller: _search,
          onChanged: _onSearch,
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), prefixIcon: Icon(Icons.search), hintText: 'Search by name, SKU or barcode...'),
        ),
      ),
      _box(220, DropdownButton<int>(
        key: const ValueKey('items-category'),
        isDense: true,
        isExpanded: true,
        value: _query.categoryId ?? -1,
        items: [
          const DropdownMenuItem(value: -1, child: Text('Every category')),
          for (final c in categories) DropdownMenuItem(value: c.id, child: Text(c.nameEn, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (v) => setState(() => _query = ProductQuery(search: _query.search, categoryId: v == null || v < 0 ? null : v)),
      )),
      _box(170, DropdownButton<String>(
        key: const ValueKey('items-status'),
        isDense: true,
        isExpanded: true,
        value: _active == null ? 'ALL' : (_active! ? 'ACTIVE' : 'INACTIVE'),
        items: const [
          DropdownMenuItem(value: 'ALL', child: Text('Every status')),
          DropdownMenuItem(value: 'ACTIVE', child: Text('Active')),
          DropdownMenuItem(value: 'INACTIVE', child: Text('Inactive')),
        ],
        onChanged: (v) => setState(() => _active = v == 'ALL' ? null : v == 'ACTIVE'),
      )),
    ];

    return rows.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the items', body: apiErrorText(e), onRetry: () => ref.invalidate(productsProvider)),
      ),
      data: (loaded) {
        final List<Product> visible = _sorted(loaded.where((p) => _active == null || p.active == _active));
        _selected.retainAll(visible.map((p) => p.id));
        final bool showStock = me?.hasModule(ModuleKeys.inventory) ?? true;
        final columns = [
          ItemColumn.rowNum,
          ItemColumn.sku,
          ItemColumn.name,
          ItemColumn.category,
          ItemColumn.price,
          if (showCost) ItemColumn.cost,
          if (showStock) ItemColumn.stock,
          ItemColumn.status,
          if (canEdit) ItemColumn.edit,
        ];
        final actions = <Widget>[
          if (canDelete && _selected.isNotEmpty)
            FilledButton.icon(
              key: const ValueKey('items-delete-selected'),
              style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
              onPressed: () => _deleteSelected(visible),
              icon: const Icon(Icons.delete_outline),
              label: Text('Delete ${_selected.length}'),
            ),
          if (canAdd)
            FilledButton.icon(
              key: const ValueKey('items-add'),
              onPressed: () => openForm(ref, NavRegistry.productForm),
              icon: const Icon(Icons.add_box_outlined),
              label: const Text('Add item'),
            ),
          IconButton(key: const ValueKey('items-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(productsProvider), icon: const Icon(Icons.refresh)),
        ];
        if (visible.isEmpty) {
          return DataView(
            filters: filters,
            actions: actions,
            child: const DataViewMessage(key: ValueKey('items-empty'), icon: Icons.inventory_2_outlined, title: 'No items found'),
          );
        }
        return DataView(
          filters: filters,
          actions: actions,
          child: PaginatedDataTable(
            key: const ValueKey('items-table'),
            header: Text(
              '${visible.length} of ${loaded.length} items · stock ${everyStore ? 'of every store added up' : 'of the selected store'}',
              key: const ValueKey('items-count'),
            ),
            rowsPerPage: visible.length <= _pageSizes.first ? visible.length : _rowsPerPage,
            availableRowsPerPage: _pageSizes,
            onRowsPerPageChanged: visible.length <= _pageSizes.first ? null : (v) => setState(() => _rowsPerPage = v ?? _rowsPerPage),
            showCheckboxColumn: canDelete,
            showFirstLastButtons: true,
            sortColumnIndex: columns.contains(_sortBy) ? columns.indexOf(_sortBy) : 1,
            sortAscending: _ascending,
            columns: [
              for (final c in columns)
                DataColumn(
                  label: Text(_label(c)),
                  numeric: c == ItemColumn.rowNum || c == ItemColumn.price || c == ItemColumn.cost || c == ItemColumn.stock,
                  onSort: (c == ItemColumn.edit || c == ItemColumn.rowNum)
                      ? null
                      : (_, asc) => setState(() {
                            _sortBy = c;
                            _ascending = asc;
                          }),
                ),
            ],
            source: _ItemSource(
              rows: visible,
              columns: columns,
              selected: _selected,
              selectable: canDelete,
              currency: currency,
              theme: Theme.of(context),
              onSelect: (id, v) => setState(() => v ? _selected.add(id) : _selected.remove(id)),
              onEdit: (p) => openForm(ref, NavRegistry.productForm, p),
            ),
          ),
        );
      },
    );
  }

  static Widget _box<T>(final double width, final DropdownButton<T> child) => SizedBox(
        width: width,
        child: InputDecorator(
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 4), prefixIcon: Icon(Icons.filter_list, size: 18)),
          child: DropdownButtonHideUnderline(child: child),
        ),
      );

  static String _label(final ItemColumn c) => switch (c) {
        ItemColumn.rowNum => '#',
        ItemColumn.sku => 'SKU',
        ItemColumn.name => 'Name',
        ItemColumn.category => 'Category',
        ItemColumn.price => 'Price',
        ItemColumn.cost => 'Cost',
        ItemColumn.stock => 'Current stock',
        ItemColumn.status => 'Status',
        ItemColumn.edit => '',
      };
}

class _ItemSource extends DataTableSource {
  _ItemSource({
    required this.rows,
    required this.columns,
    required this.selected,
    required this.selectable,
    required this.currency,
    required this.theme,
    required this.onSelect,
    required this.onEdit,
  });

  final List<Product> rows;
  final List<ItemColumn> columns;
  final Set<int> selected;
  final bool selectable;
  final String currency;
  final ThemeData theme;
  final void Function(int, bool) onSelect;
  final void Function(Product) onEdit;

  @override
  DataRow? getRow(final int index) {
    if (index >= rows.length) return null;
    final Product p = rows[index];
    return DataRow.byIndex(
      index: index,
      selected: selected.contains(p.id),
      onSelectChanged: selectable ? (v) => onSelect(p.id, v ?? false) : null,
      cells: [for (final c in columns) DataCell(_cell(p, c, index))],
    );
  }

  Widget _cell(final Product p, final ItemColumn c, final int index) {
    final Color hint = theme.colorScheme.onSurfaceVariant;
    String qty(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
    return switch (c) {
      ItemColumn.rowNum => Text('${index + 1}', style: TextStyle(color: hint)),
      ItemColumn.sku => SelectableText(p.sku, style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
      ItemColumn.name => Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(p.nameEn, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (p.nameKm.isNotEmpty) Text(p.nameKm, style: TextStyle(fontSize: 12, color: hint)),
          ],
        ),
      ItemColumn.category => Text(p.categoryName ?? '—', style: p.categoryName == null ? TextStyle(color: hint) : null),
      ItemColumn.price => Text(formatAmount(p.price, currency)),
      ItemColumn.cost => Text(p.costUnset ? 'Not set' : formatAmount(p.cost, currency)),
      ItemColumn.stock => !p.trackInventory
          ? Text('Not tracked', style: TextStyle(color: hint))
          : Row(mainAxisSize: MainAxisSize.min, children: [
              if (p.stock <= 0)
                _badge('Out', theme.colorScheme.error)
              else if (p.lowStock || p.stock <= p.lowStockThreshold)
                _badge('Low', Colors.orange.shade800),
              const SizedBox(width: 6),
              Text('${qty(p.stock)}${p.stockUnitCode == null ? '' : ' ${p.stockUnitCode}'}', key: ValueKey('item-stock-${p.id}')),
            ]),
      ItemColumn.status => Text(p.active ? 'Active' : 'Inactive', style: TextStyle(color: p.active ? null : hint)),
      ItemColumn.edit => IconButton(
          key: ValueKey('item-edit-${p.id}'),
          tooltip: 'Edit ${p.nameEn}',
          icon: const Icon(Icons.edit_outlined, size: 20),
          onPressed: () => onEdit(p),
        ),
    };
  }

  static Widget _badge(final String text, final Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
      );

  @override
  bool get isRowCountApproximate => false;

  @override
  int get rowCount => rows.length;

  @override
  int get selectedRowCount => selected.length;
}
