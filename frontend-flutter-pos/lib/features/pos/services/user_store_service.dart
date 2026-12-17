// Which store(s) a user account works in: user-to-store memberships (`user_stores`).
//   GET    /api/stores                      every store (for the picker)
//   GET    /api/users/{id}/stores           a user's memberships (active and revoked; PERM_USERS_STORES_MANAGE)
//   PUT    /api/users/{id}/stores/{storeId} grant
//   DELETE /api/users/{id}/stores/{storeId} revoke
// Top Management (the server's `allStoresAccess` flag AND USERS_STORES_MANAGE) picks one store for an account, or ALL of them ([kAllStores]);
// nobody else reaches this service's writes (the server refuses them). No role name decides anything here.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/store_admin_service.dart';
import '../../../core/utils/bounded_concurrency.dart';

/// The picker value that means "every store".
const int kAllStores = -1;

class UserStoreService {
  UserStoreService(this._api);

  final ApiService _api;

  Future<List<StoreRecord>> listStores() async {
    final json = await _api.get<List<dynamic>>('/api/stores');
    return json.map((e) => StoreRecord.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// The user's ACTIVE store ids (revoked memberships are listed by the server too and ignored here).
  Future<Set<int>> activeStoreIds(final int userId) async {
    final rows = await _api.get<List<dynamic>>('/api/users/$userId/stores');
    return {
      for (final row in rows.cast<Map<String, dynamic>>())
        if (row['active'] == true) (row['storeId'] as num).toInt(),
    };
  }

  /// [activeStoreIds] for many users, a few at a time. A user whose call failed (e.g. 403 without USERS_STORES_MANAGE) is left out.
  Future<Map<int, Set<int>>> activeStoreIdsFor(final Iterable<int> userIds) async {
    final results = await mapBounded<int, Set<int>>(userIds.toSet().toList(), activeStoreIds, concurrency: 4);
    return {for (final r in results) if (r.error == null && r.value != null) r.item: r.value!};
  }

  /// Makes the user's active memberships exactly [selection] ([kAllStores] or one store id): grants what is missing and
  /// revokes what is extra.
  Future<void> assign(final int userId, final int selection, final List<StoreRecord> stores) async {
    final wanted = selection == kAllStores ? stores.map((s) => s.id).toSet() : <int>{selection};
    final current = await activeStoreIds(userId);
    for (final id in wanted.difference(current)) {
      await _api.put<Map<String, dynamic>>('/api/users/$userId/stores/$id');
    }
    for (final id in current.difference(wanted)) {
      await _api.delete<void>('/api/users/$userId/stores/$id');
    }
  }

  /// What a set of active store ids is as a picker value: every store (when there is more than one) = [kAllStores], exactly one
  /// store = its id, anything else = null (nothing sensible to preselect).
  static int? selectionFrom(final Set<int> active, final List<StoreRecord> stores) {
    if (active.isEmpty) return null;
    if (stores.length > 1 && stores.every((s) => active.contains(s.id))) return kAllStores;
    return active.length == 1 ? active.single : null;
  }

  /// The badge text: "All stores", the store name(s), or null for no store.
  static String? label(final Set<int> active, final List<StoreRecord> stores, final String allStoresLabel) {
    if (active.isEmpty) return null;
    if (stores.length > 1 && stores.every((s) => active.contains(s.id))) return allStoresLabel;
    final names = [for (final s in stores) if (active.contains(s.id)) s.name];
    return names.isEmpty ? null : names.join(', ');
  }
}

final Provider<UserStoreService> userStoreServiceProvider =
    Provider<UserStoreService>((final Ref ref) => UserStoreService(ref.watch(apiServiceProvider)));
