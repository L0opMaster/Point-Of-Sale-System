import 'package:shared_preferences/shared_preferences.dart';

import 'web_kv_store.dart';

/// SharedPreferences + in-memory [WebKvStore] used on Dart VM / widget tests
/// and as a fallback when browser IndexedDB is unavailable.
class PrefsWebKvStore implements WebKvStore {
  static const String _prefix = 'pos_web_offline_cache_v1:';
  final Map<String, String> _mem = <String, String>{};

  @override
  Future<String?> read(final String key) async {
    final String? mem = _mem[key];
    if (mem != null) return mem;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? stored = prefs.getString('$_prefix$key');
      if (stored != null) {
        _mem[key] = stored;
      }
      return stored;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(final String key, final String value) async {
    _mem[key] = value;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_prefix$key', value);
    } catch (_) {}
  }

  @override
  Future<void> remove(final String key) async {
    _mem.remove(key);
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_prefix$key');
    } catch (_) {}
  }

  @override
  Future<void> clear() async {
    _mem.clear();
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final List<String> keys =
          prefs.getKeys().where((k) => k.startsWith(_prefix)).toList();
      for (final String k in keys) {
        await prefs.remove(k);
      }
    } catch (_) {}
  }
}

WebKvStore createWebKvStore() => PrefsWebKvStore();
