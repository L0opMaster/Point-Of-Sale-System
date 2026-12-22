import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/api_service.dart' show ApiException;
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/widgets/dialog_header.dart';

/// Lets the logged-in user change their own password via
/// `POST /api/auth/change-password`. Opened from the "My Account" section of
/// `settings_modules_screen.dart`. The current session's token stays valid
/// after a successful change (see `AuthService.changePassword`'s doc
/// comment), so this dialog just closes on success — no re-login needed.
Future<void> showChangePasswordDialog(
  BuildContext context,
  WidgetRef ref,
) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogCtx) => const _ChangePasswordDialog(),
  );
}

class _ChangePasswordDialog extends ConsumerStatefulWidget {
  const _ChangePasswordDialog();

  @override
  ConsumerState<_ChangePasswordDialog> createState() =>
      _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends ConsumerState<_ChangePasswordDialog> {
  final _currentCtl = TextEditingController();
  final _newCtl = TextEditingController();
  final _confirmCtl = TextEditingController();

  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _currentCtl.dispose();
    _newCtl.dispose();
    _confirmCtl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = context.l10n;
    if (_currentCtl.text.isEmpty ||
        _newCtl.text.isEmpty ||
        _confirmCtl.text.isEmpty) {
      setState(() => _error = l10n.errorValidation);
      return;
    }
    if (_newCtl.text != _confirmCtl.text) {
      setState(() => _error = l10n.changePasswordMismatch);
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref.read(authServiceProvider).changePassword(
            currentPassword: _currentCtl.text,
            newPassword: _newCtl.text,
          );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
      messenger.showSnackBar(
        SnackBar(content: Text('${l10n.changePasswordSuccess}. Please sign in again.')),
      );
      await ref.read(authProvider.notifier).logout();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return HeaderedAlertDialog(
      closeEnabled: !_submitting,
      title: Text(l10n.changePasswordDialogTitle),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _currentCtl,
                obscureText: true,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: l10n.changePasswordCurrentLabel,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _newCtl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: l10n.changePasswordNewLabel,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _confirmCtl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: l10n.changePasswordConfirmLabel,
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: (_) => _submit(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!,
                    style: const TextStyle(
                        color: PosTheme.errorRed, fontSize: 13)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        ElevatedButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : Text(l10n.changePasswordSubmitButton),
        ),
      ],
    );
  }
}
