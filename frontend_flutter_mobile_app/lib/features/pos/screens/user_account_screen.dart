import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_mobile_app/core/config/pos_theme.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/user_account_model.dart';
import 'package:frontend_flutter_mobile_app/features/pos/providers/role_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/providers/user_account_provider.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/utils/api_error_text.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/user_access.dart';

class UserAccountScreen extends ConsumerStatefulWidget {
  const UserAccountScreen({super.key});

  @override
  ConsumerState<UserAccountScreen> createState() => _UserAccountScreenState();
}

class _UserAccountScreenState extends ConsumerState<UserAccountScreen> {
  static const int _pageSize = 6;

  final TextEditingController _searchCtl = TextEditingController();
  int _currentPage = 0;
  bool _hasLoadedOnce = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await ref.read(userAccountProvider.notifier).load();
      await ref.read(roleProvider.notifier).load();
      if (mounted) setState(() => _hasLoadedOnce = true);
    });
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  void _search(String value) {
    setState(() => _currentPage = 0);
  }

  List<UserAccountResponse> _filtered(List<UserAccountResponse> users) {
    final needle = _searchCtl.text.trim().toLowerCase();
    if (needle.isEmpty) return users;
    return users
        .where(
          (u) =>
              u.fullName.toLowerCase().contains(needle) ||
              u.email.toLowerCase().contains(needle) ||
              (u.username?.toLowerCase().contains(needle) ?? false) ||
              u.roles.any((r) => r.toLowerCase().contains(needle)),
        )
        .toList();
  }

  Future<void> _openCreateUserDialog() async {
    final roleState = ref.read(roleProvider);
    final roles = roleState.roles.where((r) => roleState.access.canAssign(r.name)).toList();
    final fullNameCtl = TextEditingController();
    final emailCtl = TextEditingController();
    final usernameCtl = TextEditingController();
    final passwordCtl = TextEditingController();
    String? selectedRole = roles.isNotEmpty ? roles.first.name : null;
    bool saving = false;
    String? error;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> save() async {
              if (fullNameCtl.text.trim().isEmpty ||
                  emailCtl.text.trim().isEmpty ||
                  passwordCtl.text.trim().isEmpty ||
                  selectedRole == null) {
                setDialogState(
                  () => error = context.l10n.userAccountAllFieldsRequired,
                );
                return;
              }

              setDialogState(() {
                saving = true;
                error = null;
              });

              try {
                await ref
                    .read(userAccountProvider.notifier)
                    .create(
                      UserAccountCreateRequest(
                        email: emailCtl.text.trim(),
                        username: usernameCtl.text.trim().isEmpty ? null : usernameCtl.text.trim(),
                        fullName: fullNameCtl.text.trim(),
                        password: passwordCtl.text.trim(),
                        roles: [selectedRole!],
                      ),
                    );
                if (context.mounted) Navigator.of(dialogContext).pop();
              } catch (e) {
                setDialogState(() {
                  saving = false;
                  error = context.l10n.userAccountCreateFailed('$e');
                });
              }
            }

            return AlertDialog(
              title: Text(context.l10n.userAccountAddTitle),
              content: SizedBox(
                width: 380,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: fullNameCtl,
                        decoration: InputDecoration(
                          labelText: context.l10n.userAccountFullNameLabel,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: emailCtl,
                        decoration: InputDecoration(
                          labelText: context.l10n.userAccountEmailLabel,
                          border: const OutlineInputBorder(),
                        ),
                        keyboardType: TextInputType.emailAddress,
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: usernameCtl,
                        decoration: const InputDecoration(
                          labelText: 'Username (optional)',
                          hintText: 'e.g. cashier1',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: passwordCtl,
                        decoration: InputDecoration(
                          labelText: context.l10n.userAccountPasswordLabel,
                          border: const OutlineInputBorder(),
                        ),
                        obscureText: true,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: selectedRole,
                        decoration: InputDecoration(
                          labelText: context.l10n.userAccountRoleLabel,
                          border: const OutlineInputBorder(),
                        ),
                        items: roles
                            .map(
                              (r) => DropdownMenuItem(
                                value: r.name,
                                child: Text(r.name),
                              ),
                            )
                            .toList(),
                        onChanged: (value) {
                          setDialogState(() => selectedRole = value);
                        },
                      ),
                      if (error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          error!,
                          style: const TextStyle(color: PosTheme.errorRed),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: Text(context.l10n.commonCancel.toUpperCase()),
                ),
                ElevatedButton(
                  onPressed: saving ? null : save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: PosTheme.primaryGreen,
                    foregroundColor: Colors.white,
                  ),
                  child: saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          context.l10n.userAccountCreateButton.toUpperCase(),
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// The roles the server lets this user hand out (GET /api/roles/access); a user holding a role outside that list
  /// (an OWNER or SYSTEM_ADMIN account, for a system administrator) cannot be changed from here.
  bool _mayChange(UserAccountResponse user) {
    final access = ref.read(roleProvider).access;
    return ref.read(currentUserProvider) != null &&
        UserAccess.canAssignRoles(ref.read(currentUserProvider)) &&
        user.roles.every(access.canAssign) &&
        user.email.toLowerCase() != (ref.read(currentUserProvider)?.email ?? '').toLowerCase();
  }

  Future<void> _openChangeRoleDialog(UserAccountResponse user) async {
    final roleState = ref.read(roleProvider);
    final choices = roleState.roles.where((r) => roleState.access.canAssign(r.name)).map((r) => r.name).toList();
    String? selected = user.roles.isNotEmpty && choices.contains(user.roles.first) ? user.roles.first : (choices.isNotEmpty ? choices.first : null);
    final reasonCtl = TextEditingController();
    bool confirming = false;
    bool saving = false;
    String? error;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final current = user.roles.isEmpty ? '-' : user.roles.join(', ');
          Future<void> apply() async {
            setDialogState(() {
              saving = true;
              error = null;
            });
            try {
              await ref.read(userAccountProvider.notifier).assignRole(user.id, selected!, reason: reasonCtl.text);
              unawaited(ref.read(permissionSyncProvider).refreshNow(force: true));
              if (context.mounted) Navigator.of(dialogContext).pop();
              if (mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(SnackBar(content: Text(this.context.l10n.roleChangeDone)));
              }
            } catch (e) {
              // last-owner protection, "only an owner can ...", and the rest: the server's words
              setDialogState(() {
                saving = false;
                confirming = false;
                error = apiErrorText(context, e);
              });
            }
          }

          return AlertDialog(
            key: const ValueKey('change-role-dialog'),
            title: Text(context.l10n.roleChangeTitle(user.fullName)),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!confirming) ...[
                    DropdownButtonFormField<String>(
                      key: const ValueKey('change-role-dropdown'),
                      initialValue: selected,
                      decoration: InputDecoration(
                        labelText: context.l10n.userAccountRoleLabel,
                        border: const OutlineInputBorder(),
                      ),
                      items: choices.map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(),
                      onChanged: (v) => setDialogState(() => selected = v),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: reasonCtl,
                      decoration: InputDecoration(labelText: context.l10n.approvalReasonOptional, isDense: true),
                    ),
                  ] else
                    Text(context.l10n.roleChangeConfirm(user.fullName, current, selected ?? '-'),
                        key: const ValueKey('change-role-confirm-text')),
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(error!, key: const ValueKey('change-role-error'), style: const TextStyle(color: PosTheme.errorRed)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.of(dialogContext).pop(),
                child: Text(context.l10n.commonCancel),
              ),
              ElevatedButton(
                key: const ValueKey('change-role-submit'),
                onPressed: saving || selected == null || (selected != null && user.roles.length == 1 && user.roles.first == selected)
                    ? null
                    : () {
                        if (!confirming) {
                          setDialogState(() => confirming = true);
                        } else {
                          apply();
                        }
                      },
                style: ElevatedButton.styleFrom(backgroundColor: PosTheme.primaryGreen, foregroundColor: Colors.white),
                child: Text(confirming ? context.l10n.roleChangeConfirmButton : context.l10n.roleChangeAction),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _toggleActive(UserAccountResponse user, bool active) async {
    try {
      await ref.read(userAccountProvider.notifier).setStatus(user.id, active);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.userAccountUpdateStatusFailed('$e')),
          backgroundColor: PosTheme.errorRed,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(userAccountProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.userAccountScreenTitle),
        elevation: 0.5,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: context.l10n.commonRefresh,
            onPressed: () => ref.read(userAccountProvider.notifier).load(),
          ),
        ],
      ),
      body: SafeArea(
        child: Builder(
          builder: (context) {
            if (!_hasLoadedOnce && state.loading) {
              return const Center(child: CircularProgressIndicator());
            }

            if (state.error != null && state.users.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(state.error!, textAlign: TextAlign.center),
                ),
              );
            }

            return _buildList(state.users, loading: state.loading);
          },
        ),
      ),
    );
  }

  Widget _buildList(
    List<UserAccountResponse> allUsers, {
    required bool loading,
  }) {
    final filtered = _filtered(allUsers);
    final totalItems = filtered.length;
    final totalPages = math.max(1, (totalItems / _pageSize).ceil());
    final safeCurrentPage = math.min(_currentPage, totalPages - 1);
    final startIndex = safeCurrentPage * _pageSize;
    final endIndex = math.min(startIndex + _pageSize, totalItems);
    final pageUsers = filtered.sublist(startIndex, endIndex);

    return RefreshIndicator(
      onRefresh: () => ref.read(userAccountProvider.notifier).load(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            color: Colors.white,
            elevation: 3,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 28, 14, 22),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        onPressed: _openCreateUserDialog,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: PosTheme.primaryGreen,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(160, 50),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        icon: const Icon(Icons.add),
                        label: Text(
                          context.l10n.userAccountAddButton.toUpperCase(),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      SizedBox(
                        width: 260,
                        height: 42,
                        child: TextField(
                          controller: _searchCtl,
                          onChanged: _search,
                          decoration: InputDecoration(
                            hintText: context.l10n.userAccountSearchHint,
                            prefixIcon: const Icon(Icons.search, size: 20),
                            suffixIcon: _searchCtl.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, size: 18),
                                    onPressed: () {
                                      _searchCtl.clear();
                                      _search('');
                                    },
                                  )
                                : null,
                            filled: true,
                            fillColor: PosTheme.backgroundPage,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                PosTheme.radiusMedium,
                              ),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 0,
                              horizontal: 12,
                            ),
                            isDense: true,
                          ),
                          style: const TextStyle(fontSize: 14),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 28,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.l10n.userAccountScreenTitle,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.black54,
                          ),
                        ),
                      ),
                      Text(
                        context.l10n.paginationShowingOfTotal(
                          '${pageUsers.length}',
                          '$totalItems',
                        ),
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                if (pageUsers.isEmpty)
                  _buildNoResults(loading: loading)
                else
                  ...pageUsers.map(_buildUserRow),
                if (pageUsers.isNotEmpty)
                  _buildPaginationControls(
                    currentPage: safeCurrentPage,
                    totalPages: totalPages,
                    totalItems: totalItems,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNoResults({required bool loading}) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(
          child: SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.account_box, size: 44, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            Text(
              _searchCtl.text.trim().isEmpty
                  ? context.l10n.userAccountEmptyMessage
                  : context.l10n.userAccountNoResultsMessage,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: Colors.black54,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _unlockUser(UserAccountResponse user) async {
    try {
      await ref.read(userAccountProvider.notifier).unlock(user.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${user.fullName} unlocked and ready to sign in')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _showChangeCredentialsDialog(UserAccountResponse user) async {
    final usernameCtl = TextEditingController(text: user.username ?? '');
    final passwordCtl = TextEditingController();
    final confirmCtl = TextEditingController();
    final reasonCtl = TextEditingController();
    String? error;
    bool saving = false;

    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Credentials · ${user.fullName}'),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${user.email} (${user.roles.join(', ')})',
                    style: const TextStyle(fontSize: 13, color: Colors.black54),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: usernameCtl,
                    enabled: !saving,
                    decoration: const InputDecoration(
                      labelText: 'Username',
                      helperText: '3-50 chars: lowercase letters, numbers, . _ -',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: passwordCtl,
                    enabled: !saving,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'New Password (leave blank to keep current)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmCtl,
                    enabled: !saving,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Confirm New Password',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: reasonCtl,
                    enabled: !saving,
                    decoration: const InputDecoration(
                      labelText: 'Reason (optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(error!, style: const TextStyle(color: PosTheme.errorRed)),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      final u = usernameCtl.text.trim();
                      final pw = passwordCtl.text;
                      final usernameChanged = u.isNotEmpty && u.toLowerCase() != (user.username ?? '').toLowerCase();
                      final hasPassword = pw.isNotEmpty;
                      if (!usernameChanged && !hasPassword) {
                        setDialogState(() => error = 'Enter a new username, a new password, or both.');
                        return;
                      }
                      if (hasPassword && pw.length < 6) {
                        setDialogState(() => error = 'Password must be at least 6 characters.');
                        return;
                      }
                      if (hasPassword && pw != confirmCtl.text) {
                        setDialogState(() => error = 'Passwords do not match.');
                        return;
                      }
                      setDialogState(() {
                        saving = true;
                        error = null;
                      });
                      try {
                        await ref.read(userAccountProvider.notifier).updateCredentials(
                              user.id,
                              username: usernameChanged ? u : null,
                              newPassword: hasPassword ? pw : null,
                              reason: reasonCtl.text,
                            );
                        if (ctx.mounted) Navigator.of(ctx).pop(true);
                      } catch (e) {
                        if (ctx.mounted) {
                          setDialogState(() {
                            saving = false;
                            error = e.toString();
                          });
                        }
                      }
                    },
              child: saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Save'),
            ),
          ],
        ),
      ),
    );
    usernameCtl.dispose();
    passwordCtl.dispose();
    confirmCtl.dispose();
    reasonCtl.dispose();
    if (ok == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Credentials updated for ${user.fullName}')),
      );
    }
  }

  Widget _buildUserRow(UserAccountResponse user) {
    final me = ref.watch(currentUserProvider);
    final bool isSelf = user.email.toLowerCase() == (me?.email ?? '').toLowerCase();
    final bool canManageTarget = !isSelf &&
        (!user.roles.contains('SUPER_ADMIN') || (me?.roles.contains('SUPER_ADMIN') ?? false)) &&
        (!user.roles.contains('OWNER') || (me?.roles.contains('OWNER') ?? false) || (me?.roles.contains('SUPER_ADMIN') ?? false)) &&
        (!user.roles.contains('SYSTEM_ADMIN') || (me?.roles.contains('OWNER') ?? false) || (me?.roles.contains('SUPER_ADMIN') ?? false));
    final bool canUnlockTarget = user.locked &&
        canManageTarget &&
        (me?.permissions?.any((p) => p == 'USERS_UNLOCK' || p == 'PERM_USERS_UNLOCK') ?? false);
    final bool canManageCredsTarget = canManageTarget &&
        (me?.permissions?.any((p) => p == 'USERS_CREDENTIALS_MANAGE' || p == 'PERM_USERS_CREDENTIALS_MANAGE') ?? false);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: PosTheme.primaryGreen,
                child: const Icon(Icons.person, color: Colors.white),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            user.fullName,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        if (user.locked) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: PosTheme.errorRed.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'Locked',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: PosTheme.errorRed),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      user.username != null && user.username!.isNotEmpty
                          ? '@${user.username} · ${user.email}'
                          : user.email,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Colors.black54,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        ...user.roles.map(
                          (r) => Chip(
                            label: Text(
                              r,
                              style: const TextStyle(fontSize: 11),
                            ),
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            backgroundColor: PosTheme.primaryGreen.withValues(
                              alpha: 0.12,
                            ),
                          ),
                        ),
                        // "All stores" only when the server flags THIS account allStoresAccess (SYSTEM_GLOBAL_ACCESS) - never from a role name.
                        if (user.allStoresAccess)
                          Chip(
                            key: ValueKey('store-badge-${user.id}'),
                            avatar: const Icon(Icons.store_outlined, size: 14),
                            label: Text(
                              context.l10n.storeSwitcherAllStores,
                              style: const TextStyle(fontSize: 11),
                            ),
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (canUnlockTarget)
                IconButton(
                  key: ValueKey('user-unlock-${user.id}'),
                  icon: const Icon(Icons.lock_open_outlined, color: PosTheme.errorRed),
                  tooltip: 'Unlock account & reset login limit',
                  onPressed: () => _unlockUser(user),
                ),
              if (canManageCredsTarget)
                IconButton(
                  key: ValueKey('user-credentials-${user.id}'),
                  icon: const Icon(Icons.password_outlined),
                  tooltip: 'Change username / password',
                  onPressed: () => _showChangeCredentialsDialog(user),
                ),
              if (UserAccess.canAssignRoles(me))
                IconButton(
                  key: ValueKey('change-role-${user.id}'),
                  icon: const Icon(Icons.manage_accounts_outlined),
                  tooltip: _mayChange(user) ? context.l10n.roleChangeAction : context.l10n.roleChangeNotAllowed,
                  onPressed: _mayChange(user) ? () => _openChangeRoleDialog(user) : null,
                ),
              Switch(
                value: user.active,
                activeThumbColor: PosTheme.primaryGreen,
                onChanged: canManageTarget ? (value) => _toggleActive(user, value) : null,
              ),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }

  Widget _buildPaginationControls({
    required int currentPage,
    required int totalPages,
    required int totalItems,
  }) {
    final firstItem = totalItems == 0 ? 0 : currentPage * _pageSize + 1;
    final lastItem = math.min((currentPage + 1) * _pageSize, totalItems);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 4,
        children: [
          Text(
            context.l10n.paginationRangeOfTotal(
              '$firstItem',
              '$lastItem',
              '$totalItems',
            ),
            style: const TextStyle(color: Colors.black54),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: context.l10n.paginationFirstPage,
            onPressed: currentPage == 0
                ? null
                : () => setState(() => _currentPage = 0),
            icon: const Icon(Icons.first_page),
          ),
          IconButton(
            tooltip: context.l10n.paginationPreviousPage,
            onPressed: currentPage == 0
                ? null
                : () => setState(() => _currentPage = currentPage - 1),
            icon: const Icon(Icons.chevron_left),
          ),
          Container(
            constraints: const BoxConstraints(minWidth: 100),
            alignment: Alignment.center,
            child: Text(
              context.l10n.paginationPageOfTotal(
                '${currentPage + 1}',
                '$totalPages',
              ),
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
          IconButton(
            tooltip: context.l10n.paginationNextPage,
            onPressed: currentPage >= totalPages - 1
                ? null
                : () => setState(() => _currentPage = currentPage + 1),
            icon: const Icon(Icons.chevron_right),
          ),
          IconButton(
            tooltip: context.l10n.paginationLastPage,
            onPressed: currentPage >= totalPages - 1
                ? null
                : () => setState(() => _currentPage = totalPages - 1),
            icon: const Icon(Icons.last_page),
          ),
        ],
      ),
    );
  }
}
