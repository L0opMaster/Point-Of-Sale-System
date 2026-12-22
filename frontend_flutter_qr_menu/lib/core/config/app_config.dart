import 'package:flutter/foundation.dart';

/// App-wide configuration. The API base URL is configurable at build time
/// via `--dart-define=API_BASE_URL=https://your-backend.example.com` or
/// `--dart-define=USE_SAME_ORIGIN=true` (when served behind a reverse proxy
/// that forwards `/api/`, `/media/`, and `/ws/` to the backend).
// ignore: avoid_classes_with_only_static_members
class AppConfig {
  static const String _apiBaseUrlOverride = String.fromEnvironment(
    'API_BASE_URL',
  );
  static const bool _useSameOrigin = bool.fromEnvironment('USE_SAME_ORIGIN');

  static String get apiBaseUrl {
    // Local-dev default only. Production/customer-facing builds MUST pass
    // --dart-define=API_BASE_URL=https://your-backend.example.com or
    // --dart-define=USE_SAME_ORIGIN=true behind a reverse proxy.
    if (_apiBaseUrlOverride.isNotEmpty) return _apiBaseUrlOverride;
    if (kIsWeb && _useSameOrigin) return Uri.base.origin;
    return 'http://localhost:8081';
  }

  static const String appName = 'QR Menu';

  /// Base path for every public QR endpoint on the backend.
  static const String qrApiBasePath = '/api/public/qr';

  // SharedPreferences keys.
  static const String tableTokenKey = 'qr_table_token';
  static const String cartKeyPrefix = 'qr_cart_';
  static const String languageKey = 'qr_language';
}
