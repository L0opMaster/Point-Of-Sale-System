// The stores the signed-in user may work in, and the one they picked.
//
// Source of truth: GET /api/users/me/stores (the caller's ACTIVE memberships). What is held here is UI context only:
// every inventory request is authorized again by the backend (StoreAccessService), so a stale or tampered selection can
// at worst produce a 403 - it can never grant access. The selection lives exactly as long as the session it was made
// in: the notifier below is rebuilt (empty) whenever the signed-in user changes or signs out, and every store-dependent
// provider watches [selectedStoreIdProvider] / [sessionUserIdProvider], so nothing of a previous user or store survives.
import 'dart:async';
import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/permitted_store.dart';
import '../models/store_type.dart';
import '../services/api_service.dart';
import '../services/store_context_service.dart';
import '../services/store_scoped_reads.dart';
import 'auth_provider.dart';

enum StoreContextStatus {
  /// No signed-in user: nothing to load.
  signedOut,
  loading,

  /// The list could not be loaded (network, 5xx, a malformed answer). Retry is offered.
  failed,

  /// The server refused to list stores for this account (403): deactivated or not authorized. NOT a reason to
  /// fall back to GET /api/stores.
  accountProblem,

  /// The user has no active membership. No store is invented.
  noStores,

  /// Several memberships and none chosen yet.
  needsSelection,
  ready,
}

class StoreContextState extends Equatable {
  const StoreContextState({
    required this.status,
    this.stores = const <PermittedStore>[],
    this.selectedId,
    this.error,
    this.statusCode,
    this.revokedStoreName,
  });

  const StoreContextState.signedOut()
    : this(status: StoreContextStatus.signedOut);

  final StoreContextStatus status;
  final List<PermittedStore> stores;
  final int? selectedId;
  final String? error;
  final int? statusCode;

  /// Set when the store the user had selected is no longer in their list, so the UI can say access may have been
  /// revoked instead of silently showing another store.
  final String? revokedStoreName;

  bool get isReady => status == StoreContextStatus.ready;

  /// The selected store, only while [isReady] and only if it is really in [stores].
  PermittedStore? get selected {
    if (!isReady) return null;
    for (final store in stores) {
      if (store.id == selectedId) return store;
    }
    return null;
  }

  @override
  List<Object?> get props => <Object?>[
    status,
    stores,
    selectedId,
    error,
    statusCode,
    revokedStoreName,
  ];
}

/// What re-reading the permitted stores after a 403 found out.
enum StoreRevalidation {
  /// The selected store is still permitted: the 403 is a permission problem, not a store problem.
  stillPermitted,

  /// The selected store is gone from the list (selection cleared) - access may have been revoked.
  revoked,

  /// The server refuses to list stores for this account at all.
  accountProblem,

  /// The list could not be re-read; nothing was changed.
  unavailable,
}

/// Thrown by a store-dependent action asked to run with no selected store. Nothing was sent.
class StoreNotSelectedException implements Exception {
  const StoreNotSelectedException();

  @override
  String toString() => 'Select a store first';
}

class StoreContextNotifier extends StateNotifier<StoreContextState> {
  StoreContextNotifier(
    this._service, {
    required int? userId,
    bool Function()? isOfflineSession,
  }) : _userId = userId,
       _isOfflineSession = isOfflineSession,
       super(
         userId == null
             ? const StoreContextState.signedOut()
             : const StoreContextState(status: StoreContextStatus.loading),
       ) {
    if (userId != null) load();
  }

  /// Whatever the state becomes, the store-scoped reads (reports, receipts, lists) follow the selected store.
  @override
  set state(final StoreContextState value) {
    super.state = value;
    StoreScopedReads.chosenStoreId = value.isReady ? value.selectedId : null;
  }

  final StoreContextService _service;
  final int? _userId;
  final bool Function()? _isOfflineSession;
  Future<StoreRevalidation>? _revalidating;
  Future<void>? _loading;

