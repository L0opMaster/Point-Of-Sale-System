import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/models/device_register_context.dart';
import '../../../core/models/register_option.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/device_register_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/providers/register_management_provider.dart';
import '../../../core/services/device_enrollment_service.dart';
import '../../../core/services/register_binding_errors.dart';
import '../../../core/services/terminal_id_service.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/register_access.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../widgets/device_security_card.dart';
import '../../../core/widgets/dialog_header.dart';

/// Settings -> Register & POS Device.
///
/// Shows this POS's terminal id (device identity) apart from the register it
/// is assigned to (cash-drawer identity), and lets an authorized user assign,
/// change or remove that assignment. Nothing is ever assigned automatically:
/// every change is picked by a person and confirmed. The backend enforces the
/// rules; this screen only offers what the user is allowed to try.
class RegisterDeviceScreen extends ConsumerStatefulWidget {
  const RegisterDeviceScreen({super.key});

  @override
  ConsumerState<RegisterDeviceScreen> createState() => _RegisterDeviceScreenState();
}

class _RegisterDeviceScreenState extends ConsumerState<RegisterDeviceScreen> {
  @override
  void initState() {
    super.initState();
    // One look at the backend when the screen opens (not on rebuilds).
    Future<void>.microtask(() {
      if (mounted) ref.read(deviceRegisterProvider.notifier).refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final device = ref.watch(deviceRegisterProvider);
    final mgmt = ref.watch(registerManagementProvider);
    final user = ref.watch(currentUserProvider);
    final canManage = RegisterAccess.canManageDeviceRegister(user);
    final canSelfRegister = RegisterAccess.canSelfRegisterDevice(user);
    final canForceUnbind = RegisterAccess.canForceUnbindDevice(user);
    final policy = ref.watch(deviceControlPolicyProvider);
    final enrolled = ref.watch(deviceEnrolledProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.registerDeviceTitle),
        actions: [
          IconButton(
            key: const ValueKey('register-device-refresh'),
            icon: const Icon(Icons.refresh),
            tooltip: l10n.commonRetry,
            onPressed: mgmt.busy ? null : () => ref.read(deviceRegisterProvider.notifier).refresh(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!policy.requireDeviceRegisterBinding)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: _MessageCard(
                key: ValueKey('register-device-flexible-notice'),
                text: 'Flexible Mode: Register binding is optional. POS sales and shifts work without assigning a register.',
              ),
            ),
          device.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => _MessageCard(
              key: const ValueKey('register-device-load-error'),
              text: l10n.registerDeviceLoadFailed,
              error: true,
            ),
            data: (context0) => _DeviceCard(
              context0: context0,
              canManage: canManage,
              canSelfRegister: canSelfRegister,
              mgmt: mgmt,
              onAssign: (c) => _assign(c, rebind: false),
              onChange: (c) => _assign(c, rebind: true),
              onRemove: _remove,
            ),
          ),
          // whether this POS is enrolled (a device secret, so a copied terminal id cannot sign in as it), and how to enroll
          if (policy.requireDeviceSecret || enrolled == true)
            const DeviceSecurityCard(),
          if (mgmt.failure != null)
            _MessageCard(
              key: const ValueKey('register-device-failure'),
              text: _failureText(l10n, mgmt),
              error: true,
            ),
          if (mgmt.failure == RegisterBindingFailure.alreadyAssigned &&
              mgmt.conflictRegisterId != null &&
              canForceUnbind)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton(
                key: const ValueKey('register-force-unbind'),
                style: FilledButton.styleFrom(backgroundColor: PosTheme.errorRed),
                onPressed: mgmt.busy ? null : _forceUnbind,
                child: Text(mgmt.operation == RegisterOperation.forceUnbinding
                    ? l10n.registerDeviceForceUnbinding
                    : l10n.registerDeviceForceUnbind),
              ),
            ),
        ],
      ),
    );
  }

  String _failureText(AppLocalizations l10n, RegisterManagementState s) => switch (s.failure!) {
        RegisterBindingFailure.forbidden => l10n.registerDeviceErrForbidden,
        RegisterBindingFailure.activeShift => l10n.registerDeviceErrActiveShift,
        RegisterBindingFailure.alreadyAssigned => l10n.registerDeviceErrAlreadyAssigned,
        RegisterBindingFailure.inactive => l10n.registerDeviceErrInactive,
        RegisterBindingFailure.mismatch => l10n.registerDeviceErrMismatch,
        RegisterBindingFailure.notFound => l10n.registerDeviceErrNotFound,
        RegisterBindingFailure.network => l10n.registerDeviceErrNetwork,
        RegisterBindingFailure.server => l10n.registerDeviceErrServer,
        RegisterBindingFailure.other => l10n.registerDeviceErrOther(s.failureDetail ?? ''),
      };

  Future<void> _assign(DeviceRegisterContext c, {required bool rebind}) async {
    final deviceId = c.deviceId;
    if (deviceId == null) return;
    final notifier = ref.read(registerManagementProvider.notifier);
    notifier.clearFailure();
    await notifier.loadOptions();
    if (!mounted) return;
    if (ref.read(registerManagementProvider).failure != null) return;

    final options = _eligible(ref.read(registerManagementProvider).options, c);
    final chosen = await showDialog<RegisterOption>(
      context: context,
      builder: (_) => _RegisterPickerDialog(options: options, rebind: rebind),
    );
    if (chosen == null || !mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final l10n = ctx.l10n;
        return HeaderedAlertDialog(
          key: const ValueKey('register-confirm-dialog'),
          title: Text(rebind
              ? l10n.registerDeviceConfirmChangeTitle
              : l10n.registerDeviceConfirmAssignTitle(chosen.label)),
          content: Text(rebind
              ? l10n.registerDeviceConfirmChangeBody(c.registerLabelWithName, chosen.label)
              : l10n.registerDeviceConfirmAssignBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.commonCancel),
            ),
            FilledButton(
              key: const ValueKey('register-confirm-action'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(rebind
                  ? l10n.registerDeviceConfirmChangeAction
                  : l10n.registerDeviceConfirmAssignAction),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    final bool canManage = RegisterAccess.canManageDeviceRegister(ref.read(currentUserProvider));
    final ok = (!canManage && !rebind)
        ? await notifier.assignCurrent(chosen.id)
        : await notifier.assign(deviceId, chosen.id, rebind: rebind);
    if (ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(rebind ? context.l10n.registerDeviceChanged : context.l10n.registerDeviceAssigned),
        backgroundColor: PosTheme.successGreen,
      ));
    }
  }

  Future<void> _forceUnbind() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final l10n = ctx.l10n;
        return HeaderedAlertDialog(
          key: const ValueKey('register-confirm-dialog'),
          title: Text(l10n.registerDeviceForceUnbindTitle),
          content: Text(l10n.registerDeviceForceUnbindBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.commonCancel),
            ),
            FilledButton(
              key: const ValueKey('register-confirm-action'),
              style: FilledButton.styleFrom(backgroundColor: PosTheme.errorRed),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.registerDeviceForceUnbindAction),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    final ok = await ref.read(registerManagementProvider.notifier).forceUnbindAndRetry();
    if (ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(context.l10n.registerDeviceAssigned),
        backgroundColor: PosTheme.successGreen,
      ));
    }
  }

  Future<void> _remove(DeviceRegisterContext c) async {
    final deviceId = c.deviceId;
    if (deviceId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final l10n = ctx.l10n;
        return HeaderedAlertDialog(
          key: const ValueKey('register-confirm-dialog'),
          title: Text(l10n.registerDeviceConfirmRemoveTitle),
          content: Text(l10n.registerDeviceConfirmRemoveBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.commonCancel),
            ),
            FilledButton(
              key: const ValueKey('register-confirm-action'),
              style: FilledButton.styleFrom(backgroundColor: PosTheme.errorRed),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.registerDeviceConfirmRemoveAction),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    final ok = await ref.read(registerManagementProvider.notifier).remove(deviceId);
    if (ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(context.l10n.registerDeviceRemoved),
        backgroundColor: PosTheme.successGreen,
      ));
    }
  }

  /// What the picker offers. A device already on a register stays in that
  /// register's store: moving it to another store is a store-administration
  /// action this screen deliberately does not offer. A device with no register
  /// yet may take any active register (labelled with its store).
  List<RegisterOption> _eligible(List<RegisterOption> all, DeviceRegisterContext c) {
    return all.where((r) {
      if (!r.active) return false;
      if (c.deviceBound) {
        if (r.id == c.registerId) return false;
        if (c.storeId != null && r.storeId != c.storeId) return false;
      }
      return true;
    }).toList();
  }
}

