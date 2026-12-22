import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/period_picker.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../reports/report_widgets.dart' show ReportCard, ReportEmpty, reportScopeLabel;
import 'operations_api.dart';

String _when(final DateTime? t) => t == null
    ? '—'
    : '${isoDate(t)} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Devices (`SHIFTS_REGISTERS_VIEW` / `_MANAGE` / `_BIND_DEVICE`), ported from POS:
/// generate one-time enrollment codes, rename terminals, assign to stores, bind/unbind registers, and terminate/reinstate devices.
class DevicesScreen extends ConsumerStatefulWidget {
  const DevicesScreen({super.key});

  @override
  ConsumerState<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends ConsumerState<DevicesScreen> {
  final TextEditingController _searchCtl = TextEditingController();
  String _query = '';
  String _statusFilter = 'all';

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  List<AdminDevice> _applyFilters(final List<AdminDevice> all) {
    final q = _query.trim().toLowerCase();
    return all.where((d) {
      final bool statusOk = switch (_statusFilter) {
        'active' => !d.isTerminated && !d.inUse,
        'in_use' => !d.isTerminated && d.inUse,
        'unassigned' => !d.isTerminated && d.storeId == null && d.register == null,
        'terminated' => d.isTerminated,
        _ => true,
      };
      if (!statusOk) return false;
      if (q.isEmpty) return true;
      return d.name.toLowerCase().contains(q) ||
          d.terminalId.toLowerCase().contains(q) ||
          (d.storeName?.toLowerCase().contains(q) ?? false) ||
          (d.register?.code.toLowerCase().contains(q) ?? false) ||
          (d.lastUserName?.toLowerCase().contains(q) ?? false);
    }).toList();
  }

  @override
  Widget build(final BuildContext context) {
    final AdminUser? me = ref.watch(currentUserProvider);
    final bool terminalsEnabled = me?.hasModule(ModuleKeys.selfServiceTerminals) ?? true;
    final bool allStores = me?.allStoresAccess ?? false;
    final bool canBind = terminalsEnabled && (me?.can(PermissionNames.shiftsRegistersBindDevice) ?? false);
    final bool canAssignStore = canBind && allStores;
    final bool canRename = canBind || (terminalsEnabled && (me?.can(PermissionNames.shiftsRegistersManage) ?? false));
    final bool canDelete = terminalsEnabled &&
        (me?.canAny(const [
              PermissionNames.shiftsRegistersManage,
              PermissionNames.deviceTerminate,
              PermissionNames.deviceTerminateAll,
            ]) ??
            false);
    final bool canTerminate = terminalsEnabled && (me?.canAny(const [PermissionNames.deviceTerminate, PermissionNames.deviceTerminateAll]) ?? false);
    final bool canReinstate = terminalsEnabled && allStores && (me?.can(PermissionNames.deviceTerminateAll) ?? false);
    final bool showSecretControls = me?.requireDeviceSecret ?? true;

    final AsyncValue<List<AdminDevice>> devices = ref.watch(adminDevicesProvider);
    final List<AdminStore>? loadedStores = ref.watch(adminStoresProvider).valueOrNull;
    final List<AdminStore> stores = loadedStores ?? const [];
    final bool showStoreColumn = loadedStores == null || loadedStores.length > 1;
    final List<AdminRegister> registers = ref.watch(adminRegistersProvider).valueOrNull ?? const [];

    void refreshAll() {
      ref
        ..invalidate(adminDevicesProvider)
        ..invalidate(adminRegistersProvider);
    }

    Future<void> createEnrollmentCode() async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        final EnrollmentCodeResult res = await generateEnrollmentCode(ref.read(authServiceProvider));
        if (!context.mounted) return;
        await showDialog<void>(
          context: context,
          builder: (c) => HeaderedAlertDialog(
            key: const ValueKey('enrollment-code-dialog'),
            title: const Text('Device enrollment code'),
            content: SizedBox(
              width: (MediaQuery.sizeOf(c).width - 64).clamp(300, 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Enter this one-time code on the POS, Waiter, Kitchen, or Mobile device during sign-in:'),
                  const SizedBox(height: 16),
                  SelectableText(
                    res.code,
                    key: const ValueKey('enrollment-code-value'),
                    textAlign: TextAlign.center,
                    style: Theme.of(c).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 4),
                  ),
                  const SizedBox(height: 8),
                  if (res.expiresInSeconds > 0)
                    Text(
                      'Expires in ${(res.expiresInSeconds / 60).ceil()} minutes',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Theme.of(c).colorScheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
            actions: [
              OutlinedButton.icon(
                key: const ValueKey('enrollment-code-copy'),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: res.code));
                  messenger.showSnackBar(const SnackBar(content: Text('Enrollment code copied')));
                },
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('Copy'),
              ),
              FilledButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Done')),
            ],
          ),
        );
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    }

