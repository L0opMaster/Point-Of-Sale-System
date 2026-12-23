import 'dart:convert';

import 'web_kv_store.dart';

/// Persistent local cache used by [OfflineDatabase] when running on Flutter Web
/// (where `sqflite` is unsupported).
///
/// Mirrors master data (`settings`, `categories`, `products`, `paymentMethods`,
/// `customers`, and `sync_metadata`) in memory for fast queries and persists JSON
/// snapshots to [WebKvStore] (browser `IndexedDB` on Web, `SharedPreferences` in
/// fallback/test environments) so catalog reads survive reloads and brief
/// offline periods.
class WebOfflineCache {
  WebOfflineCache({final WebKvStore? store})
      : _store = store ?? createPlatformWebKvStore();

  final WebKvStore _store;

  static const String _categoriesKey = 'categories';
  static const String _paymentMethodsKey = 'payment_methods';
  static const String _customersKey = 'customers';
  static const String _metadataKey = 'sync_metadata';
  static const String _offlineHeldTicketsKey = 'offline_held_tickets_v1';
  static const String _offlineHeldSeqKey = 'offline_held_ticket_seq_v1';
  static String _settingsKey(final int storeId) => 'settings_$storeId';
  static String _productsKey(final int storeId) => 'products_$storeId';
  static String _cachedServerHeldTicketsKey(final int? storeId) =>
      'cached_server_held_tickets_${storeId ?? 'all'}';

  final Map<int, Map<String, dynamic>> _settingsByStore =
      <int, Map<String, dynamic>>{};
  final Map<int, List<Map<String, dynamic>>> _productsByStore =
      <int, List<Map<String, dynamic>>>{};
  List<Map<String, dynamic>>? _categories;
  List<Map<String, dynamic>>? _paymentMethods;
  List<Map<String, dynamic>>? _customers;
  Map<String, String>? _metadata;

  Future<void> replaceBootstrapSnapshot({
    required final int storeId,
    required final Map<String, dynamic>? settingsJson,
    required final List<Map<String, dynamic>> categoriesJson,
    required final List<Map<String, dynamic>> productsJson,
    required final List<Map<String, dynamic>> paymentMethodsJson,
    required final List<Map<String, dynamic>> customersJson,
    required final String generatedAt,
  }) async {
    if (settingsJson != null) {
      final Map<String, dynamic> copy = Map<String, dynamic>.from(settingsJson);
      _settingsByStore[storeId] = copy;
      await _store.write(_settingsKey(storeId), jsonEncode(copy));
    }

    final List<Map<String, dynamic>> activeCategories = categoriesJson
        .where((c) => (c['active'] as bool? ?? true))
        .map((c) => <String, dynamic>{
              'id': (c['id'] as num).toInt(),
              'nameEn': c['nameEn']?.toString() ?? '',
              'nameKm': c['nameKm']?.toString(),
              'active': true,
            })
        .toList()
      ..sort(_compareNameEn);
    _categories = activeCategories;
    await _store.write(_categoriesKey, jsonEncode(activeCategories));

    final List<Map<String, dynamic>> storedProducts = productsJson
        .map((p) => Map<String, dynamic>.from(p))
        .toList()
      ..sort(_compareProduct);
    _productsByStore[storeId] = storedProducts;
    await _store.write(_productsKey(storeId), jsonEncode(storedProducts));

    if (paymentMethodsJson.isNotEmpty) {
      final List<Map<String, dynamic>> activeMethods = paymentMethodsJson
          .where((m) => (m['active'] as bool? ?? true))
          .map((m) => <String, dynamic>{
                'id': (m['id'] as num).toInt(),
                'code': m['code']?.toString() ?? '',
                'name': m['name']?.toString() ?? '',
                'cash': m['cash'] as bool? ?? m['isCash'] as bool? ?? false,
                'active': true,
              })
          .toList()
        ..sort((a, b) => ((a['id'] as num).toInt()).compareTo((b['id'] as num).toInt()));
      _paymentMethods = activeMethods;
      await _store.write(_paymentMethodsKey, jsonEncode(activeMethods));
    }

    if (customersJson.isNotEmpty) {
      final List<Map<String, dynamic>> storedCustomers = customersJson
          .map((c) => Map<String, dynamic>.from(c))
          .toList()
        ..sort((a, b) => _customerDisplay(a).compareTo(_customerDisplay(b)));
      _customers = storedCustomers;
      await _store.write(_customersKey, jsonEncode(storedCustomers));
    }

    final Map<String, String> meta = await _loadMetadata();
    meta['last_bootstrap_at_$storeId'] = generatedAt;
    meta['last_bootstrap_store_id'] = storeId.toString();
    _metadata = meta;
    await _store.write(_metadataKey, jsonEncode(meta));
  }

