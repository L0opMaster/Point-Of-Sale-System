import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/widgets/data_view.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../shell/nav_registry.dart';
import '../shell/nav_state.dart';
import 'access_api.dart';
import 'role_dialogs.dart';

/// The Roles list, ported from the POS's `RoleManagementScreen` as a desktop table: each role with its number of permissions, how many
/// accounts hold it (when the caller may read the users) and whether the caller may edit it. A role opens in the role page (read-only when
/// it cannot be edited). "New role" (ROLES_CREATE and the all-stores scope) creates one and opens it; "Audit history" (ROLES_AUDIT_VIEW)
/// shows who changed which role.
class RolesScreen extends ConsumerStatefulWidget {
  const RolesScreen({super.key});

  @override
  ConsumerState<RolesScreen> createState() => _RolesScreenState();
}

class _RolesScreenState extends ConsumerState<RolesScreen> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<List<RoleModel>> roles = ref.watch(rolesProvider);
    final RoleAccess access = ref.watch(roleAccessProvider).valueOrNull ?? const RoleAccess();
    final AdminUser? me = ref.watch(currentUserProvider);
    // users are a separate right (USERS_VIEW): without it the Users column is left out
    final List<UserAccount>? users = (me?.can('USERS_VIEW') ?? false) ? ref.watch(usersProvider).valueOrNull : null;

    final filters = [
      SizedBox(
        width: 320,
        child: TextField(
          key: const ValueKey('roles-search'),
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            isDense: true,
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.search),
            hintText: 'Search roles...',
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
    ];
    final actions = [
      if (UserAccess.canViewRoleAudit(me))
        OutlinedButton.icon(
          key: const ValueKey('roles-audit'),
          onPressed: () => ref.read(currentRouteProvider.notifier).state = NavRegistry.roleAudit,
          icon: const Icon(Icons.history),
          label: const Text('Audit history'),
        ),
      if (UserAccess.canCreateRoles(me))
        FilledButton.icon(
          key: const ValueKey('roles-new'),
          onPressed: () async {
            final RoleModel? created = await showDialog<RoleModel>(context: context, builder: (_) => const NewRoleDialog());
            // straight on to its permissions
            if (created != null && mounted) openForm(ref, NavRegistry.roleForm, created);
          },
          icon: const Icon(Icons.add),
          label: const Text('New role'),
        ),
      IconButton(key: const ValueKey('roles-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(rolesProvider), icon: const Icon(Icons.refresh)),
    ];

    return roles.when(
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        actions: actions,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the roles', body: apiErrorText(e), onRetry: () => ref.invalidate(rolesProvider)),
      ),
      data: (all) {
        final String needle = _search.text.trim().toLowerCase();
        final List<RoleModel> visible = [for (final r in all) if (needle.isEmpty || r.name.toLowerCase().contains(needle)) r];
        if (visible.isEmpty) {
          return DataView(filters: filters, actions: actions, child: const DataViewMessage(icon: Icons.search_off, title: 'No roles found'));
        }
        return DataView(
          filters: filters,
          actions: actions,
          refreshing: roles.isRefreshing,
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
              key: const ValueKey('roles-table'),
              columns: [
                const DataColumn(label: Text('Role')),
                const DataColumn(label: Text('Permissions'), numeric: true),
                if (users != null) const DataColumn(label: Text('Users'), numeric: true),
                const DataColumn(label: Text('Access')),
                const DataColumn(label: Text('')),
              ],
              rows: [
                for (final RoleModel r in visible)
                  () {
                    final String? lock = roleLockReason(r, me, access);
                    return DataRow(
                      key: ValueKey('role-row-${r.name}'),
                      cells: [
                        DataCell(Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                        DataCell(Text('${r.permissions.length}')),
                        if (users != null) DataCell(Text('${users.where((u) => u.roles.contains(r.name)).length}')),
                        DataCell(Tooltip(
                          message: lock ?? 'You can edit this role',
                          child: Chip(
                            visualDensity: VisualDensity.compact,
                            avatar: Icon(lock == null ? Icons.edit_outlined : Icons.lock_outline, size: 16),
                            label: Text(lock == null ? 'Editable' : 'Read only'),
                          ),
                        )),
                        DataCell(TextButton(
                          key: ValueKey('role-open-${r.name}'),
                          onPressed: () => openForm(ref, NavRegistry.roleForm, r),
                          child: Text(lock == null ? 'Edit permissions' : 'View permissions'),
                        )),
                      ],
                    );
                  }(),
              ],
            ),
            ),
          ),
        );
      },
    );
  }
}
