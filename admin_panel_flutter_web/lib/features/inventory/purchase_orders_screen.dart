import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/format/currency.dart';
import '../../core/widgets/data_view.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../shell/nav_registry.dart';
import '../shell/nav_state.dart';
import 'inventory_api.dart';
import 'inventory_scope.dart';
import 'receive_goods_dialog.dart';

/// The actions a purchase order offers (the POS's): the status transitions, and `receive` - the goods receipt (receive_goods_dialog.dart).
const Map<String, List<String>> purchaseOrderActions = {
  'DRAFT': ['submit', 'cancel'],
  'SUBMITTED': ['approve', 'send', 'cancel'],
  'APPROVED': ['receive', 'send', 'cancel'],
  'PARTIALLY_RECEIVED': ['receive', 'send', 'close'],
  'RECEIVED': ['send', 'close'],
};

/// The right each transition needs (the server's guards).
const Map<String, String> purchaseOrderActionRight = {
  'submit': 'INV_PURCHASES_CREATE',
  'send': 'INV_PURCHASES_CREATE',
  'close': 'INV_PURCHASES_CREATE',
  'approve': 'INV_PURCHASES_APPROVE',
  'cancel': 'INV_PURCHASES_CANCEL',
  'receive': 'INV_PURCHASES_RECEIVE',
};

/// Purchase Orders (INV_PURCHASES_VIEW), ported from the POS's `PurchaseOrdersScreen` as a wide table with the status transitions on each
/// row; Receive (INV_PURCHASES_RECEIVE, on an approved or partly received order) opens the goods receipt. Store scope
/// (inventory_scope.dart): the store picked in the App Bar, every store with a Store column on "All stores", a branch manager's own store.
/// "New purchase order" (INV_PURCHASES_CREATE) opens the order form.
class PurchaseOrdersScreen extends ConsumerStatefulWidget {
  const PurchaseOrdersScreen({super.key});

  @override
  ConsumerState<PurchaseOrdersScreen> createState() => _PurchaseOrdersScreenState();
}

