import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/services/api_service.dart' show ApiException;
import '../../../core/services/auth_service.dart';

/// Lets the logged-in user change their own login username via `POST /api/auth/change-username`.
Future<void> showChangeUsernameDialog(BuildContext context, WidgetRef ref) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogCtx) => const _ChangeUsernameDialog(),
  );
}

class _ChangeUsernameDialog extends ConsumerStatefulWidget {
  const _ChangeUsernameDialog();

  @override
  ConsumerState<_ChangeUsernameDialog> createState() =>
      _ChangeUsernameDialogState();
}

class _ChangeUsernameDialogState extends ConsumerState<_ChangeUsernameDialog> {
  final _usernameCtl = TextEditingController();
  final _passwordCtl = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final user = ref.read(currentUserProvider);
    if (user?.username != null) {
      _usernameCtl.text = user!.username!;
    }
  }

  @override
  void dispose() {
    _usernameCtl.dispose();
    _passwordCtl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_usernameCtl.text.trim().isEmpty || _passwordCtl.text.isEmpty) {
      setState(() => _error = 'Enter your new username and current password.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final updated = await ref.read(authServiceProvider).changeUsername(
            currentPassword: _passwordCtl.text,
            newUsername: _usernameCtl.text.trim(),
          );
      await ref.read(authProvider.notifier).refreshUser();
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Username updated to @$updated')),
      );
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
    return AlertDialog(
      title: const Text('Change Username'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _usernameCtl,
                enabled: !_submitting,
                decoration: const InputDecoration(
                  labelText: 'New Username',
                  helperText: '3-50 chars: lowercase letters, numbers, . _ -',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: PosTheme.spacingMd),
              TextField(
                controller: _passwordCtl,
                enabled: !_submitting,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Current Password',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: PosTheme.spacingSm),
                Text(_error!, style: const TextStyle(color: PosTheme.errorRed)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Update Username'),
        ),
      ],
    );
  }
}
