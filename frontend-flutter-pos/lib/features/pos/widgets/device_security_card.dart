import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/device_enrollment_service.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/register_access.dart';
import '../../../core/widgets/dialog_header.dart';

/// Register & POS Device -> Device security: whether THIS POS is enrolled (holds a device secret, so a copied terminal id cannot sign in
/// as it), and - for whoever may bind devices (`SHIFTS_REGISTERS_BIND_DEVICE`, the server's rule for issuing codes) - the two ways to
/// enroll: this device at once, or a one-time code to type on another device (at its login screen). See [DeviceEnrollmentService].
class DeviceSecurityCard extends ConsumerStatefulWidget {
  const DeviceSecurityCard({super.key});

  @override
  ConsumerState<DeviceSecurityCard> createState() => _DeviceSecurityCardState();
}

class _DeviceSecurityCardState extends ConsumerState<DeviceSecurityCard> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _enrollThis() => _run(() async {
        final messenger = ScaffoldMessenger.of(context);
        final l10n = context.l10n;
        try {
          await ref.read(deviceEnrollmentServiceProvider).secureThisDevice();
          ref.invalidate(deviceEnrolledProvider);
          messenger.showSnackBar(SnackBar(content: Text(l10n.deviceSecurityEnrolledDone), backgroundColor: PosTheme.successGreen));
        } catch (e) {
          messenger.showSnackBar(SnackBar(
            content: Text(l10n.deviceSecurityFailed(e is ApiException ? e.message : '$e')),
            backgroundColor: PosTheme.errorRed,
          ));
        }
      });

  Future<void> _codeForOther() => _run(() async {
        final l10n = context.l10n;
        final messenger = ScaffoldMessenger.of(context);
        EnrollmentCode code;
        try {
          code = await ref.read(deviceEnrollmentServiceProvider).issueCode();
        } catch (e) {
          messenger.showSnackBar(SnackBar(
            content: Text(l10n.deviceSecurityFailed(e is ApiException ? e.message : '$e')),
            backgroundColor: PosTheme.errorRed,
          ));
          return;
        }
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (ctx) => HeaderedAlertDialog(
            key: const ValueKey('enrollment-code-dialog'),
            title: Text(l10n.deviceSecurityCodeTitle),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SelectableText(
                  code.display,
                  key: const ValueKey('enrollment-code'),
                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: 3, fontFamily: 'monospace'),
                ),
                const SizedBox(height: 12),
                Text(l10n.deviceSecurityCodeBody(code.expiresIn.inMinutes), textAlign: TextAlign.center),
              ],
            ),
            actions: [
              TextButton.icon(
                icon: const Icon(Icons.copy, size: 18),
                label: Text(MaterialLocalizations.of(ctx).copyButtonLabel),
                onPressed: () => Clipboard.setData(ClipboardData(text: code.code)),
              ),
              FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(MaterialLocalizations.of(ctx).closeButtonLabel)),
            ],
          ),
        );
      });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final enrolled = ref.watch(deviceEnrolledProvider).valueOrNull;
    final canEnroll = RegisterAccess.canManageDeviceRegister(ref.watch(currentUserProvider));
    final requireDeviceSecret =
        ref.watch(deviceControlPolicyProvider.select((p) => p.requireDeviceSecret));
    final Color color = enrolled == true
        ? PosTheme.successGreen
        : (requireDeviceSecret ? Colors.orange.shade800 : PosTheme.textSecondaryOf(context));
    final IconData statusIcon = enrolled == true
        ? Icons.verified_user_outlined
        : (requireDeviceSecret ? Icons.gpp_maybe_outlined : Icons.shield_outlined);
    return Card(
      key: const ValueKey('device-security-card'),
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(statusIcon, color: color),
                const SizedBox(width: 8),
                Text(l10n.deviceSecurityTitle, style: Theme.of(context).textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 8),
            if (enrolled != null)
              Text(
                enrolled ? l10n.deviceSecurityEnrolled : l10n.deviceSecurityNotEnrolled,
                key: ValueKey(enrolled ? 'device-security-enrolled' : 'device-security-not-enrolled'),
                style: TextStyle(color: PosTheme.textSecondaryOf(context)),
              ),
            const SizedBox(height: 12),
            if (canEnroll)
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const ValueKey('device-security-enroll-this'),
                    icon: const Icon(Icons.verified_user_outlined),
                    label: Text(l10n.deviceSecurityEnrollThis),
                    onPressed: _busy ? null : _enrollThis,
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('device-security-code-for-other'),
                    icon: const Icon(Icons.pin_outlined),
                    label: Text(l10n.deviceSecurityCodeForOther),
                    onPressed: _busy ? null : _codeForOther,
                  ),
                ],
              )
            else if (enrolled == false)
              Text(l10n.deviceSecurityAskManager, style: TextStyle(color: PosTheme.textHintOf(context))),
          ],
        ),
      ),
    );
  }
}