  Future<bool> _applyCachedFallback() async {
    final cached = await _loadCachedStores();
    if (!mounted) return true;
    if (cached != null) {
      var prefer = state.selectedId;
      if (prefer == null && cached.length > 1) {
        final last = await _lastUsedStoreId();
        if (!mounted) return true;
        if (last != null && cached.any((s) => s.id == last)) prefer = last;
      }
      _apply(cached, preferId: prefer);
      return true;
    }
    return false;
  }

  /// (Re)loads the permitted stores. A ready context stays ready while it reloads, so dependent screens keep their
  /// data. A call made while a load is already running joins it instead of sending a second request.
  Future<void> load() =>
      _loading ??= _load().whenComplete(() => _loading = null);

  Future<void> _load() async {
    if (_userId == null) return;
    if (!state.isReady) {
      state = const StoreContextState(status: StoreContextStatus.loading);
    }
    if ((_isOfflineSession?.call() ?? false) && await _applyCachedFallback()) {
      return;
    }
    try {
      final stores = await _service.fetchMyStores();
      if (!mounted) return;
      unawaited(_saveCachedStores(stores));
      // the store chosen in this session, else the one used last time (when it is still one of the user's stores)
      var prefer = state.selectedId;
      if (prefer == null && stores.length > 1) {
        final last = await _lastUsedStoreId();
        if (!mounted) return;
        if (last != null && stores.any((s) => s.id == last)) prefer = last;
      }
      _apply(stores, preferId: prefer);
    } on NetworkUnavailableException catch (error) {
      if (!mounted) return;
      if (await _applyCachedFallback()) return;
      _fail(error);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.statusCode == 401 &&
          (_isOfflineSession?.call() ?? false) &&
          await _applyCachedFallback()) {
        return;
      }
      _fail(error);
    } catch (error) {
      if (!mounted) return;
      _fail(error);
    }
  }

  /// Chooses one of the permitted stores. An id that is not in the list is ignored.
  void select(final int storeId) {
    if (!state.stores.any((s) => s.id == storeId)) return;
    if (state.isReady && state.selectedId == storeId) return;
    state = StoreContextState(
      status: StoreContextStatus.ready,
      stores: state.stores,
      selectedId: storeId,
    );
    _rememberStore(storeId);
  }

  // per user: another account on the same device never inherits this one's store
  String get _lastStoreKey => 'last_used_store_id_${_userId ?? 0}';
  String get _cachedStoresKey => 'cached_store_context_v1_${_userId ?? 0}';

  Future<void> _saveCachedStores(final List<PermittedStore> stores) async {
    if (_userId == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cachedStoresKey,
        jsonEncode(stores.map((s) => s.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<List<PermittedStore>?> _loadCachedStores() async {
    if (_userId == null) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cachedStoresKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      return decoded
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => PermittedStore.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<int?> _lastUsedStoreId() async {
    try {
      return (await SharedPreferences.getInstance()).getInt(_lastStoreKey);
    } catch (_) {
      return null; // no storage (tests, private mode): simply no default
    }
  }

  Future<void> _rememberStore(final int storeId) async {
    try {
      await (await SharedPreferences.getInstance()).setInt(_lastStoreKey, storeId);
    } catch (_) {
      // a store that cannot be remembered is not an error
    }
  }

  @override
  void dispose() {
    StoreScopedReads.chosenStoreId = null;
    super.dispose();
  }

  /// A store-dependent request came back 403. Re-reads the memberships ONCE (concurrent callers share the same
  /// request) and updates the context; it never retries the failed operation itself.
  Future<StoreRevalidation> revalidateAfterForbidden() {
    if (_userId == null) return Future.value(StoreRevalidation.unavailable);
    return _revalidating ??= _revalidate().whenComplete(
      () => _revalidating = null,
    );
  }

  Future<StoreRevalidation> _revalidate() async {
    final selectedBefore = state.selectedId;
    try {
      final stores = await _service.fetchMyStores();
      if (!mounted) return StoreRevalidation.unavailable;
      _apply(stores, preferId: selectedBefore);
      final stillThere =
          selectedBefore != null &&
          state.selectedId == selectedBefore &&
          state.isReady;
      return stillThere
          ? StoreRevalidation.stillPermitted
          : StoreRevalidation.revoked;
    } catch (error) {
      if (!mounted) return StoreRevalidation.unavailable;
      if (error is ApiException && error.statusCode == 403) {
        _fail(error);
        return StoreRevalidation.accountProblem;
      }
      return StoreRevalidation.unavailable;
    }
  }

  void _apply(
    final List<PermittedStore> stores, {
    required final int? preferId,
  }) {
    final previousName = _nameOf(state.stores, preferId);
    int? chosen;
    if (preferId != null) {
      // Keep the selection only if it is still permitted. If it is not, never swap in another store on the user's
      // behalf - not even when exactly one is left: they choose again, with a notice.
      if (stores.any((s) => s.id == preferId)) chosen = preferId;
    } else if (stores.length == 1) {
      chosen = stores.single.id;
    }
    if (chosen != null) {
      state = StoreContextState(
        status: StoreContextStatus.ready,
        stores: stores,
        selectedId: chosen,
      );
      return;
    }
    // A previously selected store that is no longer permitted is never silently replaced.
    final revoked = preferId != null ? (previousName ?? '#$preferId') : null;
    state = StoreContextState(
      status: stores.isEmpty
          ? StoreContextStatus.noStores
          : StoreContextStatus.needsSelection,
      stores: stores,
      revokedStoreName: revoked,
    );
  }

  void _fail(final Object error) {
    final code = error is ApiException ? error.statusCode : null;
    state = StoreContextState(
      status: code == 403
          ? StoreContextStatus.accountProblem
          : StoreContextStatus.failed,
      error: error is FormatException
          ? 'Unexpected answer from the server'
          : '$error',
      statusCode: code,
    );
  }

  static String? _nameOf(final List<PermittedStore> stores, final int? id) {
    for (final s in stores) {
      if (s.id == id) return s.name;
    }
    return null;
  }
}

/// "All stores" on the report screens (an all-stores user only): the reports are the combined view with their per-store breakdown, while
/// every other screen stays on the selected store. Choosing a store (the switcher) turns it off. It follows [StoreScopedReads.allStoresView].
final StateProvider<bool> allStoresViewProvider = StateProvider<bool>((final ref) {
  ref.watch(sessionUserIdProvider); // a new session starts on the selected store
  StoreScopedReads.allStoresView = false;
  ref.listenSelf((_, final next) => StoreScopedReads.allStoresView = next);
  return false;
});

/// The id of the signed-in user, or null. Providers that hold user- or store-specific data watch it so they are
/// rebuilt empty on logout, on a 401 logout and on an account switch.
final Provider<int?> sessionUserIdProvider = Provider<int?>(
  (final Ref<int?> ref) => ref.watch(currentUserProvider)?.id,
);

final StateNotifierProvider<StoreContextNotifier, StoreContextState>
storeContextProvider =
    StateNotifierProvider<StoreContextNotifier, StoreContextState>((final ref) {
      final userId = ref.watch(sessionUserIdProvider);
      return StoreContextNotifier(
        ref.watch(storeContextServiceProvider),
        userId: userId,
        isOfflineSession: () => ref.read(authProvider.notifier).isOfflineSession,
      );
    });

/// The selected, permitted store - or null while loading / unselected / without access.
final Provider<PermittedStore?> selectedStoreProvider =
    Provider<PermittedStore?>(
      (final Ref<PermittedStore?> ref) =>
          ref.watch(storeContextProvider.select((s) => s.selected)),
    );

final Provider<int?> selectedStoreIdProvider = Provider<int?>(
  (final Ref<int?> ref) => ref.watch(selectedStoreProvider)?.id,
);

/// Feature flags for the currently selected store (defaults to Restaurant when
/// no store is selected yet so existing flows keep working).
final Provider<StoreFeatures> selectedStoreFeaturesProvider =
    Provider<StoreFeatures>(
      (final Ref<StoreFeatures> ref) =>
          ref.watch(selectedStoreProvider)?.effectiveFeatures ??
          StoreFeatures.forType(StoreType.restaurant),
    );
