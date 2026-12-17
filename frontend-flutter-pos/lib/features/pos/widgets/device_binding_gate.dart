import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/models/register_option.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/device_register_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/providers/register_management_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/services/register_binding_errors.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/register_access.dart';

/// Keeps the Register (cart) and the Shift screen out of reach of a POS device that is not bound to a register.
///
/// Nothing is guessed for an unbound device: whoever holds `SHIFTS_REGISTERS_BIND_DEVICE` can bind a register right from
/// this gate (or open Register & POS Device for full setup), everyone else is told to ask a system administrator. The device
/// status is the one [deviceRegisterProvider] loads from `GET /api/devices/current`; until it has answered (or when it could
/// not be asked) the page stays closed too. The server refuses to open a shift from an unbound device as well
/// (`DEVICE_NOT_REGISTERED`) - this only decides what is offered.
///
/// Approved exceptions: the device setup pages are never behind this gate (they are how a device gets bound), and a page opened with
/// [allowTopManagement] (the Dashboard) lets top management through on any device - the server exempts all-stores callers from its own
/// device check too (DeviceContextFilter, `SYSTEM_GLOBAL_ACCESS`). Everyone else needs the bound device there as well.
class DeviceBindingGate extends ConsumerWidget {
  const DeviceBindingGate({super.key, required this.child, this.allowTopManagement = false});

  final Widget child;