extension on DeviceRegisterContext {
  String get registerLabelWithName {
    final code = registerCode ?? '';
    final name = registerName ?? '';
    if (name.isEmpty || name == code) return code;
    return '$code — $name';
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({
    required this.context0,
    required this.canManage,
    required this.canSelfRegister,
    required this.mgmt,
    required this.onAssign,
    required this.onChange,
    required this.onRemove,
  });

  final DeviceRegisterContext? context0;
  final bool canManage;
  final bool canSelfRegister;
  final RegisterManagementState mgmt;
  final ValueChanged<DeviceRegisterContext> onAssign;
  final ValueChanged<DeviceRegisterContext> onChange;
  final ValueChanged<DeviceRegisterContext> onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final c = context0;
    final bound = c?.deviceBound ?? false;
    final known = c?.deviceKnown ?? false;

    return Container(
      padding: const EdgeInsets.all(PosTheme.spacingLg),
      decoration: BoxDecoration(
        color: PosTheme.backgroundCardOf(context),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        border: Border.all(color: PosTheme.borderColorOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.registerDevicePosDevice,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          // Device identity: read-only, never editable.
          _caption(context, l10n.registerDeviceTerminalId),
          FutureBuilder<String>(
            future: TerminalIdService.getOrCreate(),
            builder: (ctx, snap) => Row(
              children: [
                Expanded(
                  child: SelectableText(
                    snap.data ?? '…',
                    key: const ValueKey('register-device-terminal'),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
                  ),
                ),
                IconButton(
                  key: const ValueKey('register-device-copy'),
                  icon: const Icon(Icons.copy, size: 18),
                  tooltip: l10n.registerDeviceCopyTerminal,
                  onPressed: snap.data == null
                      ? null
                      : () async {
                          await Clipboard.setData(ClipboardData(text: snap.data!));
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(content: Text(l10n.registerDeviceCopied)),
                            );
                          }
                        },
                ),
              ],
            ),
          ),
          const Divider(height: 28),
          // Register identity.
          _caption(context, bound ? l10n.registerDeviceAssignedRegister : l10n.registerDeviceRegister),
          if (bound) ...[
            Text(c!.registerCode ?? '',
                key: const ValueKey('register-device-code'),
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            if ((c.registerName ?? '').isNotEmpty && c.registerName != c.registerCode)
              Text(c.registerName!, key: const ValueKey('register-device-name')),
            const SizedBox(height: 12),
            _caption(context, l10n.registerDeviceStore),
            Text(c.storeName ?? '', key: const ValueKey('register-device-store')),
            const SizedBox(height: 12),
            _caption(context, l10n.registerDeviceStatus),
            Text(l10n.registerDeviceStatusAssigned,
                key: const ValueKey('register-device-status'),
                style: TextStyle(color: PosTheme.primaryGreen, fontWeight: FontWeight.w600)),
          ] else ...[
            Text(l10n.registerDeviceNotAssigned,
                key: const ValueKey('register-device-not-assigned'),
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(l10n.registerDeviceUnassignedInfo),
          ],
          const SizedBox(height: 16),
          if (c != null && !known)
            Text(l10n.registerDeviceUnknownDevice, key: const ValueKey('register-device-unknown'))
          else if (c != null && (canManage || (!bound && canSelfRegister)))
            ..._actions(context, c, bound)
          else if (c != null && !bound)
            Text(l10n.registerDeviceContactManager, key: const ValueKey('register-device-contact-manager')),
        ],
      ),
    );
  }

