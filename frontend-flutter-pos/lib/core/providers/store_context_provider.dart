// The store the app is working in (multi-store).
//
// Who may switch: top management - whoever the server says holds SYSTEM_GLOBAL_ACCESS (`allStoresAccess` on `GET /api/auth/me`;
// no role name is consulted). They see every store (`GET /api/users/me/stores`) and pick Store 1 / 2 / 3 in the top bar; "All stores"
// is offered only on report / finance screens. Everyone else is locked to their own store (their register's store, else their
// one membership) and sees a fixed badge instead; nothing here can widen what they may read.
//
// Selling is always bound to ONE store: "All stores" never reaches the Register (see [StoreContextNotifier.leaveAllStores]).
//
// This is UI context only: it feeds [StoreScopedReads] so the store-scoped reads carry `storeId`, and the server authorizes
// that store again on every request (StoreAccessService), so a stale or tampered choice can at worst earn a 403.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/permitted_store.dart';
import '../models/store_type.dart';
import '../services/store_scoped_reads.dart';
import '../utils/settings_access.dart';
import '../utils/user_access.dart';
import 'auth_provider.dart';
import 'device_register_provider.dart';
import 'me_provider.dart';
import 'my_stores_provider.dart';

/// The signed-in user's id, or null. Store-specific providers watch it so a logout or account switch starts clean.
final Provider<int?> sessionUserIdProvider = Provider<int?>(
  (final Ref ref) => ref.watch(currentUserProvider.select((final user) => user?.id)),
);

/// Top management: a user the server lets use every store (`allStoresAccess` of `GET /api/auth/me`, the SYSTEM_GLOBAL_ACCESS permission).
/// Only they get the store switcher; everyone else is locked to their own store.
final Provider<bool> canSwitchStoreProvider = Provider<bool>(
  (final Ref ref) => ref.watch(storePolicyProvider.select((p) => p.allStoresAccess)),
);

/// Back Office General Staff (and Top Management): may open Back Office screens (Dashboard, Reports, Finance)
/// without being bound to a physical POS register, while still requiring a bound register to open `/pos` or `/shifts`.
final Provider<bool> hasBackofficeAccessProvider = Provider<bool>(
  (final Ref ref) => ref.watch(storePolicyProvider.select((p) => p.backofficeAccess || p.allStoresAccess)),
);

/// May this user change COMPANY-WIDE settings (a "king")? Exactly the server's `requireTopManagement`: a permission that writes company-wide
/// data (`SETTINGS_COMPANY_DEFAULTS_MANAGE`, or the endpoint's own `SETTINGS_*_MANAGE`, see [SettingsAccess]) AND
/// the all-stores scope the server flags `allStoresAccess` (true for the OWNER role and for a caller who may use every store). No role name is
/// consulted: a role whose permissions were edited gets exactly what they give. Everyone else is a "general": locked to their own store.
final Provider<bool> hasGlobalStoreAccessProvider = Provider<bool>(
  (final Ref ref) => SettingsAccess.isTopManagement(
    ref.watch(currentUserProvider),
    allStoresAccess: ref.watch(storePolicyProvider.select((p) => p.allStoresAccess)),
  ),
);

/// May this user hand out store access (assign a user to stores, pick the store of a new employee)? Top management only: the server's
/// `allStoresAccess` flag AND the USERS_STORES_MANAGE permission - what the server's user-store administration (`UserStoreService`) decides.
/// A branch manager gets the locked store instead of a picker.
final Provider<bool> canAssignUserStoresProvider = Provider<bool>(
  (final Ref ref) => ref.watch(canSwitchStoreProvider) && ref.watch(currentUserProvider.select(UserAccess.canAssignStores)),
);

/// True when the signed-in user has access to more than one store (multi-store).
/// Single-store users (<= 1 store) hide store switcher / locked-store badges on app bars.
final Provider<bool> hasMultipleStoresProvider = Provider<bool>((final Ref ref) {
  final stores = ref.watch(myStoresProvider).valueOrNull;
  return stores != null && stores.length > 1;
});

/// The name of the store a user who cannot switch is locked to (only when they have > 1 store).
/// Returns null for top management (they have the switcher), for single-store users, and while unknown.
final Provider<String?> lockedStoreNameProvider = Provider<String?>((final Ref ref) {
  if (ref.watch(canSwitchStoreProvider)) return null;
  final stores = ref.watch(myStoresProvider).valueOrNull;
  if (stores == null || stores.length <= 1) return null;
  final id = StoreScopedReads.deviceStoreId ?? ref.watch(pickedStoreIdProvider);
  for (final s in stores) {
    if (s.id == id) return s.name;
  }
  return null;
});

class StoreContextState {
  const StoreContextState({this.selectedId, this.allStores = false, this.epoch = 0});

  /// The store the owner chose (null until they choose or the default is applied).
  final int? selectedId;

  /// "All stores" (reports only).
  final bool allStores;

  /// Bumped on every change, so pages can reload when the store changes.
  final int epoch;
}

class StoreContextNotifier extends StateNotifier<StoreContextState> {
  StoreContextNotifier({required final int? userId, required final bool canSwitch})
      : _userId = userId,
        _canSwitch = canSwitch,
        super(const StoreContextState()) {
    if (canSwitch) _restore();
  }

