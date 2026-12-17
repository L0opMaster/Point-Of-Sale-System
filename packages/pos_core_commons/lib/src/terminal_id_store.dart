import 'dart:async';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// The stable identity of ONE app installation: its terminal id.
///
/// Created the first time it is asked for, persisted under [storageKey], and reused on every later launch, login and request. It belongs
/// to the device, not to the session: logout and token expiry never touch it, and the user never types it. The [prefix] tells the apps
/// apart in the backend's device list (`POS-`, `MOBILE-`, `WAITER-`, `KITCHEN-`). The id itself carries no authority: the backend binds it
/// to a register / store, and an enrolled device must also prove itself with its device secret ([DeviceSecretHeader]).
class TerminalIdStore {
  TerminalIdStore({
    required this.prefix,
    this.storageKey = 'terminal_id',
    this.readBackup,
    this.writeBackup,
  });

  final String prefix;
  final String storageKey;
  final Future<String?> Function(String key)? readBackup;
  final Future<void> Function(String key, String value)? writeBackup;

  String? _cached;
  Future<String>? _pending;

  /// The persisted terminal id, generating and saving one on first use.
  Future<String> getOrCreate() {
    final cached = _cached;
    if (cached != null) return Future<String>.value(cached);
    // Concurrent first callers share one load, so only one id is ever created.
    return _pending ??= _load();
  }

  Future<String> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final existing = prefs.getString(storageKey);
      if (existing != null && existing.trim().isNotEmpty) {
        final trimmed = existing.trim();
        unawaited(_safeWriteBackup(trimmed));
        return _cached = trimmed;
      }
      final restored = await _safeReadBackup();
      if (restored != null && restored.trim().isNotEmpty) {
        final trimmed = restored.trim();
        await prefs.setString(storageKey, trimmed);
        return _cached = trimmed;
      }
      final created = '$prefix${uuidV4()}';
      await prefs.setString(storageKey, created);
      unawaited(_safeWriteBackup(created));
      return _cached = created;
    } finally {
      _pending = null;
    }
  }

  Future<String?> _safeReadBackup() async {
    final fn = readBackup;
    if (fn == null) return null;
    try {
      return await fn(storageKey).timeout(const Duration(milliseconds: 500));
    } catch (_) {
      return null;
    }
  }

  Future<void> _safeWriteBackup(String value) async {
    final fn = writeBackup;
    if (fn == null) return;
    try {
      await fn(storageKey, value).timeout(const Duration(milliseconds: 500));
    } catch (_) {}
  }

  /// Test hook: forget the in-memory copy, as a fresh app launch would.
  void resetMemoryForTesting() {
    _cached = null;
    _pending = null;
  }

  /// A random (version 4) UUID from a cryptographically secure source.
  static String uuidV4([Random? random]) {
    final r = random ?? Random.secure();
    final bytes = List<int>.generate(16, (_) => r.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
