import 'package:equatable/equatable.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

/// Auth models — same shape as `frontend-flutter-pos/lib/core/models/
/// auth_models.dart` (this app authenticates against the same
/// `/api/auth/login` endpoint on backend-spring-boot). JSON (de)serialization
/// is hand-written here rather than `json_serializable`-generated, since a
/// foundation-only app doesn't need the build_runner codegen step for three
/// small models.
class User extends Equatable {
  const User({
    required this.id,
    required this.email,
    this.username,
    required this.fullName,
    required this.roles,
    this.permissions,
    this.enabledModules,
  });

  factory User.fromJson(final Map<String, dynamic> json) => User(
        id: json['id'] as int,
        email: json['email'] as String,
        username: json['username'] as String?,
        fullName: json['fullName'] as String,
        roles: (json['roles'] as List<dynamic>).cast<String>(),
        permissions: (json['permissions'] as List<dynamic>?)?.cast<String>(),
        enabledModules: (json['enabledModules'] as List<dynamic>?)?.cast<String>(),
      );

  final int id;
  final String email;
  final String? username;
  final String fullName;
  final List<String> roles;
  final List<String>? permissions;
  final List<String>? enabledModules;

  bool get isSuperAdmin => roles.contains('SUPER_ADMIN');
  bool hasModule(final String? moduleKey) =>
      FeatureGate.isEnabled(enabledModules, moduleKey, isSuperAdmin: isSuperAdmin);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'email': email,
        if (username != null) 'username': username,
        'fullName': fullName,
        'roles': roles,
        'permissions': permissions,
        if (enabledModules != null) 'enabledModules': enabledModules,
      };

  @override
  List<Object?> get props => <Object?>[id, email, username, fullName, roles, permissions, enabledModules];
}

class AuthResponse extends Equatable {
  const AuthResponse({required this.token, required this.user});

  factory AuthResponse.fromJson(final Map<String, dynamic> json) =>
      AuthResponse(
        token: json['token'] as String,
        user: User.fromJson(json['user'] as Map<String, dynamic>),
      );

  final String token;
  final User user;

  Map<String, dynamic> toJson() =>
      <String, dynamic>{'token': token, 'user': user.toJson()};

  @override
  List<Object> get props => <Object>[token, user];
}

class LoginRequest extends Equatable {
  const LoginRequest({
    required this.email,
    required this.password,
    this.terminalId,
  });

  final String email;
  final String password;
  final String? terminalId;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'email': email,
        'password': password,
        if (terminalId != null) 'terminalId': terminalId,
      };

  @override
  List<Object?> get props => <Object?>[email, password, terminalId];
}
