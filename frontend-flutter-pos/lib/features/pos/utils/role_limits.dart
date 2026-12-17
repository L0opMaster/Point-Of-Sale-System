import '../../../core/models/auth_models.dart';
import '../providers/role_provider.dart';
import '../services/user_account_service.dart';

/// Roles only a king may hand out. The server enforces this (see UserService); the pickers simply do not offer them to anyone else.
const Set<String> kProtectedRoles = {'OWNER', 'SYSTEM_ADMIN'};

/// The standard roles offered when the server cannot be asked which ones the caller may assign.
const List<String> kFallbackAssignableRoles = ['ACCOUNTANT', 'CASHIER', 'MANAGER'];

/// Whether [caller] may give the OWNER / SYSTEM_ADMIN roles: they hold one of them themselves.
bool callerMayGrantProtectedRoles(final User? caller) => caller != null && caller.roles.any(kProtectedRoles.contains);

/// [names] without OWNER and SYSTEM_ADMIN unless [caller] is an OWNER or SYSTEM_ADMIN.
List<String> selectableRoleNames(final User? caller, final Iterable<String> names) => [
      for (final name in names)
        if (callerMayGrantProtectedRoles(caller) || !kProtectedRoles.contains(name)) name,
    ];

/// The role names a "new account" role picker offers [caller].
///
/// From the role catalogue when it could be read (a user with role management): every role the server says the caller may assign.
/// A branch manager manages users but cannot read the catalogue (role management is a separate right), so then the names come from
/// `GET /api/users/assignable-roles`. Either way OWNER and SYSTEM_ADMIN are dropped unless [caller] is an OWNER / SYSTEM_ADMIN.
/// When neither source answers (e.g. a backend that predates the endpoint) it falls back to [kFallbackAssignableRoles] rather than an empty,
/// unusable dropdown; the server still validates the role that is picked.
Future<List<String>> assignableRoleNames({
  required final RoleState roleState,
  required final User? caller,
  required final UserAccountService service,
}) async {
  if (roleState.roles.isNotEmpty) {
    return selectableRoleNames(
        caller, roleState.roles.where((r) => roleState.access.canAssign(r.name)).map((r) => r.name));
  }
  try {
    final names = selectableRoleNames(caller, await service.listAssignableRoles());
    if (names.isNotEmpty) return names;
  } catch (_) {
    // fall through to the standard roles
  }
  return selectableRoleNames(caller, kFallbackAssignableRoles);
}
