import '../models/auth_models.dart';
import 'permissions.dart';

/// What the User Accounts and Roles screens offer a user: level 2 (a screen opens with its `_VIEW`) and level 3 (each button needs its own right).
///
/// Every rule is the granular permission the server's guards on `UserController`, `RoleController` and `PermissionController` (V198) accept.
/// Changing a user's role needs `USERS_ROLE_ASSIGN`. The server decides every request, and its safety rules (only an owner touches an owner,
/// nobody changes themselves, the last owner stays) are not repeated here. Permissions only: no role name is consulted.
class UserAccess {
  const UserAccess._();

  // ── user accounts ──
  static const List<String> usersView = <String>['USERS_VIEW'];
  static const List<String> usersCreate = <String>['USERS_CREATE'];
  static const List<String> usersStatus = <String>['USERS_STATUS_MANAGE'];
  static const List<String> usersPermissions = <String>['USERS_PERMISSIONS_MANAGE'];
  static const List<String> usersStores = <String>['USERS_STORES_MANAGE'];
  static const String roleAssign = 'USERS_ROLE_ASSIGN';

  // ── roles ──
  static const List<String> rolesView = <String>['ROLES_VIEW'];
  static const List<String> rolesEdit = <String>['ROLES_PERMISSIONS_EDIT'];
  static const List<String> rolesGrantAll = <String>['ROLES_GRANT_ALL'];
  static const List<String> rolesAudit = <String>['ROLES_AUDIT_VIEW'];
  static const List<String> catalogView = <String>['ROLES_CATALOG_VIEW'];

  static bool canViewUsers(final User? user) => Permissions.hasAny(user, usersView);
  static bool canAddUser(final User? user) => Permissions.hasAny(user, usersCreate);
  static bool canSetUserStatus(final User? user) => Permissions.hasAny(user, usersStatus);
  static bool canManageUserPermissions(final User? user) => Permissions.hasAny(user, usersPermissions);
  static bool canAssignStores(final User? user) => Permissions.hasAny(user, usersStores);

  /// `USERS_ROLE_ASSIGN`.
  static bool canAssignRoles(final User? user) => Permissions.has(user, roleAssign);

  static bool canViewRoles(final User? user) => Permissions.hasAny(user, rolesView);
  static bool canEditRolePermissions(final User? user) => Permissions.hasAny(user, rolesEdit);
  static bool canGrantAll(final User? user) => Permissions.hasAny(user, rolesGrantAll);
  static bool canViewRoleAudit(final User? user) => Permissions.hasAny(user, rolesAudit);
  static bool canViewCatalog(final User? user) => Permissions.hasAny(user, catalogView);
}
