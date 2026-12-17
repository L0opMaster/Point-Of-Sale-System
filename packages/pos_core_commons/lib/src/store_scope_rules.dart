/// Which READ requests carry the store the app is working in (`storeId`), so each screen shows - and the server authorizes - that store.
///
/// Each app lists its own store-scoped endpoints ([lists], [reports]) and keeps its own state (the device's store, the picked one, top
/// management's switcher); the decision of what to add is made here, the same way in every app. It is a request, never proof: the backend
/// checks the store again. Nothing is guessed: with no store known, nothing is added and the server falls back to the caller's own store.
class StoreScopeRules {
  const StoreScopeRules({required this.lists, required this.reports, this.alsoCombinable = const <String>{}});

  /// Store-scoped lists (receipts, shifts, tables, purchasing ...): they always follow the selected store.
  final Set<String> lists;

  /// Store-scoped reports: they follow the selected store, or every store together in "All stores".
  final Set<String> reports;

  /// Lists that may also be read for every store together (besides the reports and the finance summaries).
  final Set<String> alsoCombinable;

  static String _path(String path) => path.split('?').first;

  /// True for a GET of one of the store-scoped lists / reports.
  bool appliesTo(String method, String path) {
    if (method.toUpperCase() != 'GET') return false;
    final p = _path(path);
    return lists.contains(p) || reports.contains(p);
  }

  /// The reads that can be shown for every store together: the store-scoped reports, the finance summaries and [alsoCombinable].
  bool isCombinable(String path) {
    final p = _path(path);
    return reports.contains(p) ||
        p.startsWith('/api/finance/') ||
        p.endsWith('/summary') ||
        p == '/api/shifts/z-report/history' ||
        alsoCombinable.contains(p);
  }

  static bool _isTruthy(final Object? value) =>
      value == true || (value is String && value.trim().toLowerCase() == 'true');

  static bool _hasNonNull(final Map<String, dynamic> map, final String key) =>
      map.containsKey(key) && map[key] != null;

  /// The `storeId` to add to a request, or null to add none: when no store is known, the request is not store-scoped, the caller chose
  /// already (`storeId` in the query or the path, or an explicit `allStores=true` read - adding a store would make the server refuse both
  /// at once), or it is an "All stores" read of a combinable path.
  int? storeIdToAdd({
    required String method,
    required String path,
    required Map<String, dynamic> queryParameters,
    required int? storeId,
    bool allStoresView = false,
  }) {
    if (storeId == null || !appliesTo(method, path)) return null;
    final Map<String, String> pathQuery =
        Uri.tryParse(path)?.queryParameters ?? const <String, String>{};
    if (_isTruthy(queryParameters['allStores']) ||
        _isTruthy(pathQuery['allStores'])) {
      return null;
    }
    if (allStoresView && isCombinable(path)) return null;
    if (_hasNonNull(queryParameters, 'storeId') ||
        (pathQuery['storeId']?.isNotEmpty ?? false)) {
      return null;
    }
    return storeId;
  }
}
