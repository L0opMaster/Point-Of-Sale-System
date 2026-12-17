import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/stores/store_filter.dart';
import '../../core/stores/store_scope.dart';
import '../../core/widgets/data_view.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'access_api.dart';
import 'user_dialogs.dart';

/// User Accounts, ported from the POS's `UserAccountScreen` as a desktop table: name and email, roles, store, the active switch and the
/// row's actions (change role / store, extra permissions).
///
/// * Each control needs its own right (V198): USERS_CREATE, USERS_STATUS_MANAGE, USERS_ROLE_ASSIGN, USERS_PERMISSIONS_MANAGE; the server
///   enforces them too. Nobody changes their own account here.
/// * Top management (when the memberships could be read) gets the Store column and the store filter, bound to the App Bar's store as on
///   the Employee List ("No store" is this list's own choice). An account the server flags `allStoresAccess` belongs to every store.
class UsersScreen extends ConsumerStatefulWidget {
  const UsersScreen({super.key});

  @override
  ConsumerState<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends ConsumerState<UsersScreen> {
  final TextEditingController _search = TextEditingController();
  bool _noStoreOnly = false;
  static const List<int> _pageSizes = [15, 30, 50];
  int _rowsPerPage = _pageSizes.first;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _onStoreFilter(final int? value) {
    final notifier = ref.read(storeSelectionProvider.notifier);
    setState(() => _noStoreOnly = value == StoreFilter.noStore);
    if (value == null) {
      notifier.selectAllStores();
    } else if (value != StoreFilter.noStore) {
      notifier.selectStore(value);
    }
  }

  Future<void> _setActive(final UserAccount u, final bool active) async {
    if (!active) {
      final bool? confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => HeaderedAlertDialog(
          key: const ValueKey('user-deactivate-confirm'),
          title: Text('Deactivate ${u.fullName}?'),
          content: Text('${u.fullName} (${u.email}) will no longer be able to sign in until reactivated.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancel')),
            FilledButton(
              key: const ValueKey('user-deactivate-go'),
              style: FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error),
              onPressed: () => Navigator.of(c).pop(true),
              child: const Text('Deactivate'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await setUserStatus(ref.read(authServiceProvider), u.id, active);
      ref.invalidate(usersProvider);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not change the status: ${apiErrorText(e)}')));
    }
  }

  Future<void> _unlock(final UserAccount u) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await unlockUser(ref.read(authServiceProvider), u.id);
      ref.invalidate(usersProvider);
      messenger.showSnackBar(SnackBar(content: Text('${u.fullName} unlocked and ready to sign in')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
    }
  }

  Future<void> _dialog(final Widget dialog, final String done) async {
    final messenger = ScaffoldMessenger.of(context);
    final bool? ok = await showDialog<bool>(context: context, builder: (_) => dialog);
    if (ok == true) messenger.showSnackBar(SnackBar(content: Text(done)));
  }

  @override
  Widget build(final BuildContext context) {
    ref.listen<StoreSelection>(storeSelectionProvider, (_, _) {
      if (_noStoreOnly) setState(() => _noStoreOnly = false);
    });
    final AdminUser? me = ref.watch(currentUserProvider);
    final AsyncValue<List<UserAccount>> users = ref.watch(usersProvider);
    final Map<int, Set<int>>? memberships = ref.watch(userMembershipsProvider).valueOrNull;
    final bool canSwitch = ref.watch(canSwitchStoreProvider);
    final List<StoreRef>? assignmentStores = canSwitch ? ref.watch(storesForAssignmentProvider).valueOrNull : null;
    final bool crossStore = canSwitch && memberships != null && (assignmentStores == null || assignmentStores.length > 1);
    final bool canAssignStores = ref.watch(canAssignUserStoresProvider);
    final RoleAccess access = ref.watch(roleAccessProvider).valueOrNull ?? const RoleAccess();
    final List<StoreRef> stores = assignmentStores ?? const [];
    final StoreSelection selection = ref.watch(storeSelectionProvider);
    final int? storeFilter = !crossStore ? null : (_noStoreOnly ? StoreFilter.noStore : selection.storeId);

    final filters = <Widget>[
      SizedBox(
        width: 320,
        child: TextField(
          key: const ValueKey('users-search'),
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            isDense: true,
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.search),
            hintText: 'Search by name, email or role...',
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: () {
                      _search.clear();
                      setState(() {});
                    },
                  ),
          ),
        ),
      ),
      if (crossStore)
        SizedBox(
          width: 240,
          child: StoreFilterDropdown(stores: {for (final s in stores) s.id: s.name}, value: storeFilter, onChanged: _onStoreFilter),
        ),
    ];
    final actions = <Widget>[
      if (UserAccess.canAddUser(me))
        FilledButton.icon(
          key: const ValueKey('users-add'),
          onPressed: () => _dialog(const CreateUserDialog(), 'User account created'),
          icon: const Icon(Icons.person_add_alt_1),
          label: const Text('Add user'),
        ),
      IconButton(
        key: const ValueKey('users-refresh'),
        tooltip: 'Refresh',
        onPressed: () => ref
          ..invalidate(usersProvider)
          ..invalidate(userMembershipsProvider),
        icon: const Icon(Icons.refresh),
      ),
    ];

