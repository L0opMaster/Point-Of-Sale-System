import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';
import '../../core/widgets/form_page.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'access_api.dart';
import 'permission_tree_editor.dart';
import 'store_assignment_field.dart';

/// Every listed user's active store ids, a few requests at a time - top management only (the memberships need USERS_STORES_MANAGE and the
/// all-stores scope). Null when they could not be read: then no Store column, no store filter and no store section.
final userMembershipsProvider = FutureProvider.autoDispose<Map<int, Set<int>>?>((ref) async {
  if (!ref.watch(canSwitchStoreProvider)) return null;
  if (ref.watch(currentUserProvider)?.can('USERS_STORES_MANAGE') != true) return null;
  final List<UserAccount> users = await ref.watch(usersProvider.future);
  final AuthService auth = ref.watch(authServiceProvider);
  final Map<int, Set<int>> out = {};
  const int batch = 4;
  for (var i = 0; i < users.length; i += batch) {
    final chunk = users.skip(i).take(batch).toList();
    final results = await Future.wait(chunk.map((u) async {
      try {
        return (u.id, await StoreMemberships.activeStoreIds(auth, u.id));
      } catch (_) {
        return (u.id, null);
      }
    }));
    for (final (int id, Set<int>? ids) in results) {
      if (ids != null) out[id] = ids;
    }
  }
  return users.isEmpty || out.isNotEmpty ? out : null;
});

/// A wide dialog frame: title, body, error, Cancel and the main action.
class _WideDialog extends StatelessWidget {
  const _WideDialog({
    super.key,
    required this.title,
    required this.child,
    required this.actionLabel,
    required this.onAction,
    this.busy = false,
    this.error,
    this.width = 720,
  });

  final String title;
  final Widget child;
  final String actionLabel;
  final VoidCallback? onAction;
  final bool busy;
  final String? error;
  final double width;

  @override
  Widget build(final BuildContext context) => HeaderedAlertDialog(
    closeEnabled: !busy,
        title: Text(title),
        content: SizedBox(
          width: width,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                child,
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(error!, key: const ValueKey('dialog-error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: busy ? null : () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('dialog-action'),
            onPressed: busy ? null : onAction,
            child: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(actionLabel),
          ),
        ],
      );
}

// ── New user ───────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

/// "Add user", ported from the POS: name, email, password and a role the caller may give, in two columns, and the store - a dropdown with
/// "All stores" for top management, the caller's own store (locked) for a branch manager. One store goes with the create call itself (a
/// branch manager may not call the membership endpoints); "All stores" is granted store by store afterwards.
class CreateUserDialog extends ConsumerStatefulWidget {
  const CreateUserDialog({super.key});

