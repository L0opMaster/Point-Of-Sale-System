import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/auth_models.dart';

enum OfflinePinVerifyStatus {
  valid,
  invalid,
  lockedOut,
  notConfigured,
  expired,
}

@immutable
class OfflinePinVerifyResult {
  const OfflinePinVerifyResult({
    required this.status,
    this.remainingAttempts = 0,
    this.lockedUntil,
  });

  final OfflinePinVerifyStatus status;
  final int remainingAttempts;
  final DateTime? lockedUntil;
}

@immutable
class CachedOfflineProfile {
  const CachedOfflineProfile({
    required this.user,
    required this.hasPin,
    required this.savedAt,
  });

  final User user;
  final bool hasPin;
  final DateTime savedAt;
}

/// Manages salted hashed Quick PINs for offline staff unlock without storing
/// plaintext PINs or ever exposing server passwords. Uses `FlutterSecureStorage`
/// for PIN hashes with a widget-test fallback mirroring `AuthTokenStore`.
class OfflinePinStore {
  OfflinePinStore({final FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage(),
        _hasCustomStorage = storage != null;

  static final OfflinePinStore instance = OfflinePinStore();

  static const String _profilesKey = 'offline_cached_profiles_v1';
  static const String _pinSecretPrefix = 'offline_pin_record_v1_';
  static const int maxFailedAttempts = 5;
  static const Duration lockoutDuration = Duration(minutes: 5);
  static const Duration maxOfflineProfileAge = Duration(days: 7);

  final FlutterSecureStorage _storage;
  final bool _hasCustomStorage;

  bool get _isWidgetTest {
    if (kReleaseMode || _hasCustomStorage) return false;
    try {
      return WidgetsBinding.instance.runtimeType.toString().contains('Test');
    } catch (_) {
      return false;
    }
  }

  /// Caches a successfully authenticated user so offline restart/unlock can restore
  /// their identity and roles without wiping pending outbox sales.
  Future<void> cacheUserProfile(final User user) async {
    final prefs = await SharedPreferences.getInstance();
    final map = _readProfilesMap(prefs);
    map[user.id.toString()] = <String, dynamic>{
      'user': user.toJson(),
      'savedAt': DateTime.now().toUtc().toIso8601String(),
    };
    await prefs.setString(_profilesKey, jsonEncode(map));
  }

  Future<List<CachedOfflineProfile>> listCachedProfiles() async {
    final prefs = await SharedPreferences.getInstance();
    final map = _readProfilesMap(prefs);
    final profiles = <CachedOfflineProfile>[];
    for (final entry in map.entries) {
      try {
        final record = Map<String, dynamic>.from(entry.value as Map);
        final user = User.fromJson(
          Map<String, dynamic>.from(record['user'] as Map),
        );
        final savedAt =
            DateTime.tryParse(record['savedAt']?.toString() ?? '') ??
            DateTime.now().toUtc();
        final pinRecord = await _readSecureRecord(user.id);
        profiles.add(
          CachedOfflineProfile(
            user: user,
            hasPin:
                pinRecord != null &&
                (pinRecord['hash'] as String?)?.isNotEmpty == true,
            savedAt: savedAt,
          ),
        );
      } catch (_) {}
    }
    profiles.sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return profiles;
  }

  Future<bool> hasPin(final int userId) async {
    final record = await _readSecureRecord(userId);
    return record != null && (record['hash'] as String?)?.isNotEmpty == true;
  }

  Future<void> setPin({
    required final int userId,
    required final String pin,
  }) async {
    final normalized = pin.trim();
    if (!RegExp(r'^\d{4,8}$').hasMatch(normalized)) {
      throw ArgumentError('Offline PIN must be 4 to 8 digits');
    }
    final salt = _generateSalt();
    final hash = _hashPin(normalized, salt);
    await _writeSecureRecord(userId, <String, dynamic>{
      'salt': salt,
      'hash': hash,
      'failedAttempts': 0,
      'lockedUntil': null,
    });
  }

  Future<void> clearPin(final int userId) async {
    await _deleteSecureRecord(userId);
  }

  /// Wipes all cached offline profiles and PIN secrets (e.g. when the device is
  /// terminated by an administrator).
  Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    final map = _readProfilesMap(prefs);
    for (final key in map.keys) {
      final uid = int.tryParse(key);
      if (uid != null) {
        await _deleteSecureRecord(uid);
      }
    }
    await prefs.remove(_profilesKey);
  }

  Future<OfflinePinVerifyResult> verifyPin({
    required final int userId,
    required final String pin,
    final DateTime? now,
  }) async {
    final record = await _readSecureRecord(userId);
    if (record == null || (record['hash'] as String?)?.isEmpty != false) {
      return const OfflinePinVerifyResult(
        status: OfflinePinVerifyStatus.notConfigured,
      );
    }

    final current = now ?? DateTime.now().toUtc();
    final prefs = await SharedPreferences.getInstance();
    final profileRaw = _readProfilesMap(prefs)[userId.toString()];
    if (profileRaw is Map) {
      final savedAt = DateTime.tryParse(
        profileRaw['savedAt']?.toString() ?? '',
      );
      if (savedAt != null &&
          current.isAfter(savedAt) &&
          current.difference(savedAt) > maxOfflineProfileAge) {
        return const OfflinePinVerifyResult(
          status: OfflinePinVerifyStatus.expired,
        );
      }
    }
    final lockedRaw = record['lockedUntil'] as String?;
    final lockedUntil = lockedRaw == null ? null : DateTime.tryParse(lockedRaw);
    if (lockedUntil != null && lockedUntil.isAfter(current)) {
      return OfflinePinVerifyResult(
        status: OfflinePinVerifyStatus.lockedOut,
        lockedUntil: lockedUntil,
      );
    }

    final salt = record['salt'] as String? ?? '';
    final expectedHash = record['hash'] as String;
    final candidateHash = _hashPin(pin.trim(), salt);

    if (_constantTimeEquals(candidateHash, expectedHash)) {
      await _writeSecureRecord(userId, <String, dynamic>{
        'salt': salt,
        'hash': expectedHash,
        'failedAttempts': 0,
        'lockedUntil': null,
      });
      return const OfflinePinVerifyResult(
        status: OfflinePinVerifyStatus.valid,
        remainingAttempts: maxFailedAttempts,
      );
    }

    final nextFailures =
        ((record['failedAttempts'] as num?)?.toInt() ?? 0) + 1;
    if (nextFailures >= maxFailedAttempts) {
      final until = current.add(lockoutDuration);
      await _writeSecureRecord(userId, <String, dynamic>{
        'salt': salt,
        'hash': expectedHash,
        'failedAttempts': 0,
        'lockedUntil': until.toIso8601String(),
      });
      return OfflinePinVerifyResult(
        status: OfflinePinVerifyStatus.lockedOut,
        remainingAttempts: 0,
        lockedUntil: until,
      );
    }

    await _writeSecureRecord(userId, <String, dynamic>{
      'salt': salt,
      'hash': expectedHash,
      'failedAttempts': nextFailures,
      'lockedUntil': null,
    });
    return OfflinePinVerifyResult(
      status: OfflinePinVerifyStatus.invalid,
      remainingAttempts: maxFailedAttempts - nextFailures,
    );
  }

  Map<String, dynamic> _readProfilesMap(final SharedPreferences prefs) {
    final raw = prefs.getString(_profilesKey);
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return <String, dynamic>{};
  }

  Future<Map<String, dynamic>?> _readSecureRecord(final int userId) async {
    final key = '$_pinSecretPrefix$userId';
    String? raw;
    if (_isWidgetTest) {
      final prefs = await SharedPreferences.getInstance();
      raw = prefs.getString(key);
    } else {
      try {
        raw = await _storage.read(key: key);
      } on MissingPluginException {
        final prefs = await SharedPreferences.getInstance();
        raw = prefs.getString(key);
      } catch (_) {
        if (kReleaseMode) return null;
        final prefs = await SharedPreferences.getInstance();
        raw = prefs.getString(key);
      }
    }
    if (raw == null || raw.isEmpty) return null;
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeSecureRecord(
    final int userId,
    final Map<String, dynamic> record,
  ) async {
    final key = '$_pinSecretPrefix$userId';
    final encoded = jsonEncode(record);
    if (_isWidgetTest) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, encoded);
      return;
    }
    try {
      await _storage.write(key: key, value: encoded);
    } on MissingPluginException {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, encoded);
    } catch (_) {
      if (kReleaseMode) return;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, encoded);
    }
  }

  Future<void> _deleteSecureRecord(final int userId) async {
    final key = '$_pinSecretPrefix$userId';
    if (_isWidgetTest) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(key);
      return;
    }
    try {
      await _storage.delete(key: key);
    } on MissingPluginException {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(key);
    } catch (_) {
      if (!kReleaseMode) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(key);
      }
    }
  }

  static String _generateSalt() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes);
  }

  /// Stretched salted SHA-256 (5,000 rounds) to slow brute-force attempts against
  /// short 4-8 digit POS PINs while remaining instant (<5ms) on any terminal.
  static String _hashPin(final String pin, final String salt) {
    List<int> digest = utf8.encode('$salt:$pin');
    for (var i = 0; i < 5000; i++) {
      digest = sha256.convert(digest).bytes;
    }
    return base64UrlEncode(digest);
  }

  static bool _constantTimeEquals(final String a, final String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
