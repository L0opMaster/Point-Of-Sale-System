import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_service.dart';

/// The one [AuthService] of the panel (overridden in tests with a fake backend and an in-memory session store).
final Provider<AuthService> authServiceProvider = Provider<AuthService>((ref) => AuthService());

/// Who is signed in: loading while the saved session is read at start, then the user or null.
///
/// Starting the panel (or pressing F5) restores the session saved in the browser, shows it at once, and refreshes the permissions and the
/// store scope from `GET /api/auth/me` behind it. A 401 from the server at any point signs the panel out.
class SessionNotifier extends StateNotifier<AsyncValue<AdminUser?>> {
  SessionNotifier(this._auth) : super(const AsyncValue.loading()) {
    _auth.onUnauthorized = () {
      if (mounted) logout();
    };
    _auth.onForbidden = () {
      if (mounted && !_refreshing) {
        _refreshing = true;
        refresh().whenComplete(() => _refreshing = false);
      }
    };
    _restore();
  }

  final AuthService _auth;
  bool _refreshing = false;

  Future<void> _restore() async {
    final AdminUser? saved = await _auth.restore();
    if (!mounted) return;
    state = AsyncValue.data(saved);
    if (saved == null) return;
    try {
      final AdminUser fresh = await _auth.refreshMe();
      if (mounted && state.valueOrNull != null) state = AsyncValue.data(fresh);
    } on AuthException {
      // offline or the server is busy: keep the saved user (a 401 has already signed out through onUnauthorized)
    }
  }

  /// Signs in; throws [AuthException] when the server refuses (the session stays signed out).
  Future<AdminUser> login(final String email, final String password) async {
    final AdminUser user = await _auth.login(email, password);
    if (mounted) state = AsyncValue.data(user);
    return user;
  }

  Future<void> logout() async {
    await _auth.logout();
    if (mounted) state = const AsyncValue.data(null);
  }

  /// Re-reads the signed-in user's permissions (`/me`) after something changed them - an edited role may be the caller's own. A failure
  /// keeps the current user (a 401 signs out through onUnauthorized).
  Future<void> refresh() async {
    if (state.valueOrNull == null) return;
    try {
      final AdminUser fresh = await _auth.refreshMe();
      if (mounted && state.valueOrNull != null) state = AsyncValue.data(fresh);
    } on AuthException {
      // keep the current user
    }
  }
}

final StateNotifierProvider<SessionNotifier, AsyncValue<AdminUser?>> sessionProvider =
    StateNotifierProvider<SessionNotifier, AsyncValue<AdminUser?>>((ref) => SessionNotifier(ref.watch(authServiceProvider)));

/// The signed-in user, or null.
final Provider<AdminUser?> currentUserProvider = Provider<AdminUser?>((ref) => ref.watch(sessionProvider).valueOrNull);
