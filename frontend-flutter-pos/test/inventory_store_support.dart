// Test support: the trusted store of a POS device, built from the REAL chain
// (current user -> deviceRegisterProvider -> GET /api/devices/current -> inventoryStoreProvider), with only the
// backend answer faked.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/device_register_context.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/device_register_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/device_register_service.dart';
import 'package:frontend_flutter_pos/features/inventory/providers/inventory_store_provider.dart';

import 'fixtures/role_permissions.dart';

const testCashier =
    User(id: 1, email: 'c@k', fullName: 'C', roles: ['CASHIER']);

/// A signed-in manager: holds every Inventory screen (_VIEW) and action permission, so the gated buttons are offered. Append
/// `currentUserProvider.overrideWith((ref) => testInventoryManager)` AFTER `...trustedStore(...)` in a test that presses them.
const testInventoryManager =
    User(id: 2, email: 'm@k', fullName: 'M', roles: ['MANAGER'], permissions: kManagerPermissions);

/// The backend's `/api/devices/current` answer for a device bound to a register of [storeId].
Map<String, dynamic> boundDeviceJson(
        {int storeId = 7,
        String storeName = 'Store Seven',
        bool active = true}) =>
    {
      'terminalId': 'POS-1',
      'knownDevice': true,
      'bound': true,
      'device': {
        'deviceId': 10,
        'terminalId': 'POS-1',
        'register': {
          'id': 3,
          'code': 'POS-01',
          'name': 'Front Counter',
          'storeId': storeId,
          'storeName': storeName,
          'active': active,
        },
      },
    };

const unboundDeviceJson = {
  'terminalId': 'POS-1',
  'knownDevice': true,
  'bound': false,
  'device': {'deviceId': 10, 'terminalId': 'POS-1'},
};

/// A device service whose answers the test controls (a value, an error, or a future it completes later).
class FakeDeviceService extends DeviceRegisterService {
  FakeDeviceService(this._answer) : super(ApiService());
  final FutureOr<Map<String, dynamic>> Function(int call) _answer;
  int calls = 0;

  @override
  Future<DeviceRegisterContext> fetchCurrent() async {
    final call = calls++;
    return DeviceRegisterContext.fromJson(await _answer(call));
  }
}

/// A signed-in cashier on a device whose backend answer is [service].
List<Override> deviceOverrides(FakeDeviceService service) => [
      currentUserProvider.overrideWith((ref) => testCashier),
      deviceRegisterServiceProvider.overrideWithValue(service),
    ];

/// A signed-in cashier on a device bound to a register of [storeId].
List<Override> trustedStore(
        {int storeId = 7, String storeName = 'Store Seven'}) =>
    deviceOverrides(FakeDeviceService(
        (_) => boundDeviceJson(storeId: storeId, storeName: storeName)));

/// Lets the device context load, then proves a store is available. Read notifiers AFTER this: a provider that
/// depends on the store is rebuilt when it arrives.
Future<void> storeReady(ProviderContainer c) async {
  c.read(deviceRegisterProvider);
  for (var i = 0; i < 5 && c.read(inventoryStoreIdProvider) == null; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  expect(c.read(inventoryStoreIdProvider), isNotNull,
      reason: 'the device store did not load');
}