  List<Widget> _actions(BuildContext context, DeviceRegisterContext c, bool bound) {
    final l10n = context.l10n;
    final busy = mgmt.busy;
    String label(String idle, String working, RegisterOperation op) =>
        mgmt.operation == op ? working : idle;
    if (!bound) {
      return [
        FilledButton(
          key: const ValueKey('register-assign'),
          onPressed: busy ? null : () => onAssign(c),
          child: Text(label(l10n.registerDeviceAssign, l10n.registerDeviceAssigning, RegisterOperation.assigning)),
        ),
      ];
    }
    return [
      FilledButton(
        key: const ValueKey('register-change'),
        onPressed: busy ? null : () => onChange(c),
        child: Text(label(l10n.registerDeviceChange, l10n.registerDeviceChanging, RegisterOperation.changing)),
      ),
      const SizedBox(height: 8),
      OutlinedButton(
        key: const ValueKey('register-remove'),
        style: OutlinedButton.styleFrom(foregroundColor: PosTheme.errorRed),
        onPressed: busy ? null : () => onRemove(c),
        child: Text(label(l10n.registerDeviceRemove, l10n.registerDeviceRemoving, RegisterOperation.removing)),
      ),
    ];
  }

  Widget _caption(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Text(text,
            style: TextStyle(fontSize: 12, color: PosTheme.textSecondaryOf(context))),
      );
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({super.key, required this.text, this.error = false});
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final color = error ? PosTheme.errorRed : PosTheme.primaryGreen;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color),
      ),
      child: Text(text, style: TextStyle(color: color)),
    );
  }
}

class _RegisterPickerDialog extends StatefulWidget {
  const _RegisterPickerDialog({required this.options, required this.rebind});
  final List<RegisterOption> options;
  final bool rebind;

  @override
  State<_RegisterPickerDialog> createState() => _RegisterPickerDialogState();
}

class _RegisterPickerDialogState extends State<_RegisterPickerDialog> {
  RegisterOption? _selected;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return HeaderedAlertDialog(
      key: const ValueKey('register-picker-dialog'),
      title: Text(l10n.registerDevicePickTitle),
      content: SizedBox(
        width: 420,
        child: widget.options.isEmpty
            ? Text(l10n.registerDeviceNoRegisters, key: const ValueKey('register-picker-empty'))
            : RadioGroup<int>(
                groupValue: _selected?.id,
                onChanged: (id) => setState(
                    () => _selected = widget.options.firstWhere((o) => o.id == id)),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final o in widget.options)
                      RadioListTile<int>(
                        key: ValueKey('register-option-${o.id}'),
                        value: o.id,
                        title: Text(o.label),
                        subtitle: Text([
                          if ((o.storeName ?? '').isNotEmpty) o.storeName!,
                          if (o.inUse) l10n.registerDeviceInUseTag,
                        ].join(' · ')),
                      ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          key: const ValueKey('register-picker-confirm'),
          onPressed: _selected == null ? null : () => Navigator.of(context).pop(_selected),
          child: Text(widget.rebind ? l10n.registerDeviceChange : l10n.registerDeviceAssign),
        ),
      ],
    );
  }
}