    return users.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        actions: actions,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the user accounts', body: apiErrorText(e), onRetry: () => ref.invalidate(usersProvider)),
      ),
      data: (all) {
        final String needle = _search.text.trim().toLowerCase();
        final List<UserAccount> visible = [
          for (final u in all)
            if ((!crossStore || StoreFilter.matches(storeFilter, memberships[u.id] ?? const <int>{}, everyStore: u.allStoresAccess)) &&
                (needle.isEmpty ||
                    u.fullName.toLowerCase().contains(needle) ||
                    u.email.toLowerCase().contains(needle) ||
                    (u.username?.toLowerCase().contains(needle) ?? false) ||
                    u.roles.any((r) => r.toLowerCase().contains(needle))))
              u,
        ];
        if (visible.isEmpty) {
          return DataView(
            filters: filters,
            actions: actions,
            child: const DataViewMessage(key: ValueKey('users-empty'), icon: Icons.person_search, title: 'No user accounts found'),
          );
        }
        return DataView(
          filters: filters,
          actions: actions,
          refreshing: users.isRefreshing,
          child: PaginatedDataTable(
            key: const ValueKey('users-table'),
            header: Text('${visible.length} of ${all.length} user accounts', key: const ValueKey('users-count')),
            rowsPerPage: visible.length <= _pageSizes.first ? visible.length : _rowsPerPage,
            availableRowsPerPage: _pageSizes,
            onRowsPerPageChanged: visible.length <= _pageSizes.first ? null : (v) => setState(() => _rowsPerPage = v ?? _rowsPerPage),
            showFirstLastButtons: true,
            columns: [
              const DataColumn(label: Text('#'), numeric: true),
              const DataColumn(label: Text('Name')),
              const DataColumn(label: Text('Roles')),
              if (crossStore) const DataColumn(label: Text('Store')),
              const DataColumn(label: Text('Active')),
              const DataColumn(label: Text('')),
            ],
            source: _UserSource(
              rows: visible,
              theme: Theme.of(context),
              crossStore: crossStore,
              storeLabel: (u) => u.allStoresAccess ? 'All stores' : StoreMemberships.label(memberships?[u.id] ?? const {}, stores),
              isMe: (u) => u.email.toLowerCase() == (me?.email ?? '').toLowerCase(),
              canSetStatus: UserAccess.canSetUserStatus(me),
              canUnlock: UserAccess.canUnlockUser(me),
              canManageCredentials: UserAccess.canManageCredentials(me),
              mayChange: (u) => mayChangeUser(me, u, access, canAssignStores: canAssignStores),
              canGrantFor: (u) =>
                  UserAccess.canManageUserPermissions(me) &&
                  (mayChangeUser(me, u, access, canAssignStores: canAssignStores) ||
                      (u.roles.contains('OWNER') && (me?.roles.contains('SYSTEM_ADMIN') ?? false))),
              onActive: _setActive,
              onUnlock: _unlock,
              onCredentials: (u) => _dialog(ChangeUserCredentialsDialog(user: u), 'Credentials of ${u.fullName} updated'),
              onChange: (u) => _dialog(ChangeUserAccessDialog(user: u, memberships: memberships?[u.id]), 'Access of ${u.fullName} changed'),
              onPermissions: (u) => _dialog(UserPermissionsDialog(user: u), 'Permissions of ${u.fullName} saved'),
            ),
          ),
        );
      },
    );
  }
}