class _PurchaseOrdersScreenState extends ConsumerState<PurchaseOrdersScreen> {
  final TextEditingController _search = TextEditingController();
  String? _status;
  static const List<int> _pageSizes = [25, 50, 100];
  int _rowsPerPage = _pageSizes.first;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _receive(final PurchaseOrder po) async {
    final messenger = ScaffoldMessenger.of(context);
    final String? reference = await showReceiveGoodsDialog(context, po);
    if (reference == null) return;
    messenger.showSnackBar(SnackBar(content: Text('Goods received${reference.isEmpty ? '' : ': $reference'} - the stock is in ${po.storeName ?? 'the order\'s store'}')));
    ref.invalidate(purchaseOrdersProvider);
    ref.invalidate(stockRowsProvider);
  }

  Future<void> _transition(final PurchaseOrder po, final String action) async {
    if (action == 'receive') return _receive(po);
    if (action == 'cancel') {
      final bool? ok = await showDialog<bool>(
        context: context,
        builder: (c) => HeaderedAlertDialog(
          title: Text('Cancel ${po.reference ?? 'this order'}?'),
          content: const Text('A cancelled purchase order cannot be reopened.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Keep it')),
            FilledButton(key: const ValueKey('po-cancel-confirm'), onPressed: () => Navigator.of(c).pop(true), child: const Text('Cancel order')),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await transitionPurchaseOrder(ref.read(authServiceProvider), po.id, action);
      messenger.showSnackBar(SnackBar(content: Text('${po.reference ?? 'Order'}: $action done')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
    }
    ref.invalidate(purchaseOrdersProvider);
  }

  @override
  Widget build(final BuildContext context) {
    final AdminUser? me = ref.watch(currentUserProvider);
    final AsyncValue<List<PurchaseOrder>> orders = ref.watch(purchaseOrdersProvider);
    final InventoryReadScope scope = ref.watch(inventoryReadScopeProvider);
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final filters = <Widget>[
      SizedBox(
        width: 300,
        child: TextField(
          key: const ValueKey('po-search'),
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), prefixIcon: Icon(Icons.search), hintText: 'Reference or supplier...'),
        ),
      ),
      SizedBox(
        width: 220,
        child: InputDecorator(
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 4), prefixIcon: Icon(Icons.filter_list, size: 18)),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              key: const ValueKey('po-status'),
              isDense: true,
              isExpanded: true,
              value: _status ?? '',
              items: [
                const DropdownMenuItem(value: '', child: Text('Every status')),
                for (final s in ['DRAFT', 'SUBMITTED', 'APPROVED', 'PARTIALLY_RECEIVED', 'RECEIVED', 'CLOSED', 'CANCELLED'])
                  DropdownMenuItem(value: s, child: Text(s)),
              ],
              onChanged: (v) => setState(() => _status = (v == null || v.isEmpty) ? null : v),
            ),
          ),
        ),
      ),
    ];
    final actions = [
      if (me?.can('INV_PURCHASES_CREATE') == true)
        FilledButton.icon(
          key: const ValueKey('po-new'),
          onPressed: () => openForm(ref, NavRegistry.purchaseOrderForm),
          icon: const Icon(Icons.add_shopping_cart),
          label: const Text('New purchase order'),
        ),
      IconButton(key: const ValueKey('po-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(purchaseOrdersProvider), icon: const Icon(Icons.refresh)),
    ];
    return orders.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        actions: actions,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the purchase orders', body: apiErrorText(e), onRetry: () => ref.invalidate(purchaseOrdersProvider)),
      ),
      data: (all) {
        final String needle = _search.text.trim().toLowerCase();
        final visible = [
          for (final po in all)
            if ((_status == null || po.status == _status) &&
                (needle.isEmpty || [po.reference, po.supplierName].any((v) => (v ?? '').toLowerCase().contains(needle))))
              po,
        ];
        if (visible.isEmpty) {
          return DataView(filters: filters, actions: actions, child: DataViewMessage(key: const ValueKey('po-empty'), icon: Icons.shopping_cart_outlined, title: all.isEmpty ? 'No purchase orders yet' : 'No order matches'));
        }
        return DataView(
          filters: filters,
          actions: actions,
          child: PaginatedDataTable(
            key: const ValueKey('po-table'),
            header: Text('${visible.length} of ${all.length} purchase orders', key: const ValueKey('po-count')),
            rowsPerPage: visible.length <= _pageSizes.first ? visible.length : _rowsPerPage,
            availableRowsPerPage: _pageSizes,
            onRowsPerPageChanged: visible.length <= _pageSizes.first ? null : (v) => setState(() => _rowsPerPage = v ?? _rowsPerPage),
            showFirstLastButtons: true,
            columns: [
              const DataColumn(label: Text('Reference')),
              const DataColumn(label: Text('Supplier')),
              if (scope.allStores) const DataColumn(label: Text('Store')),
              const DataColumn(label: Text('Status')),
              const DataColumn(label: Text('Expected')),
              const DataColumn(label: Text('Total'), numeric: true),
              const DataColumn(label: Text('Lines'), numeric: true),
              const DataColumn(label: Text('')),
            ],
            source: _PoSource(
              rows: visible,
              storeColumn: scope.allStores,
              currency: currency,
              may: (action) => me?.can(purchaseOrderActionRight[action]!) == true,
              onAction: _transition,
            ),
          ),
        );
      },
    );
  }
}

class _PoSource extends DataTableSource {
  _PoSource({required this.rows, required this.storeColumn, required this.currency, required this.may, required this.onAction});

  final List<PurchaseOrder> rows;
  final bool storeColumn;
  final String currency;
  final bool Function(String action) may;
  final void Function(PurchaseOrder, String) onAction;

  @override
  DataRow? getRow(final int index) {
    if (index >= rows.length) return null;
    final PurchaseOrder po = rows[index];
    final List<String> offered = [for (final a in purchaseOrderActions[po.status] ?? const <String>[]) if (may(a)) a];
    return DataRow.byIndex(index: index, cells: [
      DataCell(Text(po.reference ?? '#${po.id}', style: const TextStyle(fontWeight: FontWeight.w600))),
      DataCell(Text(po.supplierName ?? '—')),
      if (storeColumn) DataCell(Text(po.storeName ?? '—')),
      DataCell(Chip(visualDensity: VisualDensity.compact, label: Text(po.status, style: const TextStyle(fontSize: 12)))),
      DataCell(Text(po.expectedArrival == null ? '—' : isoDate(po.expectedArrival!))),
      DataCell(Text(po.total == null ? '—' : formatAmount(po.total!, currency))),
      DataCell(Text('${po.lines.length}')),
      DataCell(Wrap(spacing: 4, children: [
        for (final a in offered)
          TextButton(
            key: ValueKey('po-$a-${po.id}'),
            onPressed: () => onAction(po, a),
            child: Text('${a[0].toUpperCase()}${a.substring(1)}'),
          ),
      ])),
    ]);
  }

  @override
  bool get isRowCountApproximate => false;

  @override
  int get rowCount => rows.length;

  @override
  int get selectedRowCount => 0;
}
