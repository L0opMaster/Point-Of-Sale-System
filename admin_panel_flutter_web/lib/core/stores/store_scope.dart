// The store the panel is looking at (multi-store), ported from the POS's store context.
//
// Who may switch: top management - whoever the server says may use every store (`allStoresAccess` of `GET /api/auth/me`; no role name is
// consulted). They pick one store, or "All stores" for the Global Dashboard, in the App Bar. Everyone else is locked to their own store:
// the panel sends no store for them and the server answers with the caller's own (a branch manager can never widen what they read).
//
// This is UI context only: the server authorizes the store again on every request (StoreAccessService), so a stale or tampered choice can
// at worst earn a 403.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/session_provider.dart';

/// A store the user may work in (`GET /api/users/me/stores`).
class StoreRef {
  const StoreRef(this.id, this.name, {this.storeType = 'RESTAURANT'});

  final int id;
  final String name;
  final String storeType;

  String get storeTypeLabel => switch (storeType.toUpperCase()) {
        'CAFE' => 'Café',
        'MINIMART' => 'Minimart',
        _ => 'Restaurant',
      };
}

/// The stores the signed-in user may use, in the server's order.
final myStoresProvider = FutureProvider.autoDispose<List<StoreRef>>((ref) async {
  if (ref.watch(currentUserProvider.select((u) => u?.id)) == null) return const [];
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>('/api/users/me/stores');
  return [
    for (final s in response.data ?? const [])
      if (s is Map && s['id'] is num)
        StoreRef(
          (s['id'] as num).toInt(),
          (s['name'] as String?) ?? '#${s['id']}',
          storeType: (s['storeType'] as String?) ?? 'RESTAURANT',
        ),
  ];
});

/// Top management only: the store switcher, "All stores" and the Global Dashboard.
final Provider<bool> canSwitchStoreProvider = Provider<bool>((ref) => ref.watch(currentUserProvider)?.allStoresAccess ?? false);

/// What top management picked: one store, or every store together. Ignored for everyone else (they read their own store).
class StoreSelection {
  const StoreSelection.allStores()
      : storeId = null,
        allStores = true;
  const StoreSelection.store(int this.storeId) : allStores = false;

  final int? storeId;
  final bool allStores;

  /// The query parameters a store-scoped read sends: `storeId` for one store, nothing for "All stores" (an all-stores caller who names no
  /// store gets every store) and nothing for a user locked to their own store (the server picks it).
  Map<String, dynamic> query({required bool canSwitch}) => canSwitch && storeId != null ? {'storeId': storeId} : const {};

  @override
  bool operator ==(Object other) => other is StoreSelection && other.storeId == storeId && other.allStores == allStores;

  @override
  int get hashCode => Object.hash(storeId, allStores);
}

/// Top management lands on the Global Dashboard ("All stores"); their last choice is remembered per user in the browser.
class StoreSelectionNotifier extends StateNotifier<StoreSelection> {
  StoreSelectionNotifier(this._userId) : super(const StoreSelection.allStores()) {
    if (_userId != null) _restore();
  }

  final int? _userId;

  // per user: another account in the same browser never inherits this one's store
  String get _key => 'admin_active_store_${_userId ?? 0}';
  static const String _allValue = 'all';

  Future<void> _restore() async {
    try {
      final String? saved = (await SharedPreferences.getInstance()).getString(_key);
      final int? id = saved == null || saved == _allValue ? null : int.tryParse(saved);
      if (mounted && id != null && state.allStores) state = StoreSelection.store(id);
    } catch (_) {
      // no storage: simply the default
    }
  }

  void selectStore(final int storeId) => _apply(StoreSelection.store(storeId));

  void selectAllStores() => _apply(const StoreSelection.allStores());

  /// When only 1 store is available, pin to it so hidden-switcher UI still resolves store context/theme; otherwise
  /// a remembered store the user may no longer use falls back to "All stores".
  void ensureValid(final List<StoreRef> stores) {
    if (stores.length == 1) {
      final int soleId = stores.single.id;
      if (state.allStores || state.storeId != soleId) {
        state = StoreSelection.store(soleId);
      }
      return;
    }
    final int? id = state.storeId;
    if (id != null && stores.isNotEmpty && !stores.any((s) => s.id == id)) _apply(const StoreSelection.allStores());
  }

  void _apply(final StoreSelection next) {
    if (next == state) return;
    state = next;
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setString(_key, next.allStores ? _allValue : '${next.storeId}'))
        .catchError((Object _) => false);
  }
}

final StateNotifierProvider<StoreSelectionNotifier, StoreSelection> storeSelectionProvider =
    StateNotifierProvider<StoreSelectionNotifier, StoreSelection>(
  (ref) => StoreSelectionNotifier(ref.watch(currentUserProvider.select((u) => u?.id))),
);

/// True when top management is looking at every store together: the Global Dashboard.
final Provider<bool> allStoresViewProvider = Provider<bool>(
  (ref) => ref.watch(canSwitchStoreProvider) && ref.watch(storeSelectionProvider).allStores,
);

/// The `storeId` query of a store-scoped read (see [StoreSelection.query]).
final Provider<Map<String, dynamic>> storeQueryProvider = Provider<Map<String, dynamic>>(
  (ref) => ref.watch(storeSelectionProvider).query(canSwitch: ref.watch(canSwitchStoreProvider)),
);