  @override
  ConsumerState<CreateUserDialog> createState() => _CreateUserDialogState();
}

class _CreateUserDialogState extends ConsumerState<CreateUserDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _email = TextEditingController();
  final TextEditingController _username = TextEditingController();
  final TextEditingController _password = TextEditingController();
  String? _role;
  int? _store;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _create(final List<String> roles) async {
    final String? role = _role ?? (roles.isEmpty ? null : roles.first);
    if (_name.text.trim().isEmpty || _email.text.trim().isEmpty || _password.text.trim().isEmpty || role == null) {
      setState(() => _error = 'Every field is required.');
      return;
    }
    final bool king = ref.read(canAssignUserStoresProvider);
    final int? selection = effectiveStoreSelection(ref, _store);
    final List<StoreRef> stores = king ? await ref.read(storesForAssignmentProvider.future) : const [];
    if (king && stores.isNotEmpty && selection == null) {
      setState(() => _error = 'Choose a store.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final AuthService auth = ref.read(authServiceProvider);
    try {
      final UserAccount created = await createUser(
        auth,
        email: _email.text.trim(),
        username: _username.text.trim().isEmpty ? null : _username.text.trim(),
        fullName: _name.text.trim(),
        password: _password.text.trim(),
        role: role,
        storeId: singleStoreOf(selection),
      );
      String? warning;
      if (king && selection == kAllStores) {
        try {
          await StoreMemberships.assign(auth, created.id, kAllStores, stores);
        } catch (e) {
          warning = 'The account was created, but its stores could not be saved: ${apiErrorText(e)}';
        }
      }
      ref
        ..invalidate(usersProvider)
        ..invalidate(userMembershipsProvider);
      if (!mounted) return;
      if (warning != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(warning)));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not create the account: ${apiErrorText(e)}';
        });
      }
    }
  }

  @override
  Widget build(final BuildContext context) {
    final List<String> roles = ref.watch(assignableRolesProvider).valueOrNull ?? const [];
    return _WideDialog(
      key: const ValueKey('create-user-dialog'),
      title: 'New user account',
      actionLabel: 'Create',
      busy: _busy,
      error: _error,
      onAction: () => _create(roles),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldGrid(children: [
            TextField(key: const ValueKey('user-name'), controller: _name, decoration: const InputDecoration(labelText: 'Full name', border: OutlineInputBorder())),
            TextField(
              key: const ValueKey('user-email'),
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
            ),
            TextField(
              key: const ValueKey('user-username'),
              controller: _username,
              decoration: const InputDecoration(
                labelText: 'Username (optional)',
                hintText: 'e.g. cashier1',
                border: OutlineInputBorder(),
              ),
            ),
            TextField(
              key: const ValueKey('user-password'),
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()),
            ),
            DropdownButtonFormField<String>(
              key: ValueKey('user-role-${roles.length}'),
              initialValue: roles.contains(_role) ? _role : (roles.isEmpty ? null : roles.first),
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Role', border: OutlineInputBorder()),
              items: [for (final r in roles) DropdownMenuItem(value: r, child: Text(r))],
              onChanged: (v) => setState(() => _role = v),
            ),
          ]),
          const SizedBox(height: 16),
          StoreAssignmentField(value: _store, onChanged: (v) => setState(() => _store = v)),
        ],
      ),
    );
  }
}

// ── Change role / store ────────────────────────────────────────────────────────────────────────────────────────────────────────────

/// May the caller change [user]'s role or store (the POS's rule)? They hold the role-assign right or are top management, every role the
/// user holds is one the server lets them assign, and it is not their own account.
bool mayChangeUser(final AdminUser? me, final UserAccount user, final RoleAccess access, {required bool canAssignStores}) =>
    me != null &&
    (UserAccess.canAssignRoles(me) || canAssignStores) &&
    user.roles.every(access.canAssign) &&
    user.email.toLowerCase() != me.email.toLowerCase();

/// Change a user's role (USERS_ROLE_ASSIGN) and/or store (top management): each half shows only to who holds its right. A role change asks
/// for confirmation first; a store-only change saves at once.
class ChangeUserAccessDialog extends ConsumerStatefulWidget {
  const ChangeUserAccessDialog({super.key, required this.user, this.memberships});

  final UserAccount user;

  /// The user's active store ids, when readable (top management).
  final Set<int>? memberships;

  @override
  ConsumerState<ChangeUserAccessDialog> createState() => _ChangeUserAccessDialogState();
}

