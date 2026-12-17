import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../models/auth_models.dart';
import '../providers/auth_provider.dart';

/// The one place the app asks "may this user do that?".
///
/// It reads the permission names the server sent (login, then `GET /api/auth/me`) and nothing else: **no role name is
/// ever consulted**, so a role whose permissions an owner edited behaves exactly as edited. The server stays the authority;
/// this only decides what is offered. The name matching itself is shared by every staff app ([PermissionNames]); this adapts it to
/// this app's [User].
class Permissions {
  const Permissions._();

  /// `PERM_POS_REGISTER_VIEW` and `POS_REGISTER_VIEW` are the same permission (old rows carry the prefix).
  static String normalize(final String permission) => PermissionNames.normalize(permission);

  static bool has(final User? user, final String permission) => PermissionNames.holds(user?.permissions, permission);

  /// True when the user holds at least one of [permissions].
  static bool hasAny(final User? user, final Iterable<String> permissions) =>
      PermissionNames.holdsAny(user?.permissions, permissions);
}

/// `ref.can('VOID_SALE')` inside a widget's build: rebuilds when the user's permissions change.
extension CanOnWidgetRef on WidgetRef {
  bool can(final String permission) =>
      Permissions.has(watch(currentUserProvider), permission);

  bool canAny(final Iterable<String> permissions) =>
      Permissions.hasAny(watch(currentUserProvider), permissions);
}

/// `ref.can('VOID_SALE')` in providers and callbacks (reads once, no rebuild).
extension CanOnRef on Ref {
  bool can(final String permission) =>
      Permissions.has(read(currentUserProvider), permission);
}