    Future<void> openRename(final AdminDevice d) async {
      final messenger = ScaffoldMessenger.of(context);
      final String? next = await showDialog<String>(
        context: context,
        builder: (_) => _RenameDeviceDialog(terminalId: d.terminalId, initialName: d.name),
      );
      if (next == null || next.isEmpty || !context.mounted) return;
      try {
        await renameDevice(ref.read(authServiceProvider), d.deviceId, next);
        if (context.mounted) refreshAll();
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    }

    Future<void> openAssignStore(final AdminDevice d) async {
      if (stores.isEmpty) return;
      int? picked = stores.any((s) => s.id == d.storeId) ? d.storeId : stores.first.id;
      final messenger = ScaffoldMessenger.of(context);
      final int? storeId = await showDialog<int>(
        context: context,
        builder: (c) => StatefulBuilder(
          builder: (c, setSt) => HeaderedAlertDialog(
            key: const ValueKey('device-store-dialog'),
            title: Text('Assign store · ${d.name.isEmpty ? d.terminalId : d.name}'),
            content: SizedBox(
              width: (MediaQuery.sizeOf(c).width - 64).clamp(300, 400),
              child: DropdownButtonFormField<int>(
                key: const ValueKey('device-store-dropdown'),
                initialValue: picked,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Store *'),
                items: [for (final s in stores) DropdownMenuItem(value: s.id, child: Text(s.name, overflow: TextOverflow.ellipsis))],
                onChanged: (v) => setSt(() => picked = v),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Cancel')),
              FilledButton(key: const ValueKey('device-store-save'), onPressed: () => Navigator.of(c).pop(picked), child: const Text('Assign')),
            ],
          ),
        ),
      );
      if (storeId == null || !context.mounted) return;
      try {
        await assignDeviceStore(ref.read(authServiceProvider), d.deviceId, storeId);
        if (context.mounted) refreshAll();
        messenger.showSnackBar(const SnackBar(content: Text('Store assigned')));
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    }

    Future<void> openBindRegister(final AdminDevice d) async {
      final available = registers.where((r) => r.active && (d.storeId == null || r.storeId == d.storeId)).toList();
      if (available.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No active registers available for this store')));
        return;
      }
      int? picked = available.any((r) => r.id == d.register?.id) ? d.register!.id : available.first.id;
      final messenger = ScaffoldMessenger.of(context);
      final int? registerId = await showDialog<int>(
        context: context,
        builder: (c) => StatefulBuilder(
          builder: (c, setSt) => HeaderedAlertDialog(
            key: const ValueKey('device-register-dialog'),
            title: Text('Bind register · ${d.name.isEmpty ? d.terminalId : d.name}'),
            content: SizedBox(
              width: (MediaQuery.sizeOf(c).width - 64).clamp(300, 420),
              child: DropdownButtonFormField<int>(
                key: const ValueKey('device-register-dropdown'),
                initialValue: picked,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Register *'),
                items: [
                  for (final r in available)
                    DropdownMenuItem(
                      value: r.id,
                      child: Text(
                        r.boundDeviceId != null && r.boundDeviceId != d.deviceId
                            ? '${r.code} — ${r.name} (bound to ${r.boundDeviceName ?? r.boundTerminalId ?? 'another device'})'
                            : '${r.code} — ${r.name}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setSt(() => picked = v),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Cancel')),
              FilledButton(key: const ValueKey('device-register-save'), onPressed: () => Navigator.of(c).pop(picked), child: const Text('Bind')),
            ],
          ),
        ),
      );
      if (registerId == null || !context.mounted) return;
      try {
        await bindDeviceRegister(ref.read(authServiceProvider), d.deviceId, registerId);
        if (context.mounted) refreshAll();
        messenger.showSnackBar(const SnackBar(content: Text('Register bound')));
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    }

    Future<void> doUnbind(final AdminDevice d) async {
      final messenger = ScaffoldMessenger.of(context);
      final bool? ok = await showDialog<bool>(
        context: context,
        builder: (c) => HeaderedAlertDialog(
          key: const ValueKey('device-unbind-confirm'),
          title: Text('Unbind ${d.name.isEmpty ? d.terminalId : d.name}?'),
          content: Text('Release register ${d.register?.code ?? ''} from this device? Refused while a shift is open.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancel')),
            FilledButton(
              key: const ValueKey('device-unbind-go'),
              onPressed: () => Navigator.of(c).pop(true),
              child: const Text('Unbind'),
            ),
          ],
        ),
      );
      if (ok != true || !context.mounted) return;
      try {
        await unbindDeviceRegister(ref.read(authServiceProvider), d.deviceId);
        if (context.mounted) refreshAll();
        messenger.showSnackBar(const SnackBar(content: Text('Register unbound')));
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    }

    Future<void> doTerminate(final AdminDevice d) async {
      final messenger = ScaffoldMessenger.of(context);
      final bool? ok = await showDialog<bool>(
        context: context,
        builder: (c) => HeaderedAlertDialog(
          key: const ValueKey('device-terminate-confirm'),
          title: Text('Terminate ${d.name.isEmpty ? d.terminalId : d.name}?'),
          content: const Text('This revokes the device secret immediately and signs out any active session on it.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancel')),
            FilledButton(
              key: const ValueKey('device-terminate-go'),
              style: FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error),
              onPressed: () => Navigator.of(c).pop(true),
              child: const Text('Terminate'),
            ),
          ],
        ),
      );
      if (ok != true || !context.mounted) return;
      try {
        await terminateDevice(ref.read(authServiceProvider), d.deviceId);
        if (context.mounted) refreshAll();
        messenger.showSnackBar(const SnackBar(content: Text('Device terminated')));
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    }

    Future<void> doReinstate(final AdminDevice d) async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        await reinstateDevice(ref.read(authServiceProvider), d.deviceId);
        if (context.mounted) refreshAll();
        messenger.showSnackBar(const SnackBar(content: Text('Device reinstated')));
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    }

    Future<void> openCreateDevice() async {
      final messenger = ScaffoldMessenger.of(context);
      final bool? ok = await showDialog<bool>(
        context: context,
        builder: (_) => _CreateDeviceDialog(stores: stores, registers: registers),
      );
      if (ok == true && context.mounted) {
        refreshAll();
        messenger.showSnackBar(const SnackBar(content: Text('Device created')));
      }
    }

    Future<void> doDelete(final AdminDevice d) async {
      final messenger = ScaffoldMessenger.of(context);
      final bool? ok = await showDialog<bool>(
        context: context,
        builder: (c) => HeaderedAlertDialog(
          key: const ValueKey('device-delete-confirm'),
          title: Text('Delete ${d.name.isEmpty ? d.terminalId : d.name}?'),
          content: Text('Permanently remove device ${d.terminalId}? Refused while a shift is active.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancel')),
            FilledButton(
              key: const ValueKey('device-delete-go'),
              style: FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error),
              onPressed: () => Navigator.of(c).pop(true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (ok != true || !context.mounted) return;
      try {
        await deleteDevice(ref.read(authServiceProvider), d.deviceId);
        if (context.mounted) refreshAll();
        messenger.showSnackBar(const SnackBar(content: Text('Device deleted')));
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    }

    final filters = <Widget>[
      Chip(key: const ValueKey('devices-scope'), avatar: const Icon(Icons.store_outlined, size: 18), label: Text(reportScopeLabel(ref))),
      SizedBox(
        width: 240,
        child: TextField(
          key: const ValueKey('devices-search'),
          controller: _searchCtl,
          decoration: InputDecoration(
            hintText: 'Search name, Device ID, store…',
            prefixIcon: const Icon(Icons.search, size: 18),
            isDense: true,
            suffixIcon: _query.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear, size: 16),
                    onPressed: () {
                      _searchCtl.clear();
                      setState(() => _query = '');
                    },
                  )
                : null,
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
      ),
      for (final (String key, String label) in const [
        ('all', 'All'),
        ('active', 'Active'),
        ('in_use', 'In use'),
        ('unassigned', 'Unassigned'),
        ('terminated', 'Terminated'),
      ])
        ChoiceChip(
          key: ValueKey('devices-filter-$key'),
          label: Text(label),
          selected: _statusFilter == key,
          onSelected: (_) => setState(() => _statusFilter = key),
        ),
    ];
    final actions = <Widget>[
      if (canRename)
        FilledButton.icon(
          key: const ValueKey('device-add'),
          onPressed: openCreateDevice,
          icon: const Icon(Icons.add_to_queue_outlined, size: 18),
          label: const Text('Add device'),
        ),
      if (canBind && showSecretControls)
        OutlinedButton.icon(
          key: const ValueKey('device-enrollment-code'),
          onPressed: createEnrollmentCode,
          icon: const Icon(Icons.key_outlined, size: 18),
          label: const Text('Enrollment code'),
        ),
      IconButton(key: const ValueKey('devices-refresh'), tooltip: 'Refresh', onPressed: refreshAll, icon: const Icon(Icons.refresh)),
    ];

    return DataView(
      filters: filters,
      actions: actions,
      refreshing: devices.isRefreshing,
      child: devices.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load devices', body: apiErrorText(e), onRetry: refreshAll),
        data: (rawList) {
          final list = _applyFilters(rawList);
          return ReportCard(
          title: list.length == rawList.length
              ? 'Registered Devices (${rawList.length})'
              : 'Registered Devices (${list.length} of ${rawList.length})',
          child: list.isEmpty
              ? ReportEmpty(rawList.isEmpty ? 'No devices registered yet.' : 'No devices match the current search or filter.')
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                  key: const ValueKey('devices-table'),
                  columns: [
                    const DataColumn(label: Text('Device')),
                    if (showStoreColumn) const DataColumn(label: Text('Store')),
                    const DataColumn(label: Text('Register')),
                    const DataColumn(label: Text('Status')),
                    if (showSecretControls) const DataColumn(label: Text('Enrolled')),
                    const DataColumn(label: Text('Last seen')),
                    if (canRename || canBind || canTerminate || canReinstate || canDelete) const DataColumn(label: Text('Actions')),
                  ],
                  rows: [
                    for (final d in list)
                      DataRow(cells: [
                        DataCell(Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(d.name.isEmpty ? d.terminalId : d.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                                if (d.name.isNotEmpty) Text(d.terminalId, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                              ],
                            ),
                            IconButton(
                              key: ValueKey('device-copy-id-${d.deviceId}'),
                              tooltip: 'Copy Device ID',
                              icon: const Icon(Icons.copy, size: 15),
                              visualDensity: VisualDensity.compact,
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: d.terminalId));
                                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Device ID copied')));
                              },
                            ),
                          ],
                        )),
                        if (showStoreColumn) DataCell(Text(d.storeName ?? 'Unassigned')),
                        DataCell(Text(d.register == null ? '—' : '${d.register!.code} (${d.register!.name})')),
                        DataCell(Chip(
                          visualDensity: VisualDensity.compact,
                          backgroundColor: d.isTerminated
                              ? Theme.of(context).colorScheme.errorContainer
                              : Theme.of(context).colorScheme.primaryContainer,
                          label: Text(
                            d.isTerminated ? 'Terminated' : (d.inUse ? 'In use' : 'Active'),
                            style: TextStyle(
                              fontSize: 12,
                              color: d.isTerminated
                                  ? Theme.of(context).colorScheme.onErrorContainer
                                  : Theme.of(context).colorScheme.onPrimaryContainer,
                            ),
                          ),
                        )),
                        if (showSecretControls)
                          DataCell(Tooltip(
                            message: d.enrolled ? 'Enrolled (device secret active)' : 'Not enrolled',
                            child: Icon(d.enrolled ? Icons.verified_user_outlined : Icons.shield_outlined,
                                size: 18, color: d.enrolled ? Colors.green.shade700 : Theme.of(context).colorScheme.onSurfaceVariant),
                          )),
                        DataCell(Text(
                          d.lastUserName != null ? '${d.lastUserName} · ${_when(d.lastSeenAt)}' : _when(d.lastSeenAt),
                          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
                        )),
                        if (canRename || canBind || canTerminate || canReinstate || canDelete)
                          DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                            if (canRename && !d.isTerminated)
                              IconButton(key: ValueKey('device-rename-${d.deviceId}'), tooltip: 'Rename', icon: const Icon(Icons.edit_outlined, size: 18), onPressed: () => openRename(d)),
                            if (canAssignStore && !d.isTerminated && stores.length > 1)
                              IconButton(
                                key: ValueKey('device-assign-store-${d.deviceId}'),
                                tooltip: d.register != null ? 'Unbind from register first' : 'Assign store',
                                icon: const Icon(Icons.store_outlined, size: 18),
                                onPressed: d.register != null ? null : () => openAssignStore(d),
                              ),
                            if (canBind && !d.isTerminated)
                              IconButton(
                                key: ValueKey('device-bind-reg-${d.deviceId}'),
                                tooltip: d.register == null ? 'Bind register' : 'Unbind register',
                                icon: Icon(d.register == null ? Icons.link : Icons.link_off, size: 18),
                                onPressed: d.register == null ? () => openBindRegister(d) : () => doUnbind(d),
                              ),
                            if (canTerminate && !d.isTerminated)
                              IconButton(
                                key: ValueKey('device-terminate-${d.deviceId}'),
                                tooltip: 'Terminate device',
                                icon: Icon(Icons.block, size: 18, color: Theme.of(context).colorScheme.error),
                                onPressed: () => doTerminate(d),
                              ),
                            if (canReinstate && d.isTerminated)
                              IconButton(
                                key: ValueKey('device-reinstate-${d.deviceId}'),
                                tooltip: 'Reinstate device',
                                icon: const Icon(Icons.restore, size: 18),
                                onPressed: () => doReinstate(d),
                              ),
                            if (canDelete)
                              IconButton(
                                key: ValueKey('device-delete-${d.deviceId}'),
                                tooltip: d.inUse ? 'Close active shift before deleting' : 'Delete device',
                                icon: Icon(Icons.delete_outline, size: 18, color: Theme.of(context).colorScheme.error),
                                onPressed: d.inUse ? null : () => doDelete(d),
                              ),
                          ])),
                      ]),
                  ],
                ),
                ),
        );
        },
      ),
    );
  }
}

