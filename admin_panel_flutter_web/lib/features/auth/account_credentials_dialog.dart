import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';

/// Self-service "My Account" dialog for Admin Web: lets any signed-in user
/// (SUPER_ADMIN, OWNER, SYSTEM_ADMIN, MANAGER, ACCOUNTANT, etc.) change their
/// own username or password.
class AccountCredentialsDialog extends ConsumerStatefulWidget {
  const AccountCredentialsDialog({super.key});

  @override
  ConsumerState<AccountCredentialsDialog> createState() => _AccountCredentialsDialogState();
}

class _AccountCredentialsDialogState extends ConsumerState<AccountCredentialsDialog>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);

  final _newUsername = TextEditingController();
  final _usernamePassword = TextEditingController();

  final _currentPassword = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirmPassword = TextEditingController();

  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final user = ref.read(currentUserProvider);
    if (user?.username != null) {
      _newUsername.text = user!.username!;
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    _newUsername.dispose();
    _usernamePassword.dispose();
    _currentPassword.dispose();
    _newPassword.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  Future<void> _submitUsername() async {
    final u = _newUsername.text.trim();
    final pw = _usernamePassword.text;
    if (u.isEmpty || pw.isEmpty) {
      setState(() => _error = 'Enter your new username and current password.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = await ref.read(authServiceProvider).changeUsername(
            currentPassword: pw,
            newUsername: u,
          );
      await ref.read(sessionProvider.notifier).refresh();
      if (!mounted) return;
      Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Username updated to @$updated')),
      );
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitPassword() async {
    if (_currentPassword.text.isEmpty || _newPassword.text.isEmpty || _confirmPassword.text.isEmpty) {
      setState(() => _error = 'All password fields are required.');
      return;
    }
    if (_newPassword.text != _confirmPassword.text) {
      setState(() => _error = 'New passwords do not match.');
      return;
    }
    if (_newPassword.text.length < 6) {
      setState(() => _error = 'Password must be at least 6 characters.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authServiceProvider).changePassword(
            currentPassword: _currentPassword.text,
            newPassword: _newPassword.text,
          );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop(true);
      messenger.showSnackBar(
        const SnackBar(content: Text('Password changed. Please sign in with your new password.')),
      );
      await ref.read(sessionProvider.notifier).logout();
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final scheme = Theme.of(context).colorScheme;
    return HeaderedAlertDialog(
      closeEnabled: !_busy,
      title: const Text('My Account Credentials'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (user != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  user.username != null && user.username!.isNotEmpty
                      ? '${user.displayName} (@${user.username} · ${user.email})'
                      : '${user.displayName} (${user.email})',
                  style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
                ),
              ),
            TabBar(
              controller: _tabs,
              onTap: (_) => setState(() => _error = null),
              tabs: const [
                Tab(text: 'Change Username'),
                Tab(text: 'Change Password'),
              ],
            ),
            const SizedBox(height: 16),
            AnimatedBuilder(
              animation: _tabs,
              builder: (_, _) {
                if (_tabs.index == 0) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        key: const ValueKey('account-new-username'),
                        controller: _newUsername,
                        enabled: !_busy,
                        decoration: const InputDecoration(
                          labelText: 'New Username',
                          helperText: '3-50 chars: lowercase letters, numbers, . _ -',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('account-username-password'),
                        controller: _usernamePassword,
                        enabled: !_busy,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Current Password',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                  );
                }
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      key: const ValueKey('account-current-password'),
                      controller: _currentPassword,
                      enabled: !_busy,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Current Password',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('account-new-password'),
                      controller: _newPassword,
                      enabled: !_busy,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'New Password',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('account-confirm-password'),
                      controller: _confirmPassword,
                      enabled: !_busy,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Confirm New Password',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                );
              },
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: scheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('account-credentials-submit'),
          onPressed: _busy
              ? null
              : () => _tabs.index == 0 ? _submitUsername() : _submitPassword(),
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Save'),
        ),
      ],
    );
  }
}
