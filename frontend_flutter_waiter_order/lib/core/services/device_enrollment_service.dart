import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_service.dart';
import 'device_secret_store.dart';
import 'terminal_id_service.dart';

/// Enrolling THIS device (Master Plan phase J: a copied terminal id must not sign in as this device).
///
/// 1. A manager issues a one-time code on the POS (Register & POS Device, "Code for another device").
/// 2. This app exchanges it for its device secret: `POST /api/auth/device-enrollment` {terminalId, code} - no sign-in needed, the code
///    is the credential - and keeps the secret in [DeviceSecretStore].
/// 3. Every later sign-in sends the secret (`X-Device-Secret`, see `AuthService.login`).
///
/// The login screen asks for the code when the server refuses the terminal id alone (`DEVICE_SECRET_INVALID`, `DEVICE_NOT_ENROLLED`).
class DeviceEnrollmentService {
  DeviceEnrollmentService(this._api, this._secrets);

  final ApiService _api;
  final DeviceSecretStore _secrets;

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

  /// Does this device hold a device secret?
  Future<bool> isEnrolled() async => (await _secrets.read()) != null;
}

final Provider<DeviceEnrollmentService> deviceEnrollmentServiceProvider = Provider<DeviceEnrollmentService>(
  (ref) => DeviceEnrollmentService(ref.watch(apiServiceProvider), ref.watch(deviceSecretStoreProvider)),
);
