import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/form_page.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../reports/report_widgets.dart' show ReportEmpty, reportScopeLabel;
import 'operations_api.dart';

/// Stores & Registers (`SHIFTS_REGISTERS_VIEW`), ported from the POS for the Back Office:
/// - **Stores** (name, Store Type `RESTAURANT` / `CAFE` / `MINIMART`, address, phone; create/edit requires `STORE_MANAGE`).
/// - **Registers** (cash drawers per store; create/edit requires `SHIFTS_REGISTERS_MANAGE`; force-unbind requires `DEVICE_TERMINATE` / `_ALL`).
class StoresRegistersScreen extends ConsumerWidget {
  const StoresRegistersScreen({super.key});

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final AdminUser? me = ref.watch(currentUserProvider);
    final bool branchesEnabled = me?.hasModule(ModuleKeys.selfServiceBranches) ?? true;
    final bool terminalsEnabled = me?.hasModule(ModuleKeys.selfServiceTerminals) ?? true;
    final bool canManageStores = branchesEnabled && (me?.can('STORE_MANAGE') ?? false);
    final bool canManageRegisters = terminalsEnabled && (me?.can('SHIFTS_REGISTERS_MANAGE') ?? false);
    final bool canUnbind = terminalsEnabled && (me?.canAny(const ['DEVICE_TERMINATE', 'DEVICE_TERMINATE_ALL']) ?? false);

    final AsyncValue<List<AdminStore>> stores = ref.watch(adminStoresProvider);
    final AsyncValue<List<AdminRegister>>? registers = terminalsEnabled ? ref.watch(adminRegistersProvider) : null;

    void refreshAll() {
      ref
        ..invalidate(adminStoresProvider)
        ..invalidate(adminRegistersProvider)
        ..invalidate(adminDevicesProvider)
        ..invalidate(myStoresProvider);
    }

    Future<void> openStoreDialog([final AdminStore? store]) async {
      final messenger = ScaffoldMessenger.of(context);
      final bool? ok = await showDialog<bool>(context: context, builder: (_) => _StoreDialog(store: store));
      if (!context.mounted) return;
      if (ok == true) {
        refreshAll();
        messenger.showSnackBar(SnackBar(content: Text(store == null ? 'Store created' : 'Store updated')));
      }
    }

    Future<void> openRegisterDialog(final List<AdminStore> storeList, [final AdminRegister? reg]) async {
      final messenger = ScaffoldMessenger.of(context);
      final int? selectedStoreId = ref.read(storeSelectionProvider).storeId;
      final bool? ok = await showDialog<bool>(
        context: context,
        builder: (_) => _RegisterDialog(stores: storeList, register: reg, initialStoreId: selectedStoreId),
      );
      if (!context.mounted) return;
      if (ok == true) {
        ref.invalidate(adminRegistersProvider);
        messenger.showSnackBar(SnackBar(content: Text(reg == null ? 'Register created' : 'Register updated')));
      }
    }

