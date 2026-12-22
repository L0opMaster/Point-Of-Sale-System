import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ignore: avoid_classes_with_only_static_members
class AppConfig {
  // ── Dev flags ────────────────────────────────────────────────────────────
  // In debug builds all API-backed services are enabled automatically so you
  // can develop against a running backend without manually flipping flags.
  // In release builds everything defaults to false for safety.
  //
  // ══ SWITCH POINTS ══════════════════════════════════════════════════════
  // These three booleans are the actual "online vs offline" switches used by
  // this app. There is no live network/connectivity check anywhere in the
  // codebase (see core/providers/connectivity_provider.dart, which exists but
  // is not read by any of these flags) — instead each flag is read once when
  // its Provider is created, and it decides whether that feature's Provider
  // builds the ONLINE (Api***Service, talks to the backend over HTTP) or the
  // OFFLINE (Local***Service, reads/writes SharedPreferences on-device)
  // implementation. Flip a flag → the app switches which implementation the
  // rest of the code talks to.
  // They can also be toggled at runtime from the developer menu, see
  // features/pos/screens/debug_settings_screen.dart (_useApiCart,
  // _syncHeldTickets).

  /// SWITCH POINT for held tickets.
  /// true  -> ApiHeldTicketService  (ONLINE, backend `/api/pos/open-tickets`)
  /// false -> LocalHeldTicketService (OFFLINE, SharedPreferences key
  ///          'held_tickets_local')
  /// Read by: features/pos/services/held_ticket_service.dart
  /// (heldTicketServiceProvider).
  ///
  /// MUST be `true` in production: a table's occupied/available status
  /// (`RestaurantTable.status`, shown on `table_selection_screen.dart`) is
  /// computed server-side from open tickets. Was `kDebugMode` (false in
  /// release) — a held ticket in a release build then only ever wrote to
  /// on-device SharedPreferences and never reached the backend, so the
  /// table's status silently never flipped to IN USE and the same table
  /// could be selected again for a second order. Same root cause, same fix,
  /// as `useApiTableService` below.
  static bool enableHeldTicketSync = true;

  /// SWITCH POINT for the shopping cart backend.
  /// true  -> ApiCartService  (ONLINE, backend `/api/carts`)
  /// false -> LocalCartService (OFFLINE, SharedPreferences key 'cart_items')
  /// NOTE: ONLINE is now the default (backend `/api/carts` is ready). The
  /// OFFLINE implementation is still fully intact in cart_service.dart and
  /// can be restored either by setting this back to `false` or by flipping
  /// the "Use API cart" toggle in the developer menu
  /// (debug_settings_screen.dart) at runtime.
  /// Read by: features/pos/services/cart_service.dart (cartServiceProvider).
  static bool useApiCartService = false;

  /// SWITCH POINT for table search/stats.
  /// true  -> ApiTableService  (ONLINE, backend `/api/tables`)
  /// false -> LocalTableService (OFFLINE, static in-memory sample data)
  /// Read by: features/pos/services/table_service.dart (tableServiceProvider).
  ///
  /// MUST be `true` in production: `LocalTableService` mints table QR tokens
  /// as local `Uuid().v4()` strings that are never stored in the backend, so
  /// a QR printed by a release build would encode an unregistered token and
  /// scanning it would always fail with "Table not found". Was
  /// `kDebugMode` (false in release) — that silently broke QR ordering in
  /// every deployed/release build. Use the backend so QR tokens are real and
  /// resolvable.
  static bool useApiTableService = true;

  // Queue key for offline held order operations
  // ignore: public_member_api_docs
  static const String heldOrderOpsQueueKey = 'held_order_ops_queue';

  // Device ID (for offline queue tracking)
  // ignore: public_member_api_docs
  static const String defaultDeviceId = 'DEVICE-1';
  // App Info
  // ignore: public_member_api_docs
  static const String appName = 'KAKNNEA';

  /// Key for storing held orders in SharedPreferences
  static const String heldOrdersKey = 'held_orders';
  // API Configuration
  // Note: Repositories typically append '/api/...', so we use the root here to avoid '/api/api/...'
  /// Build-time override, e.g. `--dart-define=API_BASE_URL=http://192.168.1.101:8081`
  /// to point this app at a backend reachable over LAN/Wi-Fi (physical
  /// devices can't resolve `localhost` to the dev machine). Takes priority
  /// over every platform-specific default below.
  static const String _apiBaseUrlOverride = String.fromEnvironment(
    'API_BASE_URL',
  );

  // ignore: public_member_api_docs
  static String get baseUrl {
    if (_apiBaseUrlOverride.isNotEmpty) return _apiBaseUrlOverride;
    if (_savedServerUrl != null && _savedServerUrl!.isNotEmpty) {
      return _savedServerUrl!;
    }
    // ignore: always_put_control_body_on_new_line
    if (kIsWeb) return 'http://localhost:8081';
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8081'; // Android Emulator host access
    }
    return 'http://localhost:8081'; // iOS Simulator / Desktop
  }

  // ignore: public_member_api_docs
  static String get apiBaseUrl => baseUrl; // Alias used by ApiService

  // Storage Keys
  // ignore: public_member_api_docs
  static const String authTokenKey = 'auth_token';
  // ignore: public_member_api_docs
  static const String userKey = 'user_data';
  // ignore: public_member_api_docs
  static const String terminalIdKey = 'terminal_id';
  // ignore: public_member_api_docs
  static const String cartKey = 'cart_items';

  // UI Constants
  static const double defaultPadding = 16;
  static const double defaultBorderRadius = 8;

  // Branding Colors (Loyverse-inspired)
  static const Color primaryColor = Color(0xFF4CAF50); // Loyverse Green
  static const Color secondaryColor = Color(0xFF2196F3); // Blue accent
  static const Color errorColor = Color(0xFFE53935); // Red-600
  static const Color successColor = Color(0xFF43A047); // Green-600
  static const Color warningColor = Color(0xFFFFA000); // Amber

  // Default IDs
  static const String defaultTerminalId = 'T1';

  /// Key for storing selected table number in preferences
  static const String selectedTableKey = 'selected_table';

  // Initialization
  static const String serverUrlKey = 'server_base_url';
  static String? _savedServerUrl;

  /// The server address the user typed in the app (null if none saved). A
  /// `--dart-define=API_BASE_URL` build override still wins over it.
  static String? get savedServerUrl => _savedServerUrl;

  /// Persists [url] (no trailing slash) as the backend address. Pass an empty
  /// string to go back to the built-in default.
  static Future<void> setServerUrl(String url) async {
    final clean = url.trim().replaceAll(RegExp(r'/+$'), '');
    final prefs = await SharedPreferences.getInstance();
    if (clean.isEmpty) {
      await prefs.remove(serverUrlKey);
      _savedServerUrl = null;
    } else {
      await prefs.setString(serverUrlKey, clean);
      _savedServerUrl = clean;
    }
  }

  static Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    _savedServerUrl = prefs.getString(serverUrlKey);
  }
}