class _ChangeUserAccessDialogState extends ConsumerState<ChangeUserAccessDialog> {
  final TextEditingController _reason = TextEditingController();
  String? _role;
  int? _store;
  int? _initialStore;
  bool _storeReady = false;
  bool _confirming = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) {
    final AdminUser? me = ref.watch(currentUserProvider);
    final bool mayRole = UserAccess.canAssignRoles(me);
    final bool mayStores = ref.watch(canAssignUserStoresProvider) && widget.memberships != null;
    final List<String> roles = mayRole ? (ref.watch(assignableRolesProvider).valueOrNull ?? const []) : const [];
    final List<StoreRef>? stores = mayStores ? ref.watch(storesForAssignmentProvider).valueOrNull : null;
    if (!_storeReady && stores != null) {
      _initialStore = StoreMemberships.selectionFrom(widget.memberships!, stores);
      _store = _initialStore;
      _storeReady = true;
    }
    final UserAccount u = widget.user;
    final String current = u.roles.isEmpty ? '-' : u.roles.join(', ');
    final String? role = _role ?? (u.roles.length == 1 && roles.contains(u.roles.first) ? u.roles.first : null);
    final bool roleChanged = mayRole && role != null && !(u.roles.length == 1 && u.roles.first == role);
    final bool storeChanged = mayStores && _store != null && _store != _initialStore;

    Future<void> apply() async {
      if (roleChanged && !_confirming) {
        setState(() => _confirming = true);
        return;
      }
      setState(() {
        _busy = true;
        _error = null;
      });
      final AuthService auth = ref.read(authServiceProvider);
      try {
        if (roleChanged) await assignUserRole(auth, u.id, role, reason: _reason.text);
        if (storeChanged) await StoreMemberships.assign(auth, u.id, _store!, stores!);
        ref
          ..invalidate(usersProvider)
          ..invalidate(userMembershipsProvider);
        if (mounted) Navigator.of(this.context).pop(true);
      } catch (e) {
        // last-owner protection, "only an owner can ...": the server's words
        if (mounted) {
          setState(() {
            _busy = false;
            _confirming = false;
            _error = apiErrorText(e);
          });
        }
      }
    }

    return _WideDialog(
      key: const ValueKey('change-user-dialog'),
      title: 'Change access · ${u.fullName}',
      width: 560,
      actionLabel: _confirming ? 'Yes, change the role' : (roleChanged ? 'Change role' : 'Save'),
      busy: _busy,
      error: _error,
      onAction: roleChanged || storeChanged ? apply : null,
      child: _confirming
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Change ${u.fullName} from $current to $role? Their permissions change on their next request.',
                    key: const ValueKey('change-role-confirm-text')),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('change-role-reason'),
                  controller: _reason,
                  decoration: const InputDecoration(labelText: 'Reason (optional)', border: OutlineInputBorder()),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Current role: $current', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(height: 16),
                if (mayRole)
                  DropdownButtonFormField<String>(
                    key: ValueKey('change-role-dropdown-${roles.length}'),
                    initialValue: role,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Role', border: OutlineInputBorder()),
                    items: [for (final r in roles) DropdownMenuItem(value: r, child: Text(r))],
                    onChanged: (v) => setState(() => _role = v),
                  ),
                if (mayStores) ...[
                  if (mayRole) const SizedBox(height: 16),
                  StoreAssignmentField(value: _store, onChanged: (v) => setState(() => _store = v)),
                ],
              ],
            ),
    );
  }
}

// ── Extra permissions ──────────────────────────────────────────────────────────────────────────────────────────────────────────────

/// Gives one staff member extra permissions on top of their role, with the permission tree laid out for the desktop. Only what the caller
/// may grant is offered (the server enforces the same subset rule); what the role already gives is shown ticked and locked.
class UserPermissionsDialog extends ConsumerStatefulWidget {
  const UserPermissionsDialog({super.key, required this.user});

  final UserAccount user;

  @override
  ConsumerState<UserPermissionsDialog> createState() => _UserPermissionsDialogState();
}