  final int? _userId;
  final bool _canSwitch;

  // per user: another account on the same device never inherits this one's store
  String get _key => 'owner_active_store_${_userId ?? 0}';
  static const String _allValue = 'all';

  Future<void> _restore() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_key);
      if (!mounted || saved == null || state.selectedId != null || state.allStores) return;
      if (saved == _allValue) {
        _apply(allStores: true);
      } else {
        final id = int.tryParse(saved);
        if (id != null) _apply(selectedId: id);
      }
    } catch (_) {
      // no storage: simply no default
    }
  }

  /// Applies the owner's first store when nothing was chosen, remembered, or when the remembered store is no longer permitted;
  /// when the user only belongs to a single store, exits "All stores" and pins to that sole store (since the switcher is hidden).
  void ensureDefault(final List<PermittedStore> stores) {
    if (!_canSwitch || stores.isEmpty) return;
    final id = state.selectedId;
    if (stores.length == 1) {
      final soleId = stores.single.id;
      if (state.allStores || id != soleId) {
        _apply(selectedId: soleId, remember: false);
      }
      return;
    }
    if (state.allStores) return;
    if (id == null || !stores.any((s) => s.id == id)) {
      _apply(selectedId: stores.first.id, remember: false);
    }
  }

  /// Switches to [storeId]. Ignored for anyone without multi-store authority.
  void select(final int storeId) {
    if (!_canSwitch || (state.selectedId == storeId && !state.allStores)) return;
    _apply(selectedId: storeId);
  }

  /// "All stores": the combined view on the report screens. Ignored for anyone without multi-store authority.
  void selectAllStores() {
    if (!_canSwitch || state.allStores) return;
    _apply(allStores: true, selectedId: state.selectedId);
  }

  /// Back to the one selected store - used whenever the user leaves the report screens, so selling and every other screen
  /// always work on a specific store.
  void leaveAllStores() {
    if (!state.allStores) return;
    _apply(selectedId: state.selectedId);
  }

  void _apply({final int? selectedId, final bool allStores = false, final bool remember = true}) {
    // The request-side values first: a listener that reloads a screen the moment the new state is published must already send the new store.
    StoreScopedReads.switcherStoreId = selectedId;
    StoreScopedReads.allStoresView = allStores;
    state = StoreContextState(selectedId: selectedId, allStores: allStores, epoch: state.epoch + 1);
    if (remember) _remember(allStores ? _allValue : '$selectedId');
  }

  Future<void> _remember(final String value) async {
    try {
      await (await SharedPreferences.getInstance()).setString(_key, value);
    } catch (_) {
      // a choice that cannot be remembered is not an error
    }
  }

  @override
  void dispose() {
    StoreScopedReads.switcherStoreId = null;
    StoreScopedReads.allStoresView = false;
    super.dispose();
  }
}

final StateNotifierProvider<StoreContextNotifier, StoreContextState> storeContextProvider =
    StateNotifierProvider<StoreContextNotifier, StoreContextState>(
  (final Ref ref) => StoreContextNotifier(
    userId: ref.watch(sessionUserIdProvider),
    canSwitch: ref.watch(canSwitchStoreProvider),
  ),
);

/// The store whose data the app is showing: the owner's choice, else the device's store, else the picked / only one. Null
/// while unknown or for the owner's "All stores" view.
final Provider<int?> activeStoreIdProvider = Provider<int?>((final Ref ref) {
  final ctx = ref.watch(storeContextProvider);
  // A device bound / rebound / unbound changes its store (set in StoreScopedReads.deviceStoreId by the device provider before it publishes):
  // watching it recomputes this, so every screen that follows the active store reloads without an app restart.
  ref.watch(deviceRegisterProvider);
  if (ctx.allStores) return null;
  if (ctx.selectedId != null) return ctx.selectedId;
  if (StoreScopedReads.deviceStoreId != null) return StoreScopedReads.deviceStoreId;
  final picked = ref.watch(pickedStoreIdProvider);
  final stores = ref.watch(myStoresProvider).valueOrNull;
  if (stores != null) {
    if (stores.length == 1) return stores.single.id;
    if (picked != null && stores.any((s) => s.id == picked)) return picked;
    return null;
  }
  return picked;
});

/// The currently active [PermittedStore], or null when in "All stores" view or before stores load.
final Provider<PermittedStore?> activeStoreProvider = Provider<PermittedStore?>((final Ref ref) {
  final stores = ref.watch(myStoresProvider).valueOrNull;
  if (stores == null || stores.isEmpty) return null;
  final activeId = ref.watch(activeStoreIdProvider);
  if (activeId == null) {
    final ctx = ref.watch(storeContextProvider);
    if (ctx.allStores) return null;
    return stores.length == 1 ? stores.single : null;
  }
  for (final s in stores) {
    if (s.id == activeId) return s;
  }
  return null;
});

/// Resolved feature flags for the active store (`RESTAURANT` defaults when unknown or in "All stores" view).
final Provider<StoreFeatures> activeStoreFeaturesProvider = Provider<StoreFeatures>((final Ref ref) {
  final store = ref.watch(activeStoreProvider);
  return store?.resolvedFeatures ?? StoreFeatures.forType(StoreType.restaurant);
});
