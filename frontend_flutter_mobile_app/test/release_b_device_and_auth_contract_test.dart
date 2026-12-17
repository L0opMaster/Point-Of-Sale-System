import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:pos_core_commons/pos_core_commons.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Mobile POS Release B Device & Auth Contracts', () {
    test('TerminalIdStore restores backed-up MOBILE- id when SharedPreferences is empty', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      String? secureBackup = 'MOBILE-11111111-2222-4333-8444-555555555555';
      final store = TerminalIdStore(
        prefix: 'MOBILE-',
        readBackup: (_) async => secureBackup,
        writeBackup: (_, v) async => secureBackup = v,
      );

      final tid = await store.getOrCreate();
      expect(tid, 'MOBILE-11111111-2222-4333-8444-555555555555');
    });

    test('PermissionNames normalizes PERM_ prefixes and exposes canonical device permissions', () {
      expect(PermissionNames.holds(const ['PERM_DEVICE_SELF_REGISTER'], PermissionNames.deviceSelfRegister), isTrue);
      expect(PermissionNames.holds(const ['DEVICE_TERMINATE'], PermissionNames.deviceTerminate), isTrue);
      expect(PermissionNames.holds(const ['PERM_POS_SELL'], PermissionNames.deviceSelfRegister), isFalse);
    });

    test('ApiService exposes DEVICE_TERMINATED contract code', () {
      expect(ApiService.deviceTerminatedCode, 'DEVICE_TERMINATED');
    });
  });
}
