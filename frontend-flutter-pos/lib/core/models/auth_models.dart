import 'package:equatable/equatable.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

part 'auth_models.g.dart';

@JsonSerializable()
class User extends Equatable {
  const User({
    required this.id,
    required this.email,
    this.username,
    required this.fullName,
    required this.roles,
    this.permissions,
    this.enabledModules,
    this.requireDevicePlacement,
    this.requireDeviceRegisterBinding,
    this.showPosDeviceControls,
    this.requireDeviceSecret,
  });

  factory User.fromJson(final Map<String, dynamic> json) =>
      _$UserFromJson(json);
  final int id;
  final String email;
  final String? username;
  final String fullName;
  final List<String> roles;
  final List<String>? permissions;
  final List<String>? enabledModules;
  final bool? requireDevicePlacement;
  final bool? requireDeviceRegisterBinding;
  final bool? showPosDeviceControls;
  final bool? requireDeviceSecret;

  bool get isSuperAdmin => roles.contains('SUPER_ADMIN');
  bool hasModule(final String? moduleKey) =>
      FeatureGate.isEnabled(enabledModules, moduleKey, isSuperAdmin: isSuperAdmin);

  Map<String, dynamic> toJson() => _$UserToJson(this);

  @override
  List<Object?> get props => <Object?>[
        id,
        email,
        username,
        fullName,
        roles,
        permissions,
        enabledModules,
        requireDevicePlacement,
        requireDeviceRegisterBinding,
        showPosDeviceControls,
        requireDeviceSecret,
      ];
}

@JsonSerializable()
class AuthResponse extends Equatable {
  const AuthResponse({
    required this.token,
    required this.user,
  });

  factory AuthResponse.fromJson(final Map<String, dynamic> json) =>
      _$AuthResponseFromJson(json);
  final String token;
  final User user;
  Map<String, dynamic> toJson() => _$AuthResponseToJson(this);

  @override
  List<Object> get props => <Object>[token, user];
}

@JsonSerializable()
class LoginRequest extends Equatable {
  const LoginRequest({
    required this.email,
    required this.password,
    this.terminalId,
  });

  factory LoginRequest.fromJson(final Map<String, dynamic> json) =>
      _$LoginRequestFromJson(json);
  final String email;
  final String password;
  final String? terminalId;
  Map<String, dynamic> toJson() => _$LoginRequestToJson(this);

  @override
  List<Object?> get props => <Object?>[email, password, terminalId];
}
