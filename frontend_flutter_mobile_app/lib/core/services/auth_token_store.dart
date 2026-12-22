import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';

/// Stores the staff JWT in platform secure storage (Android Keystore / iOS
/// Keychain) instead of plaintext SharedPreferences, migrating any legacy
/// SharedPreferences token on first read. In release builds, failures never
/// downgrade to plaintext SharedPreferences.
class AuthTokenStore {
  AuthTokenStore._();

  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static const String _key = AppConfig.authTokenKey;
  static bool _cacheLoaded = false;
  static String? _cached;
  static String? _memoryFallback;

  static bool get _isWidgetTest {
    if (kReleaseMode) return false;
    try {
      return WidgetsBinding.instance.runtimeType.toString().contains('Test');
    } catch (_) {
      return false;
    }
  }

  static Future<String?> read() async {
    if (!_isWidgetTest) {
      if (_cacheLoaded) return _cached;
      try {
        final String? secure = await _secureStorage.read(key: _key);
        if (secure != null && secure.isNotEmpty) {
          _memoryFallback = secure;
          _cached = secure;
          _cacheLoaded = true;
          return secure;
        }
        final prefs = await SharedPreferences.getInstance();
        final String? legacy = prefs.getString(_key);
        if (legacy != null && legacy.isNotEmpty) {
          await _secureStorage.write(key: _key, value: legacy);
          await prefs.remove(_key);
          _memoryFallback = legacy;
          _cached = legacy;
          _cacheLoaded = true;
          return legacy;
        }
        _cached = null;
        _cacheLoaded = true;
        return null;
      } catch (e) {
        debugPrint('AuthTokenStore secure read failed: $e');
        if (kReleaseMode) return _memoryFallback;
      }
    }
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_key);
  }

  static Future<void> write(String token) async {
    _memoryFallback = token;
    _cached = token;
    _cacheLoaded = true;
    final prefs = await SharedPreferences.getInstance();
    if (!_isWidgetTest) {
      try {
        await _secureStorage.write(key: _key, value: token);
        await prefs.remove(_key);
        return;
      } catch (e) {
        debugPrint('AuthTokenStore secure write failed: $e');
        if (kReleaseMode) return;
      }
    }
    await prefs.setString(_key, token);
  }

  static Future<void> clear() async {
    _memoryFallback = null;
    _cached = null;
    _cacheLoaded = false;
    if (!_isWidgetTest) {
      try {
        await _secureStorage.delete(key: _key);
      } catch (_) {}
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