  /// Let top management (the server's `allStoresAccess`) through without a bound device.
  final bool allowTopManagement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return child; // signed out: the login flow owns the screen
    if (allowTopManagement && ref.watch(hasBackofficeAccessProvider)) return child;
    // Flexible / Easy Mode (V222): when Super Admin turns register binding OFF, POS & Shifts open immediately.
    final bool requireRegisterBinding =
        ref.watch(deviceControlPolicyProvider.select((p) => p.requireDeviceRegisterBinding));
    if (!requireRegisterBinding) return child;
    final device = ref.watch(deviceRegisterProvider);
    final mgmt = ref.watch(registerManagementProvider);
    return device.when(
      loading: () => const _GateScaffold(key: ValueKey('device-gate-loading'), child: CircularProgressIndicator()),
      error: (_, __) => _GateScaffold(
        key: const ValueKey('device-gate-load-failed'),
        child: _GateCard(
          icon: Icons.cloud_off_outlined,
          title: context.l10n.deviceGateNotRegisteredTitle,
          body: context.l10n.deviceGateLoadFailedBody,
          actions: [_refreshButton(context, ref), _logoutButton(context, ref)],
        ),
      ),
      data: (context0) {
        if (context0 == null) {
          // not asked yet (the provider loads right after sign-in)
          return const _GateScaffold(key: ValueKey('device-gate-loading'), child: CircularProgressIndicator());
        }
        if (context0.deviceBound || !context0.requireRegisterBinding) return child;
        final l10n = context.l10n;
        if (RegisterAccess.canSelfRegisterDevice(user)) {
          final bool canFullSetup = RegisterAccess.canManageDeviceRegister(user);
          final bool showDeviceControls =
              ref.watch(deviceControlPolicyProvider.select((p) => p.showPosDeviceControls));
          final bool terminalsEnabled = user.hasModule(ModuleKeys.selfServiceTerminals);
          final bool branchesEnabled = user.hasModule(ModuleKeys.selfServiceBranches);
          final bool canOpenSetup = canFullSetup && showDeviceControls && terminalsEnabled;
          final bool canOpenStores = canFullSetup && ((showDeviceControls && terminalsEnabled) || branchesEnabled);
          final String? tid = context0.terminalId;
          return _GateScaffold(
            key: const ValueKey('device-gate-unbound-manager'),
            child: _GateCard(
              icon: Icons.link_off_outlined,
              title: l10n.deviceGateUnboundTitle,
              body: l10n.deviceGateUnboundBody,
              deviceIdBadge: tid != null && tid.isNotEmpty ? tid : null,
              actions: [
                if (context0.deviceId != null || !canFullSetup)
                  FilledButton.icon(
                    key: const ValueKey('device-gate-quick-bind'),
                    icon: mgmt.busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.point_of_sale_rounded),
                    label: Text(mgmt.busy ? l10n.commonLoading : 'Bind Register & Open'),
                    onPressed: mgmt.busy
                        ? null
                        : () => _quickBind(
                              context,
                              ref,
                              context0.deviceId,
                              useSelfRegister: !canFullSetup || context0.deviceId == null,
                              canFullSetup: canFullSetup,
                              canOpenStores: canOpenStores,
                            ),
                  ),
                if (canOpenSetup)
                  OutlinedButton.icon(
                    key: const ValueKey('device-gate-open-setup'),
                    icon: const Icon(Icons.settings_outlined),
                    label: Text(l10n.deviceGateOpenSetup),
                    onPressed: () async {
                      await Navigator.of(context).pushNamed('/register-device');
                      if (context.mounted) {
                        await ref.read(deviceRegisterProvider.notifier).refresh();
                      }
                    },
                  ),
                _refreshButton(context, ref),
              ],
            ),
          );
        }
        final String? tid = context0.terminalId;
        return _GateScaffold(
          key: const ValueKey('device-gate-unbound-cashier'),
          child: _GateCard(
            icon: Icons.point_of_sale_outlined,
            title: l10n.deviceGateNotRegisteredTitle,
            body: l10n.deviceGateNotRegisteredBody,
            deviceIdBadge: tid != null && tid.isNotEmpty ? tid : null,
            actions: [
              if (tid != null && tid.isNotEmpty)
                OutlinedButton.icon(
                  key: const ValueKey('device-gate-copy-id'),
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('Copy Device ID'),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: tid));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Device ID copied')),
                    );
                  },
                ),
              _refreshButton(context, ref),
              _logoutButton(context, ref),
            ],
          ),
        );
      },
    );
  }

  Future<void> _quickBind(
    BuildContext context,
    WidgetRef ref,
    int? deviceId, {
    bool useSelfRegister = false,
    bool canFullSetup = true,
    bool canOpenStores = true,
  }) async {
    final notifier = ref.read(registerManagementProvider.notifier);
    notifier.clearFailure();
    await notifier.loadOptions();
    if (!context.mounted) return;
    final state = ref.read(registerManagementProvider);
    if (state.failure != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_failureMessage(context, state)), backgroundColor: PosTheme.errorRed),
      );
      return;
    }
    final active = state.options.where((r) => r.active).toList();
    if (active.isEmpty) {
      final openStores = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('No Active Registers'),
          content: Text(
            canOpenStores
                ? 'No active registers were found. Create or activate a register in Stores & Registers first.'
                : 'No active registers are available for your store yet. Please ask an administrator to create one.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(ctx.l10n.commonCancel)),
            if (canOpenStores)
              FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Open Stores & Registers')),
          ],
        ),
      );
      if (openStores == true && canOpenStores && context.mounted) {
        await Navigator.of(context).pushNamed('/stores-registers');
        if (context.mounted) await ref.read(deviceRegisterProvider.notifier).refresh();
      }
      return;
    }

    final free = active.where((r) => !r.inUse).toList();
    final RegisterOption? singleFree = free.length == 1 ? free.first : null;

    final chosen = await showDialog<RegisterOption>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('device-gate-quick-bind-dialog'),
        title: const Text('Select a Register'),
        content: SizedBox(
          width: 400,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: active.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final r = active[i];
                final bool recommended = singleFree != null && r.id == singleFree.id;
                return ListTile(
                  key: ValueKey('quick-bind-register-${r.id}'),
                  selected: recommended,
                  leading: Icon(
                    Icons.point_of_sale_outlined,
                    color: r.inUse ? PosTheme.textSecondaryOf(ctx) : PosTheme.primaryGreen,
                  ),
                  title: Text(r.label),
                  subtitle: r.storeName != null && r.storeName!.isNotEmpty ? Text(r.storeName!) : null,
                  trailing: r.inUse
                      ? const Chip(label: Text('In use'), visualDensity: VisualDensity.compact)
                      : const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(ctx).pop(r),
                );
              },
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(ctx.l10n.commonCancel)),
          if (singleFree != null)
            FilledButton.icon(
              icon: const Icon(Icons.check, size: 18),
              label: Text('Bind ${singleFree.label}'),
              onPressed: () => Navigator.of(ctx).pop(singleFree),
            ),
        ],
      ),
    );
    if (chosen == null || !context.mounted) return;

    final ok = (useSelfRegister || deviceId == null)
        ? await notifier.assignCurrent(chosen.id)
        : await notifier.assign(deviceId, chosen.id, rebind: false);
    if (!context.mounted) return;
    if (!ok) {
      final failed = ref.read(registerManagementProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_failureMessage(context, failed)), backgroundColor: PosTheme.errorRed),
      );
    }
  }

  String _failureMessage(BuildContext context, RegisterManagementState s) {
    final l10n = context.l10n;
    return switch (s.failure) {
      RegisterBindingFailure.forbidden => l10n.registerDeviceErrForbidden,
      RegisterBindingFailure.activeShift => l10n.registerDeviceErrActiveShift,
      RegisterBindingFailure.alreadyAssigned => l10n.registerDeviceErrAlreadyAssigned,
      RegisterBindingFailure.inactive => l10n.registerDeviceErrInactive,
      RegisterBindingFailure.mismatch => l10n.registerDeviceErrMismatch,
      RegisterBindingFailure.notFound => l10n.registerDeviceErrNotFound,
      RegisterBindingFailure.network => l10n.registerDeviceErrNetwork,
      RegisterBindingFailure.server => l10n.registerDeviceErrServer,
      RegisterBindingFailure.other => l10n.registerDeviceErrOther(s.failureDetail ?? ''),
      null => l10n.registerDeviceLoadFailed,
    };
  }

  Widget _refreshButton(BuildContext context, WidgetRef ref) => OutlinedButton.icon(
        key: const ValueKey('device-gate-refresh'),
        icon: const Icon(Icons.refresh),
        label: Text(context.l10n.deviceGateRefresh),
        onPressed: () async {
          try {
            await ref.read(permissionSyncProvider).refreshNow(force: true);
          } catch (_) {}
          await ref.read(deviceRegisterProvider.notifier).refresh();
        },
      );

  Widget _logoutButton(BuildContext context, WidgetRef ref) => TextButton.icon(
        key: const ValueKey('device-gate-logout'),
        icon: const Icon(Icons.logout_rounded),
        label: Text(context.l10n.authLogout),
        style: TextButton.styleFrom(foregroundColor: PosTheme.errorRed),
        onPressed: () async {
          final navigator = Navigator.of(context);
          await ref.read(authProvider.notifier).logout();
          if (!navigator.mounted) return;
          await navigator.pushNamedAndRemoveUntil('/login', (route) => false);
        },
      );
}

