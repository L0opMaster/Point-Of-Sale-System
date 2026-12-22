import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A saved sign-in: the bearer token and the user it was issued to (as JSON).
class SavedSession {
  const SavedSession(this.token, this.user);

  final String token;
  final Map<String, dynamic> user;
}

/// Where the signed-in session is kept so it survives a page reload (F5).
///
/// On the web [SharedPrefsSessionStore] writes to the browser's localStorage. The Principal Engineer approved keeping the token there:
/// the panel renders with CanvasKit (no app-controlled DOM to inject into), and surviving a reload is a UX requirement. The token still
/// expires (its `exp`), and a 401 from the server signs the panel out.
abstract class SessionStore {
  Future<SavedSession?> read();
  Future<void> write(SavedSession session);
  Future<void> clear();
}

class SharedPrefsSessionStore implements SessionStore {
  static const String tokenKey = 'admin_auth_token';
  static const String userKey = 'admin_auth_user';

  /// The saved session, or null when there is none or it cannot be read (storage blocked, a corrupt entry): signing in again fixes it.
  @override
  Future<SavedSession?> read() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? token = prefs.getString(tokenKey);
      final String? user = prefs.getString(userKey);
      if (token == null || token.isEmpty || user == null) return null;
      return SavedSession(token, jsonDecode(user) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(final SavedSession session) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(tokenKey, session.token);
      await prefs.setString(userKey, jsonEncode(session.user));
    } catch (_) {
      // storage blocked or quota exceeded — keep session in memory for this tab
    }
  }

  @override
  Future<void> clear() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(tokenKey);
      await prefs.remove(userKey);
    } catch (_) {
      // nothing stored, nothing to clear
    }
  }
}

/// An in-memory store, for tests.
class MemorySessionStore implements SessionStore {
  MemorySessionStore([this.session]);

  SavedSession? session;

  @override
  Future<SavedSession?> read() async => session;

  @override
  Future<void> write(final SavedSession value) async => session = value;

  @override
  Future<void> clear() async => session = null;
}
