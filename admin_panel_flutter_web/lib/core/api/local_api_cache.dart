import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Client-side two-tier cache for Admin Web `GET /api/...` reads:
///
/// 1. Bounded in-memory LRU+TTL map for sub-millisecond reuse when switching tabs/routes.
/// 2. Bounded `SharedPreferences` (`localStorage` on Flutter Web) persistence for master data
///    and offline stale fallback across page reloads.
///
/// Cache keys are scoped to the authenticated user (`u<userId>`) and cleared on logout/401
/// or explicit platform cache clear. Mutations (`POST`/`PUT`/`PATCH`/`DELETE`) automatically
/// invalidate matching and dependent API prefixes so edits show up immediately.
class LocalApiCache {
  LocalApiCache({
    this.maxMemoryEntries = 120,
    this.maxPersistedEntries = 40,
    this.maxPersistedPayloadBytes = 180 * 1024,
    this.persistToPrefs = true,
    final DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const String _storagePrefix = 'admin_api_cache_v1:';
  static const String skipCacheExtraKey = 'skipLocalCache';

  final int maxMemoryEntries;
  final int maxPersistedEntries;
  final int maxPersistedPayloadBytes;
  final bool persistToPrefs;
  final DateTime Function() _now;

  final Map<String, _CacheEntry> _memory = <String, _CacheEntry>{};
  String _scope = 'anon';

  static const Set<String> _excludedPrefixes = <String>{
    '/api/auth/',
    '/api/platform/cache',
    '/api/platform/rate-limits',
    '/api/audit-logs',
    '/api/platform/audit-logs',
  };

  static const List<String> _masterDataPrefixes = <String>[
    '/api/stores',
    '/api/users/me/stores',
    '/api/categories',
    '/api/units',
    '/api/modifiers',
    '/api/discounts',
    '/api/settings/',
    '/api/roles',
    '/api/permissions',
    '/api/suppliers',
    '/api/positions',
    '/api/departments',
    '/api/platform/modules',
  ];

  static const Map<String, List<String>> _crossInvalidations = <String, List<String>>{
    '/api/roles': <String>['/api/users', '/api/permissions'],
    '/api/users': <String>['/api/roles', '/api/employees'],
    '/api/employees': <String>['/api/users'],
    '/api/stores': <String>['/api/users/me/stores', '/api/registers', '/api/devices', '/api/settings/'],
    '/api/registers': <String>['/api/stores', '/api/devices'],
    '/api/devices': <String>['/api/registers'],
    '/api/categories': <String>['/api/products'],
    '/api/units': <String>['/api/products'],
    '/api/modifiers': <String>['/api/products'],
    '/api/products': <String>['/api/categories', '/api/inventory', '/api/reports'],
    '/api/inventory': <String>['/api/products', '/api/reports'],
    '/api/purchase-orders': <String>['/api/inventory', '/api/reports', '/api/finance', '/api/suppliers'],
    '/api/goods-receipts': <String>['/api/inventory', '/api/purchase-orders', '/api/reports', '/api/finance'],
    '/api/suppliers': <String>['/api/purchase-orders', '/api/finance'],
    '/api/expenses': <String>['/api/reports', '/api/finance'],
    '/api/other-incomes': <String>['/api/reports', '/api/finance'],
    '/api/shifts': <String>['/api/reports', '/api/pos'],
    '/api/pos': <String>['/api/reports', '/api/shifts', '/api/inventory', '/api/tables'],
    '/api/settings': <String>['/api/platform', '/api/reports', '/api/stores'],
    '/api/platform': <String>['/api/settings'],
    '/api/customers': <String>['/api/rewards'],
  };

  /// Scopes all subsequent cache keys to [userId]. Switching to another non-null user clears
  /// in-memory entries from the previous identity.
  void setScope(final int? userId) {
    final String next = userId == null ? 'anon' : 'u$userId';
    if (next != _scope) {
      _memory.clear();
      _scope = next;
    }
  }

  bool isCacheable(final RequestOptions options) {
    if (options.method.toUpperCase() != 'GET') return false;
    if (options.responseType != ResponseType.json) return false;
    if (options.extra[skipCacheExtraKey] == true) return false;
    final Object? cc = options.headers['Cache-Control'] ?? options.headers['cache-control'];
    if (cc is String && cc.toLowerCase().contains('no-cache')) return false;
    final String path = _normalizePath(options.path);
    for (final String prefix in _excludedPrefixes) {
      if (path.startsWith(prefix)) return false;
    }
    return path.startsWith('/api/');
  }

  Duration ttlForPath(final String path) {
    final String normalized = _normalizePath(path);
    for (final String prefix in _masterDataPrefixes) {
      if (normalized.startsWith(prefix)) {
        return const Duration(seconds: 180);
      }
    }
    return const Duration(seconds: 30);
  }

  @visibleForTesting
  String buildCacheKey(final String path, final Map<String, dynamic> queryParameters) {
    final String normPath = _normalizePath(path);
    final List<String> entries = <String>[];
    final List<String> sortedKeys = queryParameters.keys.toList()..sort();
    for (final String key in sortedKeys) {
      final Object? val = queryParameters[key];
      if (val != null) {
        entries.add('$key=${Uri.encodeQueryComponent(val.toString())}');
      }
    }
    final String qs = entries.isEmpty ? '' : '?${entries.join('&')}';
    return '$_scope|$normPath$qs';
  }

  Future<CachedApiHit?> read(final RequestOptions options, {final bool allowStale = false}) async {
    if (!isCacheable(options)) return null;
    final String key = buildCacheKey(options.path, options.queryParameters);
    final DateTime now = _now().toUtc();

    final _CacheEntry? mem = _memory[key];
    if (mem != null) {
      final bool fresh = !now.isAfter(mem.expiresAt);
      if (fresh || allowStale) {
        // Refresh LRU position on read.
        _memory.remove(key);
        _memory[key] = mem;
        return CachedApiHit(data: _deepCloneJson(mem.data), isStale: !fresh);
      }
    }

    final _CacheEntry? persisted = persistToPrefs ? await _readPersisted(key) : null;
    if (persisted == null) return null;
    _putMemory(key, persisted);
    final bool fresh = !now.isAfter(persisted.expiresAt);
    if (!fresh && !allowStale) return null;
    return CachedApiHit(data: _deepCloneJson(persisted.data), isStale: !fresh);
  }

  Future<void> write(final RequestOptions options, final Object? data) async {
    if (!isCacheable(options)) return;
    if (data is! Map && data is! List) return;
    final String path = _normalizePath(options.path);
    final String key = buildCacheKey(path, options.queryParameters);
    final DateTime now = _now().toUtc();
    final _CacheEntry entry = _CacheEntry(
      path: path,
      data: _deepCloneJson(data),
      storedAt: now,
      expiresAt: now.add(ttlForPath(path)),
    );
    _putMemory(key, entry);
    if (persistToPrefs) {
      await _writePersisted(key, entry);
    }
  }

  Future<void> invalidateForMutation(final String rawPath) async {
    final String normPath = _normalizePath(rawPath);
    if (!normPath.startsWith('/api/')) return;
    final Set<String> prefixes = <String>{_resourceRoot(normPath)};
    for (final MapEntry<String, List<String>> e in _crossInvalidations.entries) {
      if (normPath.startsWith(e.key)) {
        prefixes.add(e.key);
        prefixes.addAll(e.value);
      }
    }

    _memory.removeWhere((final String _, final _CacheEntry entry) {
      for (final String p in prefixes) {
        if (entry.path.startsWith(p)) return true;
      }
      return false;
    });

    if (!persistToPrefs) return;

    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String scopeKeyPrefix = '$_storagePrefix$_scope|';
      final List<String> toRemove = <String>[];
      for (final String k in prefs.getKeys()) {
        if (!k.startsWith(scopeKeyPrefix)) continue;
        final String keyRest = k.substring(_storagePrefix.length);
        final int sep = keyRest.indexOf('|');
        if (sep < 0) continue;
        final String pathPart = keyRest.substring(sep + 1).split('?').first;
        for (final String p in prefixes) {
          if (pathPart.startsWith(p)) {
            toRemove.add(k);
            break;
          }
        }
      }
      for (final String k in toRemove) {
        await prefs.remove(k);
      }
    } catch (_) {}
  }

  Future<void> clear() async {
    _memory.clear();
    if (!persistToPrefs) return;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final List<String> keys = prefs.getKeys().where((k) => k.startsWith(_storagePrefix)).toList();
      for (final String k in keys) {
        await prefs.remove(k);
      }
    } catch (_) {}
  }

