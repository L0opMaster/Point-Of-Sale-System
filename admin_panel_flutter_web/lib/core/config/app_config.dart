import 'package:flutter/foundation.dart';

/// Where the admin panel finds the backend.
class AppConfig {
  const AppConfig._();

  /// `--dart-define=API_BASE_URL=https://pos.example.com` for a deployed panel. Takes priority over the default below.
  static const String _apiBaseUrlOverride = String.fromEnvironment('API_BASE_URL');
  static const bool _useSameOrigin = bool.fromEnvironment('USE_SAME_ORIGIN');

  /// Default for local development only (the backend's default port, see backend-spring-boot application.yml). The backend's CORS list
  /// (`app.cors.allowed-origins`) must contain the panel's origin: run it with `flutter run -d chrome --web-port 3000`.
  static String get apiBaseUrl {
    if (_apiBaseUrlOverride.isNotEmpty) return _apiBaseUrlOverride;
    if (kIsWeb && _useSameOrigin) return Uri.base.origin;
    return 'http://localhost:8081';
  }
}
