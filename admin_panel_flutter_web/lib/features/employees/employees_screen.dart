import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/format/currency.dart';
import '../../core/stores/store_filter.dart';
import '../../core/stores/store_scope.dart';
import '../../core/widgets/data_view.dart';
import '../shell/nav_registry.dart';
import '../shell/nav_state.dart';
import 'employees_provider.dart';

/// The Employee List, ported from the POS's `EmployeeManagementScreen` as a desktop data view: a sortable, paginated table across the
/// full width instead of narrow list tiles.
///
/// * Search and the status filter are the server's (`q`, `status`); sorting, paging and the store filter work on the loaded rows.
/// * Top management (all-stores access) gets the Store column and the store filter. The filter IS the panel's store: it starts on the App
///   Bar's choice and follows it, and picking a store here moves the App Bar too, so the panel never shows two stores at once. "No store"
///   (employees placed in no store) is the one choice of this list only; a change in the App Bar leaves it.
/// * A branch manager's list is already the server's choice of their own store: no Store column, no filter.
/// * The salary column needs HR_EMPLOYEES_SALARY_VIEW; selecting rows to delete needs HR_EMPLOYEES_DELETE (the server checks both).
class EmployeesScreen extends ConsumerStatefulWidget {
  const EmployeesScreen({super.key});

  @override
  ConsumerState<EmployeesScreen> createState() => _EmployeesScreenState();
}

enum EmployeeColumn { name, position, department, store, phone, email, hireDate, salary, status, edit }

class _EmployeesScreenState extends ConsumerState<EmployeesScreen> {
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;
  EmployeeQuery _query = const EmployeeQuery();

  /// "No store": this list's own extra choice on top of the App Bar's store.
  bool _noStoreOnly = false;

