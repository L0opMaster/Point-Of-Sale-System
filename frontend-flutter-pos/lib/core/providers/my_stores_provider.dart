// The stores the signed-in user may use (`GET /api/users/me/stores`), and the one they picked when a POS device has no store of
// its own (no register) and the user has several. A POS device bound to a register never asks: its store is the register's.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/permitted_store.dart';
import '../services/api_service.dart';
import '../services/store_scoped_reads.dart';
import 'auth_provider.dart';

/// The caller's stores: their memberships, or - for a one-store shop whose users have none yet - that store; an owner gets every
/// store. Re-read when the signed-in user changes.
final FutureProvider<List<PermittedStore>> myStoresProvider =
    FutureProvider<List<PermittedStore>>((final Ref ref) async {
  final int? userId = ref.watch(currentUserProvider.select((final user) => user?.id));
  if (userId == null) return const <PermittedStore>[];
  final isOffline = ref.read(authProvider.notifier).isOfflineSession;
  if (isOffline) {
    final cached = await _loadCachedStores(userId);
    if (cached != null) return cached;
  }
  try {
    final rows =
        await ref.watch(apiServiceProvider).get<List<dynamic>>('/api/users/me/stores');
    final stores = rows.map(PermittedStore.fromJson).toList(growable: false);
    unawaited(_saveCachedStores(userId, stores));
    return stores;
  } on NetworkUnavailableException {
    final cached = await _loadCachedStores(userId);
    if (cached != null) return cached;
    rethrow;
  } on ApiException catch (e) {
    if (e.statusCode == 401 && ref.read(authProvider.notifier).isOfflineSession) {
      final cached = await _loadCachedStores(userId);
      if (cached != null) return cached;
    }
    rethrow;
  }
});

Future<void> _saveCachedStores(final int userId, final List<PermittedStore> stores) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'cached_my_stores_v1_$userId',
      jsonEncode(stores.map((s) => s.toJson()).toList()),
    );
  } catch (_) {}
}

Future<List<PermittedStore>?> _loadCachedStores(final int userId) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('cached_my_stores_v1_$userId');
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! List) return null;
    return decoded.map(PermittedStore.fromJson).toList(growable: false);
  } catch (_) {
    return null;
  }
}

/// The store the user picked on this device (only used when the device has no store of its own). Remembers the last one used.
class PickedStoreNotifier extends StateNotifier<int?> {
  PickedStoreNotifier(this._userId) : super(null) {
    _restore();
  }

  final int? _userId;

  // per user: another account on the same device never inherits this one's store
  String get _key => 'last_used_store_id_${_userId ?? 0}';

  Future<void> _restore() async {
    try {
      final last = (await SharedPreferences.getInstance()).getInt(_key);
      if (mounted && state == null && last != null) {
        state = last;
        StoreScopedReads.chosenStoreId = last;
      }
    } catch (_) {
      // no storage: simply no default
    }
  }

  Future<void> pick(final int storeId) async {
    state = storeId;
    StoreScopedReads.chosenStoreId = storeId;
    try {
      await (await SharedPreferences.getInstance()).setInt(_key, storeId);
    } catch (_) {
      // a store that cannot be remembered is not an error
    }
  }

  @override
  void dispose() {
    StoreScopedReads.chosenStoreId = null;
    super.dispose();
  }
}

final StateNotifierProvider<PickedStoreNotifier, int?> pickedStoreIdProvider =
    StateNotifierProvider<PickedStoreNotifier, int?>(
        (final Ref ref) => PickedStoreNotifier(ref.watch(currentUserProvider.select((final u) => u?.id))));
