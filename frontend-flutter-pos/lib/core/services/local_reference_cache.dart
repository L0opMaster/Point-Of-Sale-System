import 'dart:convert';

import 'package:dio/dio.dart';

/// Bounded in-memory TTL + mutation-invalidating cache for POS low-churn
/// reference reads (`/api/categories`, `/api/units`, `/api/stores`,
/// `/api/settings/*`), avoiding redundant roundtrips across screen switches
/// while keeping live stock, sales, shifts, and held tickets strictly network-fresh.
class LocalReferenceCache {
  LocalReferenceCache({
    this.ttl = const Duration(seconds: 60),
    this.maxEntries = 64,
    final DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const String skipExtraKey = 'skipLocalCache';

  final Duration ttl;
  final int maxEntries;
  final DateTime Function() _now;
  final Map<String, _RefEntry> _entries = <String, _RefEntry>{};

  static const List<String> _cacheablePrefixes = <String>[
    '/api/categories',
    '/api/units',
    '/api/stores',
    '/api/settings/payment-methods',
    '/api/settings/general',
    '/api/settings/business',
    '/api/settings/company-profile',
    '/api/settings/tax',
    '/api/settings/currencies',
    '/api/settings/stores/',
  ];

  static bool isCacheable(final RequestOptions options) {
    if (options.method.toUpperCase() != 'GET') return false;
    if (options.responseType != ResponseType.json) return false;
    if (options.extra[skipExtraKey] == true) return false;
    final String path = _normalizePath(options.path);
    for (final String p in _cacheablePrefixes) {
      if (path.startsWith(p)) return true;
    }
    return false;
  }

  Object? read(final RequestOptions options, {final bool allowStale = false}) {
    if (!isCacheable(options)) return null;
    final String key = _buildKey(options);
    final _RefEntry? entry = _entries[key];
    if (entry == null) return null;
    final bool fresh = !_now().toUtc().isAfter(entry.expiresAt);
    if (!fresh && !allowStale) return null;
    _entries.remove(key);
    _entries[key] = entry;
    return _clone(entry.data);
  }

  void write(final RequestOptions options, final Object? data) {
    if (!isCacheable(options)) return;
    if (data is! Map && data is! List) return;
    final String path = _normalizePath(options.path);
    final String key = _buildKey(options);
    _entries.remove(key);
    _entries[key] = _RefEntry(
      path: path,
      data: _clone(data),
      expiresAt: _now().toUtc().add(ttl),
    );
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  void invalidateForMutation(final String rawPath) {
    final String path = _normalizePath(rawPath);
    if (!path.startsWith('/api/')) return;
    final List<String> parts =
        path.split('/').where((s) => s.isNotEmpty).toList();
    final String root = parts.length >= 2 ? '/${parts[0]}/${parts[1]}' : path;
    _entries.removeWhere(
      (final String _, final _RefEntry entry) =>
          entry.path.startsWith(root) ||
          (root == '/api/settings' && entry.path.startsWith('/api/stores')) ||
          (root == '/api/stores' && entry.path.startsWith('/api/settings/stores/')),
    );
  }

  void clear() => _entries.clear();

  static String _buildKey(final RequestOptions options) {
    final String path = _normalizePath(options.path);
    final List<String> keys = options.queryParameters.keys.toList()..sort();
    final List<String> pairs = <String>[];
    for (final String k in keys) {
      final Object? v = options.queryParameters[k];
      if (v != null) {
        pairs.add('$k=${Uri.encodeQueryComponent(v.toString())}');
      }
    }
    return pairs.isEmpty ? path : '$path?${pairs.join('&')}';
  }

  static String _normalizePath(final String raw) {
    final Uri? u = Uri.tryParse(raw);
    return u != null && u.path.isNotEmpty ? u.path : raw;
  }

  static Object? _clone(final Object? value) {
    if (value == null || value is num || value is bool || value is String) {
      return value;
    }
    if (value is List) return value.map(_clone).toList();
    if (value is Map) {
      return value.map(
        (k, v) => MapEntry<String, dynamic>(k.toString(), _clone(v)),
      );
    }
    return jsonDecode(jsonEncode(value));
  }
}

class _RefEntry {
  const _RefEntry({
    required this.path,
    required this.data,
    required this.expiresAt,
  });

  final String path;
  final Object? data;
  final DateTime expiresAt;
}
