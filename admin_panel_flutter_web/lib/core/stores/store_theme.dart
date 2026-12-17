// The store's own theme colour (store_settings.primary_color, set in Store Settings), ported from the POS's `store_theme_provider.dart`.
//
// The panel paints the colour of the store it is looking at: the one top management picked in the App Bar, or a locked user's only store.
// "All stores" has no store of its own, so it shows the system colour.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_provider.dart';
import '../theme/app_theme.dart';
import 'store_scope.dart';

/// The colour every store starts with (the migration's default); not treated as a customisation.
const String kDefaultStoreColorHex = '#00897B';

/// Parses "#RRGGBB" (the "#" is optional); null for anything else.
Color? parseHexColor(final String? hex) {
  if (hex == null) return null;
  final RegExpMatch? match = RegExp(r'^#?([0-9A-Fa-f]{6})$').firstMatch(hex.trim());
  if (match == null) return null;
  return Color(0xFF000000 | int.parse(match.group(1)!, radix: 16));
}

/// The store whose colour the panel paints, or null for none: "All stores", or a locked user with no single store of their own.
final Provider<int?> themeStoreIdProvider = Provider<int?>((ref) {
  final List<StoreRef>? stores = ref.watch(myStoresProvider).valueOrNull;
  if (stores != null && stores.length == 1) return stores.single.id;
  if (ref.watch(canSwitchStoreProvider)) return ref.watch(storeSelectionProvider).storeId;
  return null;
});

/// The active store's colour (null = none set), from `GET /api/settings/stores/{id}/theme`. While another store's colour loads the current
/// one stays, so a switch does not flash the system colour.
class StoreThemeNotifier extends StateNotifier<Color?> {
  StoreThemeNotifier(this._client) : super(null);

  final Dio _client;
  int? _storeId;
  int _request = 0;

  /// Loads [storeId]'s colour. A 403 (this user may not read that store's theme) is simply no colour; any other failure keeps what is showing.
  Future<void> load(final int? storeId) async {
    _storeId = storeId;
    final int id = ++_request;
    if (storeId == null) {
      state = null;
      return;
    }
    try {
      final response = await _client.get<Map<String, dynamic>>('/api/settings/stores/$storeId/theme');
      if (mounted && id == _request) state = parseHexColor(response.data?['primaryColor'] as String?);
    } on DioException catch (e) {
      if (mounted && id == _request && e.response?.statusCode == 403) state = null;
    }
  }

  /// Reads the colour again (it was just saved in Store Settings).
  Future<void> reload() => load(_storeId);
}

final StateNotifierProvider<StoreThemeNotifier, Color?> storeThemeColorProvider = StateNotifierProvider<StoreThemeNotifier, Color?>((ref) {
  final StoreThemeNotifier notifier = StoreThemeNotifier(ref.watch(authServiceProvider).client);
  ref.listen<int?>(themeStoreIdProvider, (_, id) => notifier.load(id), fireImmediately: true);
  return notifier;
});

/// The colour main.dart seeds the theme with: the store's own when it has one (anything other than the default), else the system colour.
final Provider<Color> themeColorProvider = Provider<Color>((ref) {
  final Color? store = ref.watch(storeThemeColorProvider);
  return store == null || store == parseHexColor(kDefaultStoreColorHex) ? kSystemColor : store;
});
