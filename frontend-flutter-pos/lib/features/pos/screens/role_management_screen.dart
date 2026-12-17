import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/features/pos/models/role_model.dart';
import 'package:frontend_flutter_pos/features/pos/providers/role_provider.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/utils/api_error_text.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/user_access.dart';
import '../models/permission_groups.dart';
import 'role_audit_screen.dart';
import '../../../core/widgets/dialog_header.dart';

class RoleManagementScreen extends ConsumerStatefulWidget {
  const RoleManagementScreen({super.key});

  @override
  ConsumerState<RoleManagementScreen> createState() =>
      _RoleManagementScreenState();
}

class _RoleManagementScreenState extends ConsumerState<RoleManagementScreen> {
  static const int _pageSize = 6;

  final TextEditingController _searchCtl = TextEditingController();
  int _currentPage = 0;
  bool _hasLoadedOnce = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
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

  List<RoleModel> _filtered(List<RoleModel> roles) {
    final needle = _searchCtl.text.trim().toLowerCase();
    if (needle.isEmpty) return roles;
    return roles.where((r) => r.name.toLowerCase().contains(needle)).toList();
  }

  /// Why [role] cannot be edited by this user, or null when it can. The server decides (GET /api/roles/access); OWNER is
  /// always locked because it holds every permission by design.
  String? _lockReason(RoleModel role) {
    if (role.name == 'SUPER_ADMIN') return 'The SUPER_ADMIN vendor role is permanently locked and cannot be edited.';
    if (role.name == 'OWNER') return context.l10n.roleLockedOwner;
    // editing a role's permissions is its own right (ROLES_PERMISSIONS_EDIT); without it the editor opens read-only
    if (!UserAccess.canEditRolePermissions(ref.read(currentUserProvider))) return context.l10n.roleEditNeedsPermission;
    final access = ref.read(roleProvider).access;
    if (!access.canEdit(role.name)) {
      // nothing at all is editable: a branch manager, who gives staff individual permissions instead of editing shared templates
      return access.known && access.editable.isEmpty ? context.l10n.roleTopManagementOnlyEdit : context.l10n.roleOwnerOnlyEdit;
    }
    return null;
  }

