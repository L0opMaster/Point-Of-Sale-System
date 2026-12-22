import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'web_kv_store.dart';
import 'web_kv_store_stub.dart';

/// Browser `IndexedDB`-backed [WebKvStore] (`kaknnea_pos_web_cache_v1`),
/// with automatic fallback to [PrefsWebKvStore] if IndexedDB is blocked
/// (for instance in restricted private-browsing contexts).
class IndexedDbWebKvStore implements WebKvStore {
  static const String _dbName = 'kaknnea_pos_web_cache_v1';
  static const String _storeName = 'kv';
  static const int _dbVersion = 1;

  final PrefsWebKvStore _fallback = PrefsWebKvStore();
  Future<JSObject?>? _dbFuture;
  bool _idbDisabled = false;

  Future<JSObject?> _openDb() {
    if (_idbDisabled) return Future<JSObject?>.value(null);
    return _dbFuture ??= _openInternal();
  }

  Future<JSObject?> _openInternal() async {
    try {
      final JSAny? idbAny = globalContext.getProperty('indexedDB'.toJS);
      if (idbAny == null || idbAny.isUndefinedOrNull) {
        _idbDisabled = true;
        return null;
      }
      final JSObject idb = idbAny as JSObject;
      final JSObject request =
          idb.callMethodVarArgs<JSObject>('open'.toJS, <JSAny?>[
        _dbName.toJS,
        _dbVersion.toJS,
      ]);

      final Completer<JSObject?> completer = Completer<JSObject?>();
      request.setProperty(
        'onupgradeneeded'.toJS,
        ((JSAny? _) {
          try {
            final JSAny? dbAny = request.getProperty('result'.toJS);
            if (dbAny != null && !dbAny.isUndefinedOrNull) {
              final JSObject db = dbAny as JSObject;
              final JSObject names =
                  db.getProperty<JSObject>('objectStoreNames'.toJS);
              final bool exists = names.callMethodVarArgs<JSBoolean>(
                'contains'.toJS,
                <JSAny?>[_storeName.toJS],
              ).toDart;
              if (!exists) {
                db.callMethodVarArgs<JSAny?>(
                  'createObjectStore'.toJS,
                  <JSAny?>[_storeName.toJS],
                );
              }
            }
          } catch (_) {}
        }).toJS,
      );
      request.setProperty(
        'onsuccess'.toJS,
        ((JSAny? _) {
          if (!completer.isCompleted) {
            final JSAny? dbAny = request.getProperty('result'.toJS);
            completer.complete(
              dbAny != null && !dbAny.isUndefinedOrNull
                  ? dbAny as JSObject
                  : null,
            );
          }
        }).toJS,
      );
      request.setProperty(
        'onerror'.toJS,
        ((JSAny? _) {
          _idbDisabled = true;
          if (!completer.isCompleted) completer.complete(null);
        }).toJS,
      );
      return await completer.future;
    } catch (_) {
      _idbDisabled = true;
      return null;
    }
  }

  Future<T?> _awaitRequest<T extends JSAny?>(final JSObject request) {
    final Completer<T?> completer = Completer<T?>();
    request.setProperty(
      'onsuccess'.toJS,
      ((JSAny? _) {
        if (!completer.isCompleted) {
          final JSAny? result = request.getProperty('result'.toJS);
          completer.complete(result as T?);
        }
      }).toJS,
    );
    request.setProperty(
      'onerror'.toJS,
      ((JSAny? _) {
        if (!completer.isCompleted) completer.completeError('IDB error');
      }).toJS,
    );
    return completer.future;
  }

  @override
  Future<String?> read(final String key) async {
    final JSObject? db = await _openDb();
    if (db == null) return _fallback.read(key);
    try {
      final JSObject tx = db.callMethodVarArgs<JSObject>(
        'transaction'.toJS,
        <JSAny?>[_storeName.toJS, 'readonly'.toJS],
      );
      final JSObject store = tx.callMethodVarArgs<JSObject>(
        'objectStore'.toJS,
        <JSAny?>[_storeName.toJS],
      );
      final JSObject req = store.callMethodVarArgs<JSObject>(
        'get'.toJS,
        <JSAny?>[key.toJS],
      );
      final JSAny? result = await _awaitRequest<JSAny?>(req);
      if (result == null || result.isUndefinedOrNull) return null;
      return (result as JSString).toDart;
    } catch (_) {
      return _fallback.read(key);
    }
  }

  @override
  Future<void> write(final String key, final String value) async {
    final JSObject? db = await _openDb();
    if (db == null) {
      await _fallback.write(key, value);
      return;
    }
    try {
      final JSObject tx = db.callMethodVarArgs<JSObject>(
        'transaction'.toJS,
        <JSAny?>[_storeName.toJS, 'readwrite'.toJS],
      );
      final JSObject store = tx.callMethodVarArgs<JSObject>(
        'objectStore'.toJS,
        <JSAny?>[_storeName.toJS],
      );
      final JSObject req = store.callMethodVarArgs<JSObject>(
        'put'.toJS,
        <JSAny?>[value.toJS, key.toJS],
      );
      await _awaitRequest<JSAny?>(req);
    } catch (_) {
      await _fallback.write(key, value);
    }
  }

  @override
  Future<void> remove(final String key) async {
    final JSObject? db = await _openDb();
    if (db == null) {
      await _fallback.remove(key);
      return;
    }
    try {
      final JSObject tx = db.callMethodVarArgs<JSObject>(
        'transaction'.toJS,
        <JSAny?>[_storeName.toJS, 'readwrite'.toJS],
      );
      final JSObject store = tx.callMethodVarArgs<JSObject>(
        'objectStore'.toJS,
        <JSAny?>[_storeName.toJS],
      );
      final JSObject req = store.callMethodVarArgs<JSObject>(
        'delete'.toJS,
        <JSAny?>[key.toJS],
      );
      await _awaitRequest<JSAny?>(req);
    } catch (_) {
      await _fallback.remove(key);
    }
  }

  @override
  Future<void> clear() async {
    final JSObject? db = await _openDb();
    if (db == null) {
      await _fallback.clear();
      return;
    }
    try {
      final JSObject tx = db.callMethodVarArgs<JSObject>(
        'transaction'.toJS,
        <JSAny?>[_storeName.toJS, 'readwrite'.toJS],
      );
      final JSObject store = tx.callMethodVarArgs<JSObject>(
        'objectStore'.toJS,
        <JSAny?>[_storeName.toJS],
      );
      final JSObject req = store.callMethodVarArgs<JSObject>(
        'clear'.toJS,
        const <JSAny?>[],
      );
      await _awaitRequest<JSAny?>(req);
    } catch (_) {}
    await _fallback.clear();
  }
}

WebKvStore createWebKvStore() => IndexedDbWebKvStore();
