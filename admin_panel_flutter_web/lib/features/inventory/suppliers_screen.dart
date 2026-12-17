import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/session_provider.dart';
import '../../core/format/currency.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/form_page.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'inventory_api.dart';

/// Suppliers, ported from the POS's `SuppliersScreen` as a wide table. The list is the SHARED read - it opens with INV_SUPPLIERS_VIEW,
/// INV_PURCHASES_VIEW (the server also lets report viewers read it) - so whoever buys can look a supplier up; adding or
/// editing one needs INV_SUPPLIERS_MANAGE.
class SuppliersScreen extends ConsumerStatefulWidget {
  const SuppliersScreen({super.key});

  @override
  ConsumerState<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends ConsumerState<SuppliersScreen> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _edit([final Supplier? s]) async {
    final messenger = ScaffoldMessenger.of(context);
    final bool? ok = await showDialog<bool>(context: context, builder: (_) => _SupplierDialog(supplier: s));
    if (ok == true) messenger.showSnackBar(SnackBar(content: Text(s == null ? 'Supplier added' : 'Supplier saved')));
  }

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<List<Supplier>> suppliers = ref.watch(suppliersProvider);
    final bool canManage = InventoryAccess.can(ref.watch(currentUserProvider), 'INV_SUPPLIERS_MANAGE');
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final filters = [
      SizedBox(
        width: 320,
        child: TextField(
          key: const ValueKey('suppliers-search'),
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), prefixIcon: Icon(Icons.search), hintText: 'Search by name, contact or phone...'),
        ),
      ),
    ];
    final actions = [
      if (canManage) FilledButton.icon(key: const ValueKey('suppliers-add'), onPressed: () => _edit(), icon: const Icon(Icons.add_business_outlined), label: const Text('Add supplier')),
      IconButton(key: const ValueKey('suppliers-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(suppliersProvider), icon: const Icon(Icons.refresh)),
    ];
    return suppliers.when(
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        actions: actions,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the suppliers', body: apiErrorText(e), onRetry: () => ref.invalidate(suppliersProvider)),
      ),
      data: (all) {
        final String needle = _search.text.trim().toLowerCase();
        final visible = [
          for (final s in all)
            if (needle.isEmpty || [s.name, s.contactPerson, s.phone, s.email].any((v) => (v ?? '').toLowerCase().contains(needle))) s,
        ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        if (visible.isEmpty) return DataView(filters: filters, actions: actions, child: const DataViewMessage(icon: Icons.local_shipping_outlined, title: 'No suppliers found'));
        return DataView(
          filters: filters,
          actions: actions,
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: DataTable(
              key: const ValueKey('suppliers-table'),
              columns: [
                const DataColumn(label: Text('Supplier')),
                const DataColumn(label: Text('Contact')),
                const DataColumn(label: Text('Phone')),
                const DataColumn(label: Text('Email')),
                const DataColumn(label: Text('Terms')),
                const DataColumn(label: Text('Lead time'), numeric: true),
                const DataColumn(label: Text('Open payable'), numeric: true),
                const DataColumn(label: Text('Last purchase')),
                const DataColumn(label: Text('Status')),
                if (canManage) const DataColumn(label: Text('')),
              ],
              rows: [
                for (final s in visible)
                  DataRow(cells: [
                    DataCell(Text(s.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                    DataCell(Text(s.contactPerson ?? '—')),
                    DataCell(Text(s.phone ?? '—')),
                    DataCell(Text(s.email ?? '—')),
                    DataCell(Text(s.paymentTerms ?? '—')),
                    DataCell(Text(s.leadTimeDays == null ? '—' : '${s.leadTimeDays} d')),
                    DataCell(Text(s.openPayable == null ? '—' : formatAmount(s.openPayable!, currency))),
                    DataCell(Text(s.lastPurchaseDate ?? '—')),
                    DataCell(Text(s.active ? 'Active' : 'Inactive')),
                    if (canManage)
                      DataCell(IconButton(key: ValueKey('supplier-edit-${s.id}'), tooltip: 'Edit ${s.name}', icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => _edit(s))),
                  ]),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SupplierDialog extends ConsumerStatefulWidget {
  const _SupplierDialog({this.supplier});

  final Supplier? supplier;

  @override
  ConsumerState<_SupplierDialog> createState() => _SupplierDialogState();
}

class _SupplierDialogState extends ConsumerState<_SupplierDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.supplier?.name ?? '');
  late final TextEditingController _contact = TextEditingController(text: widget.supplier?.contactPerson ?? '');
  late final TextEditingController _phone = TextEditingController(text: widget.supplier?.phone ?? '');
  late final TextEditingController _email = TextEditingController(text: widget.supplier?.email ?? '');
  late final TextEditingController _terms = TextEditingController(text: widget.supplier?.paymentTerms ?? '');
  late final TextEditingController _lead = TextEditingController(text: widget.supplier?.leadTimeDays?.toString() ?? '');
  late bool _active = widget.supplier?.active ?? true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _contact, _phone, _email, _terms, _lead]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'A name is required.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    String? t(final TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    try {
      await saveSupplier(ref.read(authServiceProvider), widget.supplier?.id, {
        'name': _name.text.trim(),
        'contactPerson': ?t(_contact),
        'phone': ?t(_phone),
        'email': ?t(_email),
        'paymentTerms': ?t(_terms),
        'leadTimeDays': ?int.tryParse(_lead.text.trim()),
        'active': _active,
      });
      ref.invalidate(suppliersProvider);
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
        key: const ValueKey('supplier-dialog'),
        title: Text(widget.supplier == null ? 'New supplier' : 'Edit supplier'),
        content: SizedBox(
          width: 640,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FieldGrid(children: [
              TextField(key: const ValueKey('supplier-name'), controller: _name, decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder())),
              TextField(controller: _contact, decoration: const InputDecoration(labelText: 'Contact person', border: OutlineInputBorder())),
              TextField(controller: _phone, decoration: const InputDecoration(labelText: 'Phone', border: OutlineInputBorder())),
              TextField(controller: _email, decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder())),
              TextField(controller: _terms, decoration: const InputDecoration(labelText: 'Payment terms', border: OutlineInputBorder())),
              TextField(controller: _lead, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Lead time (days)', border: OutlineInputBorder())),
            ]),
            SwitchListTile(title: const Text('Active'), value: _active, onChanged: (v) => setState(() => _active = v)),
            if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ]),
        ),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(key: const ValueKey('supplier-save'), onPressed: _busy ? null : _save, child: const Text('Save')),
        ],
      );
}
