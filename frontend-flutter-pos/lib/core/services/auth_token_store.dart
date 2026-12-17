import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';

/// Stores the bearer JWT in platform secure storage (Keystore / Keychain / Credential Manager / Web Crypto)
/// with an in-memory cache so [ApiService] does not hit disk/keystore on every HTTP request.
///
/// Automatically migrates any legacy plaintext token from [SharedPreferences] on first read and removes
/// the plaintext copy. Falls back to [SharedPreferences] only when secure storage is unavailable (e.g.,
/// headless widget tests without the secure-storage platform channel).
class AuthTokenStore {
  AuthTokenStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage(),
        _hasCustomStorage = storage != null;

  static final AuthTokenStore instance = AuthTokenStore();

  final FlutterSecureStorage _storage;
  final bool _hasCustomStorage;
  String? _cached;
  bool _cacheLoaded = false;

  bool get _isWidgetTest {
    if (kReleaseMode || _hasCustomStorage) return false;
    try {
      return WidgetsBinding.instance.runtimeType.toString().contains('Test');
    } catch (_) {
      return false;
    }
  }

  Future<String?> read() async {
    if (_cacheLoaded) return _cached;
    if (_isWidgetTest) {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(AppConfig.authTokenKey);
    }
    try {
      final secureValue = await _storage.read(key: AppConfig.authTokenKey);
      if (secureValue != null && secureValue.isNotEmpty) {
        _cached = secureValue;
        _cacheLoaded = true;
        return _cached;
      }
      // Migrate legacy plaintext token out of SharedPreferences if present.
      final prefs = await SharedPreferences.getInstance();
      final legacy = prefs.getString(AppConfig.authTokenKey);
      if (legacy != null && legacy.isNotEmpty) {
        await _storage.write(key: AppConfig.authTokenKey, value: legacy);
        await prefs.remove(AppConfig.authTokenKey);
        _cached = legacy;
        _cacheLoaded = true;
        return _cached;
      }
      _cached = null;
      _cacheLoaded = true;
      return null;
    } on MissingPluginException {
      // Widget / unit test environment without FlutterSecureStorage plugin.
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(AppConfig.authTokenKey);
    } catch (e) {
      debugPrint('AuthTokenStore.read fallback: $e');
      if (kReleaseMode) return _cached;
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(AppConfig.authTokenKey);
    }
  }

  Future<void> write(final String token) async {
    _cached = token;
    _cacheLoaded = true;
    if (_isWidgetTest) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConfig.authTokenKey, token);
      return;
    }
    try {
      await _storage.write(key: AppConfig.authTokenKey, value: token);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(AppConfig.authTokenKey);
    } on MissingPluginException {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConfig.authTokenKey, token);
    } catch (e) {
      debugPrint('AuthTokenStore.write fallback: $e');
      if (kReleaseMode) return;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConfig.authTokenKey, token);
    }
  }

  Future<void> clear() async {
    _cached = null;
    _cacheLoaded = true;
    if (!_isWidgetTest) {
      try {
        await _storage.delete(key: AppConfig.authTokenKey);
      } catch (_) {
        // ignore if plugin unavailable or key absent
      }
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConfig.authTokenKey);
  }

  /// Resets the in-memory cache (for tests).
  void resetCacheForTest() {
    _cached = null;
    _cacheLoaded = false;
  }
}
