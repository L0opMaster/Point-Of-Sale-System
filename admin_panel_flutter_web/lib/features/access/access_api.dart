// Users, roles and store memberships: the endpoints the POS's Administration screens use, ported for the web panel.
//
//   GET  /api/roles                         the roles with their permissions (ROLES_VIEW)
//   GET  /api/permissions                   the permission catalogue (ROLES_CATALOG_VIEW or ROLES_PERMISSIONS_EDIT)
//   GET  /api/roles/access                  which roles this caller may edit / assign, which permissions they may not touch
//   PUT  /api/roles/{id}/permissions        replace a role's permissions (ROLES_PERMISSIONS_EDIT)
//   POST /api/roles                         create a role (ROLES_CREATE, V204; 409 ROLE_NAME_TAKEN, 400 ROLE_NAME_INVALID)
//   PUT  /api/roles/{id}/permissions/grant-all   give a role every permission (ROLES_GRANT_ALL)
//   GET  /api/roles/audit?limit=            who changed which role / user role, newest first (ROLES_AUDIT_VIEW)
//   GET  /api/users, POST /api/users        user accounts (USERS_VIEW / USERS_CREATE)
//   PUT  /api/users/{id}/status|roles|permissions
//   GET  /api/users/assignable-roles        the roles a branch manager may give (they cannot read the role catalogue)
//   GET  /api/stores, GET|PUT|DELETE /api/users/{id}/stores[/{storeId}]   store memberships (USERS_STORES_MANAGE)
//
// The server checks every right again; the panel only decides what it offers.
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';
import 'permission_tree.dart';

Dio _client(final Ref ref) => ref.watch(authServiceProvider).client;

/// The rights of the Users and Roles screens (V198), checked by the server too.
class UserAccess {
  const UserAccess._();

  static bool canAddUser(final AdminUser? u) => u?.can('USERS_CREATE') ?? false;
  static bool canSetUserStatus(final AdminUser? u) => u?.can('USERS_STATUS_MANAGE') ?? false;
  static bool canUnlockUser(final AdminUser? u) => u?.can('USERS_UNLOCK') ?? false;
  static bool canManageCredentials(final AdminUser? u) => u?.can('USERS_CREDENTIALS_MANAGE') ?? false;
  static bool canManageUserPermissions(final AdminUser? u) => u?.can('USERS_PERMISSIONS_MANAGE') ?? false;
  static bool canAssignRoles(final AdminUser? u) => u?.can('USERS_ROLE_ASSIGN') ?? false;
  static bool canEditRolePermissions(final AdminUser? u) => u?.can('ROLES_PERMISSIONS_EDIT') ?? false;
  static bool canViewRoleAudit(final AdminUser? u) => u?.can('ROLES_AUDIT_VIEW') ?? false;
  static bool canViewCatalog(final AdminUser? u) => u?.can('ROLES_CATALOG_VIEW') ?? false;
  static bool isSuperAdmin(final AdminUser? u) => u?.roles.contains('SUPER_ADMIN') ?? false;
  static bool isOwner(final AdminUser? u) => u?.roles.contains('OWNER') ?? false;

  /// Creating a role (V204): ROLES_CREATE AND the all-stores scope - role templates are shared by every store (the server's rule).
  static bool canCreateRoles(final AdminUser? u) => (u?.can('ROLES_CREATE') ?? false) && (u?.allStoresAccess ?? false);

  /// "Grant all" on [role]: only for a holder of ROLES_GRANT_ALL or an OWNER/SUPER_ADMIN, with the all-stores scope; never on OWNER or
  /// SUPER_ADMIN (locked structural roles) and on SYSTEM_ADMIN for an OWNER or SUPER_ADMIN only.
  static bool canGrantAll(final AdminUser? u, final String role) =>
      u != null &&
      (u.can('ROLES_GRANT_ALL') || isOwner(u) || isSuperAdmin(u)) &&
      u.allStoresAccess &&
      role != 'OWNER' &&
      role != 'SUPER_ADMIN' &&
      (role != 'SYSTEM_ADMIN' || isOwner(u) || isSuperAdmin(u));
}

/// Top management may hand out store access: the server's all-stores scope AND USERS_STORES_MANAGE (`UserStoreService` on the server).
/// Everyone else (a branch manager) is locked to their own store and never sees a store dropdown.
final Provider<bool> canAssignUserStoresProvider = Provider<bool>(
  (ref) => ref.watch(canSwitchStoreProvider) && (ref.watch(currentUserProvider)?.can('USERS_STORES_MANAGE') ?? false),
);

