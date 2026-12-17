import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/widgets/form_page.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../shell/nav_state.dart';
import 'access_api.dart';
import 'permission_tree_editor.dart';
import 'role_dialogs.dart';

/// A role's permissions, ported from the POS's role editor as a full desktop page with the permission tree ([PermissionTreeEditor]) across
/// the width.
///
/// * Read-only - with the reason shown - when the caller may not edit it (OWNER always; without ROLES_PERMISSIONS_EDIT; or when the server's
///   `GET /api/roles/access` does not list it as editable for them).
/// * Saving sends the ticked permissions PLUS the ones the role holds that the tree does not show (legacy rows nothing checks any more), so
///   an edit never drops a permission the user could not see. An optional reason goes to the role audit.
/// * "Grant all" gives the role every permission in one call - only for a holder of ROLES_GRANT_ALL or an OWNER (see
///   [UserAccess.canGrantAll]), after a confirmation; the server checks the same and audits every grant.
class RoleFormScreen extends ConsumerStatefulWidget {
  const RoleFormScreen({super.key, required this.role});

  final RoleModel role;

  @override
  ConsumerState<RoleFormScreen> createState() => _RoleFormScreenState();
}

class _RoleFormScreenState extends ConsumerState<RoleFormScreen> {
  final TextEditingController _reason = TextEditingController();

  /// The role as the server last answered (a "grant all" replaces it).
  late RoleModel _role = widget.role;
  Set<String>? _selected;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _back() => ref.read(currentRouteProvider.notifier).state = 'accessRole';

  /// What the tree offers: the catalogue (legacy rows dropped); without the catalogue (a viewer), the role's own permissions, read-only.
  Map<String, String> _offered(final List<PermissionInfo> catalogue) => offeredPermissions(
        catalogue.isNotEmpty ? [for (final p in catalogue) (p.name, p.description)] : [for (final p in _role.permissions) (p, null)],
      );

  Future<void> _save(final Map<String, String> offered) async {
    final Set<String> selected = _selected!;
    // what the role holds that the tree does not offer: sent back as it is
    final List<String> kept = [for (final p in _role.permissions) if (!offered.containsKey(PermissionNames.normalize(p))) p];
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await updateRolePermissions(ref.read(authServiceProvider), _role.id, {...selected, ...kept}, reason: _reason.text);
      ref.invalidate(rolesProvider);
      // the edited role may be the caller's own: their permissions change without a new sign-in
      if (ref.read(currentUserProvider)?.roles.contains(_role.name) ?? false) {
        await ref.read(sessionProvider.notifier).refresh();
      }
      messenger.showSnackBar(SnackBar(content: Text('Role ${_role.name} saved')));
      if (mounted) _back();
    } catch (e) {
      // the server's refusal as it is (last-owner protection, "only an owner can edit this role", ...)
      if (mounted) setState(() => _error = apiErrorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _grantAll(final Map<String, String> offered, final Set<String> restricted) async {
    // a restricted permission the role does not hold yet stays out: the server leaves it out of this caller's "all"
    final int count = offered.keys.where((p) => !restricted.contains(p) || _selected!.contains(p)).length;
    if (!await confirmGrantAll(context, _role.name, count, withheld: restricted.isNotEmpty) || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      final RoleModel updated = await grantAllToRole(ref.read(authServiceProvider), _role.id);
      ref.invalidate(rolesProvider);
      if (ref.read(currentUserProvider)?.roles.contains(_role.name) ?? false) {
        await ref.read(sessionProvider.notifier).refresh();
      }
      if (!mounted) return;
      setState(() {
        _role = updated;
        _selected = {for (final p in updated.permissions) if (offered.containsKey(PermissionNames.normalize(p))) PermissionNames.normalize(p)};
      });
      messenger.showSnackBar(SnackBar(content: Text('${updated.name} now has every permission${restricted.isEmpty ? '' : ' you can grant'}')));
    } catch (e) {
      // e.g. the delegation rule: a non-owner cannot hand out a permission they do not hold
      if (mounted) setState(() => _error = apiErrorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<List<PermissionInfo>> catalogue = ref.watch(permissionCatalogProvider);
    final AsyncValue<RoleAccess> access = ref.watch(roleAccessProvider);
    if (catalogue.isLoading || access.isLoading) return const Center(child: CircularProgressIndicator());
    final AdminUser? me = ref.watch(currentUserProvider);
    final String? lockReason = roleLockReason(_role, me, access.valueOrNull ?? const RoleAccess());
    final bool readOnly = lockReason != null || (catalogue.valueOrNull ?? const []).isEmpty;
    final Map<String, String> offered = _offered(catalogue.valueOrNull ?? const []);
    final Set<String> restricted = {...?access.valueOrNull?.lockedPermissions}..retainAll(offered.keys);
    _selected ??= {for (final p in _role.permissions) if (offered.containsKey(PermissionNames.normalize(p))) PermissionNames.normalize(p)};
    final int hiddenKept = _role.permissions.where((p) => !offered.containsKey(PermissionNames.normalize(p))).length;
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return FormPage(
      title: 'Role · ${_role.name}',
      backLabel: 'Roles',
      onBack: _back,
      onSave: readOnly ? null : () => _save(offered),
      saving: _saving,
      error: _error,
      main: [
        FormSection(
          title: readOnly ? 'Read only' : 'Change',
          icon: readOnly ? Icons.lock_outline : Icons.edit_note,
          trailing: UserAccess.canGrantAll(me, _role.name) && offered.isNotEmpty
              ? OutlinedButton.icon(
                  key: const ValueKey('role-grant-all'),
                  style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
                  onPressed: _saving ? null : () => _grantAll(offered, restricted),
                  icon: const Icon(Icons.done_all),
                  label: const Text('Grant all permissions'),
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (lockReason != null)
                Container(
                  key: const ValueKey('role-locked-banner'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: scheme.tertiaryContainer, borderRadius: BorderRadius.circular(8)),
                  child: Row(children: [
                    const Icon(Icons.lock_outline, size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: Text(lockReason)),
                  ]),
                )
              else if (readOnly)
                const Text('The permission catalogue is not readable with your rights, so this role is shown read-only.')
              else
                TextField(
                  key: const ValueKey('role-editor-reason'),
                  controller: _reason,
                  enabled: !_saving,
                  decoration: const InputDecoration(
                    labelText: 'Reason (optional, kept in the role audit)',
                    border: OutlineInputBorder(),
                  ),
                ),
              if (hiddenKept > 0) ...[
                const SizedBox(height: 12),
                Text(
                  '$hiddenKept older permission${hiddenKept == 1 ? '' : 's'} of this role ${hiddenKept == 1 ? 'is' : 'are'} not shown and will be kept as ${hiddenKept == 1 ? 'it is' : 'they are'}.',
                  key: const ValueKey('role-hidden-kept'),
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
        FormSection(
          title: 'Permissions',
          icon: Icons.admin_panel_settings_outlined,
          child: PermissionTreeEditor(
            offered: offered,
            selected: _selected!,
            restricted: restricted,
            readOnly: readOnly || _saving,
            onChanged: (next) => setState(() => _selected = next),
          ),
        ),
      ],
    );
  }
}