  Future<void> _openPermissionEditor(RoleModel role) async {
    final allPermissions = ref.read(roleProvider).permissions;
    final lockedPermissions = ref.read(roleProvider).access.lockedPermissions;
    final lockReason = _lockReason(role);
    final readOnly = lockReason != null;
    final selected = <String>{...role.permissions.map((p) => p.name)};
    final permissionSearchCtl = TextEditingController();
    final reasonCtl = TextEditingController();
    bool saving = false;
    String? error;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> save() async {
              setDialogState(() {
                saving = true;
                error = null;
              });
              try {
                await ref
                    .read(roleProvider.notifier)
                    .updateRolePermissions(role.id, selected.toList(), reason: reasonCtl.text);
                // The edited role may be the caller's own: re-read permissions now (no new sign-in needed).
                unawaited(ref.read(permissionSyncProvider).refreshNow(force: true));
                if (context.mounted) Navigator.of(dialogContext).pop();
                if (mounted) {
                  ScaffoldMessenger.of(this.context).showSnackBar(SnackBar(content: Text(this.context.l10n.roleSaved)));
                }
              } catch (e) {
                // The server's refusal is shown as it is (last-owner protection, "only an owner can edit this role", ...).
                setDialogState(() {
                  saving = false;
                  error = apiErrorText(context, e);
                });
              }
            }

            final needle = permissionSearchCtl.text.trim().toLowerCase();
            final visible = (needle.isEmpty
                    ? allPermissions
                    : allPermissions.where((p) => p.name.toLowerCase().contains(needle)).toList())
                .toList();

            Widget groupSection(PermissionGroup group, String title) {
              final items = visible.where((p) => PermissionGroups.of(p.name) == group).toList();
              if (items.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 2),
                    child: Text(title,
                        key: ValueKey('permission-group-${group.name}'),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.black54)),
                  ),
                  for (final permission in items)
                    SwitchListTile(
                      key: ValueKey('permission-switch-${permission.name}'),
                      value: selected.contains(permission.name),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(permission.name),
                      subtitle: lockedPermissions.contains(permission.name)
                          ? Text(context.l10n.rolePermissionSystemAdminOnly,
                              key: ValueKey('permission-locked-${permission.name}'), style: const TextStyle(fontSize: 12))
                          : permission.description != null && permission.description!.isNotEmpty
                              ? Text(permission.description!, style: const TextStyle(fontSize: 12))
                              : null,
                      // Read-only roles show their switches but cannot move them; a locked permission stays as the role holds it.
                      onChanged: readOnly || saving || lockedPermissions.contains(permission.name)
                          ? null
                          : (checked) => setDialogState(() {
                                if (checked) {
                                  selected.add(permission.name);
                                } else {
                                  selected.remove(permission.name);
                                }
                              }),
                    ),
                ],
              );
            }

            return HeaderedAlertDialog(
              closeEnabled: !saving,
              title: Text(context.l10n.roleManagementScreenPermissionsFor(role.name)),
              content: SizedBox(
                width: 460,
                height: 520,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (readOnly) ...[
                      Container(
                        key: const ValueKey('role-locked-banner'),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: PosTheme.warningAmber.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
                        ),
                        child: Row(children: [
                          const Icon(Icons.lock_outline, size: 18),
                          const SizedBox(width: 8),
                          Expanded(child: Text(lockReason)),
                        ]),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (error != null) ...[
                      Text(error!,
                          key: const ValueKey('role-editor-error'),
                          style: const TextStyle(color: PosTheme.errorRed)),
                      const SizedBox(height: 8),
                    ],
                    TextField(
                      controller: permissionSearchCtl,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: InputDecoration(
                        hintText: context.l10n.permissionScreenSearchHint,
                        prefixIcon: const Icon(Icons.search, size: 20),
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(PosTheme.radiusMedium)),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: visible.isEmpty
                          ? Center(child: Text(context.l10n.permissionScreenEmpty))
                          : ListView(
                              children: [
                                groupSection(PermissionGroup.sale, context.l10n.roleGroupSale),
                                groupSection(PermissionGroup.management, context.l10n.roleGroupManagement),
                                groupSection(PermissionGroup.both, context.l10n.roleGroupBoth),
                              ],
                            ),
                    ),
                    if (!readOnly)
                      TextField(
                        key: const ValueKey('role-editor-reason'),
                        controller: reasonCtl,
                        enabled: !saving,
                        decoration: InputDecoration(
                          labelText: context.l10n.roleEditorReasonLabel,
                          isDense: true,
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.of(dialogContext).pop(),
                  child: Text(context.l10n.commonCancel),
                ),
                if (!readOnly)
                  ElevatedButton(
                    key: const ValueKey('role-editor-save'),
                    onPressed: saving ? null : save,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: PosTheme.primaryGreen,
                      foregroundColor: Colors.white,
                    ),
                    child: saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : Text(context.l10n.commonSave),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(roleProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.roleManagementScreenTitle),
        elevation: 0.5,
        actions: [
          if (UserAccess.canViewRoleAudit(ref.watch(currentUserProvider)))
          IconButton(
            key: const ValueKey('role-audit-button'),
            icon: const Icon(Icons.history),
            tooltip: context.l10n.roleAuditButton,
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const RoleAuditScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: context.l10n.commonRefresh,
            onPressed: () => ref.read(roleProvider.notifier).load(),
          ),
        ],
      ),
      body: SafeArea(
        child: Builder(builder: (context) {
          if (!_hasLoadedOnce && state.loading) {
            return const Center(child: CircularProgressIndicator());
          }

          if (state.error != null && state.roles.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(state.error!, textAlign: TextAlign.center),
              ),
            );
          }

          return _buildList(state.roles, loading: state.loading);
        }),
      ),
    );
  }

  Widget _buildList(List<RoleModel> allRoles, {required bool loading}) {
    final filtered = _filtered(allRoles);
    final totalItems = filtered.length;
    final totalPages = math.max(1, (totalItems / _pageSize).ceil());
    final safeCurrentPage = math.min(_currentPage, totalPages - 1);
    final startIndex = safeCurrentPage * _pageSize;
    final endIndex = math.min(startIndex + _pageSize, totalItems);
    final pageRoles = filtered.sublist(startIndex, endIndex);

    return RefreshIndicator(
      onRefresh: () => ref.read(roleProvider.notifier).load(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(28),
        children: [
          Card(
            color: Colors.white,
            elevation: 3,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(30, 24, 30, 20),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.l10n.roleManagementScreenTitle,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 260,
                        height: 42,
                        child: TextField(
                          controller: _searchCtl,
                          onChanged: _search,
                          decoration: InputDecoration(
                            hintText: context.l10n.roleManagementScreenSearchHint,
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
                              borderRadius:
                                  BorderRadius.circular(PosTheme.radiusMedium),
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
                  padding:
                      const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.l10n.roleManagementScreenListHeader,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.black54,
                          ),
                        ),
                      ),
                      Text(
                        context.l10n.paginationShowingOfTotal(
                          pageRoles.length.toString(),
                          totalItems.toString(),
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
                if (pageRoles.isEmpty)
                  _buildNoResults(loading: loading)
                else
                  ...pageRoles.map(_buildRoleRow),
                if (pageRoles.isNotEmpty)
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
            Icon(Icons.accessibility_new, size: 44, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            Text(
              _searchCtl.text.trim().isEmpty
                  ? context.l10n.roleManagementScreenEmpty
                  : context.l10n.roleManagementScreenNoMatch,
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

  Widget _buildRoleRow(RoleModel role) {
    return Column(
      children: [
        ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 28, vertical: 6),
          leading: CircleAvatar(
            radius: 22,
            backgroundColor: PosTheme.primaryGreen,
            child: const Icon(Icons.accessibility_new, color: Colors.white),
          ),
          title: Text(
            role.name,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          subtitle: Text(
            context.l10n.roleManagementScreenPermissionsGranted(
              role.permissions.length.toString(),
            ),
            style: const TextStyle(fontSize: 13, color: Colors.black54),
          ),
          trailing: _lockReason(role) != null
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(context.l10n.roleReadOnlyBadge,
                        key: ValueKey('role-locked-${role.name}'),
                        style: const TextStyle(fontSize: 12, color: Colors.black54)),
                    const SizedBox(width: 6),
                    const Icon(Icons.lock_outline, size: 18, color: Colors.black54),
                  ],
                )
              : const Icon(Icons.chevron_right),
          onTap: () => _openPermissionEditor(role),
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
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Text(
            context.l10n.paginationRangeOfTotal(
              firstItem.toString(),
              lastItem.toString(),
              totalItems.toString(),
            ),
            style: const TextStyle(color: Colors.black54),
          ),
          const SizedBox(width: 20),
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
              context.l10n.paginationPageOf(
                (currentPage + 1).toString(),
                totalPages.toString(),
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
