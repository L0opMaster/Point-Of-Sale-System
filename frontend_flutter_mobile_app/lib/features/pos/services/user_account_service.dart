import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/user_account_model.dart';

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
