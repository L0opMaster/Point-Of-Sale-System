import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/managed_device.dart';
import 'api_service.dart';

/// Settings -> Devices: the connected devices, their names, and revoking one.
///
/// `GET /api/devices` carries the store the app is working in (this device's store) through [StoreScopedReads]. Top management reads
/// every device at once ([allStores]: no store is sent, which only an all-stores caller is answered with every device, the phones and
/// screens bound to no store included) and narrows the list with the screen's own store filter. The backend is the authority on who may
/// do what: a branch manager is answered only the devices of their own store, and a refused call is an [ApiException] (403).
class DeviceManagementService {
  DeviceManagementService(this._api);
  final ApiService _api;

  Future<List<ManagedDevice>> list({final bool allStores = false}) async {
    final json = await _api.get<List<dynamic>>(
      '/api/devices',
      // `allStores` keeps StoreScopedReads from adding the active store (the server ignores the flag itself)
      queryParameters: allStores ? const <String, dynamic>{'allStores': true} : null,
    );
    return json.map((e) => ManagedDevice.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// `POST /api/devices` - creates/pre-registers a device (optional terminalId, storeId, registerId).
  Future<ManagedDevice> create({
    required final String name,
    final String? terminalId,
    final int? storeId,
    final int? registerId,
  }) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/api/devices',
      data: <String, dynamic>{
        'name': name.trim(),
        if (terminalId != null && terminalId.trim().isNotEmpty) 'terminalId': terminalId.trim(),
        if (storeId != null) 'storeId': storeId,
        if (registerId != null) 'registerId': registerId,
      },
    );
    return ManagedDevice.fromJson(json);
  }

  /// `PUT /api/devices/{id}/store` - assigns an unbound device to a store.
  Future<ManagedDevice> assignStore(final int deviceId, final int storeId) async {
    final json = await _api.put<Map<String, dynamic>>(
      '/api/devices/$deviceId/store',
      data: <String, dynamic>{'storeId': storeId},
    );
    return ManagedDevice.fromJson(json);
  }

  /// `DELETE /api/devices/{id}` - deletes a device when no active shift is open on it.
  Future<void> delete(final int deviceId) async {
    await _api.delete<dynamic>('/api/devices/$deviceId');
  }

  /// `PUT /api/devices/{id}/name`.
  Future<ManagedDevice> rename(final int deviceId, final String name) async {
    final json = await _api.put<Map<String, dynamic>>(
      '/api/devices/$deviceId/name',
      data: <String, dynamic>{'name': name},
    );
    return ManagedDevice.fromJson(json);
  }

  /// `POST /api/devices/{id}/terminate` - revokes the device and frees its register (DEVICE_TERMINATE).
  Future<ManagedDevice> terminate(final int deviceId) async {
    final json = await _api.post<Map<String, dynamic>>('/api/devices/$deviceId/terminate');
    return ManagedDevice.fromJson(json);
  }

  /// `POST /api/devices/{id}/reinstate` - lets a terminated device sign in again, bound to no register (top management only).
  Future<ManagedDevice> reinstate(final int deviceId) async {
    final json = await _api.post<Map<String, dynamic>>('/api/devices/$deviceId/reinstate');
    return ManagedDevice.fromJson(json);
  }
}

final Provider<DeviceManagementService> deviceManagementServiceProvider = Provider<DeviceManagementService>(
  (final Ref<DeviceManagementService> ref) => DeviceManagementService(ref.watch(apiServiceProvider)),
);
