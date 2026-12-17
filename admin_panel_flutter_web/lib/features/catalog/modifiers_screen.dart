import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/format/currency.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/form_page.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'catalog_api.dart';

/// Modifiers, ported from the POS's `ModifierManagement` as a desktop master-detail page: the modifier groups ("Size", "Toppings") on the
/// left, the selected group's options with their price change on the right. Creating, editing and deleting each need their own right
/// (CATALOG_MODIFIERS_CREATE / _EDIT / _DELETE); which items a group applies to is set on the item form.
class ModifiersScreen extends ConsumerStatefulWidget {
  const ModifiersScreen({super.key});

  @override
  ConsumerState<ModifiersScreen> createState() => _ModifiersScreenState();
}

class _ModifiersScreenState extends ConsumerState<ModifiersScreen> {
  int? _selected;

  Future<void> _run(final Future<void> Function(AuthService auth) action, final String done) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action(ref.read(authServiceProvider));
      ref.invalidate(modifierGroupsProvider);
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
    }
  }

  Future<void> _groupDialog([final ModifierGroup? g]) async {
    final Map<String, dynamic>? body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _GroupDialog(group: g));
    if (body == null) return;
    await _run(
      (auth) => g == null
          ? auth.client.post<dynamic>('/api/modifiers/groups', data: body)
          : auth.client.put<dynamic>('/api/modifiers/groups/${g.id}', data: body),
      g == null ? 'Modifier group created' : 'Modifier group saved',
    );
  }

  Future<void> _optionDialog(final ModifierGroup g, [final ModifierOption? o]) async {
    final Map<String, dynamic>? body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _OptionDialog(option: o));
    if (body == null) return;
    await _run(
      (auth) => o == null
          ? auth.client.post<dynamic>('/api/modifiers/groups/${g.id}/options', data: body)
          : auth.client.put<dynamic>('/api/modifiers/options/${o.id}', data: body),
      o == null ? 'Option added' : 'Option saved',
    );
  }

  Future<void> _delete(final String what, final String path) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (c) => HeaderedAlertDialog(
        title: Text('Delete $what?'),
        content: const Text('Items that use it lose it from their next sale on.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('modifier-delete-confirm'),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error),
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) await _run((auth) => auth.client.delete<void>(path), '$what deleted');
  }

  @override
  Widget build(final BuildContext context) {
    final AdminUser? me = ref.watch(currentUserProvider);
    final bool canCreate = CatalogAccess.can(me, 'CATALOG_MODIFIERS_CREATE');
    final bool canEdit = CatalogAccess.can(me, 'CATALOG_MODIFIERS_EDIT');
    final bool canDelete = CatalogAccess.can(me, 'CATALOG_MODIFIERS_DELETE');
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final AsyncValue<List<ModifierGroup>> groups = ref.watch(modifierGroupsProvider);
    final actions = [
      if (canCreate)
        FilledButton.icon(key: const ValueKey('modifiers-add-group'), onPressed: () => _groupDialog(), icon: const Icon(Icons.add), label: const Text('Add group')),
      IconButton(key: const ValueKey('modifiers-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(modifierGroupsProvider), icon: const Icon(Icons.refresh)),
    ];
    return groups.when(
      loading: () => DataView(filters: const [], actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: const [],
        actions: actions,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the modifiers', body: apiErrorText(e), onRetry: () => ref.invalidate(modifierGroupsProvider)),
      ),
      data: (all) {
        if (all.isEmpty) {
          return DataView(filters: const [], actions: actions, child: const DataViewMessage(icon: Icons.tune, title: 'No modifier groups yet'));
        }
        final ModifierGroup group = all.firstWhere((g) => g.id == _selected, orElse: () => all.first);
        final ColorScheme scheme = Theme.of(context).colorScheme;
        return DataView(
          filters: [Text('${all.length} modifier group${all.length == 1 ? '' : 's'}', key: const ValueKey('modifiers-count'))],
          actions: actions,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 360,
                child: Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    for (final g in all)
                      ListTile(
                        key: ValueKey('modifier-group-${g.id}'),
                        selected: g.id == group.id,
                        selectedTileColor: scheme.secondaryContainer,
                        title: Text(g.nameEn, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text([
                          '${g.options.length} option${g.options.length == 1 ? '' : 's'}',
                          if (g.required) 'required',
                          if (g.multiSelect) 'several',
                          if (!g.active) 'inactive',
                        ].join(' · ')),
                        onTap: () => setState(() => _selected = g.id),
                      ),
                  ]),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: FormSection(
                  key: ValueKey('modifier-detail-${group.id}'),
                  title: '${group.nameEn}${group.nameKm.isEmpty ? '' : ' · ${group.nameKm}'}',
                  icon: Icons.tune,
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (canEdit) TextButton.icon(key: const ValueKey('modifier-edit-group'), onPressed: () => _groupDialog(group), icon: const Icon(Icons.edit_outlined), label: const Text('Edit group')),
                    if (canDelete)
                      TextButton.icon(
                        key: const ValueKey('modifier-delete-group'),
                        style: TextButton.styleFrom(foregroundColor: scheme.error),
                        onPressed: () => _delete('the group ${group.nameEn}', '/api/modifiers/groups/${group.id}'),
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Delete'),
                      ),
                    if (canEdit) FilledButton.tonalIcon(
                        key: const ValueKey('modifier-add-option'),
                        // the theme's filled style is for the primary action: this one stays quieter
                        style: FilledButton.styleFrom(
                          backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
                          foregroundColor: Theme.of(context).colorScheme.onSecondaryContainer,
                        ),
                        onPressed: () => _optionDialog(group),
                        icon: const Icon(Icons.add),
                        label: const Text('Add option'),
                      ),
                  ]),
                  child: group.options.isEmpty
                      ? const Text('No options yet.')
                      : DataTable(
                          key: const ValueKey('modifier-options-table'),
                          columns: [
                            const DataColumn(label: Text('Option (English)')),
                            const DataColumn(label: Text('Option (Khmer)')),
                            const DataColumn(label: Text('Price change'), numeric: true),
                            const DataColumn(label: Text('Status')),
                            if (canEdit || canDelete) const DataColumn(label: Text('')),
                          ],
                          rows: [
                            for (final o in group.options)
                              DataRow(cells: [
                                DataCell(Text(o.nameEn)),
                                DataCell(Text(o.nameKm)),
                                DataCell(Text('${o.priceDelta > 0 ? '+' : ''}${formatAmount(o.priceDelta, currency)}')),
                                DataCell(Text(o.active ? 'Active' : 'Inactive')),
                                if (canEdit || canDelete)
                                  DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                                    if (canEdit)
                                      IconButton(key: ValueKey('modifier-option-edit-${o.id}'), tooltip: 'Edit', icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => _optionDialog(group, o)),
                                    if (canDelete)
                                      IconButton(
                                        key: ValueKey('modifier-option-delete-${o.id}'),
                                        tooltip: 'Delete',
                                        icon: const Icon(Icons.delete_outline, size: 20),
                                        onPressed: () => _delete('the option ${o.nameEn}', '/api/modifiers/options/${o.id}'),
                                      ),
                                  ])),
                              ]),
                          ],
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A modifier group's fields; pops the request body.
class _GroupDialog extends StatefulWidget {
  const _GroupDialog({this.group});

  final ModifierGroup? group;

  @override
  State<_GroupDialog> createState() => _GroupDialogState();
}

class _GroupDialogState extends State<_GroupDialog> {
  late final TextEditingController _en = TextEditingController(text: widget.group?.nameEn ?? '');
  late final TextEditingController _km = TextEditingController(text: widget.group?.nameKm ?? '');
  late final TextEditingController _order = TextEditingController(text: '${widget.group?.displayOrder ?? 0}');
  late bool _required = widget.group?.required ?? false;
  late bool _multi = widget.group?.multiSelect ?? false;
  late bool _active = widget.group?.active ?? true;
  String? _error;

  @override
  void dispose() {
    _en.dispose();
    _km.dispose();
    _order.dispose();
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) => HeaderedAlertDialog(
        key: const ValueKey('modifier-group-dialog'),
        title: Text(widget.group == null ? 'New modifier group' : 'Edit modifier group'),
        content: SizedBox(
          width: 600,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FieldGrid(children: [
              TextField(key: const ValueKey('group-name-en'), controller: _en, decoration: const InputDecoration(labelText: 'Name (English)', border: OutlineInputBorder())),
              TextField(key: const ValueKey('group-name-km'), controller: _km, decoration: const InputDecoration(labelText: 'Name (Khmer)', border: OutlineInputBorder())),
              TextField(controller: _order, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Display order', border: OutlineInputBorder())),
              SwitchListTile(key: const ValueKey('group-required'), title: const Text('Required'), value: _required, onChanged: (v) => setState(() => _required = v)),
              SwitchListTile(key: const ValueKey('group-multi'), title: const Text('Several options'), value: _multi, onChanged: (v) => setState(() => _multi = v)),
              SwitchListTile(title: const Text('Active'), value: _active, onChanged: (v) => setState(() => _active = v)),
            ]),
            if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('group-save'),
            onPressed: () {
              if (_en.text.trim().isEmpty || _km.text.trim().isEmpty) {
                setState(() => _error = 'Both names are required.');
                return;
              }
              Navigator.of(context).pop({
                'nameEn': _en.text.trim(),
                'nameKm': _km.text.trim(),
                'required': _required,
                'multiSelect': _multi,
                'active': _active,
                'displayOrder': int.tryParse(_order.text.trim()) ?? 0,
              });
            },
            child: const Text('Save'),
          ),
        ],
      );
}

/// A modifier option's fields; pops the request body.
class _OptionDialog extends StatefulWidget {
  const _OptionDialog({this.option});

  final ModifierOption? option;

  @override
  State<_OptionDialog> createState() => _OptionDialogState();
}

class _OptionDialogState extends State<_OptionDialog> {
  late final TextEditingController _en = TextEditingController(text: widget.option?.nameEn ?? '');
  late final TextEditingController _km = TextEditingController(text: widget.option?.nameKm ?? '');
  late final TextEditingController _price = TextEditingController(text: widget.option == null ? '0' : '${widget.option!.priceDelta}');
  late final TextEditingController _order = TextEditingController(text: '${widget.option?.displayOrder ?? 0}');
  late bool _active = widget.option?.active ?? true;
  String? _error;

  @override
  void dispose() {
    for (final c in [_en, _km, _price, _order]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) => HeaderedAlertDialog(
        key: const ValueKey('modifier-option-dialog'),
        title: Text(widget.option == null ? 'New option' : 'Edit option'),
        content: SizedBox(
          width: 600,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FieldGrid(children: [
              TextField(key: const ValueKey('option-name-en'), controller: _en, decoration: const InputDecoration(labelText: 'Name (English)', border: OutlineInputBorder())),
              TextField(key: const ValueKey('option-name-km'), controller: _km, decoration: const InputDecoration(labelText: 'Name (Khmer)', border: OutlineInputBorder())),
              TextField(
                key: const ValueKey('option-price'),
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                decoration: const InputDecoration(labelText: 'Price change', border: OutlineInputBorder()),
              ),
              TextField(controller: _order, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Display order', border: OutlineInputBorder())),
              SwitchListTile(title: const Text('Active'), value: _active, onChanged: (v) => setState(() => _active = v)),
            ]),
            if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('option-save'),
            onPressed: () {
              final double? price = double.tryParse(_price.text.trim());
              if (_en.text.trim().isEmpty || _km.text.trim().isEmpty || price == null) {
                setState(() => _error = 'Both names and a price change (0 is fine) are required.');
                return;
              }
              Navigator.of(context).pop({
                'nameEn': _en.text.trim(),
                'nameKm': _km.text.trim(),
                'priceDelta': price,
                'active': _active,
                'displayOrder': int.tryParse(_order.text.trim()) ?? 0,
              });
            },
            child: const Text('Save'),
          ),
        ],
      );
}
