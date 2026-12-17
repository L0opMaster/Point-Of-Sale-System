// ignore_for_file: public_member_api_docs, sort_constructors_first
class UserAccountResponse {
  final int id;
  final String email;
  final String? username;
  final String fullName;
  final bool active;
  final List<String> roles;

  /// True when the server says THIS account holds SYSTEM_GLOBAL_ACCESS (it may use every store). Never inferred from a role name.
  final bool allStoresAccess;
  final bool locked;
  final String? lockoutUntil;

  UserAccountResponse({
    required this.id,
    required this.email,
    this.username,
    required this.fullName,
    required this.active,
    required this.roles,
    this.allStoresAccess = false,
    this.locked = false,
    this.lockoutUntil,
  });

  factory UserAccountResponse.fromJson(Map<String, dynamic> json) {
    return UserAccountResponse(
      id: (json['id'] as num?)?.toInt() ?? 0,
      email: json['email'] as String? ?? '',
      username: json['username'] as String?,
      fullName: json['fullName'] as String? ?? '',
      active: json['active'] as bool? ?? true,
      roles: (json['roles'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      allStoresAccess: json['allStoresAccess'] == true,
      locked: json['locked'] == true,
      lockoutUntil: json['lockoutUntil'] as String?,
    );
  }
}

class UserAccountCreateRequest {
  final String email;
  final String? username;
  final String fullName;
  final String password;
  final List<String> roles;

  /// Binds the new account to this one store when it is created (the server refuses a store the caller may not use). Null = no store
  /// is sent: the server then binds a branch manager's hire to all of their stores, and leaves a king's hire unbound.
  final int? storeId;

  UserAccountCreateRequest({
    required this.email,
    this.username,
    required this.fullName,
    required this.password,
    required this.roles,
    this.storeId,
  });

  Map<String, dynamic> toJson() {
    return {
      'email': email,
      if (username != null && username!.trim().isNotEmpty) 'username': username!.trim(),
      'fullName': fullName,
      'password': password,
      'roles': roles,
      if (storeId != null) 'storeId': storeId,
    };
  }
}

class PermissionOption {
  final String name;
  final String? description;

  const PermissionOption({required this.name, this.description});

  factory PermissionOption.fromJson(Map<String, dynamic> json) =>
      PermissionOption(name: json['name'] as String? ?? '', description: json['description'] as String?);
}

/// `GET /api/users/{id}/permissions`: what the permission dialog shows. [grantable] is what the CALLER may hand out (every
/// permission for an owner / system admin, otherwise only the ones they hold); the dialog offers nothing else.
class UserPermissionsResponse {
  final int userId;
  final List<String> roles;
  final List<String> rolePermissions;
  final List<String> extraPermissions;
  final List<PermissionOption> grantable;

  const UserPermissionsResponse({
    required this.userId,
    required this.roles,
    required this.rolePermissions,
    required this.extraPermissions,
    required this.grantable,
  });

  factory UserPermissionsResponse.fromJson(Map<String, dynamic> json) {
    List<String> names(String key) =>
        (json[key] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [];
    return UserPermissionsResponse(
      userId: (json['userId'] as num?)?.toInt() ?? 0,
      roles: names('roles'),
      rolePermissions: names('rolePermissions'),
      extraPermissions: names('extraPermissions'),
      grantable: (json['grantable'] as List<dynamic>?)
              ?.cast<Map<String, dynamic>>()
              .map(PermissionOption.fromJson)
              .toList() ??
          const [],
    );
  }
}
