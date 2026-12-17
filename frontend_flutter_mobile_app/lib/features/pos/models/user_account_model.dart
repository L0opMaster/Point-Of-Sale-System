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
      roles:
          (json['roles'] as List<dynamic>?)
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

  UserAccountCreateRequest({
    required this.email,
    this.username,
    required this.fullName,
    required this.password,
    required this.roles,
  });

  Map<String, dynamic> toJson() {
    return {
      'email': email,
      if (username != null && username!.trim().isNotEmpty) 'username': username!.trim(),
      'fullName': fullName,
      'password': password,
      'roles': roles,
    };
  }
}
