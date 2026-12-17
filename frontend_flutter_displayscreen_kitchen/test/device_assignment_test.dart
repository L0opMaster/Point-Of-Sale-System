import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_displayscreen_kitchen/core/providers/device_status_provider.dart';

void main() {
  group('DeviceAssignment.fromJson (GET /api/devices/current)', () {
    test('a known device with a store is assigned', () {
      final d = DeviceAssignment.fromJson(<String, dynamic>{
        'terminalId': 'T-1',
        'knownDevice': true,
        'device': <String, dynamic>{'storeId': 7, 'storeName': 'Riverside'},
      });
      expect(d.assigned, isTrue);
      expect(d.storeName, 'Riverside');
      expect(d.terminalId, 'T-1');
    });

    test('a known device with NO store is waiting for a manager', () {
      final d = DeviceAssignment.fromJson(<String, dynamic>{
        'terminalId': 'T-2',
        'knownDevice': true,
        'device': <String, dynamic>{'storeId': null, 'storeName': null},
      });
      expect(d.assigned, isFalse);
    });

    test('an unknown device, or a reply without a device, is never assigned', () {
      expect(
        DeviceAssignment.fromJson(<String, dynamic>{'knownDevice': false}).assigned,
        isFalse,
      );
      expect(
        DeviceAssignment.fromJson(<String, dynamic>{
          'knownDevice': false,
          'device': <String, dynamic>{'storeId': 3},
        }).assigned,
        isFalse,
      );
    });

    test('flexible mode (requireDevicePlacement=false) allows known unplaced devices without blocking', () {
      final d = DeviceAssignment.fromJson(<String, dynamic>{
        'terminalId': 'T-3',
        'knownDevice': true,
        'requireDevicePlacement': false,
        'device': <String, dynamic>{'storeId': null},
      });
      expect(d.assigned, isTrue);
    });
  });
}
