import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/services/api_service.dart' show ApiException;
import '../../../core/services/auth_service.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Settings → Account: shows the logged-in user's own info (name, email,
/// role) and lets them change their own password via
/// `POST /api/auth/change-password` — the only account-management ability a
/// kitchen-display login gets (there's no user-management screen here,
/// unlike the POS app's `user_account_screen.dart`, which manages *other*
/// employees). Same backend contract/UX shape as the POS app's "My Account"
/// section in `settings_modules_screen.dart` + its
/// `change_password_dialog.dart`, just as a standalone screen instead of a
/// dialog since this app has no existing settings hub to embed it in.
class AccountSettingsScreen extends ConsumerStatefulWidget {
  const AccountSettingsScreen({super.key});

  @override
  ConsumerState<AccountSettingsScreen> createState() =>
      _AccountSettingsScreenState();
}

class _AccountSettingsScreenState
    extends ConsumerState<AccountSettingsScreen> {
  final _newUsernameCtl = TextEditingController();
  final _usernamePasswordCtl = TextEditingController();
  bool _updatingUsername = false;
  String? _usernameError;

  final _currentCtl = TextEditingController();
  final _newCtl = TextEditingController();
  final _confirmCtl = TextEditingController();

  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final user = ref.read(currentUserProvider);
    if (user?.username != null) {
      _newUsernameCtl.text = user!.username!;
    }
  }

  @override
  void dispose() {
    _newUsernameCtl.dispose();
    _usernamePasswordCtl.dispose();
    _currentCtl.dispose();
    _newCtl.dispose();
    _confirmCtl.dispose();
    super.dispose();
  }

  Future<void> _submitUsername(AppLocalizations l10n) async {
    if (_newUsernameCtl.text.trim().isEmpty || _usernamePasswordCtl.text.isEmpty) {
      setState(() => _usernameError = l10n.accountUsernameRequired);
      return;
    }
    setState(() {
      _updatingUsername = true;
      _usernameError = null;
    });
    try {
      final updated = await ref.read(authServiceProvider).changeUsername(
            currentPassword: _usernamePasswordCtl.text,
            newUsername: _newUsernameCtl.text.trim(),
          );
      await ref.read(authProvider.notifier).refreshMe();
      if (!mounted) return;
      _usernamePasswordCtl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.accountUsernameUpdated(updated))),
      );
    } on ApiException catch (e) {
      if (mounted) setState(() => _usernameError = e.message);
    } catch (e) {
      if (mounted) setState(() => _usernameError = '$e');
    } finally {
      if (mounted) setState(() => _updatingUsername = false);
    }
  }

  Future<void> _submit(AppLocalizations l10n) async {
    if (_currentCtl.text.isEmpty ||
        _newCtl.text.isEmpty ||
        _confirmCtl.text.isEmpty) {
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
      _currentCtl.clear();
      _newCtl.clear();
      _confirmCtl.clear();
      messenger.showSnackBar(
        SnackBar(content: Text('${l10n.changePasswordSuccess}. ${l10n.accountReloginPrompt}')),
      );
      Navigator.of(context).popUntil((r) => r.isFirst);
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
    final l10n = AppLocalizations.of(context);
    final user = ref.watch(currentUserProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.accountSettingsTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.badge_outlined),
                  title: Text(l10n.myAccountNameLabel),
                  subtitle: Text(user?.fullName ?? '—'),
                ),
                ListTile(
                  leading: const Icon(Icons.alternate_email),
                  title: Text(l10n.accountUsernameLabel),
                  subtitle: Text(user?.username != null ? '@${user!.username}' : '—'),
                ),
                ListTile(
                  leading: const Icon(Icons.email_outlined),
                  title: Text(l10n.myAccountEmailLabel),
                  subtitle: Text(user?.email ?? '—'),
                ),
                ListTile(
                  leading: const Icon(Icons.shield_outlined),
                  title: Text(l10n.myAccountRoleLabel),
                  subtitle: Text(user?.roles.join(', ') ?? '—'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            l10n.accountChangeUsernameTitle,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _newUsernameCtl,
            decoration: InputDecoration(
              labelText: l10n.accountNewUsernameLabel,
              helperText: l10n.accountUsernameHelper,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _usernamePasswordCtl,
            obscureText: true,
            decoration: InputDecoration(
              labelText: l10n.changePasswordCurrentLabel,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => _submitUsername(l10n),
          ),
          if (_usernameError != null) ...[
            const SizedBox(height: 8),
            Text(_usernameError!, style: TextStyle(color: Colors.red.shade700)),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _updatingUsername ? null : () => _submitUsername(l10n),
              child: _updatingUsername
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : Text(l10n.accountUpdateUsernameButton),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            l10n.changePasswordSectionTitle,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _currentCtl,
            obscureText: true,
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
            onSubmitted: (_) => _submit(l10n),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: Colors.red.shade700)),
          ],
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _submitting ? null : () => _submit(l10n),
              child: _submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : Text(l10n.changePasswordSubmitButton),
            ),
          ),
        ],
      ),
    );
  }
}
