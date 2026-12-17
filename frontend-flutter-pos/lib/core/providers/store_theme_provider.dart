// The store's own theme colour (store_settings.primary_color, set in Settings -> Company & store settings).
//
// Each store has a brand colour. The app paints it as its primary colour for whoever is working in that store: a POS terminal bound to a
// register loads its register's store, and an owner who switches store in the drawer sees that store's colour.
//
//  * [storeThemeColorProvider] holds the active store's colour (null = none set), fetched from `GET /api/settings/stores/{id}/theme`
//    whenever the active store changes. The last colour is cached in shared_preferences, so a terminal paints its brand colour at once
//    on startup, before the network answers.
//  * [effectiveMainColorProvider] is what main.dart applies: the store's colour when the store has its own, else the device's own choice
//    (Settings -> Main Color, mainColorProvider). The default teal counts as "not customised", so it never overrides that device choice.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_service.dart';
import 'auth_provider.dart';
import 'device_register_provider.dart';
import 'main_color_provider.dart';
import 'store_context_provider.dart';

const String _cachedColorKey = 'store_theme_primary_color';

/// The colour every store starts with (the migration's default); not treated as a customisation.
const String kDefaultStoreColorHex = '#00897B';

/// Parses "#RRGGBB" (the "#" is optional); null for anything else.
Color? parseHexColor(final String? hex) {
  if (hex == null) return null;
  final match = RegExp(r'^#?([0-9A-Fa-f]{6})$').firstMatch(hex.trim());
  if (match == null) return null;
  return Color(0xFF000000 | int.parse(match.group(1)!, radix: 16));
}

/// "#RRGGBB" for [color].
String colorToHex(final Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

class StoreThemeNotifier extends StateNotifier<Color?> {
  StoreThemeNotifier(this._api) : super(null) {
    _restoreCached();
  }

  final ApiService _api;
  int _request = 0;

  Future<void> _restoreCached() async {
    try {
      final cached = parseHexColor((await SharedPreferences.getInstance()).getString(_cachedColorKey));
      // never overwrite something the server already told us
      if (mounted && cached != null && state == null) state = cached;
    } catch (_) {
      // no storage: just no instant colour
    }
  }

  /// Loads [storeId]'s colour and applies it. A failure keeps what is showing (the cached / last colour). A 403 (this user may not read
  /// that store's theme) is not an error for the app: the store simply has no colour for them, so the device's own colour applies - and
  /// the cache is left alone, so a later successful load or the next start still paints the last real colour at once.
  Future<void> loadFor(final int? storeId) async {
    if (storeId == null) return;
    final id = ++_request;
    try {
      final json = await _api.get<Map<String, dynamic>>('/api/settings/stores/$storeId/theme');
      if (!mounted || id != _request) return;
      final color = parseHexColor(json['primaryColor'] as String?);
      state = color;
      await _cache(color);
    } on ApiException catch (e) {
      if (!mounted || id != _request) return;
      // not allowed: no store colour (the device's choice shows); anything else (offline, 5xx): keep the current colour
      if (e.isForbidden) state = null;
    } catch (_) {
      // offline: keep the current colour
    }
  }

  /// Applies [color] straight away (e.g. right after it was saved in the settings screen).
  Future<void> apply(final Color? color) async {
    state = color;
    await _cache(color);
  }

  Future<void> _cache(final Color? color) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (color == null) {
        await prefs.remove(_cachedColorKey);
      } else {
        await prefs.setString(_cachedColorKey, colorToHex(color));
      }
    } catch (_) {
      // a colour that cannot be cached is not an error
    }
  }
}

final StateNotifierProvider<StoreThemeNotifier, Color?> storeThemeColorProvider =
    StateNotifierProvider<StoreThemeNotifier, Color?>((final Ref ref) {
  final notifier = StoreThemeNotifier(ref.watch(apiServiceProvider));
  bool disposed = false;
  bool scheduled = false;
  ref.onDispose(() => disposed = true);

  void scheduleReload() {
    if (disposed || scheduled) return;
    scheduled = true;
    Future<void>.microtask(() {
      scheduled = false;
      if (disposed) return;
      // not signed in = no token to ask with (and a 401 would send the app back to login)
      if (ref.read(currentUserProvider) == null) return;
      notifier.loadFor(ref.read(activeStoreIdProvider));
    });
  }

  ref.listen<int?>(activeStoreIdProvider, (_, __) => scheduleReload());
  // the device's own store (its register) is read from here, and arrives after the device context loads
  ref.listen(deviceRegisterProvider, (_, __) => scheduleReload());
  ref.listen(currentUserProvider, (_, __) => scheduleReload());
  scheduleReload();
  return notifier;
});

/// The colour main.dart applies: the store's own colour when it has one (anything other than the default teal), else the device's choice.
final Provider<Color> effectiveMainColorProvider = Provider<Color>((final Ref ref) {
  final store = ref.watch(storeThemeColorProvider);
  final device = ref.watch(mainColorProvider);
  if (store == null || colorToHex(store) == kDefaultStoreColorHex) return device;
  return store;
});
