/// Networking/storage config for the Waiter Order app.
///
/// Ported from `frontend-flutter-pos/lib/core/config/app_config.dart` (same
/// shape as `frontend_flutter_displayscreen_kitchen`'s copy): this app
/// talks to the same backend (backend-spring-boot) over the same
/// `/api/auth/login` + bearer-token contract as the POS app, so the
/// storage key names are kept identical on purpose — not because storage
/// is shared between apps (it isn't, each app has its own on-device
/// SharedPreferences), but so the convention stays consistent across the
/// fleet.
// ignore: avoid_classes_with_only_static_members
class AppConfig {
  /// Build-time override, e.g.
  /// `flutter run --dart-define=API_BASE_URL=http://192.168.1.x:8081` to
  /// point this app at a backend reachable over LAN/Wi-Fi (a waiter's
  /// handheld device can't resolve `localhost` to the backend machine).
  /// Takes priority over the default below.
  static const String _apiBaseUrlOverride = String.fromEnvironment(
    'API_BASE_URL',
  );

  static String get baseUrl {
    if (_apiBaseUrlOverride.isNotEmpty) return _apiBaseUrlOverride;
    // Default for local development only (backend's default port, see
    // backend-spring-boot/src/main/resources/application.yml). Always pass
    // API_BASE_URL for a real device.
    return 'http://localhost:8081';
  }

  /// Alias used by ApiService.
  static String get apiBaseUrl => baseUrl;

  // Storage keys — same names as frontend-flutter-pos/frontend_flutter_
  // displayscreen_kitchen.
  static const String authTokenKey = 'auth_token';
  static const String userKey = 'user_data';

  /// This installation's stable terminal id (see `TerminalIdService`). Not
  /// cleared on logout.
  static const String terminalIdKey = 'terminal_id';

  static const String appName = 'KAKNNEA Waiter Order';
}