  void _putMemory(final String key, final _CacheEntry entry) {
    _memory.remove(key);
    _memory[key] = entry;
    while (_memory.length > maxMemoryEntries) {
      _memory.remove(_memory.keys.first);
    }
  }

  Future<_CacheEntry?> _readPersisted(final String key) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString('$_storagePrefix$key');
      if (raw == null || raw.isEmpty) return null;
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final DateTime? storedAt = DateTime.tryParse(decoded['storedAt']?.toString() ?? '');
      final DateTime? expiresAt = DateTime.tryParse(decoded['expiresAt']?.toString() ?? '');
      final String? path = decoded['path']?.toString();
      if (storedAt == null || expiresAt == null || path == null) return null;
      return _CacheEntry(
        path: path,
        data: decoded['data'],
        storedAt: storedAt.toUtc(),
        expiresAt: expiresAt.toUtc(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _writePersisted(final String key, final _CacheEntry entry) async {
    try {
      final String encoded = jsonEncode(<String, dynamic>{
        'path': entry.path,
        'storedAt': entry.storedAt.toIso8601String(),
        'expiresAt': entry.expiresAt.toIso8601String(),
        'data': entry.data,
      });
      if (encoded.length > maxPersistedPayloadBytes) return;

      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String fullKey = '$_storagePrefix$key';
      await prefs.setString(fullKey, encoded);

      final List<String> allCacheKeys = prefs.getKeys().where((k) => k.startsWith(_storagePrefix)).toList();
      if (allCacheKeys.length > maxPersistedEntries) {
        final List<({String key, DateTime storedAt})> dated = <({String key, DateTime storedAt})>[];
        for (final String k in allCacheKeys) {
          DateTime ts = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
          try {
            final String? raw = prefs.getString(k);
            if (raw != null) {
              final Object? parsed = jsonDecode(raw);
              if (parsed is Map && parsed['storedAt'] != null) {
                ts = DateTime.tryParse(parsed['storedAt'].toString())?.toUtc() ?? ts;
              }
            }
          } catch (_) {}
          dated.add((key: k, storedAt: ts));
        }
        dated.sort((a, b) => a.storedAt.compareTo(b.storedAt));
        final int excess = dated.length - maxPersistedEntries;
        for (int i = 0; i < excess; i++) {
          if (dated[i].key != fullKey) {
            await prefs.remove(dated[i].key);
          }
        }
      }
    } catch (_) {}
  }

  static String _normalizePath(final String rawPath) {
    final Uri? parsed = Uri.tryParse(rawPath);
    return parsed != null && parsed.path.isNotEmpty ? parsed.path : rawPath;
  }

  static String _resourceRoot(final String normalizedPath) {
    final List<String> parts = normalizedPath.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.length >= 2 && parts[0] == 'api') {
      return '/${parts[0]}/${parts[1]}';
    }
    return normalizedPath;
  }

  static Object? _deepCloneJson(final Object? value) {
    if (value == null || value is num || value is bool || value is String) return value;
    if (value is List) return value.map(_deepCloneJson).toList();
    if (value is Map) {
      return value.map((k, v) => MapEntry<String, dynamic>(k.toString(), _deepCloneJson(v)));
    }
    return jsonDecode(jsonEncode(value));
  }
}

class CachedApiHit {
  const CachedApiHit({required this.data, required this.isStale});