  EmployeeColumn _sortBy = EmployeeColumn.name;
  bool _ascending = true;
  final Set<int> _selected = {};
  static const List<int> _pageSizes = [15, 30, 50];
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
      if (mounted) setState(() => _query = EmployeeQuery(search: text.trim(), status: _query.status));
    });
  }

  /// The store filter's value: the App Bar's store (null = every store), or [StoreFilter.noStore].
  int? _storeFilter(final StoreSelection selection) => _noStoreOnly ? StoreFilter.noStore : selection.storeId;

  void _onStoreFilter(final int? value) {
    final notifier = ref.read(storeSelectionProvider.notifier);
    setState(() {
      _noStoreOnly = value == StoreFilter.noStore;
      _selected.clear();
    });
    if (value == null) {
      notifier.selectAllStores();
    } else if (value != StoreFilter.noStore) {
      notifier.selectStore(value);
    }
  }

  List<Employee> _sorted(final Iterable<Employee> rows) {
    int byText(String? a, String? b) => (a ?? '').toLowerCase().compareTo((b ?? '').toLowerCase());
    final int Function(Employee, Employee) compare = switch (_sortBy) {
      EmployeeColumn.name => (a, b) => byText(a.fullName, b.fullName),
      EmployeeColumn.position => (a, b) => byText(a.position, b.position),
      EmployeeColumn.department => (a, b) => byText(a.department, b.department),
      EmployeeColumn.store => (a, b) => byText(a.storeName, b.storeName),
      EmployeeColumn.phone => (a, b) => byText(a.phone, b.phone),
      EmployeeColumn.email => (a, b) => byText(a.email, b.email),
      EmployeeColumn.hireDate => (a, b) => byText(a.hireDate, b.hireDate),
      EmployeeColumn.salary => (a, b) => a.baseSalary.compareTo(b.baseSalary),
      EmployeeColumn.status => (a, b) => byText(a.status, b.status),
      EmployeeColumn.edit => (a, b) => 0,
    };
    final List<Employee> list = rows.toList()..sort((a, b) => _ascending ? compare(a, b) : compare(b, a));
    return list;
  }

  Future<void> _deleteSelected(final List<Employee> visible) async {
    final ids = visible.where((e) => _selected.contains(e.id)).map((e) => e.id).toList();
    if (ids.isEmpty) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => HeaderedAlertDialog(
        title: const Text('Delete employees'),
        content: Text('Delete ${ids.length} selected employee${ids.length == 1 ? '' : 's'}? This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('employees-delete-confirm'),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(dialogContext).colorScheme.error),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final int done = await deleteEmployees(ref.read(authServiceProvider), ids);
      messenger.showSnackBar(SnackBar(content: Text('Deleted $done employee${done == 1 ? '' : 's'}')));
    } on DioException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not delete: ${AuthException.from(e, 'refused').message}')));
    }
    if (!mounted) return;
    setState(_selected.clear);
    ref.invalidate(employeesProvider);
  }

  @override
  Widget build(final BuildContext context) {
    // a store picked in the App Bar replaces this list's "No store"
    ref.listen<StoreSelection>(storeSelectionProvider, (_, _) {
      if (_noStoreOnly) setState(() => _noStoreOnly = false);
    });
    final AdminUser? user = ref.watch(currentUserProvider);
    final List<StoreRef>? loadedStores = ref.watch(myStoresProvider).valueOrNull;
    final bool crossStore = ref.watch(canSwitchStoreProvider) && (loadedStores == null || loadedStores.length > 1);
    final bool canSeeSalary = HrAccess.canSeeSalary(user);
    final bool canDelete = HrAccess.canDelete(user);
    final bool canEdit = HrAccess.canEdit(user);
    final StoreSelection selection = ref.watch(storeSelectionProvider);
    final int? storeFilter = crossStore ? _storeFilter(selection) : null;
    final AsyncValue<List<Employee>> rows = ref.watch(employeesProvider(_query));
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final List<StoreRef> stores = loadedStores ?? const [];

    final filters = <Widget>[
      SizedBox(
        width: 320,
        child: TextField(
          key: const ValueKey('employees-search'),
          controller: _search,
          onChanged: _onSearch,
          decoration: const InputDecoration(
            isDense: true,
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.search),
            hintText: 'Search employees...',
          ),
        ),
      ),
      SizedBox(
        width: 180,
        child: InputDecorator(
          decoration: const InputDecoration(
            isDense: true,
            border: OutlineInputBorder(),
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            // the same height as the search and store boxes, which lead with an icon too
            prefixIcon: Icon(Icons.filter_list, size: 18),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              key: const ValueKey('employees-status-filter'),
              isDense: true,
              isExpanded: true,
              value: _query.status ?? 'ALL',
              items: const [
                DropdownMenuItem(value: 'ALL', child: Text('All statuses')),
                DropdownMenuItem(value: 'ACTIVE', child: Text('Active')),
                DropdownMenuItem(value: 'INACTIVE', child: Text('Inactive')),
              ],
              onChanged: (v) => setState(() {
                _query = EmployeeQuery(search: _query.search, status: v == 'ALL' ? null : v);
                _selected.clear();
              }),
            ),
          ),
        ),
      ),
      if (crossStore)
        SizedBox(
          width: 240,
          child: StoreFilterDropdown(
            stores: {for (final StoreRef s in stores) s.id: s.name},
            value: storeFilter,
            onChanged: _onStoreFilter,
          ),
        ),
    ];

    return rows.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        child: DataViewMessage(
          icon: Icons.cloud_off_outlined,
          title: 'Could not load the employees',
          body: e is DioException ? AuthException.from(e, '$e').message : '$e',
          onRetry: () => ref.invalidate(employeesProvider(_query)),
        ),
      ),
      data: (loaded) {
        final List<Employee> visible = _sorted(
          crossStore ? loaded.where((e) => StoreFilter.matches(storeFilter, [if (e.storeId != null) e.storeId!])) : loaded,
        );
        _selected.retainAll(visible.map((e) => e.id));
        final columns = <EmployeeColumn>[
          EmployeeColumn.name,
          EmployeeColumn.position,
          EmployeeColumn.department,
          if (crossStore) EmployeeColumn.store,
          EmployeeColumn.phone,
          EmployeeColumn.email,
          EmployeeColumn.hireDate,
          if (canSeeSalary) EmployeeColumn.salary,
          EmployeeColumn.status,
          if (canEdit) EmployeeColumn.edit,
        ];
        final actions = <Widget>[
          if (canDelete && _selected.isNotEmpty)
            FilledButton.icon(
              key: const ValueKey('employees-delete-selected'),
              style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
              onPressed: () => _deleteSelected(visible),
              icon: const Icon(Icons.delete_outline),
              label: Text('Delete ${_selected.length}'),
            ),
          if (HrAccess.canAdd(user))
            FilledButton.icon(
              key: const ValueKey('employees-add'),
              onPressed: () => openForm(ref, NavRegistry.employeeForm),
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Add employee'),
            ),
          IconButton(
            key: const ValueKey('employees-refresh'),
            tooltip: 'Refresh',
            onPressed: () => ref.invalidate(employeesProvider(_query)),
            icon: const Icon(Icons.refresh),
          ),
        ];
        if (visible.isEmpty) {
          return DataView(
            filters: filters,
            actions: actions,
            child: const DataViewMessage(
              key: ValueKey('employees-empty'),
              icon: Icons.badge_outlined,
              title: 'No employees found',
              body: 'Change the search or the filters to see more.',
            ),
          );
        }
        return DataView(
          filters: filters,
          actions: actions,
          child: PaginatedDataTable(
            key: const ValueKey('employees-table'),
            header: Text('${visible.length} of ${loaded.length} employees', key: const ValueKey('employees-count')),
            // everything on one page: the table is as tall as its rows (no empty padding rows) and offers no page size
            rowsPerPage: visible.length <= _pageSizes.first ? visible.length : _rowsPerPage,
            availableRowsPerPage: _pageSizes,
            onRowsPerPageChanged: visible.length <= _pageSizes.first ? null : (v) => setState(() => _rowsPerPage = v ?? _rowsPerPage),
            showCheckboxColumn: canDelete,
            showFirstLastButtons: true,
            sortColumnIndex: columns.contains(_sortBy) ? columns.indexOf(_sortBy) : 0,
            sortAscending: _ascending,
            columns: [
              for (final EmployeeColumn c in columns)
                DataColumn(
                  label: Text(_label(c)),
                  numeric: c == EmployeeColumn.salary,
                  onSort: c == EmployeeColumn.edit
                      ? null
                      : (_, ascending) => setState(() {
                            _sortBy = c;
                            _ascending = ascending;
                          }),
                ),
            ],
            source: _EmployeeSource(
              rows: visible,
              columns: columns,
              selected: _selected,
              selectable: canDelete,
              currency: currency,
              theme: Theme.of(context),
              onSelect: (id, value) => setState(() => value ? _selected.add(id) : _selected.remove(id)),
              onEdit: (e) => openForm(ref, NavRegistry.employeeForm, e),
            ),
          ),
        );
      },
    );
  }

  static String _label(final EmployeeColumn c) => switch (c) {
        EmployeeColumn.name => 'Name',
        EmployeeColumn.position => 'Position',
        EmployeeColumn.department => 'Department',
        EmployeeColumn.store => 'Store',
        EmployeeColumn.phone => 'Phone',
        EmployeeColumn.email => 'Email',
        EmployeeColumn.hireDate => 'Hire date',
        EmployeeColumn.salary => 'Base salary',
        EmployeeColumn.status => 'Status',
        EmployeeColumn.edit => '',
      };
}

