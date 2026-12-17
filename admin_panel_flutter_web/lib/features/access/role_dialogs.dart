import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart' show authServiceProvider;
import '../../core/widgets/form_page.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'package:pos_core_commons/pos_core_commons.dart';

import 'access_api.dart';

/// The name the server will store (`RoleController.normalizeRoleName`): "store supervisor" -> STORE_SUPERVISOR.
String normalizeRoleName(final String raw) => raw.trim().replaceAll(RegExp(r'[\s-]+'), '_').toUpperCase();

/// The server's rule for a role name, checked before sending: 2-50 letters, digits or underscores, starting with a letter, not a protected
/// name, not ROLE_/PERM_... Null when it is fine.
String? roleNameProblem(final String normalized) {
  if (normalized.isEmpty) return 'Required';
  if (!RegExp(r'^[A-Z][A-Z0-9_]{1,49}$').hasMatch(normalized)) {
    return '2 to 50 letters, digits or underscores, starting with a letter';
  }
  if (kProtectedRoles.contains(normalized)) return '$normalized is a protected role';
  if (normalized.startsWith('ROLE_') || normalized.startsWith('PERM_')) return 'A role name cannot start with ROLE_ or PERM_';
  return null;
}

/// "New role" (`POST /api/roles`, ROLES_CREATE and the all-stores scope): a name, and optionally the permissions of an existing role to start
/// from (each one must be a permission the creator may hand out - the server's delegation rule, so what they may not is left out of the copy).
/// Pops the created role.
class NewRoleDialog extends ConsumerStatefulWidget {
  const NewRoleDialog({super.key});

  @override
  ConsumerState<NewRoleDialog> createState() => _NewRoleDialogState();
}

class _NewRoleDialogState extends ConsumerState<NewRoleDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _reason = TextEditingController();
  int? _copyFrom;
  bool _busy = false;
  String? _nameError;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _create(final List<RoleModel> roles) async {
    final String name = normalizeRoleName(_name.text);
    final String? problem = roleNameProblem(name);
    if (problem != null) {
      setState(() => _nameError = problem);
      return;
    }
    if (roles.any((r) => r.name.toUpperCase() == name)) {
      setState(() => _nameError = 'A role named $name already exists');
      return;
    }
    setState(() {
      _busy = true;
      _nameError = null;
      _error = null;
    });
    final RoleModel? source = roles.where((r) => r.id == _copyFrom).firstOrNull;
    final Set<String> locked = ref.read(roleAccessProvider).valueOrNull?.lockedPermissions ?? const {};
    try {
      final RoleModel created = await createRole(
        ref.read(authServiceProvider),
        name,
        permissions: [...?source?.permissions.where((p) => !locked.contains(PermissionNames.normalize(p)))],
        reason: _reason.text.trim().isNotEmpty ? _reason.text : (source == null ? null : 'copied from ${source.name}'),
      );
      ref.invalidate(rolesProvider);
      ref.invalidate(roleAccessProvider);
      if (mounted) Navigator.of(context).pop(created);
    } on DioException catch (e) {
      final AuthException refused = AuthException.from(e, 'Could not create the role');
      if (!mounted) return;
      setState(() {
        _busy = false;
        // the name is taken (409) or not acceptable (400): say so at the field; anything else (403 delegation, ...) below
        if (refused.code == 'ROLE_NAME_TAKEN' || refused.code == 'ROLE_NAME_INVALID') {
          _nameError = refused.message;
        } else {
          _error = refused.message;
        }
      });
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
    final List<RoleModel> roles = ref.watch(rolesProvider).valueOrNull ?? const [];
    final Set<String> locked = ref.watch(roleAccessProvider).valueOrNull?.lockedPermissions ?? const {};
    final String preview = normalizeRoleName(_name.text);
    return HeaderedAlertDialog(
      closeEnabled: !_busy,
      key: const ValueKey('new-role-dialog'),
      title: const Text('New role'),
      content: SizedBox(
        width: 640,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FieldGrid(children: [
              TextField(
                key: const ValueKey('new-role-name'),
                controller: _name,
                autofocus: true,
                onChanged: (_) => setState(() => _nameError = null),
                decoration: InputDecoration(
                  labelText: 'Role name',
                  hintText: 'e.g. Store supervisor',
                  border: const OutlineInputBorder(),
                  errorText: _nameError,
                  errorMaxLines: 2,
                  helperText: preview.isEmpty ? null : 'Saved as $preview',
                ),
              ),
              DropdownButtonFormField<int?>(
                key: const ValueKey('new-role-copy-from'),
                initialValue: _copyFrom,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Start from', border: OutlineInputBorder()),
                items: [
                  const DropdownMenuItem<int?>(value: null, child: Text('No permissions (set them next)')),
                  for (final r in roles)
                    if (r.name != 'OWNER' && r.name != 'SUPER_ADMIN')
                      DropdownMenuItem<int?>(value: r.id, child: Text('A copy of ${r.name} (${r.permissions.length})')),
                ],
                onChanged: (v) => setState(() => _copyFrom = v),
              ),
            ]),
            if (roles.where((r) => r.id == _copyFrom).firstOrNull?.permissions.any((p) => locked.contains(PermissionNames.normalize(p))) ?? false) ...[
              const SizedBox(height: 8),
              Text(
                'The permissions only a system administrator can grant are left out of the copy.',
                key: const ValueKey('new-role-copy-restricted'),
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('new-role-reason'),
              controller: _reason,
              decoration: const InputDecoration(labelText: 'Reason (optional, kept in the role audit)', border: OutlineInputBorder()),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, key: const ValueKey('new-role-error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('new-role-create'),
          onPressed: _busy ? null : () => _create(roles),
          child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Create role'),
        ),
      ],
    );
  }
}

/// Asks before "Grant all": the role gets every one of [count] permissions; [withheld] says some are not the caller's to give. True to go ahead.
Future<bool> confirmGrantAll(final BuildContext context, final String role, final int count, {final bool withheld = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => HeaderedAlertDialog(
        key: const ValueKey('grant-all-confirm'),
        icon: Icons.warning_amber_rounded,
        title: Text('Give $role every permission?'),
        content: SizedBox(
          width: 480,
          child: Text(
            'Everyone with the $role role gets all $count permissions at once - including user, role and settings management. '
            '${withheld ? 'Permissions only a system administrator can grant are not included. ' : ''}'
            'Each grant is written to the role audit. Use the permission list to give a narrower set instead.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('grant-all-go'),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(dialogContext).colorScheme.error),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Grant all'),
          ),
        ],
      ),
    ) ??
    false;
