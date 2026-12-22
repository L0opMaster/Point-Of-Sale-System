import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/device_status_provider.dart';
import '../../../l10n/generated/app_localizations.dart';

/// The device is signed in but no manager has put it in a branch yet: nothing store-bound may open. It says so, shows the device id so
/// the manager can find it in Devices, and offers Refresh (ask again) and Sign out.
class AwaitingAssignmentScreen extends ConsumerWidget {
  const AwaitingAssignmentScreen({super.key, this.terminalId});

  final String? terminalId;

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return _GateScaffold(
      key: const ValueKey<String>('device-gate-awaiting-assignment'),
      icon: Icons.store_mall_directory_outlined,
      title: l10n.deviceGateAwaitingTitle,
      body: l10n.deviceGateAwaitingBody,
      detail: terminalId == null ? null : l10n.deviceGateDeviceId(terminalId!),
      copyValue: terminalId,
    );
  }
}

/// The assignment could not be read (no connection, server down). The app stays closed rather than guessing a branch.
class DeviceCheckFailedScreen extends ConsumerWidget {
  const DeviceCheckFailedScreen({super.key});

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return _GateScaffold(
      key: const ValueKey<String>('device-gate-load-failed'),
      icon: Icons.cloud_off_outlined,
      title: l10n.deviceGateLoadFailedTitle,
      body: l10n.deviceGateLoadFailedBody,
    );
  }
}

class _GateScaffold extends ConsumerWidget {
  const _GateScaffold({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.detail,
    this.copyValue,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? detail;
  final String? copyValue;

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Icon(icon, size: 64, color: theme.colorScheme.primary),
                  const SizedBox(height: 24),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  Text(body,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge),
                  if (detail != null) ...<Widget>[
                    const SizedBox(height: 12),
                    SelectableText(
                      detail!,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 4),
                    Center(
                      child: TextButton.icon(
                        icon: const Icon(Icons.copy, size: 16),
                        label: Text(l10n.deviceGateCopyId),
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(text: copyValue ?? detail!),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(l10n.deviceGateIdCopied)),
                          );
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 32),
                  FilledButton.icon(
                    key: const ValueKey<String>('device-gate-refresh'),
                    icon: const Icon(Icons.refresh),
                    label: Text(l10n.deviceGateRefresh),
                    onPressed: () => ref.invalidate(deviceAssignmentProvider),
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    key: const ValueKey<String>('device-gate-logout'),
                    icon: const Icon(Icons.logout),
                    label: Text(l10n.deviceGateLogout),
                    style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.error),
                    onPressed: () => ref.read(authProvider.notifier).logout(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown on the login screen after a manager terminated this device.
class DeviceRevokedBanner extends StatelessWidget {
  const DeviceRevokedBanner({super.key});

  @override
  Widget build(final BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey<String>('device-revoked-banner'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(Icons.block, color: scheme.onErrorContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.deviceRevokedTitle,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: scheme.onErrorContainer,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.deviceRevokedBody,
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
