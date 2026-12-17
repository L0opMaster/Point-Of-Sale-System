/// The device-register provider that does nothing: no `GET /api/devices/current`, no pending timer.
///
/// The active store (`activeStoreIdProvider`) follows the device binding, so a test that reads it creates the device provider too - and
/// the real one reads the backend as soon as a user is signed in. A test that is not about the device overrides it with this.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_pos/core/providers/device_register_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/device_register_service.dart';

final Override idleDeviceRegister =
    deviceRegisterProvider.overrideWith((ref) => DeviceRegisterNotifier(DeviceRegisterService(ApiService())));
