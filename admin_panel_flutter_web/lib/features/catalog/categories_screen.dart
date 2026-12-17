import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/form_page.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'catalog_api.dart';

/// Categories, ported from the POS's `CategoryManagementScreen` as a desktop table: English and Khmer names, the parent category and the
/// status, with a two-column dialog to add or edit one (CATALOG_CATEGORIES_CREATE / _EDIT).
class CategoriesScreen extends ConsumerStatefulWidget {
  const CategoriesScreen({super.key});

  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _edit(final List<Category> all, [final Category? category]) async {
    final messenger = ScaffoldMessenger.of(context);
    final bool? saved = await showDialog<bool>(context: context, builder: (_) => _CategoryDialog(all: all, category: category));
    if (saved == true) messenger.showSnackBar(SnackBar(content: Text(category == null ? 'Category created' : 'Category saved')));
  }

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<List<Category>> categories = ref.watch(categoriesProvider);
    final AdminUser? me = ref.watch(currentUserProvider);
    final bool canCreate = CatalogAccess.can(me, 'CATALOG_CATEGORIES_CREATE');
    final bool canEdit = CatalogAccess.can(me, 'CATALOG_CATEGORIES_EDIT');
    final filters = [
      SizedBox(
        width: 320,
        child: TextField(
          key: const ValueKey('categories-search'),
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), prefixIcon: Icon(Icons.search), hintText: 'Search categories...'),
        ),
      ),
    ];
    return categories.when(
      loading: () => DataView(filters: filters, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the categories', body: apiErrorText(e), onRetry: () => ref.invalidate(categoriesProvider)),
      ),
      data: (all) {
        final String needle = _search.text.trim().toLowerCase();
        final Map<int, String> names = {for (final c in all) c.id: c.nameEn};
        final visible = [
          for (final c in all)
            if (needle.isEmpty || c.nameEn.toLowerCase().contains(needle) || c.nameKm.toLowerCase().contains(needle)) c,
        ]..sort((a, b) => a.nameEn.toLowerCase().compareTo(b.nameEn.toLowerCase()));
        final actions = [
          if (canCreate)
            FilledButton.icon(key: const ValueKey('categories-add'), onPressed: () => _edit(all), icon: const Icon(Icons.add), label: const Text('Add category')),
          IconButton(key: const ValueKey('categories-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(categoriesProvider), icon: const Icon(Icons.refresh)),
        ];
        if (visible.isEmpty) return DataView(filters: filters, actions: actions, child: const DataViewMessage(icon: Icons.category_outlined, title: 'No categories found'));
        return DataView(
          filters: filters,
          actions: actions,
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: DataTable(
              key: const ValueKey('categories-table'),
              columns: [
                const DataColumn(label: Text('Name (English)')),
                const DataColumn(label: Text('Name (Khmer)')),
                const DataColumn(label: Text('Parent')),
                const DataColumn(label: Text('Status')),
                if (canEdit) const DataColumn(label: Text('')),
              ],
              rows: [
                for (final c in visible)
                  DataRow(cells: [
                    DataCell(Text(c.nameEn, style: const TextStyle(fontWeight: FontWeight.w600))),
                    DataCell(Text(c.nameKm)),
                    DataCell(Text(c.parentId == null ? '—' : (names[c.parentId] ?? '#${c.parentId}'))),
                    DataCell(Text(c.active ? 'Active' : 'Inactive')),
                    if (canEdit)
                      DataCell(IconButton(
                        key: ValueKey('category-edit-${c.id}'),
                        tooltip: 'Edit ${c.nameEn}',
                        icon: const Icon(Icons.edit_outlined, size: 20),
                        onPressed: () => _edit(all, c),
                      )),
                  ]),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CategoryDialog extends ConsumerStatefulWidget {
  const _CategoryDialog({required this.all, this.category});

  final List<Category> all;
  final Category? category;

  @override
  ConsumerState<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends ConsumerState<_CategoryDialog> {
  late final TextEditingController _en = TextEditingController(text: widget.category?.nameEn ?? '');
  late final TextEditingController _km = TextEditingController(text: widget.category?.nameKm ?? '');
  late int? _parent = widget.category?.parentId;
  late bool _active = widget.category?.active ?? true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _en.dispose();
    _km.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_en.text.trim().isEmpty || _km.text.trim().isEmpty) {
      setState(() => _error = 'Both names are required.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await saveCategory(ref.read(authServiceProvider), widget.category?.id,
          {'nameEn': _en.text.trim(), 'nameKm': _km.text.trim(), 'parentId': _parent, 'active': _active});
      ref.invalidate(categoriesProvider);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = apiErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(final BuildContext context) => HeaderedAlertDialog(
    closeEnabled: !_busy,
        key: const ValueKey('category-dialog'),
        title: Text(widget.category == null ? 'New category' : 'Edit category'),
        content: SizedBox(
          width: 600,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FieldGrid(children: [
                TextField(key: const ValueKey('category-name-en'), controller: _en, decoration: const InputDecoration(labelText: 'Name (English)', border: OutlineInputBorder())),
                TextField(key: const ValueKey('category-name-km'), controller: _km, decoration: const InputDecoration(labelText: 'Name (Khmer)', border: OutlineInputBorder())),
                DropdownButtonFormField<int?>(
                  key: const ValueKey('category-parent'),
                  initialValue: _parent,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Parent category', border: OutlineInputBorder()),
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('None (top level)')),
                    for (final c in widget.all)
                      if (c.id != widget.category?.id) DropdownMenuItem<int?>(value: c.id, child: Text(c.nameEn)),
                  ],
                  onChanged: (v) => setState(() => _parent = v),
                ),
                SwitchListTile(key: const ValueKey('category-active'), title: const Text('Active'), value: _active, onChanged: (v) => setState(() => _active = v)),
              ]),
              if (_error != null) ...[const SizedBox(height: 12), Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(key: const ValueKey('category-save'), onPressed: _busy ? null : _save, child: const Text('Save')),
        ],
      );
}