class _GateScaffold extends StatelessWidget {
  const _GateScaffold({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Scaffold(
      appBar: canPop
          ? AppBar(
              key: const ValueKey('device-gate-appbar'),
              backgroundColor: Colors.transparent,
              elevation: 0,
              foregroundColor: onSurface,
              iconTheme: IconThemeData(color: onSurface),
            )
          : null,
      body: SafeArea(child: Center(child: Padding(padding: const EdgeInsets.all(24), child: child))),
    );
  }
}

class _GateCard extends StatelessWidget {
  const _GateCard({
    required this.icon,
    required this.title,
    required this.body,
    required this.actions,
    this.deviceIdBadge,
  });

  final IconData icon;
  final String title;
  final String body;
  final List<Widget> actions;
  final String? deviceIdBadge;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 48, color: PosTheme.primaryGreen),
                const SizedBox(height: 16),
                Text(title, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(body, style: TextStyle(color: PosTheme.textSecondaryOf(context)), textAlign: TextAlign.center),
                if (deviceIdBadge != null) ...[
                  const SizedBox(height: 12),
                  Chip(
                    avatar: const Icon(Icons.devices_outlined, size: 16),
                    label: SelectableText('Device ID: $deviceIdBadge', style: const TextStyle(fontSize: 12)),
                  ),
                ],
                const SizedBox(height: 20),
                Wrap(spacing: 12, runSpacing: 8, alignment: WrapAlignment.center, children: actions),
              ],
            ),
          ),
        ),
      );
}