  Future<List<Map<String, dynamic>>> queryCachedProducts({
    required final int storeId,
    final String? query,
    final int? categoryId,
    final int? limit,
    final int? offset,
  }) async {
    final List<Map<String, dynamic>> all = await _loadProducts(storeId);
    final String trimmed = query?.trim().toLowerCase() ?? '';
    Iterable<Map<String, dynamic>> filtered = all;
    if (categoryId != null) {
      filtered = filtered.where(
        (p) => (p['categoryId'] as num?)?.toInt() == categoryId,
      );
    }
    if (trimmed.isNotEmpty) {
      filtered = filtered.where((p) {
        final String nameEn = (p['nameEn']?.toString() ?? '').toLowerCase();
        final String nameKm = (p['nameKm']?.toString() ?? '').toLowerCase();
        final String sku = (p['sku']?.toString() ?? '').toLowerCase();
        final String barcode = (p['barcode']?.toString() ?? '').toLowerCase();
        return nameEn.contains(trimmed) ||
            nameKm.contains(trimmed) ||
            sku.contains(trimmed) ||
            barcode.contains(trimmed);
      });
    }
    List<Map<String, dynamic>> rows =
        filtered.map((p) => Map<String, dynamic>.from(p)).toList();
    final int start = (offset ?? 0).clamp(0, rows.length);
    if (limit != null) {
      final int end = (start + limit).clamp(start, rows.length);
      rows = rows.sublist(start, end);
    } else if (start > 0) {
      rows = rows.sublist(start);
    }
    return rows;
  }