    Future<void> toggleRegisterActive(final AdminRegister r, final bool active) async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        await updateRegister(ref.read(authServiceProvider), r.id, active: active);
        if (!context.mounted) return;
        ref.invalidate(adminRegistersProvider);
      } catch (e) {
        if (!context.mounted) return;
        messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    }

    Future<void> unbindRegister(final AdminRegister r) async {
      final messenger = ScaffoldMessenger.of(context);
      final bool? confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => HeaderedAlertDialog(
          key: const ValueKey('register-unbind-confirm'),
          title: Text('Force-unbind ${r.code}?'),
          content: Text('Any POS device currently bound to ${r.name} (${r.code}) will be released. Refused while a shift is active.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancel')),
            FilledButton(
              key: const ValueKey('register-unbind-go'),
              style: FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error),
              onPressed: () => Navigator.of(c).pop(true),
              child: const Text('Force unbind'),
            ),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
      try {
        await forceUnbindRegister(ref.read(authServiceProvider), r.id);
        if (!context.mounted) return;
        ref
          ..invalidate(adminRegistersProvider)
          ..invalidate(adminDevicesProvider);
        messenger.showSnackBar(SnackBar(content: Text('Register ${r.code} unbound')));
      } catch (e) {
        if (!context.mounted) return;
        messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    }

    Future<void> confirmDeleteRegister(final AdminRegister r) async {
      final messenger = ScaffoldMessenger.of(context);
      final bool? confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => HeaderedAlertDialog(
          key: const ValueKey('register-delete-confirm'),
          title: Text('Delete register ${r.code}?'),
          content: Text('Delete ${r.name} (${r.code})? Any bound device will be detached. Registers with past shifts must be deactivated instead.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancel')),
            FilledButton(
              key: const ValueKey('register-delete-go'),
              style: FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error),
              onPressed: () => Navigator.of(c).pop(true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
      try {
        await deleteRegister(ref.read(authServiceProvider), r.id);
        if (!context.mounted) return;
        ref
          ..invalidate(adminRegistersProvider)
          ..invalidate(adminDevicesProvider);
        messenger.showSnackBar(SnackBar(content: Text('Register ${r.code} deleted')));
      } catch (e) {
        if (!context.mounted) return;
        messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    }

    final filters = <Widget>[
      Chip(key: const ValueKey('stores-scope'), avatar: const Icon(Icons.store_outlined, size: 18), label: Text(reportScopeLabel(ref))),
    ];
    final actions = <Widget>[
      if (canManageStores)
        FilledButton.icon(
          key: const ValueKey('store-add'),
          onPressed: () => openStoreDialog(),
          icon: const Icon(Icons.add_business_outlined, size: 18),
          label: const Text('Add store'),
        ),
      if (canManageRegisters && (stores.valueOrNull?.isNotEmpty ?? false))
        OutlinedButton.icon(
          key: const ValueKey('register-add'),
          onPressed: () => openRegisterDialog(stores.valueOrNull!),
          icon: const Icon(Icons.point_of_sale_outlined, size: 18),
          label: const Text('Add register'),
        ),
      IconButton(key: const ValueKey('stores-refresh'), tooltip: 'Refresh', onPressed: refreshAll, icon: const Icon(Icons.refresh)),
    ];

    return DataView(
      filters: filters,
      actions: actions,
      refreshing: stores.isRefreshing || (registers?.isRefreshing ?? false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FormSection(
            key: const ValueKey('stores-section'),
            title: 'Stores',
            icon: Icons.storefront_outlined,
            child: stores.when(
              loading: () => const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
              error: (e, _) => DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load stores', body: apiErrorText(e), onRetry: () => ref.invalidate(adminStoresProvider)),
              data: (all) => all.isEmpty
                  ? const ReportEmpty('No stores configured')
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        key: const ValueKey('stores-table'),
                        horizontalMargin: 0,
                        columns: [
                          const DataColumn(label: Text('Name')),
                          const DataColumn(label: Text('Type')),
                          const DataColumn(label: Text('Address')),
                          const DataColumn(label: Text('Phone')),
                          if (canManageStores) const DataColumn(label: Text('')),
                        ],
                        rows: [
                          for (final s in all)
                            DataRow(cells: [
                              DataCell(Text(s.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                              DataCell(_storeTypeChip(context, s.storeType)),
                              DataCell(Text(s.address ?? '—')),
                              DataCell(Text(s.phone ?? '—')),
                              if (canManageStores)
                                DataCell(IconButton(
                                  key: ValueKey('store-edit-${s.id}'),
                                  tooltip: 'Edit ${s.name}',
                                  icon: const Icon(Icons.edit_outlined, size: 20),
                                  onPressed: () => openStoreDialog(s),
                                )),
                            ]),
                        ],
                      ),
                    ),
            ),
          ),
          if (terminalsEnabled && registers != null) ...[
            const SizedBox(height: 16),
            FormSection(
              key: const ValueKey('registers-section'),
              title: 'Registers (Cash Drawers)',
              icon: Icons.point_of_sale_outlined,
              child: registers.when(
                loading: () => const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
                error: (e, _) => DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load registers', body: apiErrorText(e), onRetry: () => ref.invalidate(adminRegistersProvider)),
                data: (all) => all.isEmpty
                    ? const ReportEmpty('No registers in this scope')
                    : SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          key: const ValueKey('registers-table'),
                          horizontalMargin: 0,
                          columnSpacing: 24,
                          columns: [
                            const DataColumn(label: Text('Code')),
                            const DataColumn(label: Text('Name')),
                            const DataColumn(label: Text('Store')),
                            const DataColumn(label: Text('Bound Device')),
                            const DataColumn(label: Text('Status')),
                            const DataColumn(label: Text('Active')),
                            if (canManageRegisters || canUnbind) const DataColumn(label: Text('')),
                          ],
                          rows: [
                            for (final r in all)
                              DataRow(cells: [
                                DataCell(Text(r.code, style: const TextStyle(fontWeight: FontWeight.w600))),
                                DataCell(Text(r.name)),
                                DataCell(Text(r.storeName ?? '#${r.storeId}')),
                                DataCell(Text(
                                  r.boundDeviceName != null && r.boundDeviceName!.isNotEmpty
                                      ? r.boundDeviceName!
                                      : (r.boundTerminalId ?? '—'),
                                )),
                                DataCell(Chip(
                                  visualDensity: VisualDensity.compact,
                                  avatar: Icon(r.inUse ? Icons.lock_clock : Icons.check_circle_outline, size: 15),
                                  label: Text(r.inUse ? 'Shift open' : 'Idle', style: const TextStyle(fontSize: 12)),
                                )),
                                DataCell(Switch(
                                  key: ValueKey('register-active-${r.id}'),
                                  value: r.active,
                                  onChanged: canManageRegisters ? (v) => toggleRegisterActive(r, v) : null,
                                )),
                                if (canManageRegisters || canUnbind)
                                  DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                                    if (canManageRegisters)
                                      IconButton(
                                        key: ValueKey('register-edit-${r.id}'),
                                        tooltip: 'Edit ${r.code}',
                                        icon: const Icon(Icons.edit_outlined, size: 20),
                                        onPressed: () => openRegisterDialog(stores.valueOrNull ?? const [], r),
                                      ),
                                    if (canUnbind)
                                      IconButton(
                                        key: ValueKey('register-unbind-${r.id}'),
                                        tooltip: 'Force-unbind device',
                                        icon: const Icon(Icons.link_off, size: 20),
                                        onPressed: r.inUse ? null : () => unbindRegister(r),
                                      ),
                                    if (canManageRegisters)
                                      IconButton(
                                        key: ValueKey('register-delete-${r.id}'),
                                        tooltip: 'Delete ${r.code}',
                                        icon: Icon(Icons.delete_outline, size: 20, color: Theme.of(context).colorScheme.error),
                                        onPressed: r.inUse ? null : () => confirmDeleteRegister(r),
                                      ),
                                  ])),
                              ]),
                          ],
                        ),
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static Widget _storeTypeChip(final BuildContext context, final String type) {
    final (String label, IconData icon) = switch (type) {
      'CAFE' => ('Café', Icons.local_cafe_outlined),
      'MINIMART' => ('Minimart', Icons.shopping_basket_outlined),
      _ => ('Restaurant', Icons.restaurant_outlined),
    };
    return Chip(
      visualDensity: VisualDensity.compact,
      avatar: Icon(icon, size: 15),
      label: Text(label, style: const TextStyle(fontSize: 12)),
    );
  }
}

class _StoreDialog extends ConsumerStatefulWidget {
  const _StoreDialog({this.store});

  final AdminStore? store;

  @override
  ConsumerState<_StoreDialog> createState() => _StoreDialogState();
}

class _StoreDialogState extends ConsumerState<_StoreDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.store?.name ?? '');
  late final TextEditingController _address = TextEditingController(text: widget.store?.address ?? '');
  late final TextEditingController _phone = TextEditingController(text: widget.store?.phone ?? '');
  late String _storeType = widget.store?.storeType ?? 'RESTAURANT';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return setState(() => _error = 'Store name is required.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await saveStore(
        ref.read(authServiceProvider),
        widget.store?.id,
        name: _name.text,
        address: _address.text,
        phone: _phone.text,
        storeType: _storeType,
      );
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
        key: const ValueKey('store-dialog'),
        closeEnabled: !_busy,
        title: Text(widget.store == null ? 'New store' : 'Edit ${widget.store!.name}'),
        content: SizedBox(
          width: (MediaQuery.sizeOf(context).width - 64).clamp(320, 480),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(key: const ValueKey('store-name'), controller: _name, enabled: !_busy, decoration: const InputDecoration(labelText: 'Store name *')),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const ValueKey('store-type'),
                initialValue: _storeType,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Store type *'),
                items: const [
                  DropdownMenuItem(value: 'RESTAURANT', child: Text('Restaurant (Tables, Kitchen, Waiter, QR)', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'CAFE', child: Text('Café (Waiting #, Kitchen, Modifiers, QR)', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'MINIMART', child: Text('Minimart (Fast Barcode Checkout)', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: _busy ? null : (v) => setState(() => _storeType = v ?? _storeType),
              ),
              const SizedBox(height: 12),
              TextField(key: const ValueKey('store-address'), controller: _address, enabled: !_busy, decoration: const InputDecoration(labelText: 'Address')),
              const SizedBox(height: 12),
              TextField(key: const ValueKey('store-phone'), controller: _phone, enabled: !_busy, decoration: const InputDecoration(labelText: 'Phone')),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, key: const ValueKey('store-error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(key: const ValueKey('store-save'), onPressed: _busy ? null : _save, child: const Text('Save')),
        ],
      );
}

class _RegisterDialog extends ConsumerStatefulWidget {
  const _RegisterDialog({required this.stores, this.register, this.initialStoreId});

  final List<AdminStore> stores;
  final AdminRegister? register;
  final int? initialStoreId;

  @override
  ConsumerState<_RegisterDialog> createState() => _RegisterDialogState();
}

class _RegisterDialogState extends ConsumerState<_RegisterDialog> {
  late final TextEditingController _code = TextEditingController(text: widget.register?.code ?? '');
  late final TextEditingController _name = TextEditingController(text: widget.register?.name ?? '');
  late int? _storeId = widget.register?.storeId ??
      (widget.stores.any((s) => s.id == widget.initialStoreId) ? widget.initialStoreId : widget.stores.firstOrNull?.id);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty || (widget.register == null && (_code.text.trim().isEmpty || _storeId == null))) {
      return setState(() => _error = 'Store, code, and name are required.');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.register == null) {
        await createRegister(ref.read(authServiceProvider), storeId: _storeId!, code: _code.text, name: _name.text);
      } else {
        await updateRegister(ref.read(authServiceProvider), widget.register!.id, name: _name.text);
      }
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
        key: const ValueKey('register-dialog'),
        closeEnabled: !_busy,
        title: Text(widget.register == null ? 'New register' : 'Edit ${widget.register!.code}'),
        content: SizedBox(
          width: (MediaQuery.sizeOf(context).width - 64).clamp(320, 440),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (widget.register == null) ...[
              DropdownButtonFormField<int>(
                key: const ValueKey('register-store'),
                initialValue: _storeId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Store *'),
                items: [for (final s in widget.stores) DropdownMenuItem(value: s.id, child: Text(s.name, overflow: TextOverflow.ellipsis))],
                onChanged: _busy ? null : (v) => setState(() => _storeId = v),
              ),
              const SizedBox(height: 12),
              TextField(key: const ValueKey('register-code'), controller: _code, enabled: !_busy, decoration: const InputDecoration(labelText: 'Code * (e.g. REG-1)')),
              const SizedBox(height: 12),
            ],
            TextField(key: const ValueKey('register-name'), controller: _name, enabled: !_busy, decoration: const InputDecoration(labelText: 'Name *')),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, key: const ValueKey('register-error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(key: const ValueKey('register-save'), onPressed: _busy ? null : _save, child: const Text('Save')),
        ],
      );
}
