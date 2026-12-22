import 'web_kv_store_stub.dart'
    if (dart.library.js_interop) 'web_kv_store_web.dart' as impl;

/// Platform-neutral key-value persistence abstraction backing [WebOfflineCache].
///
/// On Flutter Web this stores JSON snapshots in browser `IndexedDB` (falling back
/// to `SharedPreferences` / memory if IndexedDB is blocked in private frames).
/// On non-web VMs / widget tests it uses `SharedPreferences` + in-memory cache.
abstract class WebKvStore {
  Future<String?> read(final String key);
  Future<void> write(final String key, final String value);
  Future<void> remove(final String key);
  Future<void> clear();
}

WebKvStore createPlatformWebKvStore() => impl.createWebKvStore();
