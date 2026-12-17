import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/format/currency.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/form_page.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'catalog_setup_api.dart';

/// Discounts (CATALOG_DISCOUNTS_VIEW), ported from the POS's `DiscountManagementScreen` as a desktop table: the reusable
/// discounts a cashier applies at the register - names, a fixed amount or a percentage, the status - with a two-column dialog to add or edit
/// one and a delete per row (CATALOG_DISCOUNTS_CREATE / _EDIT / _DELETE).
class DiscountsScreen extends ConsumerStatefulWidget {
  const DiscountsScreen({super.key});

  @override
  ConsumerState<DiscountsScreen> createState() => _DiscountsScreenState();
}

class _DiscountsScreenState extends ConsumerState<DiscountsScreen> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _edit([final Discount? discount]) async {
    final messenger = ScaffoldMessenger.of(context);
    final bool? saved = await showDialog<bool>(context: context, builder: (_) => _DiscountDialog(discount: discount));
    if (saved != true) return;
    ref.invalidate(discountsProvider);
    messenger.showSnackBar(SnackBar(content: Text(discount == null ? 'Discount created' : 'Discount saved')));
  }

  Future<void> _delete(final Discount d) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (c) => HeaderedAlertDialog(
        title: Text('Delete "${d.nameEn}"?'),
        content: const Text('Cashiers can no longer apply it. Sales that already used it keep it.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Keep it')),
          FilledButton(key: const ValueKey('discount-delete-confirm'), onPressed: () => Navigator.of(c).pop(true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await deleteDiscount(ref.read(authServiceProvider), d.id);
      messenger.showSnackBar(SnackBar(content: Text('"${d.nameEn}" deleted')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
    }
    ref.invalidate(discountsProvider);
  }

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<List<Discount>> discounts = ref.watch(discountsProvider);
    final AdminUser? me = ref.watch(currentUserProvider);
    final bool canCreate = CatalogSetupAccess.can(me, 'CATALOG_DISCOUNTS_CREATE');
    final bool canEdit = CatalogSetupAccess.can(me, 'CATALOG_DISCOUNTS_EDIT');
    final bool canDelete = CatalogSetupAccess.can(me, 'CATALOG_DISCOUNTS_DELETE');
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final filters = [
      SizedBox(
        width: 320,
        child: TextField(
          key: const ValueKey('discounts-search'),
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), prefixIcon: Icon(Icons.search), hintText: 'Search discounts...'),
        ),
      ),
    ];
    final actions = [
      if (canCreate) FilledButton.icon(key: const ValueKey('discounts-add'), onPressed: _edit, icon: const Icon(Icons.add), label: const Text('Add discount')),
      IconButton(key: const ValueKey('discounts-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(discountsProvider), icon: const Icon(Icons.refresh)),
    ];
    return discounts.when(
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        actions: actions,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the discounts', body: apiErrorText(e), onRetry: () => ref.invalidate(discountsProvider)),
      ),
      data: (all) {
        final String needle = _search.text.trim().toLowerCase();
        final visible = [
          for (final d in all)
            if (needle.isEmpty || d.nameEn.toLowerCase().contains(needle) || d.nameKm.toLowerCase().contains(needle)) d,
        ]..sort((a, b) => a.nameEn.toLowerCase().compareTo(b.nameEn.toLowerCase()));
        if (visible.isEmpty) return DataView(filters: filters, actions: actions, child: const DataViewMessage(icon: Icons.percent, title: 'No discounts found'));
        return DataView(
          filters: filters,
          actions: actions,
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: DataTable(
              key: const ValueKey('discounts-table'),
              columns: [
                const DataColumn(label: Text('Name (English)')),
                const DataColumn(label: Text('Name (Khmer)')),
                const DataColumn(label: Text('Type')),
                const DataColumn(label: Text('Value'), numeric: true),
                const DataColumn(label: Text('Status')),
                if (canEdit || canDelete) const DataColumn(label: Text('')),
              ],
              rows: [
                for (final d in visible)
                  DataRow(cells: [
                    DataCell(Text(d.nameEn, style: const TextStyle(fontWeight: FontWeight.w600))),
                    DataCell(Text(d.nameKm)),
                    DataCell(Text(d.isPercent ? 'Percentage' : 'Fixed amount')),
                    DataCell(Text(d.isPercent ? '${d.value.toStringAsFixed(d.value == d.value.roundToDouble() ? 0 : 2)}%' : formatAmount(d.value, currency),
                        key: ValueKey('discount-value-${d.id}'))),
                    DataCell(Text(d.active ? 'Active' : 'Inactive')),
                    if (canEdit || canDelete)
                      DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                        if (canEdit)
                          IconButton(key: ValueKey('discount-edit-${d.id}'), tooltip: 'Edit ${d.nameEn}', icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => _edit(d)),
                        if (canDelete)
                          IconButton(key: ValueKey('discount-delete-${d.id}'), tooltip: 'Delete ${d.nameEn}', icon: const Icon(Icons.delete_outline, size: 20), onPressed: () => _delete(d)),
                      ])),
                  ]),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DiscountDialog extends ConsumerStatefulWidget {
  const _DiscountDialog({this.discount});

  final Discount? discount;

  @override
  ConsumerState<_DiscountDialog> createState() => _DiscountDialogState();
}

class _DiscountDialogState extends ConsumerState<_DiscountDialog> {
  late final TextEditingController _en = TextEditingController(text: widget.discount?.nameEn ?? '');
  late final TextEditingController _km = TextEditingController(text: widget.discount?.nameKm ?? '');
  late final TextEditingController _value = TextEditingController(text: widget.discount == null ? '' : '${widget.discount!.value}');
  late String _type = widget.discount?.type ?? 'PERCENT';
  late bool _active = widget.discount?.active ?? true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _en.dispose();
    _km.dispose();
    _value.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final double? value = double.tryParse(_value.text.trim());
    final String? problem = _en.text.trim().isEmpty
        ? 'The English name is required.'
        : (value == null || value <= 0)
            ? 'The value must be above zero.'
            : (_type == 'PERCENT' && value > 100)
                ? 'A percentage cannot be above 100.'
                : null;
    if (problem != null) return setState(() => _error = problem);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await saveDiscount(ref.read(authServiceProvider), widget.discount?.id, {
        'nameEn': _en.text.trim(),
        'nameKm': _km.text.trim(),
        'discountType': _type,
        'discountValue': value,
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
  Widget build(final BuildContext context) => HeaderedAlertDialog(
    closeEnabled: !_busy,
        key: const ValueKey('discount-dialog'),
        title: Text(widget.discount == null ? 'New discount' : 'Edit discount'),
        content: SizedBox(
          width: 600,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FieldGrid(children: [
                TextField(key: const ValueKey('discount-name-en'), controller: _en, decoration: const InputDecoration(labelText: 'Name (English) *', border: OutlineInputBorder())),
                TextField(key: const ValueKey('discount-name-km'), controller: _km, decoration: const InputDecoration(labelText: 'Name (Khmer)', border: OutlineInputBorder())),
                SegmentedButton<String>(
                  key: const ValueKey('discount-type'),
                  segments: const [
                    ButtonSegment(value: 'PERCENT', label: Text('Percentage')),
                    ButtonSegment(value: 'FIXED', label: Text('Fixed amount')),
                  ],
                  selected: {_type},
                  onSelectionChanged: (s) => setState(() => _type = s.first),
                ),
                TextField(
                  key: const ValueKey('discount-value'),
                  controller: _value,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: 'Value *', border: const OutlineInputBorder(), suffixText: _type == 'PERCENT' ? '%' : null),
                ),
                SwitchListTile(key: const ValueKey('discount-active'), title: const Text('Active'), value: _active, onChanged: (v) => setState(() => _active = v)),
              ]),
              if (_error != null) ...[const SizedBox(height: 12), Text(_error!, key: const ValueKey('discount-error'), style: TextStyle(color: Theme.of(context).colorScheme.error))],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(key: const ValueKey('discount-save'), onPressed: _busy ? null : _save, child: const Text('Save')),
        ],
      );
}
