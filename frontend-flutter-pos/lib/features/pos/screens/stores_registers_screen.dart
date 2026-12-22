import 'dart:async';

import 'package:flutter/material.dart';
import 'package:pos_core_commons/pos_core_commons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/models/register_option.dart';
import '../../../core/models/store_type.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/device_register_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/store_admin_service.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/register_access.dart';
import '../../../core/widgets/dialog_header.dart';

/// Settings -> Stores & Registers.
///
/// The one-time setup an owner or manager does before a POS device can be assigned to a register: create the
/// store(s) and each store's registers (cash drawers), rename them, and switch a register on or off. Assigning THIS
/// device to a register stays on Settings -> Register & POS Device (it must run on the device itself). The backend
/// decides who may do what; this screen only offers the actions to roles that can try them and shows what the
/// server answered (a refusal never changes anything).
class StoresRegistersScreen extends ConsumerStatefulWidget {
  const StoresRegistersScreen({super.key});

  @override
  ConsumerState<StoresRegistersScreen> createState() => _StoresRegistersScreenState();
}

class _StoresRegistersScreenState extends ConsumerState<StoresRegistersScreen> {
  List<StoreRecord> _stores = const [];
  List<RegisterOption> _registers = const [];
  bool _loading = true;
  bool _loadFailed = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_load);
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final service = ref.read(storeAdminServiceProvider);
      final results = await Future.wait<Object>([service.listStores(), service.listRegisters()]);
      if (!mounted) return;
      setState(() {
        _stores = results[0] as List<StoreRecord>;
        _registers = results[1] as List<RegisterOption>;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  /// Runs a write, then reloads; a refusal shows the server's reason and changes nothing.
  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    final l10n = context.l10n;
    try {
      await action();
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.storesRegistersSaved), backgroundColor: PosTheme.successGreen),
      );
    } catch (e) {
      if (!mounted) return;
      final forbidden = e is ApiException && e.statusCode == 403;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(forbidden ? l10n.storesRegistersForbidden : l10n.storesRegistersSaveFailed('$e')),
          backgroundColor: PosTheme.errorRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Map<String, String>?> _form({
    required String title,
    required List<_Field> fields,
    StoreType? initialStoreType,
  }) {
    final l10n = context.l10n;
    final controllers = {for (final f in fields) f.key: TextEditingController(text: f.initial)};
    final formKey = GlobalKey<FormState>();
    StoreType? selectedStoreType = initialStoreType;
    return showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => HeaderedAlertDialog(
          title: Text(title),
          content: Form(
            key: formKey,
            child: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final f in fields)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: TextFormField(
                        key: ValueKey('stores-form-${f.key}'),
                        controller: controllers[f.key],
                        decoration: InputDecoration(labelText: f.label, hintText: f.hint),
                        validator: f.required
                            ? (v) => (v == null || v.trim().isEmpty) ? l10n.storesRegistersRequired : null
                            : null,
                      ),
                    ),
                  if (selectedStoreType != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: DropdownButtonFormField<StoreType>(
                        key: const ValueKey('stores-form-storeType'),
                        value: selectedStoreType,
                        decoration: const InputDecoration(labelText: 'Store Type'),
                        items: StoreType.values
                            .map((t) => DropdownMenuItem<StoreType>(value: t, child: Text(t.label)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setDialogState(() => selectedStoreType = v);
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: Text(l10n.commonCancel)),
            FilledButton(
              key: const ValueKey('stores-form-save'),
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.of(dialogContext).pop({
                  for (final e in controllers.entries) e.key: e.value.text.trim(),
                  if (selectedStoreType != null) 'storeType': selectedStoreType!.apiValue,
                });
              },
              child: Text(l10n.commonSave),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addStore() async {
    final l10n = context.l10n;
    final v = await _form(
      title: l10n.storesRegistersAddStore,
      initialStoreType: StoreType.restaurant,
      fields: [
        _Field('name', l10n.storesRegistersName, required: true),
        _Field('address', l10n.storesRegistersAddress),
        _Field('phone', l10n.storesRegistersPhone),
      ],
    );
    if (v == null) return;
    await _run(() => ref.read(storeAdminServiceProvider).createStore(
          name: v['name']!,
          address: v['address'],
          phone: v['phone'],
          storeType: StoreType.parse(v['storeType']),
        ));
  }

  Future<void> _editStore(StoreRecord s) async {
    final l10n = context.l10n;
    final v = await _form(
      title: l10n.storesRegistersEditStore,
      initialStoreType: s.storeType,
      fields: [
        _Field('name', l10n.storesRegistersName, required: true, initial: s.name),
        _Field('address', l10n.storesRegistersAddress, initial: s.address ?? ''),
        _Field('phone', l10n.storesRegistersPhone, initial: s.phone ?? ''),
      ],
    );
    if (v == null) return;
    await _run(() => ref.read(storeAdminServiceProvider).updateStore(
          s.id,
          name: v['name']!,
          address: v['address'],
          phone: v['phone'],
          storeType: StoreType.parse(v['storeType']),
        ));
  }

  Future<void> _addRegister(StoreRecord s) async {
    final l10n = context.l10n;
    final v = await _form(title: '${l10n.storesRegistersAddRegister} - ${s.name}', fields: [
      _Field('code', l10n.storesRegistersCode, required: true, hint: l10n.storesRegistersCodeHint),
      _Field('name', l10n.storesRegistersName, required: true),
    ]);
    if (v == null) return;
    await _run(() => ref
        .read(storeAdminServiceProvider)
        .createRegister(storeId: s.id, code: v['code']!, name: v['name']!));
  }

  Future<void> _editRegister(RegisterOption r) async {
    final l10n = context.l10n;
    final v = await _form(title: l10n.storesRegistersEditRegister, fields: [
      _Field('name', l10n.storesRegistersName, required: true, initial: r.name),
    ]);
    if (v == null) return;
    await _run(() => ref.read(storeAdminServiceProvider).updateRegister(r.id, name: v['name']));
  }

  /// Severe confirmation, then the store-wide unbind. The server decides (permission, store, active shift); a refusal is
  /// shown as it came and nothing changed.
  Future<void> _unbindAll(StoreRecord s) async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final l10n = ctx.l10n;
        return HeaderedAlertDialog(
          key: const ValueKey('stores-unbind-all-dialog'),
          icon: Icons.warning_amber_rounded,
          title: Text(l10n.storesRegistersUnbindAllTitle(s.name)),
          content: Text(l10n.storesRegistersUnbindAllBody),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(l10n.commonCancel)),
            FilledButton(
              key: const ValueKey('stores-unbind-all-confirm'),
              style: FilledButton.styleFrom(backgroundColor: PosTheme.errorRed),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.storesRegistersUnbindAllAction),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final count = await ref.read(storeAdminServiceProvider).unbindAllDevices(s.id);
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(l10n.storesRegistersUnbindAllDone(count)),
        backgroundColor: PosTheme.successGreen,
      ));
      if (ref.exists(deviceRegisterProvider)) {
        unawaited(ref.read(deviceRegisterProvider.notifier).refresh().catchError((_) {}));
      }
    } catch (e) {
      if (!mounted) return;
      final forbidden = e is ApiException && e.statusCode == 403;
      messenger.showSnackBar(SnackBar(
        content: Text(forbidden
            ? l10n.storesRegistersForbidden
            : l10n.storesRegistersUnbindAllFailed(e is ApiException ? e.message : '$e')),
        backgroundColor: PosTheme.errorRed,
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setActive(RegisterOption r, bool active) =>
      _run(() => ref.read(storeAdminServiceProvider).updateRegister(r.id, active: active));

  Future<void> _deleteRegister(RegisterOption r) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => HeaderedAlertDialog(
        key: const ValueKey('register-delete-confirm'),
        icon: Icons.delete_outline,
        title: Text('Delete ${r.code}?'),
        content: Text('Delete register ${r.label}? Any bound device will be detached. Registers with shift history must be deactivated instead.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(l10n.commonCancel)),
          FilledButton(
            key: const ValueKey('register-delete-go'),
            style: FilledButton.styleFrom(backgroundColor: PosTheme.errorRed),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(() => ref.read(storeAdminServiceProvider).deleteRegister(r.id));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final user = ref.watch(currentUserProvider);
    // seeing the list needs the registers view (or any right that works on registers); Add / Edit register and the active switch need
    // SHIFTS_REGISTERS_MANAGE; editing a store is STORE_MANAGE; unbinding every device of a store is DEVICE_TERMINATE_ALL
    final showDeviceControls = ref.watch(deviceControlPolicyProvider.select((p) => p.showPosDeviceControls));
    final terminalsEnabled = user?.hasModule(ModuleKeys.selfServiceTerminals) ?? false;
    final branchesEnabled = user?.hasModule(ModuleKeys.selfServiceBranches) ?? false;
    final bool showRegisterControls = showDeviceControls && terminalsEnabled;
    final canManageRegisters = showRegisterControls && RegisterAccess.canManageRegisters(user);
    final canManageStores = branchesEnabled && RegisterAccess.canManageStores(user);
    final canUnbindAll = showRegisterControls && RegisterAccess.canUnbindAllDevices(user);
    final canView = (showRegisterControls || branchesEnabled) && (RegisterAccess.canViewRegisters(user) || canUnbindAll);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.storesRegistersTitle),
        actions: [
          IconButton(
            key: const ValueKey('stores-refresh'),
            icon: const Icon(Icons.refresh),
            tooltip: l10n.commonRetry,
            onPressed: (_busy || !canView) ? null : _load,
          ),
        ],
      ),
      body: !canView
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(l10n.storesRegistersNotAllowed, key: const ValueKey('stores-not-allowed'), textAlign: TextAlign.center),
              ),
            )
          : _loading
              ? const Center(child: CircularProgressIndicator())
              : _loadFailed
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(l10n.storesRegistersLoadFailed, key: const ValueKey('stores-load-failed')),
                          const SizedBox(height: 8),
                          TextButton(onPressed: _load, child: Text(l10n.commonRetry)),
                        ],
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (canManageStores) ...[
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FilledButton.icon(
                              key: const ValueKey('stores-add-store'),
                              onPressed: _busy ? null : _addStore,
                              icon: const Icon(Icons.add_business_outlined),
                              label: Text(l10n.storesRegistersAddStore),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (_stores.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(l10n.storesRegistersNoStores, key: const ValueKey('stores-empty')),
                          ),
                        for (final s in _stores) _storeCard(s, canManageStores, canUnbindAll, canManageRegisters, showRegisterControls),
                      ],
                    ),
    );
  }

  Widget _storeCard(StoreRecord s, bool canEditStore, bool canUnbindAll, bool canManageRegisters, bool showRegisterControls) {
    final l10n = context.l10n;
    final registers = _registers.where((r) => r.storeId == s.id).toList();
    final details = [if ((s.address ?? '').isNotEmpty) s.address!, if ((s.phone ?? '').isNotEmpty) s.phone!].join(' · ');
    return Card(
      key: ValueKey('store-${s.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.store_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(s.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                          Container(
                            key: ValueKey('store-type-${s.id}'),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: PosTheme.primaryGreen.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              s.storeType.label,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: PosTheme.primaryGreen,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (details.isNotEmpty) Text(details, style: const TextStyle(fontSize: 12, color: Colors.black54)),
                    ],
                  ),
                ),
                if (canEditStore)
                  IconButton(
                    key: ValueKey('store-edit-${s.id}'),
                    icon: const Icon(Icons.edit_outlined),
                    tooltip: l10n.storesRegistersEditStore,
                    onPressed: _busy ? null : () => _editStore(s),
                  ),
              ],
            ),
            if (showRegisterControls) ...[
              const Divider(),
              if (registers.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(l10n.storesRegistersNoRegisters, key: ValueKey('store-no-registers-${s.id}')),
                ),
              for (final r in registers)
                ListTile(
                  key: ValueKey('register-${r.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.point_of_sale_outlined),
                  title: Text(r.label),
                  subtitle: r.inUse ? Text(l10n.storesRegistersInUse) : null,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (canManageRegisters) ...[
                        Text(l10n.storesRegistersActive),
                        Switch(
                          key: ValueKey('register-active-${r.id}'),
                          value: r.active,
                          onChanged: _busy ? null : (v) => _setActive(r, v),
                        ),
                        IconButton(
                          key: ValueKey('register-edit-${r.id}'),
                          icon: const Icon(Icons.edit_outlined),
                          tooltip: l10n.storesRegistersEditRegister,
                          onPressed: _busy ? null : () => _editRegister(r),
                        ),
                        IconButton(
                          key: ValueKey('register-delete-${r.id}'),
                          icon: const Icon(Icons.delete_outline, color: PosTheme.errorRed),
                          tooltip: 'Delete ${r.code}',
                          onPressed: (_busy || r.inUse) ? null : () => _deleteRegister(r),
                        ),
                      ] else
                        // read only: what the register is, without the switch
                        Text(r.active ? l10n.commonActive : l10n.commonInactive, key: ValueKey('register-status-${r.id}')),
                    ],
                  ),
                ),
              if (canManageRegisters)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: ValueKey('store-add-register-${s.id}'),
                    onPressed: _busy ? null : () => _addRegister(s),
                    icon: const Icon(Icons.add),
                    label: Text(l10n.storesRegistersAddRegister),
                  ),
                ),
              if (canUnbindAll)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: ValueKey('store-unbind-all-${s.id}'),
                    style: TextButton.styleFrom(foregroundColor: PosTheme.errorRed),
                    onPressed: _busy ? null : () => _unbindAll(s),
                    icon: const Icon(Icons.link_off),
                    label: Text(l10n.storesRegistersUnbindAll),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Field {
  const _Field(this.key, this.label, {this.required = false, this.initial = '', this.hint});
  final String key;
  final String label;
  final bool required;
  final String initial;
  final String? hint;
}