// ── Roles ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class RoleModel {
  const RoleModel({required this.id, required this.name, required this.permissions});

  factory RoleModel.fromJson(final Map<String, dynamic> json) => RoleModel(
        id: (json['id'] as num?)?.toInt() ?? 0,
        name: json['name'] as String? ?? '',
        permissions: [
          for (final p in (json['permissions'] as List<dynamic>?) ?? const [])
            if (p is Map) '${p['name']}' else '$p',
        ],
      );

  final int id;
  final String name;
  final List<String> permissions;
}

/// A permission of the catalogue (or one a caller may grant), with the server's description.
class PermissionInfo {
  const PermissionInfo(this.name, [this.description]);

  factory PermissionInfo.fromJson(final Object? json) => json is Map
      ? PermissionInfo('${json['name']}', json['description'] as String?)
      : PermissionInfo('$json');

  final String name;
  final String? description;
}

/// Which roles this caller may edit and assign (`GET /api/roles/access`). [known] false: the server did not say (an older backend); then
/// everything but OWNER is offered and the server refuses what it must.
class RoleAccess {
  const RoleAccess({this.editable = const {}, this.assignable = const {}, this.lockedPermissions = const {}, this.known = false});

  factory RoleAccess.fromJson(final Map<String, dynamic> json) => RoleAccess(
        editable: {for (final e in (json['editable'] as List<dynamic>?) ?? const []) '$e'},
        assignable: {for (final e in (json['assignable'] as List<dynamic>?) ?? const []) '$e'},
        lockedPermissions: {for (final e in (json['lockedPermissions'] as List<dynamic>?) ?? const []) PermissionNames.normalize('$e')},
        known: true,
      );

  final Set<String> editable;
  final Set<String> assignable;

  /// The permissions this caller may neither add to a role nor remove from one (normalized): only a system administrator hands them out, so an
  /// editor shows them as they are and never sends a change the server would refuse.
  final Set<String> lockedPermissions;
  final bool known;

  bool canEdit(final String role) => known ? editable.contains(role) : (role != 'OWNER' && role != 'SUPER_ADMIN');
  bool canAssign(final String role) => known ? assignable.contains(role) : (role != 'OWNER' && role != 'SUPER_ADMIN');
}

final rolesProvider = FutureProvider.autoDispose<List<RoleModel>>((ref) async {
  final response = await _client(ref).get<List<dynamic>>('/api/roles');
  return [for (final r in response.data ?? const []) RoleModel.fromJson(r as Map<String, dynamic>)];
});

/// The permission catalogue; empty for a caller who may view roles but not read the catalogue.
final permissionCatalogProvider = FutureProvider.autoDispose<List<PermissionInfo>>((ref) async {
  try {
    final response = await _client(ref).get<List<dynamic>>('/api/permissions');
    return [for (final p in response.data ?? const []) PermissionInfo.fromJson(p)];
  } on DioException {
    return const [];
  }
});

final roleAccessProvider = FutureProvider.autoDispose<RoleAccess>((ref) async {
  try {
    final response = await _client(ref).get<Map<String, dynamic>>('/api/roles/access');
    return RoleAccess.fromJson(response.data ?? const {});
  } on DioException {
    return const RoleAccess();
  }
});

Future<RoleModel> updateRolePermissions(final AuthService auth, final int roleId, final Iterable<String> permissions, {String? reason}) async {
  final response = await auth.client.put<Map<String, dynamic>>('/api/roles/$roleId/permissions', data: {
    'permissions': permissions.toList(),
    if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
  });
  return RoleModel.fromJson(response.data ?? const {});
}

/// `POST /api/roles`: a new role (the server normalises the name), optionally starting with [permissions].
Future<RoleModel> createRole(final AuthService auth, final String name, {Iterable<String> permissions = const [], String? reason}) async {
  final response = await auth.client.post<Map<String, dynamic>>('/api/roles', data: {
    'name': name,
    if (permissions.isNotEmpty) 'permissions': permissions.toList(),
    if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
  });
  return RoleModel.fromJson(response.data ?? const {});
}

/// `PUT /api/roles/{id}/permissions/grant-all`: the role gets every permission (audited as "grant all" by the server).
Future<RoleModel> grantAllToRole(final AuthService auth, final int roleId) async {
  final response = await auth.client.put<Map<String, dynamic>>('/api/roles/$roleId/permissions/grant-all');
  return RoleModel.fromJson(response.data ?? const {});
}

/// One line of the role audit (`GET /api/roles/audit`).
class RoleAuditEntry {
  const RoleAuditEntry({
    required this.id,
    required this.action,
    this.createdAt,
    this.roleName,
    this.permission,
    this.userEmail,
    this.changedBy,
    this.reason,
  });

