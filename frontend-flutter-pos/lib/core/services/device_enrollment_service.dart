import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_service.dart';
import 'device_secret_store.dart';
import 'terminal_id_service.dart';

/// A one-time enrollment code as a manager reads it out: 10 characters, shown in two groups of five, valid for [expiresIn].
class EnrollmentCode {
  const EnrollmentCode(this.code, this.expiresIn);

  final String code;
  final Duration expiresIn;

  /// `ABCDE-FGHJK` (the server ignores the dash and the case).
  String get display => code.length == 10 ? '${code.substring(0, 5)}-${code.substring(5)}' : code;
}

/// Enrolling THIS POS (Master Plan phase J: a copied terminal id must not sign in as this device).
///
/// 1. A manager issues a one-time code: `POST /api/devices/enrollment-codes` (the bind-device right).
/// 2. This POS exchanges it for its device secret: `POST /api/auth/device-enrollment` {terminalId, code} - no sign-in needed, the code
///    is the credential - and keeps the secret in [DeviceSecretStore].
/// 3. Every later sign-in sends the secret (`X-Device-Secret`, see `AuthService.login`).
///
/// A manager signed in on this POS can do both at once ([secureThisDevice]); a code issued elsewhere is typed in at the login screen.
class DeviceEnrollmentService {
  DeviceEnrollmentService(this._api, this._secrets);

  final ApiService _api;
  final DeviceSecretStore _secrets;

  Future<EnrollmentCode> issueCode() async {
    final json = await _api.post<Map<String, dynamic>>('/api/devices/enrollment-codes');
    return EnrollmentCode(json['code'] as String, Duration(seconds: (json['expiresInSeconds'] as num?)?.toInt() ?? 900));
  }

  /// Exchanges [code] for this device's secret and stores it (replacing an older one).
  Future<void> enrollThisDevice(String code) async {
    final terminalId = await TerminalIdService.getOrCreate();
    final json = await _api.post<Map<String, dynamic>>(
      '/api/auth/device-enrollment',
      data: {'terminalId': terminalId, 'code': code.trim()},
    );
    final secret = json['deviceSecret'] as String?;
    if (secret == null || secret.isEmpty) {
      throw ApiException('The server sent no device secret');
    }
    await _secrets.write(secret);
  }

  /// A manager on this POS: a new code, exchanged at once for this device.
  Future<void> secureThisDevice() async => enrollThisDevice((await issueCode()).code);

  /// Does this POS hold a device secret?
  Future<bool> isEnrolled() async => (await _secrets.read()) != null;
}

final Provider<DeviceEnrollmentService> deviceEnrollmentServiceProvider = Provider<DeviceEnrollmentService>(
  (ref) => DeviceEnrollmentService(ref.watch(apiServiceProvider), ref.watch(deviceSecretStoreProvider)),
);

/// Whether this POS holds a device secret; refreshed after an enrollment.
final FutureProvider<bool> deviceEnrolledProvider = FutureProvider<bool>(
  (ref) => ref.watch(deviceEnrollmentServiceProvider).isEnrolled(),
);
