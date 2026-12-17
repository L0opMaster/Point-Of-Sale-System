import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_pos/features/pos/models/role_model.dart';
import 'package:frontend_flutter_pos/features/pos/services/role_service.dart';

class RoleState {
  final bool loading;
  final List<RoleModel> roles;
  final List<PermissionModel> permissions;
  final String? error;

  /// What the caller may edit and assign, as the server says (see [RoleAccess]).
  final RoleAccess access;

  const RoleState({
    required this.loading,
    required this.roles,
    required this.permissions,
    this.error,
    this.access = const RoleAccess(),
  });

  factory RoleState.initial() =>
      const RoleState(loading: false, roles: [], permissions: []);

  RoleState copyWith({
    bool? loading,
    List<RoleModel>? roles,
    List<PermissionModel>? permissions,
    RoleAccess? access,
    String? error,
    bool clearError = false,
  }) {
    return RoleState(
      loading: loading ?? this.loading,
      roles: roles ?? this.roles,
      access: access ?? this.access,
      permissions: permissions ?? this.permissions,
      error: clearError ? null : error ?? this.error,
    );
  }
}

class RoleNotifier extends StateNotifier<RoleState> {
  final RoleService _service;

  RoleNotifier(this._service) : super(RoleState.initial());

  Future<void> load() async {
    state = state.copyWith(loading: true, clearError: true);
    try {
      final roles = await _service.listRoles();
      // The catalogue is a separate right (ROLES_CATALOG_VIEW, or ROLES_PERMISSIONS_EDIT which needs it): a user who may only VIEW roles still sees them.
      List<PermissionModel> permissions;
      try {
        permissions = await _service.listPermissions();
      } catch (_) {
        permissions = const [];
      }
      RoleAccess access;
      try {
        access = await _service.getAccess();
      } catch (_) {
        access = const RoleAccess(); // an older backend: offer everything but OWNER, the server still refuses what it must
      }
      state = state.copyWith(
        loading: false,
        clearError: true,
        roles: roles,
        permissions: permissions,
        access: access,
      );
    } catch (e) {
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  Future<void> updateRolePermissions(
      int roleId, List<String> permissionNames, {String? reason}) async {
    await _service.updateRolePermissions(roleId, permissionNames, reason: reason);
    await load();
  }

  Future<List<RoleAuditEntry>> audit({int limit = 200}) => _service.listAudit(limit: limit);
}

final roleProvider = StateNotifierProvider<RoleNotifier, RoleState>((ref) {
  return RoleNotifier(ref.watch(roleServiceProvider));
});