class _EmployeeSource extends DataTableSource {
  _EmployeeSource({
    required this.rows,
    required this.columns,
    required this.selected,
    required this.selectable,
    required this.currency,
    required this.theme,
    required this.onSelect,
    required this.onEdit,
  });

  final List<Employee> rows;
  final List<EmployeeColumn> columns;
  final Set<int> selected;
  final bool selectable;
  final String currency;
  final ThemeData theme;
  final void Function(int id, bool selected) onSelect;
  final void Function(Employee employee) onEdit;

  @override
  DataRow? getRow(final int index) {
    if (index >= rows.length) return null;
    final Employee e = rows[index];
    return DataRow.byIndex(
      index: index,
      selected: selected.contains(e.id),
      onSelectChanged: selectable ? (v) => onSelect(e.id, v ?? false) : null,
      cells: [for (final EmployeeColumn c in columns) DataCell(_cell(e, c))],
    );
  }

  Widget _cell(final Employee e, final EmployeeColumn c) {
    final Color hint = theme.colorScheme.onSurfaceVariant;
    Widget text(final String? v, {String empty = '—'}) =>
        Text(v == null || v.trim().isEmpty ? empty : v, style: v == null || v.trim().isEmpty ? TextStyle(color: hint) : null);
    return switch (c) {
      EmployeeColumn.name => Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(e.fullName, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (e.employeeCode != null && e.employeeCode!.isNotEmpty) Text(e.employeeCode!, style: TextStyle(fontSize: 12, color: hint)),
          ],
        ),
      EmployeeColumn.position => text(e.position, empty: 'No position set'),
      EmployeeColumn.department => text(e.department),
      EmployeeColumn.store => text(e.storeName, empty: 'No store'),
      EmployeeColumn.phone => text(e.phone),
      EmployeeColumn.email => text(e.email),
      EmployeeColumn.hireDate => text(e.hireDate),
      EmployeeColumn.salary => Text(formatAmount(e.baseSalary, currency)),
      EmployeeColumn.status => Chip(
          visualDensity: VisualDensity.compact,
          label: Text(e.isActive ? 'Active' : (e.status.isEmpty ? '—' : '${e.status[0]}${e.status.substring(1).toLowerCase()}')),
          backgroundColor: (e.isActive ? Colors.green : theme.colorScheme.error).withValues(alpha: 0.12),
          side: BorderSide.none,
        ),
      EmployeeColumn.edit => IconButton(
          key: ValueKey('employee-edit-${e.id}'),
          tooltip: 'Edit ${e.fullName}',
          icon: const Icon(Icons.edit_outlined, size: 20),
          onPressed: () => onEdit(e),
        ),
    };
  }

  @override
  bool get isRowCountApproximate => false;

  @override
  int get rowCount => rows.length;

  @override
  int get selectedRowCount => selected.length;
}
