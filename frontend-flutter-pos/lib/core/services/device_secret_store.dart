import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where THIS POS keeps its device secret: the proof, sent at every sign-in, that it really is the device its terminal id names
/// (Master Plan phase J; see `DeviceEnrollmentService`). It lives in the platform's secure storage (Windows Credential Manager, Android
/// Keystore, the macOS / iOS keychain), never in the shared preferences next to the terminal id, and never in a log.
///
/// Losing it (a reinstalled POS, a wiped profile) only means enrolling the device again with a new manager's code.
abstract class DeviceSecretStore {
  Future<String?> read();
  Future<void> write(String secret);
  Future<void> clear();
}

class SecureDeviceSecretStore implements DeviceSecretStore {
  SecureDeviceSecretStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  static const String key = 'kaknnea_device_secret';

  final FlutterSecureStorage _storage;

  /// The stored secret, or null when there is none - or when the platform has no secure storage to ask (a widget test): a device without
  /// a secret signs in as an unenrolled device, it never invents one.
  @override
  Future<String?> read() async {
    try {
      final value = await _storage.read(key: key);
      return value == null || value.trim().isEmpty ? null : value;
    } catch (e) {
      debugPrint('Device secret not readable: $e');
      return null;
    }
  }

  @override
  Future<void> write(String secret) => _storage.write(key: key, value: secret);

  @override
  Future<void> clear() async {
    try {
      await _storage.delete(key: key);
    } catch (_) {
      // nothing stored, nothing to clear
    }
  }
}

/// An in-memory store, for tests.
class MemoryDeviceSecretStore implements DeviceSecretStore {
  MemoryDeviceSecretStore([this.secret]);

  String? secret;

  @override
  Future<String?> read() async => secret;

  @override
  Future<void> write(String value) async => secret = value;

  @override
  Future<void> clear() async => secret = null;
}

final Provider<DeviceSecretStore> deviceSecretStoreProvider = Provider<DeviceSecretStore>((ref) => SecureDeviceSecretStore());
