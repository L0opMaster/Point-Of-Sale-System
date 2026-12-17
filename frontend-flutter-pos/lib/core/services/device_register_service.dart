import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/device_register_context.dart';
import '../models/register_option.dart';
import 'api_service.dart';

/// `GET /api/devices/current` - the backend's view of this POS device.
class DeviceRegisterService {
  DeviceRegisterService(this._api);
  final ApiService _api;

  Future<DeviceRegisterContext> fetchCurrent() async {
    final json = await _api.get<Map<String, dynamic>>('/api/devices/current');
    return DeviceRegisterContext.fromJson(json);
  }

  /// `GET /api/registers` - every register (the screen filters; the backend validates a bind).
  Future<List<RegisterOption>> listRegisters() async {
    final json = await _api.get<List<dynamic>>('/api/registers');
    return json
        .map((e) => RegisterOption.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// `POST /api/devices/current/bind` - self-register & bind THIS device to a register (DEVICE_SELF_REGISTER).
  Future<void> bindCurrent(final int registerId) async {
    await _api.post<Map<String, dynamic>>(
      '/api/devices/current/bind',
      data: <String, dynamic>{
        'registerId': registerId,
        'allowStoreChange': false,
      },
    );
  }

  /// `DELETE /api/devices/current/bind` - self-unbind THIS device.
  Future<void> unbindCurrent() async {
    await _api.delete<Map<String, dynamic>>('/api/devices/current/bind');
  }

  /// `PUT /api/devices/{id}/register`. Cross-store moves are never requested from the POS.
  Future<void> bind(final int deviceId, final int registerId) async {
    await _api.put<Map<String, dynamic>>(
      '/api/devices/$deviceId/register',
      data: <String, dynamic>{
        'registerId': registerId,
        'allowStoreChange': false,
      },
    );
  }

  /// `POST /api/registers/{id}/unbind` - frees a register from whichever device holds it
  /// (needs DEVICE_TERMINATE or DEVICE_TERMINATE_ALL).
  Future<void> forceUnbindRegister(final int registerId) async {
    await _api.post<Map<String, dynamic>>('/api/registers/$registerId/unbind');
  }

  /// `DELETE /api/devices/{id}/register`.
  Future<void> unbind(final int deviceId) async {
    await _api.delete<Map<String, dynamic>>('/api/devices/$deviceId/register');
  }
}

final Provider<DeviceRegisterService> deviceRegisterServiceProvider =
    Provider<DeviceRegisterService>(
  (final Ref<DeviceRegisterService> ref) =>
      DeviceRegisterService(ref.watch(apiServiceProvider)),
);
