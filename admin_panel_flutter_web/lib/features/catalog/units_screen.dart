import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/form_page.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'catalog_api.dart' show unitsProvider;
import 'catalog_setup_api.dart';

String _n(final double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';

/// Units (CATALOG_UNITS_VIEW), ported from the POS's `UnitManagementScreen` as a desktop table: code, names, symbol, group, what it converts
/// to, whether it takes fractions, how many items use it and its status - with a two-column dialog to add or edit one
/// (CATALOG_UNITS_CREATE / CATALOG_UNITS_EDIT) and an active switch per row (CATALOG_UNITS_EDIT).
class UnitsScreen extends ConsumerStatefulWidget {
  const UnitsScreen({super.key});

  @override
  ConsumerState<UnitsScreen> createState() => _UnitsScreenState();
}

class _UnitsScreenState extends ConsumerState<UnitsScreen> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _refresh() {
    ref.invalidate(unitDefsProvider);
    ref.invalidate(unitsProvider); // the item form's unit pickers
  }

  Future<void> _edit(final List<UnitDef> all, [final UnitDef? unit]) async {
    final messenger = ScaffoldMessenger.of(context);
    final bool? saved = await showDialog<bool>(context: context, builder: (_) => _UnitDialog(all: all, unit: unit));
    if (saved != true) return;
    _refresh();
    messenger.showSnackBar(SnackBar(content: Text(unit == null ? 'Unit created' : 'Unit saved')));
  }

  Future<void> _toggle(final UnitDef u, final bool active) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await setUnitActive(ref.read(authServiceProvider), u.id, active);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
    }
    _refresh();
  }

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<List<UnitDef>> units = ref.watch(unitDefsProvider);
    final AdminUser? me = ref.watch(currentUserProvider);
    final bool canCreate = me?.can('CATALOG_UNITS_CREATE') ?? false;
    final bool canEdit = me?.can('CATALOG_UNITS_EDIT') ?? false;
    final filters = [
      SizedBox(
        width: 320,
        child: TextField(
          key: const ValueKey('units-search'),
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), prefixIcon: Icon(Icons.search), hintText: 'Code, name or group...'),
        ),
      ),
    ];
    return units.when(
      loading: () => DataView(filters: filters, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the units', body: apiErrorText(e), onRetry: _refresh),
      ),
      data: (all) {
        final String needle = _search.text.trim().toLowerCase();
        final visible = [
          for (final u in all)
            if (needle.isEmpty || [u.code, u.nameEn, u.nameKm, u.group].any((v) => v.toLowerCase().contains(needle))) u,
        ]..sort((a, b) => a.group == b.group ? a.code.compareTo(b.code) : a.group.compareTo(b.group));
        final actions = [
          if (canCreate) FilledButton.icon(key: const ValueKey('units-add'), onPressed: () => _edit(all), icon: const Icon(Icons.add), label: const Text('Add unit')),
          IconButton(key: const ValueKey('units-refresh'), tooltip: 'Refresh', onPressed: _refresh, icon: const Icon(Icons.refresh)),
        ];
        if (visible.isEmpty) return DataView(filters: filters, actions: actions, child: const DataViewMessage(icon: Icons.straighten, title: 'No units found'));
        return DataView(
          filters: filters,
          actions: actions,
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                key: const ValueKey('units-table'),
                columns: [
                  const DataColumn(label: Text('Code')),
                  const DataColumn(label: Text('Name (English)')),
                  const DataColumn(label: Text('Name (Khmer)')),
                  const DataColumn(label: Text('Symbol')),
                  const DataColumn(label: Text('Group')),
                  const DataColumn(label: Text('Converts to')),
                  const DataColumn(label: Text('Fractions')),
                  const DataColumn(label: Text('Used by'), numeric: true),
                  const DataColumn(label: Text('Active')),
                  if (canEdit) const DataColumn(label: Text('')),
                ],
                rows: [
                  for (final u in visible)
                    DataRow(cells: [
                      DataCell(Text(u.code, style: const TextStyle(fontWeight: FontWeight.w600))),
                      DataCell(Text(u.nameEn)),
                      DataCell(Text(u.nameKm)),
                      DataCell(Text(u.symbol)),
                      DataCell(Text(u.group)),
                      DataCell(Text(u.baseUnit ? 'Base unit' : '1 ${u.symbol} = ${_n(u.conversionFactor)} ${u.baseUnitCode ?? u.group}')),
                      DataCell(Text(u.allowsFraction ? 'Yes' : 'Whole only')),
                      DataCell(Text('${u.usageCount}')),
                      DataCell(Switch(key: ValueKey('unit-active-${u.id}'), value: u.active, onChanged: canEdit ? (v) => _toggle(u, v) : null)),
                      if (canEdit)
                        DataCell(IconButton(
                          key: ValueKey('unit-edit-${u.id}'),
                          tooltip: 'Edit ${u.code}',
                          icon: const Icon(Icons.edit_outlined, size: 20),
                          onPressed: () => _edit(all, u),
                        )),
                    ]),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _UnitDialog extends ConsumerStatefulWidget {
  const _UnitDialog({required this.all, this.unit});

  final List<UnitDef> all;
  final UnitDef? unit;

  @override
  ConsumerState<_UnitDialog> createState() => _UnitDialogState();
}

class _UnitDialogState extends ConsumerState<_UnitDialog> {
  late final TextEditingController _code = TextEditingController(text: widget.unit?.code ?? '');
  late final TextEditingController _en = TextEditingController(text: widget.unit?.nameEn ?? '');
  late final TextEditingController _km = TextEditingController(text: widget.unit?.nameKm ?? '');
  late final TextEditingController _symbol = TextEditingController(text: widget.unit?.symbol ?? '');
  late final TextEditingController _group = TextEditingController(text: widget.unit?.group ?? '');
  late final TextEditingController _factor = TextEditingController(text: _n(widget.unit?.conversionFactor ?? 1));
  late bool _base = widget.unit?.baseUnit ?? true;
  late int? _baseId = widget.unit?.baseUnitId;
  late bool _fraction = widget.unit?.allowsFraction ?? true;
  late bool _active = widget.unit?.active ?? true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_code, _en, _km, _symbol, _group, _factor]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The units this one may convert to: the other units of its group.
  List<UnitDef> get _candidates => [
        for (final u in widget.all)
          if (u.group == _group.text.trim() && u.id != widget.unit?.id) u,
      ];

  Future<void> _save() async {
    final double? factor = double.tryParse(_factor.text.trim());
    final String? problem = [_code, _en, _symbol, _group].any((c) => c.text.trim().isEmpty)
        ? 'Code, English name, symbol and group are required.'
        : (!_base && !_candidates.any((u) => u.id == _baseId))
            ? 'Choose the base unit this unit converts to.'
            : (!_base && (factor == null || factor <= 0))
                ? 'The conversion factor must be above zero.'
                : null;
    if (problem != null) return setState(() => _error = problem);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await saveUnit(ref.read(authServiceProvider), widget.unit?.id, {
        'code': _code.text.trim(),
        'name': _en.text.trim(),
        'nameEn': _en.text.trim(),
        // the server needs a Khmer name: the English one stands in until someone writes it (the POS does the same)
        'nameKm': _km.text.trim().isEmpty ? _en.text.trim() : _km.text.trim(),
        'symbol': _symbol.text.trim(),
        'baseUnitGroup': _group.text.trim(),
        'baseUnit': _base,
        'baseUnitId': _base ? null : _baseId,
        'conversionFactor': _base ? 1 : factor,
        'allowsFraction': _fraction,
        'active': _active,
      });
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
  Widget build(final BuildContext context) {
    final List<UnitDef> candidates = _candidates;
    InputDecoration deco(final String label) => InputDecoration(labelText: label, border: const OutlineInputBorder());
    return HeaderedAlertDialog(
      closeEnabled: !_busy,
      key: const ValueKey('unit-dialog'),
      title: Text(widget.unit == null ? 'New unit' : 'Edit unit ${widget.unit!.code}'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FieldGrid(children: [
                TextField(key: const ValueKey('unit-code'), controller: _code, decoration: deco('Code *')),
                TextField(key: const ValueKey('unit-symbol'), controller: _symbol, decoration: deco('Symbol *')),
                TextField(key: const ValueKey('unit-name-en'), controller: _en, decoration: deco('Name (English) *')),
                TextField(key: const ValueKey('unit-name-km'), controller: _km, decoration: deco('Name (Khmer)')),
                TextField(
                  key: const ValueKey('unit-group'),
                  controller: _group,
                  onChanged: (_) => setState(() {}),
                  decoration: deco('Group * (WEIGHT, VOLUME, COUNT...)'),
                ),
                SwitchListTile(key: const ValueKey('unit-base'), title: const Text('Base unit of its group'), value: _base, onChanged: (v) => setState(() => _base = v)),
                if (!_base)
                  DropdownButtonFormField<int>(
                    key: ValueKey('unit-base-id-${_group.text.trim()}'),
                    initialValue: candidates.any((u) => u.id == _baseId) ? _baseId : null,
                    isExpanded: true,
                    hint: Text(candidates.isEmpty ? 'No other unit in this group' : 'Choose a unit'),
                    decoration: deco('Converts to *'),
                    items: [for (final u in candidates) DropdownMenuItem(value: u.id, child: Text('${u.code} · ${u.nameEn}'))],
                    onChanged: (v) => setState(() => _baseId = v),
                  ),
                if (!_base)
                  TextField(
                    key: const ValueKey('unit-factor'),
                    controller: _factor,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: deco('1 of this unit = how many of the base *'),
                  ),
                SwitchListTile(key: const ValueKey('unit-fraction'), title: const Text('Allows fractions (e.g. 0.5)'), value: _fraction, onChanged: (v) => setState(() => _fraction = v)),
                SwitchListTile(key: const ValueKey('unit-active'), title: const Text('Active'), value: _active, onChanged: (v) => setState(() => _active = v)),
              ]),
              if (_error != null) ...[const SizedBox(height: 12), Text(_error!, key: const ValueKey('unit-error'), style: TextStyle(color: Theme.of(context).colorScheme.error))],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        FilledButton(key: const ValueKey('unit-save'), onPressed: _busy ? null : _save, child: const Text('Save')),
      ],
    );
  }
}