class _UserSource extends DataTableSource {
  _UserSource({
    required this.rows,
    required this.theme,
    required this.crossStore,
    required this.storeLabel,
    required this.isMe,
    required this.canSetStatus,
    required this.canUnlock,
    required this.canManageCredentials,
    required this.mayChange,
    required this.canGrantFor,
    required this.onActive,
    required this.onUnlock,
    required this.onCredentials,
    required this.onChange,
    required this.onPermissions,
  });

  final List<UserAccount> rows;
  final ThemeData theme;
  final bool crossStore;
  final String? Function(UserAccount) storeLabel;
  final bool Function(UserAccount) isMe;
  final bool canSetStatus;
  final bool canUnlock;
  final bool canManageCredentials;
  final bool Function(UserAccount) mayChange;
  final bool Function(UserAccount) canGrantFor;
  final void Function(UserAccount, bool) onActive;
  final void Function(UserAccount) onUnlock;
  final void Function(UserAccount) onCredentials;
  final void Function(UserAccount) onChange;
  final void Function(UserAccount) onPermissions;

  @override
  DataRow? getRow(final int index) {
    if (index >= rows.length) return null;
    final UserAccount u = rows[index];
    final Color hint = theme.colorScheme.onSurfaceVariant;
    final String? store = storeLabel(u);
    final bool me = isMe(u);
    return DataRow.byIndex(
      index: index,
      cells: [
        DataCell(Text('${index + 1}', style: TextStyle(color: hint))),
        DataCell(Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Text(me ? '${u.fullName} (you)' : u.fullName, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (u.locked) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.error.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text('Locked', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: theme.colorScheme.error)),
                ),
              ],
            ]),
            Text(
              u.username != null && u.username!.isNotEmpty ? '@${u.username} · ${u.email}' : u.email,
              style: TextStyle(fontSize: 12, color: hint),
            ),
          ],
        )),
        DataCell(Wrap(spacing: 4, children: [
          for (final r in u.roles) Chip(visualDensity: VisualDensity.compact, label: Text(r, style: const TextStyle(fontSize: 12))),
        ])),
        if (crossStore) DataCell(Text(store ?? 'No store', style: store == null ? TextStyle(color: hint) : null)),
        DataCell(Switch(
          key: ValueKey('user-active-${u.id}'),
          value: u.active,
          onChanged: canSetStatus && !me && mayChange(u) ? (v) => onActive(u, v) : null,
        )),
        DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
          if (u.locked && canUnlock && !me && mayChange(u))
            IconButton(
              key: ValueKey('user-unlock-${u.id}'),
              tooltip: 'Unlock account & reset login limit',
              icon: Icon(Icons.lock_open_outlined, color: theme.colorScheme.error),
              onPressed: () => onUnlock(u),
            ),
          if (canManageCredentials && !me && mayChange(u))
            IconButton(
              key: ValueKey('user-credentials-${u.id}'),
              tooltip: 'Change username / password',
              icon: const Icon(Icons.password_outlined),
              onPressed: () => onCredentials(u),
            ),
          IconButton(
            key: ValueKey('user-change-${u.id}'),
            tooltip: mayChange(u) ? 'Change role / store' : 'You cannot change this account',
            icon: const Icon(Icons.manage_accounts_outlined),
            onPressed: mayChange(u) ? () => onChange(u) : null,
          ),
          if (canGrantFor(u) && !me)
            IconButton(
              key: ValueKey('user-permissions-${u.id}'),
              tooltip: 'Extra permissions',
              icon: const Icon(Icons.key_outlined),
              onPressed: () => onPermissions(u),
            ),
        ])),
      ],
    );
  }

  @override
  bool get isRowCountApproximate => false;

  @override
  int get rowCount => rows.length;

  @override
  int get selectedRowCount => 0;
}