  factory RoleAuditEntry.fromJson(final Map<String, dynamic> json) => RoleAuditEntry(
        id: (json['id'] as num?)?.toInt() ?? 0,
        action: '${json['action'] ?? ''}',
        createdAt: DateTime.tryParse('${json['createdAt'] ?? ''}')?.toLocal(),
        roleName: json['roleName'] as String?,
        permission: json['permission'] as String?,
        userEmail: json['userEmail'] as String?,
        changedBy: json['changedBy'] as String?,
        reason: json['reason'] as String?,
      );

  final int id;

  /// GRANT / REVOKE (a role's permission), CREATE (a new role), ASSIGN_ROLE / REMOVE_ROLE (a user's role), or another server action.
  final String action;
  final DateTime? createdAt;
  final String? roleName;
  final String? permission;
  final String? userEmail;
  final String? changedBy;
  final String? reason;

  /// The sentence the POS shows for the line.
  String get summary {
    final String role = roleName ?? '?';
    return switch (action) {
      'GRANT' => 'Granted ${permission ?? '?'} to $role',
      'REVOKE' => 'Revoked ${permission ?? '?'} from $role',
      'CREATE' => 'Created the role $role',
      'ASSIGN_ROLE' => 'Gave ${userEmail ?? '?'} the role $role',
      'REMOVE_ROLE' => 'Took the role $role from ${userEmail ?? '?'}',
      'GRANT_USER' => 'Gave ${userEmail ?? '?'} the extra permission ${permission ?? '?'}',
      'REVOKE_USER' => 'Took the extra permission ${permission ?? '?'} from ${userEmail ?? '?'}',
      _ => '$action · $role',
    };
  }

  /// Something was given (green) or taken (red).
  bool get isGrant => const {'GRANT', 'ASSIGN_ROLE', 'CREATE', 'GRANT_USER'}.contains(action);

  /// Every action the server writes (RoleController, UserService, the user-permission service), for the audit filter.
  static const List<String> actions = ['GRANT', 'REVOKE', 'CREATE', 'ASSIGN_ROLE', 'REMOVE_ROLE', 'GRANT_USER', 'REVOKE_USER'];
}

/// The newest [limit] audit lines (the server caps it at 1000).
final roleAuditProvider = FutureProvider.autoDispose.family<List<RoleAuditEntry>, int>((ref, limit) async {
  final response = await _client(ref).get<List<dynamic>>('/api/roles/audit', queryParameters: {'limit': limit});
  return [for (final e in response.data ?? const []) RoleAuditEntry.fromJson(e as Map<String, dynamic>)];
});

/// Why [role] cannot be edited by [user], or null when it can (the POS's rule). OWNER is always locked: it holds every permission by design.
String? roleLockReason(final RoleModel role, final AdminUser? user, final RoleAccess access) {
  if (role.name == 'SUPER_ADMIN') return 'The SUPER_ADMIN vendor role is permanently locked and cannot be edited.';
  if (role.name == 'OWNER') return 'The OWNER role always has every business permission and cannot be edited.';
  if (!UserAccess.canEditRolePermissions(user)) return 'Editing role permissions needs the "Edit role permissions" right.';
  if (!access.canEdit(role.name)) {
    return access.known && access.editable.isEmpty
        ? 'Only top management edits role templates. Give staff individual permissions from User Accounts instead.'
        : 'Only an owner or super administrator can edit this role.';
  }
  return null;
}

// ── Roles a caller may hand out ────────────────────────────────────────────────────────────────────────────────────────────────────

/// Protected roles: SUPER_ADMIN is vendor-only; OWNER and SYSTEM_ADMIN require OWNER or SUPER_ADMIN.
const Set<String> kProtectedRoles = {'SUPER_ADMIN', 'OWNER', 'SYSTEM_ADMIN'};

/// Offered when the server cannot be asked which roles the caller may assign; the server still validates the pick.
const List<String> kFallbackAssignableRoles = ['ACCOUNTANT', 'CASHIER', 'MANAGER'];

List<String> selectableRoleNames(final AdminUser? caller, final Iterable<String> names) {
  final bool superAdmin = UserAccess.isSuperAdmin(caller);
  final bool owner = UserAccess.isOwner(caller);
  return [
    for (final n in names)
      if (superAdmin || (owner && n != 'SUPER_ADMIN') || !kProtectedRoles.contains(n)) n,
  ];
}

