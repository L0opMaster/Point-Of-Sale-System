import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/permitted_store.dart';
import 'api_service.dart';

/// Where the signed-in user's permitted stores come from.
///
/// The ONLY source is `GET /api/users/me/stores` (active memberships of the
/// caller, resolved by the server from the token). `GET /api/stores` lists every
/// store and says nothing about what this user may use, so it is never a
/// fallback for this.
abstract class StoreContextService {
  Future<List<PermittedStore>> fetchMyStores();
}

class ApiStoreContextService implements StoreContextService {
  ApiStoreContextService(this._api);

  final ApiService _api;

  @override
  Future<List<PermittedStore>> fetchMyStores() async {
    final rows = await _api.get<List<dynamic>>('/api/users/me/stores');
    return rows.map(PermittedStore.fromJson).toList(growable: false);
  }
}

final Provider<StoreContextService> storeContextServiceProvider =
    Provider<StoreContextService>(
      (final Ref<StoreContextService> ref) =>
          ApiStoreContextService(ref.watch(apiServiceProvider)),
    );