class _RenameDeviceDialog extends StatefulWidget {
  const _RenameDeviceDialog({required this.terminalId, required this.initialName});

  final String terminalId;
  final String initialName;

  @override
  State<_RenameDeviceDialog> createState() => _RenameDeviceDialogState();
}

class _RenameDeviceDialogState extends State<_RenameDeviceDialog> {
  late final TextEditingController _ctl = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) => HeaderedAlertDialog(
        key: const ValueKey('device-rename-dialog'),
        title: Text('Rename ${widget.terminalId}'),
        content: SizedBox(
          width: (MediaQuery.sizeOf(context).width - 64).clamp(300, 400),
          child: TextField(
            key: const ValueKey('device-name-input'),
            controller: _ctl,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Device name *'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('device-rename-save'),
            onPressed: () => Navigator.of(context).pop(_ctl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      );
}

class _CreateDeviceDialog extends ConsumerStatefulWidget {
  const _CreateDeviceDialog({required this.stores, required this.registers});

  final List<AdminStore> stores;
  final List<AdminRegister> registers;

  @override
  ConsumerState<_CreateDeviceDialog> createState() => _CreateDeviceDialogState();
}

class _CreateDeviceDialogState extends ConsumerState<_CreateDeviceDialog> {
  final TextEditingController _nameCtl = TextEditingController();
  final TextEditingController _tidCtl = TextEditingController();
  int? _storeId;
  int? _registerId;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.stores.length == 1) {
      _storeId = widget.stores.first.id;
    }
  }

  @override
  void dispose() {
    _nameCtl.dispose();
    _tidCtl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_nameCtl.text.trim().isEmpty) {
      setState(() => _error = 'Device name is required.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await createDevice(
        ref.read(authServiceProvider),
        name: _nameCtl.text,
        terminalId: _tidCtl.text,
        storeId: _storeId,
        registerId: _registerId,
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
  Widget build(final BuildContext context) {
    final availableRegisters = widget.registers
        .where((r) => r.active && r.boundDeviceId == null && (_storeId == null || r.storeId == _storeId))
        .toList();
    return HeaderedAlertDialog(
      key: const ValueKey('device-create-dialog'),
      closeEnabled: !_busy,
      title: const Text('Add device'),
      content: SizedBox(
        width: (MediaQuery.sizeOf(context).width - 64).clamp(320, 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('device-create-name'),
                controller: _nameCtl,
                enabled: !_busy,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Device name *', hintText: 'Front Counter POS'),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('device-create-terminal-id'),
                controller: _tidCtl,
                enabled: !_busy,
                decoration: const InputDecoration(
                  labelText: 'Terminal ID (optional)',
                  hintText: 'Leave blank to auto-generate POS-XXXXXXXX',
                ),
              ),
              if (widget.stores.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<int?>(
                  key: const ValueKey('device-create-store'),
                  initialValue: _storeId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Store (optional)'),
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('Unassigned')),
                    for (final s in widget.stores)
                      DropdownMenuItem<int?>(value: s.id, child: Text(s.name, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: _busy
                      ? null
                      : (v) => setState(() {
                            _storeId = v;
                            if (_registerId != null &&
                                !widget.registers.any((r) => r.id == _registerId && (v == null || r.storeId == v))) {
                              _registerId = null;
                            }
                          }),
                ),
              ],
              if (availableRegisters.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<int?>(
                  key: ValueKey('device-create-register-$_storeId'),
                  initialValue: availableRegisters.any((r) => r.id == _registerId) ? _registerId : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Bind to register (optional)'),
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('None (bind later)')),
                    for (final r in availableRegisters)
                      DropdownMenuItem<int?>(
                        value: r.id,
                        child: Text('${r.code} — ${r.name}', overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (v) => setState(() {
                            _registerId = v;
                            if (v != null) {
                              final reg = widget.registers.firstWhere((r) => r.id == v);
                              _storeId = reg.storeId;
                            }
                          }),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, key: const ValueKey('device-create-error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        FilledButton(key: const ValueKey('device-create-save'), onPressed: _busy ? null : _save, child: const Text('Create')),
      ],
    );
  }
}
