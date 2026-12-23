import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_service.dart';
import 'auth_provider.dart';

/// True after the backend said this device was terminated by a manager (a 401 `DEVICE_TERMINATED`, or the same code at sign-in).
/// The login screen shows "Device Revoked" while it is set; it is cleared by the next successful sign-in.
final StateProvider<bool> deviceRevokedProvider =
    StateProvider<bool>((final Ref ref) => false);

/// Whether this device has been placed in a branch. A waiter phone or a kitchen screen holds no register, so the store a manager gave
/// it (`PUT /api/devices/{id}/store`) is the only thing that says which branch's tables and tickets it may use.
@immutable
class DeviceAssignment {
  const DeviceAssignment({
    required this.terminalId,
    required this.assigned,
    this.storeId,
    this.storeName,
  });

  /// `GET /api/devices/current`: `knownDevice` is true for an active device row, and `device.storeId` is the register's store or the
  /// assigned store (null when the device belongs to none). When `requireDevicePlacement` is `false` (flexible mode), an active
  /// known device enters without blocking on "Waiting for assignment".
  factory DeviceAssignment.fromJson(final Map<String, dynamic> json) {
    final Object? device = json['device'];
    final bool known = json['knownDevice'] == true;
    final Object? rawStoreId = device is Map ? device['storeId'] : null;
    final int? storeId = rawStoreId is num ? rawStoreId.toInt() : null;
    final bool requirePlacement = json.containsKey('requireDevicePlacement')
        ? json['requireDevicePlacement'] == true
        : true;
    return DeviceAssignment(
      terminalId: json['terminalId'] as String?,
      assigned: known && (storeId != null || !requirePlacement),
      storeId: storeId,
      storeName: device is Map ? device['storeName'] as String? : null,
    );
  }

  final String? terminalId;
  final bool assigned;
  final int? storeId;
  final String? storeName;
}

/// Asked once per sign-in (it watches the signed-in user, so another account or a refresh asks again). The screens behind the gate
/// do not start until this says the device is assigned.
final AutoDisposeFutureProvider<DeviceAssignment> deviceAssignmentProvider =
    FutureProvider.autoDispose<DeviceAssignment>((final Ref ref) async {
  ref.watch(currentUserProvider);
  final Map<String, dynamic> json = await ref
      .watch(apiServiceProvider)
      .get<Map<String, dynamic>>('/api/devices/current');
  return DeviceAssignment.fromJson(json);
});