/// The role names a "new account" / "change role" picker offers (the POS's `assignableRoleNames`): from the role catalogue when it could be
/// read, else `GET /api/users/assignable-roles` (a branch manager), else the standard roles.
Future<List<String>> assignableRoleNames(final Ref ref) async {
  final AdminUser? caller = ref.read(currentUserProvider);
  try {
    final roles = await ref.read(rolesProvider.future);
    if (roles.isNotEmpty) {
      final access = await ref.read(roleAccessProvider.future);
      return selectableRoleNames(caller, roles.where((r) => access.canAssign(r.name)).map((r) => r.name));
    }
  } on DioException {
    // no role catalogue for this caller: ask the user-management endpoint
  }
  try {
    final response = await _client(ref).get<List<dynamic>>('/api/users/assignable-roles');
    final names = selectableRoleNames(caller, [for (final r in response.data ?? const []) '$r']);
    if (names.isNotEmpty) return names;
  } on DioException {
    // fall through to the standard roles
  }
  return selectableRoleNames(caller, kFallbackAssignableRoles);
}

final assignableRolesProvider = FutureProvider.autoDispose<List<String>>((ref) => assignableRoleNames(ref));

// ── Users ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class UserAccount {
  const UserAccount({
    required this.id,
    required this.email,
    this.username,
    required this.fullName,
    this.active = true,
    this.roles = const [],
    this.allStoresAccess = false,
    this.locked = false,
    this.lockoutUntil,
  });

  factory UserAccount.fromJson(final Map<String, dynamic> json) => UserAccount(
        id: (json['id'] as num?)?.toInt() ?? 0,
        email: json['email'] as String? ?? '',
        username: json['username'] as String?,
        fullName: json['fullName'] as String? ?? '',
        active: json['active'] as bool? ?? true,
        roles: [for (final r in (json['roles'] as List<dynamic>?) ?? const []) '$r'],
        allStoresAccess: json['allStoresAccess'] == true,
        locked: json['locked'] == true,
        lockoutUntil: json['lockoutUntil'] as String?,
      );

  final int id;
  final String email;
  final String? username;
  final String fullName;
  final bool active;
  final List<String> roles;

  /// The server's flag for THIS account: it may use every store (the "All stores" badge).
  final bool allStoresAccess;
  final bool locked;
  final String? lockoutUntil;
}

final usersProvider = FutureProvider.autoDispose<List<UserAccount>>((ref) async {
  final response = await _client(ref).get<List<dynamic>>('/api/users');
  return [for (final u in response.data ?? const []) UserAccount.fromJson(u as Map<String, dynamic>)];
});

Future<UserAccount> createUser(
  final AuthService auth, {
  required String email,
  String? username,
  required String fullName,
  required String password,
  required String role,
  int? storeId,
}) async {
  final response = await auth.client.post<Map<String, dynamic>>('/api/users', data: {
    'email': email,
    if (username != null && username.trim().isNotEmpty) 'username': username.trim(),
    'fullName': fullName,
    'password': password,
    'roles': [role],
    'storeId': ?storeId,
  });
  return UserAccount.fromJson(response.data ?? const {});
}

Future<void> unlockUser(final AuthService auth, final int userId) =>
    auth.client.post<Map<String, dynamic>>('/api/users/$userId/unlock');

Future<UserAccount> updateUserCredentials(
  final AuthService auth,
  final int userId, {
  String? username,
  String? newPassword,
  String? reason,
}) async {
  final response = await auth.client.put<Map<String, dynamic>>('/api/users/$userId/credentials', data: {
    if (username != null && username.trim().isNotEmpty) 'username': username.trim(),
    if (newPassword != null && newPassword.isNotEmpty) 'newPassword': newPassword,
    if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
  });
  return UserAccount.fromJson(response.data ?? const {});
}

Future<void> setUserStatus(final AuthService auth, final int userId, final bool active) =>
    auth.client.put<Map<String, dynamic>>('/api/users/$userId/status', data: {'active': active});

Future<void> assignUserRole(final AuthService auth, final int userId, final String role, {String? reason}) =>
    auth.client.put<Map<String, dynamic>>('/api/users/$userId/roles', data: {
      'roles': [role],
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    });

/// One user's permissions: what their role gives, the extras on top, and what this caller may grant (`GET /api/users/{id}/permissions`).
class UserPermissions {
  const UserPermissions({this.roles = const [], this.rolePermissions = const [], this.extraPermissions = const [], this.grantable = const []});

  factory UserPermissions.fromJson(final Map<String, dynamic> json) {
    List<String> names(final String key) => [for (final e in (json[key] as List<dynamic>?) ?? const []) '$e'];
    return UserPermissions(
      roles: names('roles'),
      rolePermissions: names('rolePermissions'),
      extraPermissions: names('extraPermissions'),
      grantable: [for (final g in (json['grantable'] as List<dynamic>?) ?? const []) PermissionInfo.fromJson(g)],
    );
  }

