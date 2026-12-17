import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/auth_service.dart';
import '../models/auth_models.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

// Auth notifier
class AuthNotifier extends StateNotifier<AsyncValue<User?>> {
  AuthNotifier(this._authService) : super(const AsyncValue.loading()) {
    _initializeAuth();
  }
  final AuthService _authService;

  Future<void> _initializeAuth() async {
    try {
      // Only navigate to POS if BOTH token and user exist, and the token
      // hasn't expired. A cached-but-expired token would otherwise let the
      // app boot straight into PosScreen and only fail on the first API
      // call — checking the JWT's `exp` claim here catches it up front.
      final token = await _authService.getToken();
      if (!mounted) return;
      if (token == null || isJwtExpired(token)) {
        if (token != null) {
          await _authService.logout();
        }
        if (!mounted) return;
        state = const AsyncValue.data(null);
        return;
      }
      final user = await _authService.getCurrentUser();
      if (!mounted) return;
      state = AsyncValue.data(user);
    } catch (error, stackTrace) {
      if (!mounted) return;
      state = AsyncValue.error(error, stackTrace);
    }
  }

  Future<void> login(
    final String email,
    final String password, {
    final String? terminalId,
  }) async {
    state = const AsyncValue.loading();
    try {
      final authResponse = await _authService.login(
        email,
        password,
        terminalId: terminalId,
      );
      isOfflineSession = false;
      state = AsyncValue.data(authResponse.user);
    } catch (error, stackTrace) {
      state = AsyncValue.error(error, stackTrace);
      // Rethrow so callers (login_screen.dart's own try/catch) can tell a
      // failed login apart from a successful one. Swallowing this here
      // meant `await ref.read(authProvider.notifier).login(...)` always
      // completed without throwing regardless of outcome, so the screen's
      // `Navigator.pushReplacementNamed('/pos')` ran unconditionally right
      // after it — a failed login (bad credentials, unreachable server,
      // whatever) silently landed the cashier on PosScreen anyway, logged
      // out, with no visible error at all.
      rethrow;
    }
  }

  bool isOfflineSession = false;

  /// Unlocks the local POS UI using a verified Offline Quick PIN when the
  /// server is unreachable or the JWT has expired offline.
  Future<void> unlockOffline(final User user) async {
    isOfflineSession = true;
    await _authService.restoreOfflineUser(user);
    if (!mounted) return;
    state = AsyncValue.data(user);
  }

  Future<void> logout() async {
    isOfflineSession = false;
    await _authService.logout();
    state = const AsyncValue.data(null);
  }

  /// Replaces the signed-in user (fresh permissions from GET /api/auth/me) and keeps the cached copy in step.
  /// Ignored when nobody is signed in or the user is a different account.
  Future<void> updateUser(final User fresh) async {
    final User? current = state.valueOrNull;
    if (current == null || current.id != fresh.id) return;
    if (current == fresh) return;
    await _authService.saveUser(fresh);
    state = AsyncValue.data(fresh);
  }

  Future<void> refreshUser() async {
    try {
      final user = await _authService.getCurrentUser();
      state = AsyncValue.data(user);
    } catch (error, stackTrace) {
      state = AsyncValue.error(error, stackTrace);
    }
  }
}

// Provider
final StateNotifierProvider<AuthNotifier, AsyncValue<User?>> authProvider =
    StateNotifierProvider<AuthNotifier, AsyncValue<User?>>((
      final StateNotifierProviderRef<AuthNotifier, AsyncValue<User?>> ref,
    ) {
      final authService = ref.watch(authServiceProvider);
      return AuthNotifier(authService);
    });

// Convenience providers
final Provider<User?> currentUserProvider = Provider<User?>(
  (final Ref<User?> ref) => ref
      .watch(authProvider)
      .maybeWhen(data: (final User? user) => user, orElse: () => null),
);

/// True after the server ended the session on purpose (401 SESSION_REVOKED); the login screen shows why, until the next sign-in.
final StateProvider<bool> sessionEndedNoticeProvider =
    StateProvider<bool>((final Ref<bool> ref) => false);

/// True after a manager terminated this phone (401 / sign-in refusal `DEVICE_TERMINATED`); the login screen says "Device Revoked" until the
/// next successful sign-in.
final StateProvider<bool> deviceRevokedProvider =
    StateProvider<bool>((final Ref<bool> ref) => false);

final Provider<bool> isAuthenticatedProvider = Provider<bool>(
  (final Ref<bool> ref) => ref.watch(currentUserProvider) != null,
);

final Provider<bool> isLoadingProvider = Provider<bool>(
  (final Ref<bool> ref) => ref.watch(authProvider).isLoading,
);