  Future<Map<String, dynamic>?> findCachedProductByBarcode({
    required final int storeId,
    required final String barcode,
  }) async {
    final String norm = barcode.trim().toLowerCase();
    if (norm.isEmpty) return null;
    final List<Map<String, dynamic>> all = await _loadProducts(storeId);
    for (final Map<String, dynamic> p in all) {
      if ((p['barcode']?.toString() ?? '').trim().toLowerCase() == norm) {
        return Map<String, dynamic>.from(p);
      }
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> queryCachedCategories() async {
    final List<Map<String, dynamic>>? cached = _categories;
    if (cached != null) {
      return cached.map((e) => Map<String, dynamic>.from(e)).toList();
    }
    final List<Map<String, dynamic>> loaded = await _readMapList(_categoriesKey);
    _categories = loaded;
    return loaded.map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<List<Map<String, dynamic>>> queryCachedPaymentMethods() async {
    final List<Map<String, dynamic>>? cached = _paymentMethods;
    if (cached != null) {
      return cached.map((e) => Map<String, dynamic>.from(e)).toList();
    }
    final List<Map<String, dynamic>> loaded =
        await _readMapList(_paymentMethodsKey);
    _paymentMethods = loaded;
    return loaded.map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<List<Map<String, dynamic>>> queryCachedCustomers({
    final String? query,
  }) async {
    List<Map<String, dynamic>>? all = _customers;
    if (all == null) {
      all = await _readMapList(_customersKey);
      _customers = all;
    }
    final String trimmed = query?.trim().toLowerCase() ?? '';
    if (trimmed.isEmpty) {
      return all.take(200).map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return all
        .where((c) {
          final String name = _customerDisplay(c);
          final String phone = (c['phone']?.toString() ?? '').toLowerCase();
          final String code = (c['code']?.toString() ?? '').toLowerCase();
          return name.contains(trimmed) ||
              phone.contains(trimmed) ||
              code.contains(trimmed);
        })
        .take(100)
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<Map<String, dynamic>?> getCachedSettings(final int storeId) async {
    final Map<int, Map<String, dynamic>> mem = _settingsByStore;
    if (mem.containsKey(storeId)) {
      return Map<String, dynamic>.from(mem[storeId]!);
    }
    try {
      final String? raw = await _store.read(_settingsKey(storeId));
      if (raw == null || raw.isEmpty) return null;
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final Map<String, dynamic> map = Map<String, dynamic>.from(decoded);
      _settingsByStore[storeId] = map;
      return Map<String, dynamic>.from(map);
    } catch (_) {
      return null;
    }
  }

  Future<String?> getMetadata(final String key) async {
    final Map<String, String> meta = await _loadMetadata();
    return meta[key];
  }

  Future<void> setMetadata(final String key, final String value) async {
    final Map<String, String> meta = await _loadMetadata();
    meta[key] = value;
    _metadata = meta;
    await _store.write(_metadataKey, jsonEncode(meta));
  }

  Future<void> upsertCachedProduct({
    required final int storeId,
    required final Map<String, dynamic> productJson,
  }) async {
    final int? id = (productJson['id'] as num?)?.toInt();
    if (id == null) return;
    final List<Map<String, dynamic>> current = await _loadProducts(storeId);
    final List<Map<String, dynamic>> updated = current
        .where((p) => (p['id'] as num?)?.toInt() != id)
        .map((p) => Map<String, dynamic>.from(p))
        .toList();
    if (productJson['active'] as bool? ?? true) {
      updated.add(Map<String, dynamic>.from(productJson));
    }
    updated.sort(_compareProduct);
    _productsByStore[storeId] = updated;
    await _store.write(_productsKey(storeId), jsonEncode(updated));
  }

  Future<void> deleteCachedProduct({
    required final int storeId,
    required final int productId,
  }) async {
    final List<Map<String, dynamic>> current = await _loadProducts(storeId);
    final List<Map<String, dynamic>> updated = current
        .where((p) => (p['id'] as num?)?.toInt() != productId)
        .map((p) => Map<String, dynamic>.from(p))
        .toList();
    _productsByStore[storeId] = updated;
    await _store.write(_productsKey(storeId), jsonEncode(updated));
  }

  Future<void> upsertCachedCustomer(final Map<String, dynamic> customerJson) async {
    final int? id = (customerJson['id'] as num?)?.toInt();
    if (id == null) return;
    final List<Map<String, dynamic>> current =
        _customers ?? await _readMapList(_customersKey);
    final List<Map<String, dynamic>> updated = current
        .where((c) => (c['id'] as num?)?.toInt() != id)
        .map((c) => Map<String, dynamic>.from(c))
        .toList()
      ..add(Map<String, dynamic>.from(customerJson))
      ..sort((a, b) => _customerDisplay(a).compareTo(_customerDisplay(b)));
    _customers = updated;
    await _store.write(_customersKey, jsonEncode(updated));
  }

  Future<void> deleteCachedCustomer(final int customerId) async {
    final List<Map<String, dynamic>> current =
        _customers ?? await _readMapList(_customersKey);
    final List<Map<String, dynamic>> updated = current
        .where((c) => (c['id'] as num?)?.toInt() != customerId)
        .map((c) => Map<String, dynamic>.from(c))
        .toList();
    _customers = updated;
    await _store.write(_customersKey, jsonEncode(updated));
  }

  Future<List<Map<String, dynamic>>> listHeldTickets({final int? storeId}) async {
    final rows = await _readMapList(_offlineHeldTicketsKey);
    final filtered = storeId == null
        ? rows
        : rows.where((r) => (r['storeId'] as num?)?.toInt() == storeId);
    final list = filtered.map((e) => Map<String, dynamic>.from(e)).toList()
      ..sort((a, b) => (b['updatedAt']?.toString() ?? '')
          .compareTo(a['updatedAt']?.toString() ?? ''));
    return list;
  }

  Future<Map<String, dynamic>> upsertHeldTicket(
      final Map<String, dynamic> ticketData) async {
    final rows = await _readMapList(_offlineHeldTicketsKey);
    final rawId = ticketData['id']?.toString();
    final parsedInt = rawId != null ? int.tryParse(rawId) : null;
    final int numericId;
    if (parsedInt != null && parsedInt < 0) {
      numericId = parsedInt;
    } else {
      final meta = await _loadMetadata();
      final next = (int.tryParse(meta[_offlineHeldSeqKey] ?? '') ?? 0) + 1;
      meta[_offlineHeldSeqKey] = next.toString();
      await _store.write(_metadataKey, jsonEncode(meta));
      numericId = -next;
    }
    final localId = numericId.toString();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final copy = Map<String, dynamic>.from(ticketData)
      ..['id'] = numericId
      ..['localId'] = localId
      ..['localOnly'] = true
      ..['updatedAt'] = nowIso;
    final updated = rows
        .where((r) => r['localId']?.toString() != localId && r['id']?.toString() != localId)
        .map((e) => Map<String, dynamic>.from(e))
        .toList()
      ..insert(0, copy);
    await _store.write(_offlineHeldTicketsKey, jsonEncode(updated));
    return copy;
  }

  Future<Map<String, dynamic>?> releaseLocalInProgressTicket(
      final String ticketId) async {
    final rows = await _readMapList(_offlineHeldTicketsKey);
    final idx = rows.indexWhere(
        (r) => r['localId']?.toString() == ticketId || r['id']?.toString() == ticketId);
    if (idx < 0) return null;
    final updatedRow = Map<String, dynamic>.from(rows[idx])
      ..['status'] = 'open'
      ..['updatedAt'] = DateTime.now().toUtc().toIso8601String();
    rows[idx] = updatedRow;
    await _store.write(_offlineHeldTicketsKey, jsonEncode(rows));
    return updatedRow;
  }

  Future<void> deleteHeldTicket(final String localId) async {
    final rows = await _readMapList(_offlineHeldTicketsKey);
    final updated = rows
        .where((r) => r['localId']?.toString() != localId && r['id']?.toString() != localId)
        .toList();
    await _store.write(_offlineHeldTicketsKey, jsonEncode(updated));
  }

  Future<List<Map<String, dynamic>>> getCachedServerHeldTickets({
    final int? storeId,
  }) async {
    final rows = await _readMapList(_cachedServerHeldTicketsKey(storeId));
    return rows
        .where((r) =>
            (r['status']?.toString() ?? '').toLowerCase() != 'in_progress')
        .map((e) => Map<String, dynamic>.from(e)..['cachedSnapshot'] = true)
        .toList();
  }

  Future<void> replaceCachedServerHeldTickets(
    final List<Map<String, dynamic>> tickets, {
    final int? storeId,
  }) async {
    final sanitized = tickets
        .where((r) =>
            (r['status']?.toString() ?? '').toLowerCase() != 'in_progress')
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    await _store.write(
        _cachedServerHeldTicketsKey(storeId), jsonEncode(sanitized));
  }

  Future<void> clear() async {
    _settingsByStore.clear();
    _productsByStore.clear();
    _categories = null;
    _paymentMethods = null;
    _customers = null;
    _metadata = null;
    await _store.clear();
  }

  Future<List<Map<String, dynamic>>> _loadProducts(final int storeId) async {
    final List<Map<String, dynamic>>? cached = _productsByStore[storeId];
    if (cached != null) return cached;
    final List<Map<String, dynamic>> loaded =
        await _readMapList(_productsKey(storeId));
    _productsByStore[storeId] = loaded;
    return loaded;
  }

  Future<Map<String, String>> _loadMetadata() async {
    final Map<String, String>? cached = _metadata;
    if (cached != null) return cached;
    try {
      final String? raw = await _store.read(_metadataKey);
      if (raw == null || raw.isEmpty) {
        return _metadata = <String, String>{};
      }
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return _metadata = decoded.map(
          (k, v) => MapEntry<String, String>(k.toString(), v.toString()),
        );
      }
    } catch (_) {}
    return _metadata = <String, String>{};
  }

  Future<List<Map<String, dynamic>>> _readMapList(final String key) async {
    try {
      final String? raw = await _store.read(key);
      if (raw == null || raw.isEmpty) return const <Map<String, dynamic>>[];
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return const <Map<String, dynamic>>[];
      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  static int _compareNameEn(
    final Map<String, dynamic> a,
    final Map<String, dynamic> b,
  ) {
    final int cmp = (a['nameEn']?.toString() ?? '')
        .toLowerCase()
        .compareTo((b['nameEn']?.toString() ?? '').toLowerCase());
    if (cmp != 0) return cmp;
    return ((a['id'] as num?)?.toInt() ?? 0)
        .compareTo((b['id'] as num?)?.toInt() ?? 0);
  }

  static int _compareProduct(
    final Map<String, dynamic> a,
    final Map<String, dynamic> b,
  ) =>
      _compareNameEn(a, b);

  static String _customerDisplay(final Map<String, dynamic> c) =>
      (c['displayName']?.toString() ?? c['nameEn']?.toString() ?? '')
          .toLowerCase();
}
