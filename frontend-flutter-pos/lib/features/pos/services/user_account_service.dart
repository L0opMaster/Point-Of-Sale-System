import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/user_account_model.dart';

abstract class UserAccountService {
  Future<List<UserAccountResponse>> listUsers();
  Future<UserAccountResponse> createUser(UserAccountCreateRequest request);
  Future<UserAccountResponse> setUserStatus(int id, bool active);
  Future<UserAccountResponse> unlockUser(int id) => throw UnimplementedError('unlockUser');
  Future<UserAccountResponse> updateCredentials(int id, {String? username, String? newPassword, String? reason}) =>
      throw UnimplementedError('updateCredentials');

  /// Gives the user exactly one role (`PUT /api/users/{id}/roles`); the server audits it and refuses what it must.
  Future<UserAccountResponse> assignRole(int id, String role, {String? reason}) =>
      throw UnimplementedError('assignRole');

  /// The role names the caller may give to a user (`GET /api/users/assignable-roles`). Needs only user management, unlike the role
  /// catalogue (`GET /api/roles`, role management), which a branch manager cannot read.
  Future<List<String>> listAssignableRoles() => throw UnimplementedError('listAssignableRoles');

  /// The user's role permissions, extra permissions and what the caller may grant (`GET /api/users/{id}/permissions`).
  Future<UserPermissionsResponse> getPermissions(int id) => throw UnimplementedError('getPermissions');

  /// Sets the user's full list of EXTRA permissions (`PUT /api/users/{id}/permissions`). The server answers 403 when the list
  /// adds or drops a permission the caller does not hold.
  Future<UserPermissionsResponse> setPermissions(int id, List<String> permissions, {String? reason}) =>
      throw UnimplementedError('setPermissions');
}

class ApiUserAccountService extends UserAccountService {
  ApiUserAccountService(this._api);

  final ApiService _api;

  @override
  Future<List<UserAccountResponse>> listUsers() async {
    final response = await _api.get<List<dynamic>>('/api/users');
    return response
        .cast<Map<String, dynamic>>()
        .map(UserAccountResponse.fromJson)
        .toList();
  }

  @override
  Future<UserAccountResponse> createUser(
      UserAccountCreateRequest request) async {
    final response = await _api.post<Map<String, dynamic>>(
      '/api/users',
      data: request.toJson(),
    );
    return UserAccountResponse.fromJson(response);
  }

  @override
  Future<UserAccountResponse> assignRole(int id, String role, {String? reason}) async {
    final response = await _api.put<Map<String, dynamic>>(
      '/api/users/$id/roles',
      data: {
        'roles': [role],
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );
    return UserAccountResponse.fromJson(response);
  }

  @override
  Future<List<String>> listAssignableRoles() async {
    final response = await _api.get<List<dynamic>>('/api/users/assignable-roles');
    return response.map((e) => e.toString()).toList();
  }

  @override
  Future<UserPermissionsResponse> getPermissions(int id) async {
    final response = await _api.get<Map<String, dynamic>>('/api/users/$id/permissions');
    return UserPermissionsResponse.fromJson(response);
  }

  @override
  Future<UserPermissionsResponse> setPermissions(int id, List<String> permissions, {String? reason}) async {
    final response = await _api.put<Map<String, dynamic>>(
      '/api/users/$id/permissions',
      data: {
        'permissions': permissions,
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );
    return UserPermissionsResponse.fromJson(response);
  }

  @override
  Future<UserAccountResponse> setUserStatus(int id, bool active) async {
    final response = await _api.put<Map<String, dynamic>>(
      '/api/users/$id/status',
      data: {'active': active},
    );
    return UserAccountResponse.fromJson(response);
  }

  @override
  Future<UserAccountResponse> unlockUser(int id) async {
    final response = await _api.post<Map<String, dynamic>>('/api/users/$id/unlock');
    return UserAccountResponse.fromJson(response);
  }

  @override
  Future<UserAccountResponse> updateCredentials(
    int id, {
    String? username,
    String? newPassword,
    String? reason,
  }) async {
    final response = await _api.put<Map<String, dynamic>>(
      '/api/users/$id/credentials',
      data: {
        if (username != null && username.trim().isNotEmpty) 'username': username.trim(),
        if (newPassword != null && newPassword.isNotEmpty) 'newPassword': newPassword,
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );
    return UserAccountResponse.fromJson(response);
  }
}

final Provider<UserAccountService> userAccountServiceProvider =
    Provider<UserAccountService>((final ref) {
  return ApiUserAccountService(ref.read(apiServiceProvider));
});
