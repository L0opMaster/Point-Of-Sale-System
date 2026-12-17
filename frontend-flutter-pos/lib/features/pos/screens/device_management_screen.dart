import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/models/managed_device.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/device_management_service.dart';
import '../../../core/services/terminal_id_service.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/register_access.dart';
import '../../../core/widgets/store_filter_dropdown.dart';
import '../../../core/widgets/dialog_header.dart';

/// Settings -> Devices.
///
/// Every device that signs in with a terminal id - POS registers, waiter phones, kitchen screens - with its terminal id, whether it is
/// active or terminated, which store it belongs to, and whether its register is in use. A manager can give a device a recognisable name
/// and terminate one (revoke it: it is signed out, cannot sign in again, and the register it held is freed).
///
/// Which devices are listed, and which may be changed, is the backend's decision: top management reads every device (the phones and
/// screens bound to no register included) and narrows them with the store filter on top, each card naming its store; a branch manager
/// only the devices bound to a register of their own store, with no store filter or store line (it would be their store on every card).
/// This screen only offers the actions a role can try, and shows what the server answered - a refusal changes nothing.
class DeviceManagementScreen extends ConsumerStatefulWidget {
  const DeviceManagementScreen({super.key});

  @override
  ConsumerState<DeviceManagementScreen> createState() => _DeviceManagementScreenState();
}

class _DeviceManagementScreenState extends ConsumerState<DeviceManagementScreen> {
  List<ManagedDevice> _devices = const [];
  bool _loading = true;
  bool _loadFailed = false;
  bool _busy = false;

  /// This installation's own terminal id: it cannot terminate itself (the server refuses too).
  String? _myTerminalId;

  /// Top management's store filter (see [StoreFilter]); null = every store.
  int? _storeFilter;

