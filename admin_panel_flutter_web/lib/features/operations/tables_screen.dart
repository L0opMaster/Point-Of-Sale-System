import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';
import '../../core/widgets/data_view.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../reports/report_widgets.dart';
import 'dining_operations_api.dart';

/// Dining tables management: list, filter, create/edit, delete, and generate/regenerate QR ordering tokens.
class TablesScreen extends ConsumerStatefulWidget {
  const TablesScreen({super.key});

  @override
  ConsumerState<TablesScreen> createState() => _TablesScreenState();
}

class _TablesScreenState extends ConsumerState<TablesScreen> {
  final TextEditingController _search = TextEditingController();
  String _searchText = '';
  String? _status;
  bool? _isActive;
  int _page = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  TablesQuery get _query => (
        search: _searchText,
        status: _status,
        section: null,
        isActive: _isActive,
        page: _page,
      );

  void _refresh() => ref.invalidate(diningTablesProvider(_query));

  Future<void> _openForm([final DiningTable? existing]) async {
    final storeSel = ref.read(storeSelectionProvider);
    final bool? saved = await showDialog<bool>(
      context: context,
      builder: (_) => _TableFormDialog(
        auth: ref.read(authServiceProvider),
        existing: existing,
        storeId: storeSel.allStores ? null : storeSel.storeId,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(existing == null ? 'Table created.' : 'Table updated.')),
      );
    }
  }

  Future<void> _confirmDelete(final DiningTable table) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Table'),
        content: Text('Delete table "${table.tableNumber}"? This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('table-delete-confirm'),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await deleteDiningTable(ref.read(authServiceProvider), table.id);
      if (!mounted) return;
      _refresh();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Table ${table.tableNumber} deleted.')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    }
  }

  Future<void> _handleQr(final DiningTable table, {required final bool regenerate}) async {
    try {
      final String token = await generateTableQrToken(ref.read(authServiceProvider), table.id, regenerate: regenerate);
      if (!mounted) return;
      _refresh();
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('QR Token — ${table.tableNumber}'),
          content: SelectableText(token.isEmpty ? '(No token returned)' : token, key: const ValueKey('table-qr-token-value')),
          actions: [
            if (token.isNotEmpty)
              TextButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: token));
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('QR token copied.')));
                },
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('Copy'),
              ),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    }
  }

  @override
  Widget build(final BuildContext context) {
    ref.listen<StoreSelection>(storeSelectionProvider, (prev, next) {
      if (prev != next && _page != 0) {
        setState(() => _page = 0);
      }
    });
    final AdminUser? user = ref.watch(currentUserProvider);
    final bool qrMenuEnabled = user?.hasModule(ModuleKeys.qrMenu) ?? true;
    final bool canEdit = user?.can('DINING_TABLES_EDIT') ?? false;
    final bool canDelete = user?.can('DINING_TABLES_DELETE') ?? false;
    final bool canQr = qrMenuEnabled && (user?.can('DINING_TABLES_QR') ?? false);
    final bool canRegenQr = qrMenuEnabled && (user?.can('DINING_TABLES_QR_REGENERATE') ?? false);

    final AsyncValue<DiningTablePage> async = ref.watch(diningTablesProvider(_query));
    return DataView(
      filters: [
        SizedBox(
          width: 220,
          child: TextField(
            controller: _search,
            decoration: InputDecoration(
              hintText: 'Search table or section…',
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: _searchText.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close, size: 16),
                      onPressed: () {
                        _search.clear();
                        setState(() {
                          _searchText = '';
                          _page = 0;
                        });
                      },
                    ),
            ),
            onSubmitted: (v) => setState(() {
              _searchText = v;
              _page = 0;
            }),
          ),
        ),
        DropdownButton<String?>(
          value: _status,
          hint: const Text('All statuses'),
          items: const [
            DropdownMenuItem(value: null, child: Text('All statuses')),
            DropdownMenuItem(value: 'AVAILABLE', child: Text('Available')),
            DropdownMenuItem(value: 'OCCUPIED', child: Text('Occupied')),
            DropdownMenuItem(value: 'RESERVED', child: Text('Reserved')),
            DropdownMenuItem(value: 'CLEANING', child: Text('Cleaning')),
          ],
          onChanged: (v) => setState(() {
            _status = v;
            _page = 0;
          }),
        ),
        DropdownButton<bool?>(
          value: _isActive,
          hint: const Text('Active & Inactive'),
          items: const [
            DropdownMenuItem(value: null, child: Text('All')),
            DropdownMenuItem(value: true, child: Text('Active only')),
            DropdownMenuItem(value: false, child: Text('Inactive only')),
          ],
          onChanged: (v) => setState(() {
            _isActive = v;
            _page = 0;
          }),
        ),
        Chip(avatar: const Icon(Icons.store_outlined, size: 18), label: Text(reportScopeLabel(ref))),
      ],
      actions: [
        if (canEdit)
          FilledButton.icon(
            key: const ValueKey('table-add-button'),
            onPressed: () => _openForm(),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add Table'),
          ),
        IconButton(tooltip: 'Refresh', onPressed: _refresh, icon: const Icon(Icons.refresh)),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(
          icon: Icons.cloud_off_outlined,
          title: 'Could not load tables',
          body: apiErrorText(e),
          onRetry: _refresh,
        ),
        data: (p) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ReportCard(
              title: 'Tables (${p.totalElements})',
              child: p.rows.isEmpty
                  ? const ReportEmpty('No dining tables match the current filters.')
                  : DataTable(
                      key: const ValueKey('tables-data-table'),
                      columns: [
                        const DataColumn(label: Text('Table')),
                        const DataColumn(label: Text('Section')),
                        const DataColumn(label: Text('Capacity'), numeric: true),
                        const DataColumn(label: Text('Status')),
                        const DataColumn(label: Text('Store')),
                        if (qrMenuEnabled) const DataColumn(label: Text('QR Token')),
                        const DataColumn(label: Text('Actions')),
                      ],
                      rows: [
                        for (final t in p.rows)
                          DataRow(cells: [
                            DataCell(Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(t.tableNumber, style: const TextStyle(fontWeight: FontWeight.w600)),
                                if ((t.displayName ?? '').isNotEmpty)
                                  Text(t.displayName!, style: Theme.of(context).textTheme.bodySmall),
                              ],
                            )),
                            DataCell(Text(t.section ?? '—')),
                            DataCell(Text('${t.capacity}')),
                            DataCell(Chip(
                              label: Text(t.isActive ? t.status : 'INACTIVE'),
                              visualDensity: VisualDensity.compact,
                            )),
                            DataCell(Text(t.storeName ?? '—')),
                            if (qrMenuEnabled)
                              DataCell(Text(t.qrToken == null || t.qrToken!.isEmpty ? 'Not generated' : t.qrToken!)),
                            DataCell(Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (canQr && (t.qrToken == null || t.qrToken!.isEmpty))
                                  IconButton(
                                    key: ValueKey('table-qr-gen-${t.id}'),
                                    tooltip: 'Generate QR token',
                                    icon: const Icon(Icons.qr_code_2),
                                    onPressed: () => _handleQr(t, regenerate: false),
                                  ),
                                if (canRegenQr && t.qrToken != null && t.qrToken!.isNotEmpty)
                                  IconButton(
                                    key: ValueKey('table-qr-regen-${t.id}'),
                                    tooltip: 'Regenerate QR token',
                                    icon: const Icon(Icons.refresh),
                                    onPressed: () => _handleQr(t, regenerate: true),
                                  ),
                                if (canEdit)
                                  IconButton(
                                    key: ValueKey('table-edit-${t.id}'),
                                    tooltip: 'Edit table',
                                    icon: const Icon(Icons.edit_outlined),
                                    onPressed: () => _openForm(t),
                                  ),
                                if (canDelete)
                                  IconButton(
                                    key: ValueKey('table-delete-${t.id}'),
                                    tooltip: 'Delete table',
                                    icon: const Icon(Icons.delete_outline),
                                    onPressed: () => _confirmDelete(t),
                                  ),
                              ],
                            )),
                          ]),
                      ],
                    ),
            ),
            if (p.totalPages > 1 || _page > 0)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text('Page ${p.page + 1} of ${p.totalPages}'),
                    IconButton(
                      onPressed: _page > 0 ? () => setState(() => _page -= 1) : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    IconButton(
                      onPressed: _page + 1 < p.totalPages ? () => setState(() => _page += 1) : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TableFormDialog extends StatefulWidget {
  const _TableFormDialog({required this.auth, this.existing, this.storeId});

  final AuthService auth;
  final DiningTable? existing;
  final int? storeId;

  @override
  State<_TableFormDialog> createState() => _TableFormDialogState();
}

class _TableFormDialogState extends State<_TableFormDialog> {
  late final TextEditingController _numberCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _capCtrl;
  late final TextEditingController _sectionCtrl;
  late final TextEditingController _notesCtrl;
  late String _status;
  late bool _isActive;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _numberCtrl = TextEditingController(text: widget.existing?.tableNumber ?? '');
    _nameCtrl = TextEditingController(text: widget.existing?.displayName ?? '');
    _capCtrl = TextEditingController(text: '${widget.existing?.capacity ?? 4}');
    _sectionCtrl = TextEditingController(text: widget.existing?.section ?? '');
    _notesCtrl = TextEditingController(text: widget.existing?.notes ?? '');
    _status = widget.existing?.status ?? 'AVAILABLE';
    _isActive = widget.existing?.isActive ?? true;
  }

  @override
  void dispose() {
    _numberCtrl.dispose();
    _nameCtrl.dispose();
    _capCtrl.dispose();
    _sectionCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final int? cap = int.tryParse(_capCtrl.text.trim());
    if (_numberCtrl.text.trim().isEmpty || cap == null || cap <= 0) {
      setState(() => _error = 'Enter a valid table number and positive capacity.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await saveDiningTable(
        widget.auth,
        widget.existing?.id,
        tableNumber: _numberCtrl.text,
        displayName: _nameCtrl.text,
        capacity: cap,
        section: _sectionCtrl.text,
        notes: _notesCtrl.text,
        status: widget.existing != null ? _status : null,
        isActive: widget.existing != null ? _isActive : null,
        storeId: widget.storeId,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = apiErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(final BuildContext context) => AlertDialog(
        title: Text(widget.existing == null ? 'Add Table' : 'Edit Table ${widget.existing!.tableNumber}'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  key: const ValueKey('table-number-field'),
                  controller: _numberCtrl,
                  decoration: const InputDecoration(labelText: 'Table Number *', hintText: 'e.g. T-01'),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('table-name-field'),
                  controller: _nameCtrl,
                  decoration: const InputDecoration(labelText: 'Display Name', hintText: 'e.g. Window Booth 1'),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('table-capacity-field'),
                        controller: _capCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Capacity *'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('table-section-field'),
                        controller: _sectionCtrl,
                        decoration: const InputDecoration(labelText: 'Section', hintText: 'e.g. Patio'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(controller: _notesCtrl, decoration: const InputDecoration(labelText: 'Notes'), maxLines: 2),
                if (widget.existing != null) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: const ['AVAILABLE', 'OCCUPIED', 'RESERVED', 'CLEANING'].contains(_status) ? _status : 'AVAILABLE',
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: const [
                      DropdownMenuItem(value: 'AVAILABLE', child: Text('Available')),
                      DropdownMenuItem(value: 'OCCUPIED', child: Text('Occupied')),
                      DropdownMenuItem(value: 'RESERVED', child: Text('Reserved')),
                      DropdownMenuItem(value: 'CLEANING', child: Text('Cleaning')),
                    ],
                    onChanged: (v) => setState(() => _status = v ?? 'AVAILABLE'),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Active'),
                    value: _isActive,
                    onChanged: (v) => setState(() => _isActive = v),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: _saving ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('table-save-button'),
            onPressed: _saving ? null : _submit,
            child: Text(_saving ? 'Saving…' : 'Save'),
          ),
        ],
      );
}
