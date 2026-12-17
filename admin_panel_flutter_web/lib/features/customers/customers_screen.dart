import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/format/currency.dart';
import '../../core/widgets/data_view.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../shell/nav_registry.dart';
import '../shell/nav_state.dart';
import 'customers_api.dart';

/// Customers (CUSTOMERS_LIST_VIEW), ported from the POS's `CustomerManagementScreen` as a wide, paged table: name, code, phone, email, type,
/// points, credit balance against the limit (with the hold and overdue marks; CUSTOMERS_CREDIT_VIEW), total sales, last purchase and the
/// status. A row opens the customer form; "Add customer" (CUSTOMERS_LIST_CREATE) a new one. Customers are company-wide: no store filter.
class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  final TextEditingController _search = TextEditingController();
  String _filter = 'ALL';
  static const List<int> _pageSizes = [25, 50, 100];
  int _rowsPerPage = _pageSizes.first;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(final Customer c) => switch (_filter) {
        'CREDIT' => c.creditBalance > 0,
        'OVERDUE' => c.overdue,
        'HOLD' => c.creditHold,
        'INACTIVE' => c.status != 'ACTIVE',
        _ => true,
      };

  @override
  Widget build(final BuildContext context) {
    final AdminUser? me = ref.watch(currentUserProvider);
    final AsyncValue<List<Customer>> customers = ref.watch(customersProvider);
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final bool credit = CustomersAccess.can(me, CustomersAccess.creditView);
    final filters = <Widget>[
      SizedBox(
        width: 320,
        child: TextField(
          key: const ValueKey('customers-search'),
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), prefixIcon: Icon(Icons.search), hintText: 'Name, phone, email or code...'),
        ),
      ),
      SegmentedButton<String>(
        key: const ValueKey('customers-filter'),
        showSelectedIcon: false,
        segments: [
          const ButtonSegment(value: 'ALL', label: Text('All')),
          if (credit) ...const [
            ButtonSegment(value: 'CREDIT', label: Text('Owing')),
            ButtonSegment(value: 'OVERDUE', label: Text('Overdue')),
            ButtonSegment(value: 'HOLD', label: Text('On hold')),
          ],
          const ButtonSegment(value: 'INACTIVE', label: Text('Inactive')),
        ],
        selected: {_filter},
        onSelectionChanged: (s) => setState(() => _filter = s.first),
      ),
    ];
    final actions = [
      if (CustomersAccess.can(me, CustomersAccess.create))
        FilledButton.icon(
          key: const ValueKey('customers-add'),
          onPressed: () => openForm(ref, NavRegistry.customerForm),
          icon: const Icon(Icons.person_add_alt_1),
          label: const Text('Add customer'),
        ),
      IconButton(key: const ValueKey('customers-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(customersProvider), icon: const Icon(Icons.refresh)),
    ];
    return customers.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(filters: filters, actions: actions,
          child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the customers', body: apiErrorText(e), onRetry: () => ref.invalidate(customersProvider))),
      data: (all) {
        final String needle = _search.text.trim().toLowerCase();
        final visible = [
          for (final c in all)
            if (_matches(c) && (needle.isEmpty || [c.name, c.nameEn, c.nameKm, c.phone, c.email, c.code].any((v) => (v ?? '').toLowerCase().contains(needle)))) c,
        ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        if (visible.isEmpty) {
          return DataView(filters: filters, actions: actions,
              child: DataViewMessage(key: const ValueKey('customers-empty'), icon: Icons.people_outline, title: all.isEmpty ? 'No customers yet' : 'No customer matches'));
        }
        final double owed = visible.fold(0, (s, c) => s + c.creditBalance);
        return DataView(
          filters: filters,
          actions: actions,
          child: PaginatedDataTable(
            key: const ValueKey('customers-table'),
            header: Text(['${visible.length} of ${all.length} customers', if (credit) 'owing ${formatAmount(owed, currency)}'].join(' · '),
                key: const ValueKey('customers-count')),
            rowsPerPage: visible.length <= _pageSizes.first ? visible.length : _rowsPerPage,
            availableRowsPerPage: _pageSizes,
            onRowsPerPageChanged: visible.length <= _pageSizes.first ? null : (n) => setState(() => _rowsPerPage = n ?? _rowsPerPage),
            showFirstLastButtons: true,
            showCheckboxColumn: false,
            columns: [
              const DataColumn(label: Text('#'), numeric: true),
              const DataColumn(label: Text('Name')),
              const DataColumn(label: Text('Code')),
              const DataColumn(label: Text('Phone')),
              const DataColumn(label: Text('Email')),
              const DataColumn(label: Text('Type')),
              const DataColumn(label: Text('Points'), numeric: true),
              if (credit) const DataColumn(label: Text('Credit balance'), numeric: true),
              if (credit) const DataColumn(label: Text('Limit'), numeric: true),
              const DataColumn(label: Text('Total sales'), numeric: true),
              const DataColumn(label: Text('Last purchase')),
              const DataColumn(label: Text('Status')),
            ],
            source: _Source(visible, credit, currency, Theme.of(context).colorScheme, (c) => openForm(ref, NavRegistry.customerForm, c)),
          ),
        );
      },
    );
  }
}

class _Source extends DataTableSource {
  _Source(this.rows, this.credit, this.currency, this.scheme, this.onOpen);

  final List<Customer> rows;
  final bool credit;
  final String currency;
  final ColorScheme scheme;
  final void Function(Customer) onOpen;

  @override
  DataRow? getRow(final int index) {
    if (index >= rows.length) return null;
    final Customer c = rows[index];
    return DataRow.byIndex(
      index: index,
      onSelectChanged: (_) => onOpen(c),
      cells: [
        DataCell(Text('${index + 1}', style: TextStyle(color: scheme.onSurfaceVariant))),
        DataCell(Text(c.name, key: ValueKey('customer-name-${c.id}'), style: const TextStyle(fontWeight: FontWeight.w600))),
        DataCell(Text(c.code ?? '—')),
        DataCell(Text(c.phone ?? '—')),
        DataCell(Text(c.email ?? '—')),
        DataCell(Text(c.type.replaceAll('_', ' '))),
        DataCell(Text('${c.points}', key: ValueKey('customer-points-${c.id}'))),
        if (credit)
          DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
            if (c.creditHold) Tooltip(message: 'Credit on hold', child: Icon(Icons.block, size: 16, color: scheme.error)),
            if (c.overdue) Tooltip(message: 'Overdue', child: Icon(Icons.schedule, size: 16, color: Colors.orange.shade800)),
            const SizedBox(width: 4),
            Text(formatAmount(c.creditBalance, currency), key: ValueKey('customer-credit-${c.id}'),
                style: TextStyle(color: c.creditBalance > 0 ? scheme.error : null)),
          ])),
        if (credit) DataCell(Text(c.creditLimit <= 0 ? 'No limit' : formatAmount(c.creditLimit, currency))),
        DataCell(Text(formatAmount(c.totalSales, currency))),
        DataCell(Text(c.lastPurchase ?? '—')),
        DataCell(Text(c.status)),
      ],
    );
  }

  @override
  bool get isRowCountApproximate => false;

  @override
  int get rowCount => rows.length;

  @override
  int get selectedRowCount => 0;
}
