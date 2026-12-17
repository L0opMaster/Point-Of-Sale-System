import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/data_view.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../shell/nav_state.dart';
import 'access_api.dart';

/// The Role Audit History (ROLES_AUDIT_VIEW), ported from the POS's `RoleAuditScreen` as a desktop table: who changed which role's
/// permissions, created a role, or changed a user's role or extra permissions - when, and why. Newest first; searchable, filterable by
/// action, and the number of lines to read is the user's (the server reads at most 1000).
class RoleAuditScreen extends ConsumerStatefulWidget {
  const RoleAuditScreen({super.key});

  @override
  ConsumerState<RoleAuditScreen> createState() => _RoleAuditScreenState();
}

class _RoleAuditScreenState extends ConsumerState<RoleAuditScreen> {
  final TextEditingController _search = TextEditingController();
  String? _action;
  int _limit = 200;
  static const List<int> _limits = [200, 500, 1000];
  static const List<int> _pageSizes = [20, 50, 100];
  int _rowsPerPage = _pageSizes.first;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static String _when(final DateTime? d) => d == null
      ? '—'
      : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
          '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  Widget _dropdown<T>(final String key, final double width, final T value, final List<DropdownMenuItem<T>> items, final ValueChanged<T?> onChanged) =>
      SizedBox(
        width: width,
        child: InputDecorator(
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 4)),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(key: ValueKey(key), isDense: true, isExpanded: true, value: value, items: items, onChanged: onChanged),
          ),
        ),
      );

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<List<RoleAuditEntry>> entries = ref.watch(roleAuditProvider(_limit));
    final filters = <Widget>[
      TextButton.icon(
        key: const ValueKey('audit-back'),
        onPressed: () => ref.read(currentRouteProvider.notifier).state = 'accessRole',
        icon: const Icon(Icons.arrow_back),
        label: const Text('Roles'),
      ),
      SizedBox(
        width: 340,
        child: TextField(
          key: const ValueKey('audit-search'),
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            isDense: true,
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.search),
            hintText: 'Role, permission, user, who or why...',
          ),
        ),
      ),
      _dropdown<String>('audit-action', 220, _action ?? '', [
        const DropdownMenuItem(value: '', child: Text('Every action')),
        for (final a in RoleAuditEntry.actions) DropdownMenuItem(value: a, child: Text(a)),
      ], (v) => setState(() => _action = (v == null || v.isEmpty) ? null : v)),
      _dropdown<int>('audit-limit', 180, _limit, [
        for (final n in _limits) DropdownMenuItem(value: n, child: Text('Newest $n')),
      ], (v) => setState(() => _limit = v ?? _limit)),
    ];
    final actions = [
      IconButton(key: const ValueKey('audit-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(roleAuditProvider(_limit)), icon: const Icon(Icons.refresh)),
    ];

    return entries.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        actions: actions,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the audit', body: apiErrorText(e), onRetry: () => ref.invalidate(roleAuditProvider(_limit))),
      ),
      data: (all) {
        final String needle = _search.text.trim().toLowerCase();
        final List<RoleAuditEntry> visible = [
          for (final e in all)
            if ((_action == null || e.action == _action) &&
                (needle.isEmpty ||
                    [e.roleName, e.permission, e.userEmail, e.changedBy, e.reason, e.action]
                        .any((v) => (v ?? '').toLowerCase().contains(needle))))
              e,
        ];
        if (visible.isEmpty) {
          return DataView(
            filters: filters,
            actions: actions,
            child: DataViewMessage(
              key: const ValueKey('role-audit-empty'),
              icon: Icons.history,
              title: all.isEmpty ? 'No role changes recorded yet' : 'No line matches',
            ),
          );
        }
        return DataView(
          filters: filters,
          actions: actions,
          child: PaginatedDataTable(
            key: const ValueKey('audit-table'),
            header: Text('${visible.length} of ${all.length} changes', key: const ValueKey('audit-count')),
            rowsPerPage: visible.length <= _pageSizes.first ? visible.length : _rowsPerPage,
            availableRowsPerPage: _pageSizes,
            onRowsPerPageChanged: visible.length <= _pageSizes.first ? null : (v) => setState(() => _rowsPerPage = v ?? _rowsPerPage),
            showFirstLastButtons: true,
            columns: const [
              DataColumn(label: Text('When')),
              DataColumn(label: Text('Action')),
              DataColumn(label: Text('Change')),
              DataColumn(label: Text('Role')),
              DataColumn(label: Text('Permission')),
              DataColumn(label: Text('User')),
              DataColumn(label: Text('Changed by')),
              DataColumn(label: Text('Reason')),
            ],
            source: _AuditSource(visible, Theme.of(context).colorScheme),
          ),
        );
      },
    );
  }
}

class _AuditSource extends DataTableSource {
  _AuditSource(this.rows, this.scheme);

  final List<RoleAuditEntry> rows;
  final ColorScheme scheme;

  @override
  DataRow? getRow(final int index) {
    if (index >= rows.length) return null;
    final RoleAuditEntry e = rows[index];
    final Color color = e.isGrant ? Colors.green.shade700 : scheme.error;
    Widget text(final String? v) => Text((v ?? '').isEmpty ? '—' : v!, overflow: TextOverflow.ellipsis);
    return DataRow.byIndex(
      index: index,
      cells: [
        DataCell(Text(_RoleAuditScreenState._when(e.createdAt))),
        DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(e.isGrant ? Icons.add_circle_outline : Icons.remove_circle_outline, size: 18, color: color),
          const SizedBox(width: 6),
          Text(e.action, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
        ])),
        DataCell(ConstrainedBox(constraints: const BoxConstraints(maxWidth: 360), child: text(e.summary))),
        DataCell(text(e.roleName)),
        DataCell(text(e.permission)),
        DataCell(text(e.userEmail)),
        DataCell(text(e.changedBy)),
        DataCell(ConstrainedBox(constraints: const BoxConstraints(maxWidth: 260), child: text(e.reason))),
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