  /// The store filter and each card's store line: top management only.
  bool get _crossStore => ref.watch(canSwitchStoreProvider);

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() async {
      final mine = await TerminalIdService.getOrCreate();
      if (mounted) setState(() => _myTerminalId = mine);
      await _load();
    });
  }

  Future<void> _load() async {
    if (!mounted) return;
    // without the right to see the list the server would refuse it: show the notice instead of asking
    if (!RegisterAccess.canViewRegisters(ref.read(currentUserProvider))) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final devices = await ref.read(deviceManagementServiceProvider).list(allStores: ref.read(canSwitchStoreProvider));
      if (!mounted) return;
      setState(() {
        _devices = devices;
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
  Future<void> _run(Future<void> Function() action, String doneMessage) async {
    setState(() => _busy = true);
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      await _load();
      messenger.showSnackBar(SnackBar(content: Text(doneMessage), backgroundColor: PosTheme.successGreen));
    } catch (e) {
      final forbidden = e is ApiException && e.statusCode == 403;
      messenger.showSnackBar(
        SnackBar(
          content: Text(forbidden ? l10n.deviceMgmtForbidden : l10n.deviceMgmtActionFailed('$e')),
          backgroundColor: PosTheme.errorRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rename(ManagedDevice d) async {
    final name = await showDialog<String>(context: context, builder: (_) => _RenameDialog(device: d));
    if (name == null || !mounted) return;
    await _run(() => ref.read(deviceManagementServiceProvider).rename(d.deviceId, name), context.l10n.deviceMgmtRenamed);
  }

  Future<void> _terminate(ManagedDevice d) async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final l10n = ctx.l10n;
        return HeaderedAlertDialog(
          key: const ValueKey('device-terminate-dialog'),
          icon: Icons.warning_amber_rounded,
          title: Text(l10n.deviceMgmtTerminateTitle(d.displayName)),
          content: Text(d.inUse ? '${l10n.deviceMgmtTerminateBody}\n\n${l10n.deviceMgmtTerminateShiftNote}' : l10n.deviceMgmtTerminateBody),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(l10n.commonCancel)),
            FilledButton(
              key: const ValueKey('device-terminate-confirm'),
              style: FilledButton.styleFrom(backgroundColor: PosTheme.errorRed),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.deviceMgmtTerminateConfirm),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    await _run(() => ref.read(deviceManagementServiceProvider).terminate(d.deviceId), context.l10n.deviceMgmtTerminated);
  }

  Future<void> _reinstate(ManagedDevice d) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final l10n = ctx.l10n;
        return HeaderedAlertDialog(
          key: const ValueKey('device-reinstate-dialog'),
          title: Text(l10n.deviceMgmtReinstateTitle(d.displayName)),
          content: Text(l10n.deviceMgmtReinstateBody),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(l10n.commonCancel)),
            FilledButton(
              key: const ValueKey('device-reinstate-confirm'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.deviceMgmtReinstateConfirm),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    await _run(() => ref.read(deviceManagementServiceProvider).reinstate(d.deviceId), context.l10n.deviceMgmtReinstated);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final user = ref.watch(currentUserProvider);
    // The store context changed (another account's session, a rebound device): read the list again.
    ref.listen<int>(storeContextProvider.select((c) => c.epoch), (_, __) => _load());
    final storeOptions = StoreFilter.storesOf<ManagedDevice>(_devices, (d) => d.storeId, (d) => d.storeName);
    final crossStore = _crossStore && storeOptions.length > 1;
    final shown = crossStore
        ? _devices.where((d) => StoreFilter.matches(_storeFilter, [if (d.storeId != null) d.storeId!])).toList()
        : _devices;

    final canView = RegisterAccess.canViewRegisters(user);
    final canRename = RegisterAccess.canRenameDevices(user);
    final canTerminate = RegisterAccess.canTerminateDevices(user);
    final canReinstate = RegisterAccess.canReinstateDevices(user);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.deviceMgmtTitle),
        actions: [
          IconButton(
            key: const ValueKey('devices-refresh'),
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
                child: Text(l10n.deviceMgmtNotAllowed, key: const ValueKey('devices-not-allowed'), textAlign: TextAlign.center),
              ),
            )
          : _loading
              ? const Center(child: CircularProgressIndicator())
              : _loadFailed
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(l10n.deviceMgmtLoadFailed, key: const ValueKey('devices-load-failed')),
                          const SizedBox(height: 8),
                          TextButton(onPressed: _load, child: Text(l10n.commonRetry)),
                        ],
                      ),
                    )
                  : _devices.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(l10n.deviceMgmtEmpty, key: const ValueKey('devices-empty')),
                          ),
                        )
                      : ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            if (crossStore)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: StoreFilterDropdown(
                                    stores: storeOptions,
                                    value: _storeFilter,
                                    onChanged: (v) => setState(() => _storeFilter = v),
                                  ),
                                ),
                              ),
                            if (shown.isEmpty)
                              Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(l10n.deviceMgmtEmpty, key: const ValueKey('devices-empty'), textAlign: TextAlign.center),
                              ),
                            for (final d in shown) _deviceCard(d, canRename, canTerminate, canReinstate, showStore: crossStore),
                          ],
                        ),
    );
  }

  /// POS registers, waiter phones and kitchen screens are told apart by the prefix each app puts on its terminal id.
  static IconData _iconFor(String terminalId) {
    if (terminalId.startsWith('WAITER-')) return Icons.phone_android_outlined;
    if (terminalId.startsWith('KITCHEN-')) return Icons.soup_kitchen_outlined;
    if (terminalId.startsWith('POS-')) return Icons.point_of_sale_outlined;
    return Icons.devices_other_outlined;
  }

  Widget _chip(String text, Color color, {Key? key}) => Container(
        key: key,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
      );

  Widget _deviceCard(ManagedDevice d, bool canRename, bool canTerminate, bool canReinstate, {required bool showStore}) {
    final l10n = context.l10n;
    final mine = d.terminalId == _myTerminalId;
    final muted = d.isTerminated ? Colors.black45 : null;
    final lastSeen = d.lastSeenAt == null ? null : DateFormat('yyyy-MM-dd HH:mm').format(d.lastSeenAt!);
    final lastUser = [
      if ((d.lastUserName ?? '').isNotEmpty) d.lastUserName!,
      if (lastSeen != null) lastSeen,
    ].join(' · ');
    final detailStyle = TextStyle(fontSize: 12, color: muted ?? Colors.black54);

    return Card(
      key: ValueKey('device-${d.deviceId}'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(_iconFor(d.terminalId), color: muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.displayName,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: muted),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          d.isTerminated
                              ? _chip(l10n.deviceMgmtStatusTerminated, PosTheme.errorRed, key: ValueKey('device-status-${d.deviceId}'))
                              : _chip(l10n.deviceMgmtStatusActive, PosTheme.successGreen, key: ValueKey('device-status-${d.deviceId}')),
                          if (d.inUse && !d.isTerminated)
                            _chip(l10n.deviceMgmtInUse, Colors.orange.shade800, key: ValueKey('device-in-use-${d.deviceId}')),
                          if (mine) _chip(l10n.deviceMgmtThisDevice, Colors.blueGrey, key: ValueKey('device-this-${d.deviceId}')),
                          if (d.enrolled && !d.isTerminated)
                            _chip(l10n.deviceMgmtEnrolled, Colors.indigo, key: ValueKey('device-enrolled-${d.deviceId}')),
                        ],
                      ),
                    ],
                  ),
                ),
                if (canRename)
                  IconButton(
                    key: ValueKey('device-rename-${d.deviceId}'),
                    icon: const Icon(Icons.edit_outlined),
                    tooltip: l10n.deviceMgmtRename,
                    onPressed: _busy ? null : () => _rename(d),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SelectableText(l10n.deviceMgmtTerminalId(d.terminalId), key: ValueKey('device-terminal-${d.deviceId}'), style: detailStyle),
            if (showStore)
              Text(
                d.hasStore ? l10n.deviceMgmtStore(d.storeName ?? '${d.storeId}') : l10n.deviceMgmtNoStore,
                key: ValueKey('device-store-${d.deviceId}'),
                style: detailStyle,
              ),
            if (d.registerLabel != null) Text(l10n.deviceMgmtRegister(d.registerLabel!), style: detailStyle),
            if (lastUser.isNotEmpty) Text(l10n.deviceMgmtLastUser(lastUser), style: detailStyle),
            if (canReinstate && d.isTerminated)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: ValueKey('device-reinstate-${d.deviceId}'),
                  onPressed: _busy ? null : () => _reinstate(d),
                  icon: const Icon(Icons.restore),
                  label: Text(l10n.deviceMgmtReinstate),
                ),
              ),
            if (canTerminate && d.active && !mine)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: ValueKey('device-terminate-${d.deviceId}'),
                  style: TextButton.styleFrom(foregroundColor: PosTheme.errorRed),
                  onPressed: _busy ? null : () => _terminate(d),
                  icon: const Icon(Icons.block),
                  label: Text(l10n.deviceMgmtTerminate),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The rename form. It owns its text controller: the dialog is still on screen while it animates out, so a controller disposed by the
/// caller right after `showDialog` returns would still be in use.
class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.device});

  final ManagedDevice device;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.device.name ?? '');
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return HeaderedAlertDialog(
      title: Text(l10n.deviceMgmtRename),
      content: Form(
        key: _formKey,
        child: SizedBox(
          width: 380,
          child: TextFormField(
            key: const ValueKey('device-name-field'),
            controller: _controller,
            autofocus: true,
            maxLength: 120,
            decoration: InputDecoration(labelText: l10n.deviceMgmtNameLabel, hintText: widget.device.terminalId),
            validator: (v) => (v == null || v.trim().isEmpty) ? l10n.deviceMgmtNameRequired : null,
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.commonCancel)),
        FilledButton(
          key: const ValueKey('device-name-save'),
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.of(context).pop(_controller.text.trim());
          },
          child: Text(l10n.commonSave),
        ),
      ],
    );
  }
}