  final List<String> roles;
  final List<String> rolePermissions;
  final List<String> extraPermissions;
  final List<PermissionInfo> grantable;
}

Future<UserPermissions> getUserPermissions(final AuthService auth, final int userId) async {
  final response = await auth.client.get<Map<String, dynamic>>('/api/users/$userId/permissions');
  return UserPermissions.fromJson(response.data ?? const {});
}

Future<void> setUserPermissions(final AuthService auth, final int userId, final List<String> permissions, {String? reason}) =>
    auth.client.put<Map<String, dynamic>>('/api/users/$userId/permissions', data: {
      'permissions': permissions,
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    });

/// The extra-permission list to send back (the POS's rule). Only what the caller may grant is shown; extras the user holds that the caller
/// does NOT hold are hidden, so they are sent back unchanged - the server refuses (403) a list that adds or drops a permission the caller
/// lacks, and dropping them silently would do exactly that.
List<String> extraPermissionsToSend(final UserPermissions info, final Set<String> checked) {
  final Set<String> offered = {
    for (final o in info.grantable)
      if (!PermissionTree.isHidden(o.name)) PermissionNames.normalize(o.name),
  };
  return [
    ...checked,
    for (final p in info.extraPermissions)
      if (!offered.contains(PermissionNames.normalize(p)) && !checked.contains(PermissionNames.normalize(p))) p,
  ];
}

// ── Store memberships ──────────────────────────────────────────────────────────────────────────────────────────────────────────────

/// The store-assignment value that means "every store" (store ids are positive).
const int kAllStores = -1;

/// Every store, for the assignment pickers (`GET /api/stores`).
final storesForAssignmentProvider = FutureProvider.autoDispose<List<StoreRef>>((ref) async {
  final response = await _client(ref).get<List<dynamic>>('/api/stores');
  return [
    for (final s in response.data ?? const [])
      if (s is Map && s['id'] is num)
        StoreRef(
          (s['id'] as num).toInt(),
          (s['name'] as String?) ?? '#${s['id']}',
          storeType: (s['storeType'] as String?) ?? 'RESTAURANT',
        ),
  ];
});

class StoreMemberships {
  const StoreMemberships._();

  /// The user's ACTIVE store ids (revoked memberships are listed by the server too and ignored here).
  static Future<Set<int>> activeStoreIds(final AuthService auth, final int userId) async {
    final response = await auth.client.get<List<dynamic>>('/api/users/$userId/stores');
    return {
      for (final row in response.data ?? const [])
        if (row is Map && row['active'] == true) (row['storeId'] as num).toInt(),
    };
  }

  /// Makes the user's active memberships exactly [selection] ([kAllStores] or one store id): grants what is missing, revokes what is extra.
  static Future<void> assign(final AuthService auth, final int userId, final int selection, final List<StoreRef> stores) async {
    final Set<int> wanted = selection == kAllStores ? stores.map((s) => s.id).toSet() : {selection};
    final Set<int> current = await activeStoreIds(auth, userId);
    for (final int id in wanted.difference(current)) {
      await auth.client.put<Map<String, dynamic>>('/api/users/$userId/stores/$id');
    }
    for (final int id in current.difference(wanted)) {
      await auth.client.delete<void>('/api/users/$userId/stores/$id');
    }
  }

  /// A set of active store ids as a picker value: every store (more than one) = [kAllStores], exactly one = its id, else null.
  static int? selectionFrom(final Set<int> active, final List<StoreRef> stores) {
    if (active.isEmpty) return null;
    if (stores.length > 1 && stores.every((s) => active.contains(s.id))) return kAllStores;
    return active.length == 1 ? active.single : null;
  }

  /// The badge text: "All stores", the store name(s), or null for no store.
  static String? label(final Set<int> active, final List<StoreRef> stores) {
    if (active.isEmpty) return null;
    if (stores.length > 1 && stores.every((s) => active.contains(s.id))) return 'All stores';
    final names = [for (final s in stores) if (active.contains(s.id)) s.name];
    return names.isEmpty ? null : names.join(', ');
  }
}

/// A branch manager's own store: their only store (`GET /api/users/me/stores`), or null when they have several (the server then puts a new
/// row in their default store).
final lockedStoreProvider = Provider.autoDispose<StoreRef?>((ref) {
  final mine = ref.watch(myStoresProvider).valueOrNull;
  return mine != null && mine.length == 1 ? mine.single : null;
});