class _UserPermissionsDialogState extends ConsumerState<UserPermissionsDialog> {
  final TextEditingController _reason = TextEditingController();
  UserPermissions? _info;
  Set<String> _checked = {};
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final UserPermissions info = await getUserPermissions(ref.read(authServiceProvider), widget.user.id);
      final Set<String> offered = {for (final g in info.grantable) PermissionNames.normalize(g.name)};
      if (!mounted) return;
      setState(() {
        _info = info;
        _checked = {
          for (final p in info.extraPermissions)
            if (offered.contains(PermissionNames.normalize(p))) PermissionNames.normalize(p),
        };
      });
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorText(e));
    }
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await setUserPermissions(ref.read(authServiceProvider), widget.user.id, extraPermissionsToSend(_info!, _checked), reason: _reason.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = apiErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(final BuildContext context) {
    final UserPermissions? info = _info;
    final double width = (MediaQuery.sizeOf(context).width * 0.8).clamp(560, 1400);
    return _WideDialog(
      key: const ValueKey('user-permissions-dialog'),
      title: 'Extra permissions · ${widget.user.fullName}',
      width: width,
      actionLabel: 'Save',
      busy: _busy,
      error: _error,
      onAction: info == null ? null : _save,
      child: info == null
          ? (_error == null ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator())) : const SizedBox.shrink())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Role: ${info.roles.join(', ')}. What the role gives is ticked and locked; tick what this person gets on top.',
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(height: 12),
                if (info.grantable.isEmpty)
                  const Text('You have no permission you can give.')
                else
                  PermissionTreeEditor(
                    offered: offeredPermissions([for (final g in info.grantable) (g.name, g.description)]),
                    locked: {for (final p in info.rolePermissions) PermissionNames.normalize(p)},
                    selected: _checked,
                    readOnly: _busy,
                    onChanged: (next) => setState(() => _checked = next),
                  ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('user-permissions-reason'),
                  controller: _reason,
                  decoration: const InputDecoration(labelText: 'Reason (optional)', border: OutlineInputBorder()),
                ),
              ],
            ),
    );
  }
}

// ── Change another user's username & password (USERS_CREDENTIALS_MANAGE) ───────────────────────────────────────────────────────────

class ChangeUserCredentialsDialog extends ConsumerStatefulWidget {
  const ChangeUserCredentialsDialog({super.key, required this.user});

  final UserAccount user;

  @override
  ConsumerState<ChangeUserCredentialsDialog> createState() => _ChangeUserCredentialsDialogState();
}

class _ChangeUserCredentialsDialogState extends ConsumerState<ChangeUserCredentialsDialog> {
  late final TextEditingController _username = TextEditingController(text: widget.user.username ?? '');
  final TextEditingController _password = TextEditingController();
  final TextEditingController _confirm = TextEditingController();
  final TextEditingController _reason = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _confirm.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final String u = _username.text.trim();
    final String pw = _password.text;
    final String confirm = _confirm.text;
    final bool usernameChanged = u.isNotEmpty && u.toLowerCase() != (widget.user.username ?? '').toLowerCase();
    final bool hasPassword = pw.isNotEmpty;

    if (!usernameChanged && !hasPassword) {
      setState(() => _error = 'Enter a new username, a new password, or both.');
      return;
    }
    if (hasPassword && pw.length < 6) {
      setState(() => _error = 'New password must be at least 6 characters.');
      return;
    }
    if (hasPassword && pw != confirm) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await updateUserCredentials(
        ref.read(authServiceProvider),
        widget.user.id,
        username: usernameChanged ? u : null,
        newPassword: hasPassword ? pw : null,
        reason: _reason.text,
      );
      ref.invalidate(usersProvider);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = apiErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(final BuildContext context) {
    return _WideDialog(
      key: const ValueKey('change-user-credentials-dialog'),
      title: 'Credentials · ${widget.user.fullName}',
      width: 520,
      actionLabel: 'Save',
      busy: _busy,
      error: _error,
      onAction: _save,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Account: ${widget.user.email} (${widget.user.roles.join(', ')})',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('cred-username'),
            controller: _username,
            enabled: !_busy,
            decoration: const InputDecoration(
              labelText: 'Username',
              helperText: '3-50 chars: lowercase letters, numbers, . _ -',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('cred-password'),
            controller: _password,
            enabled: !_busy,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'New Password (leave blank to keep current)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('cred-confirm-password'),
            controller: _confirm,
            enabled: !_busy,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Confirm New Password',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('cred-reason'),
            controller: _reason,
            enabled: !_busy,
            decoration: const InputDecoration(
              labelText: 'Reason (optional)',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
    );
  }
}
