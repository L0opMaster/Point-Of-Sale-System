import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/services/offline_pin_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  User dummyUser() => User(
        id: 77,
        email: 'cashier@kaknnea.local',
        fullName: 'Cashier',
        roles: const <String>['CASHIER'],
        permissions: const <String>['POS_REGISTER_SELL'],
      );

  test('caches user profile and validates salted PIN with brute-force lockout', () async {
    final store = OfflinePinStore();
    final user = dummyUser();
    await store.cacheUserProfile(user);
    await store.setPin(userId: user.id, pin: '2580');

    final profiles = await store.listCachedProfiles();
    expect(profiles, hasLength(1));
    expect(profiles.first.hasPin, isTrue);

    final ok = await store.verifyPin(userId: user.id, pin: '2580');
    expect(ok.status, OfflinePinVerifyStatus.valid);

    final now = DateTime.utc(2026, 12, 16, 12, 0, 0);
    for (var i = 0; i < OfflinePinStore.maxFailedAttempts - 1; i++) {
      final bad = await store.verifyPin(userId: user.id, pin: '0000', now: now);
      expect(bad.status, OfflinePinVerifyStatus.invalid);
    }

    final locked = await store.verifyPin(userId: user.id, pin: '0000', now: now);
    expect(locked.status, OfflinePinVerifyStatus.lockedOut);

    // Even the right PIN is blocked until lockoutDuration expires.
    final blockedRightPin = await store.verifyPin(
      userId: user.id,
      pin: '2580',
      now: now.add(const Duration(minutes: 2)),
    );
    expect(blockedRightPin.status, OfflinePinVerifyStatus.lockedOut);

    // Succeeds once lockout window passes.
    final unlockedLater = await store.verifyPin(
      userId: user.id,
      pin: '2580',
      now: now.add(OfflinePinStore.lockoutDuration + const Duration(seconds: 1)),
    );
    expect(unlockedLater.status, OfflinePinVerifyStatus.valid);
  });
}
