import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/auth_models.dart';
import '../services/auth_service.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

/// Ported from `frontend-flutter-pos/lib/core/providers/auth_provider.dart`.
class AuthNotifier extends StateNotifier<AsyncValue<User?>> {
  AuthNotifier(this._authService) : super(const AsyncValue.loading()) {
    _initializeAuth();
  }
  final AuthService _authService;

  Future<void> _initializeAuth() async {
    try {
      // Only restore the session if BOTH token and user exist, and the
      // token hasn't expired. A cached-but-expired token would otherwise
      // let the app boot straight into the kitchen display and only fail
      // on the first API call.
      final token = await _authService.getToken();
      if (!mounted) return;
      if (token == null || isJwtExpired(token)) {
        if (token != null) {
          await _authService.logout();
        }
        if (mounted) state = const AsyncValue.data(null);
        return;
      }
      final user = await _authService.getCurrentUser();
      if (mounted) {
        state = AsyncValue.data(user);
        if (user != null) {
          unawaited(refreshMe());
        }
      }
    } catch (error, stackTrace) {
      if (mounted) state = AsyncValue.error(error, stackTrace);
    }
  }

  Future<void> login(
    final String email,
    final String password, {
    final String? terminalId,
  }) async {
    state = const AsyncValue.loading();
    try {
      final authResponse =
          await _authService.login(email, password, terminalId: terminalId);
      state = AsyncValue.data(authResponse.user);
    } catch (error, stackTrace) {
      state = AsyncValue.error(error, stackTrace);
    }
  }

  Future<void> refreshMe() async {
    try {
      final user = await _authService.refreshMe();
      if (user != null) {
        state = AsyncValue.data(user);
      }
    } catch (_) {
      // Keep existing cached session on transient error.
    }
  }

  Future<void> logout() async {
    await _authService.logout();
    state = const AsyncValue.data(null);
  }
}

final StateNotifierProvider<AuthNotifier, AsyncValue<User?>> authProvider =
    StateNotifierProvider<AuthNotifier, AsyncValue<User?>>((final Ref ref) {
  final authService = ref.watch(authServiceProvider);
  return AuthNotifier(authService);
});

final Provider<User?> currentUserProvider = Provider<User?>(
  (final Ref<User?> ref) => ref.watch(authProvider).maybeWhen(
        data: (final User? user) => user,
        orElse: () => null,
      ),
);

final Provider<bool> isAuthenticatedProvider = Provider<bool>(
  (final Ref<bool> ref) => ref.watch(currentUserProvider) != null,
);