  final Object? data;
  final bool isStale;
}

class _CacheEntry {
  const _CacheEntry({
    required this.path,
    required this.data,
    required this.storedAt,
    required this.expiresAt,
  });

  final String path;
  final Object? data;
  final DateTime storedAt;
  final DateTime expiresAt;
}

/// Dio interceptor wiring [LocalApiCache] transparently onto Admin Web requests:
/// - **Network-first while online**: every `GET` reads the latest server state
///   (so edits made from POS terminals or other admins appear immediately)
///   and refreshes the local two-tier cache (`memory` + `SharedPreferences`).
/// - **Mutation invalidation**: `POST`/`PUT`/`PATCH`/`DELETE` responses
///   evict matching and dependent entries so deleted/edited records are purged.
/// - **Offline / gateway fallback**: when the network or backend is unreachable
///   (timeouts, connection errors, 502–504), serves the cached `GET` snapshot
///   marked with `x-local-cache: STALE`.
class LocalReadCacheInterceptor extends Interceptor {
  LocalReadCacheInterceptor(this._cache);

  final LocalApiCache _cache;

  @override
  Future<void> onRequest(final RequestOptions options, final RequestInterceptorHandler handler) async {
    handler.next(options);
  }

  @override
  Future<void> onResponse(final Response<dynamic> response, final ResponseInterceptorHandler handler) async {
    final RequestOptions options = response.requestOptions;
    final String method = options.method.toUpperCase();
    if (method == 'GET') {
      final int code = response.statusCode ?? 0;
      if (code >= 200 && code < 300) {
        await _cache.write(options, response.data);
      }
    } else if (method == 'POST' || method == 'PUT' || method == 'PATCH' || method == 'DELETE') {
      await _cache.invalidateForMutation(options.path);
    }
    handler.next(response);
  }

  @override
  Future<void> onError(final DioException err, final ErrorInterceptorHandler handler) async {
    final RequestOptions options = err.requestOptions;
    final int? status = err.response?.statusCode;
    final bool isTransientOffline = err.type == DioExceptionType.connectionTimeout ||
        err.type == DioExceptionType.sendTimeout ||
        err.type == DioExceptionType.receiveTimeout ||
        err.type == DioExceptionType.connectionError ||
        status == 502 ||
        status == 503 ||
        status == 504;
    if (isTransientOffline && _cache.isCacheable(options)) {
      final CachedApiHit? stale = await _cache.read(options, allowStale: true);
      if (stale != null) {
        handler.resolve(
          Response<dynamic>(
            requestOptions: options,
            statusCode: 200,
            data: stale.data,
            headers: Headers.fromMap(<String, List<String>>{
              'x-local-cache': <String>['STALE'],
            }),
          ),
        );
        return;
      }
    }
    handler.next(err);
  }
}
