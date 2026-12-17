import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/services/device_register_service.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/device_binding_gate.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inventory_store_support.dart';

void main() {
  group('Back Office General Staff RBAC tier', () {
    test('StorePolicy.fromMe parses backofficeAccess independently of allStoresAccess', () {
      final policy = StorePolicy.fromMe(<String, dynamic>{
        'allStoresAccess': false,
        'backofficeAccess': true,
      });
      expect(policy.allStoresAccess, isFalse);
      expect(policy.backofficeAccess, isTrue);
    });

    testWidgets(
        'DeviceBindingGate allows Back Office staff on Dashboard (allowTopManagement: true) but still blocks /pos',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      const accountant = User(
        id: 4,
        email: 'accountant@kaknnea.local',
        fullName: 'HQ Accountant',
        roles: <String>['ACCOUNTANT'],
        permissions: <String>['BACKOFFICE_ACCESS', 'REPORTS_FINANCE_VIEW'],
      );

      Future<void> pumpGate({required bool allowTopManagement}) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWith((ref) => accountant),
              storePolicyProvider.overrideWith(
                (ref) => const StorePolicy(allStoresAccess: false, backofficeAccess: true),
              ),
              deviceRegisterServiceProvider.overrideWithValue(FakeDeviceService((_) => unboundDeviceJson)),
            ],
            child: MaterialApp(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
              ],
              supportedLocales: const [Locale('en')],
              home: DeviceBindingGate(
                allowTopManagement: allowTopManagement,
                child: const Scaffold(body: Text('PROTECTED_CONTENT')),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      // Back Office Dashboard: allowed without bound register
      await pumpGate(allowTopManagement: true);
      expect(find.text('PROTECTED_CONTENT'), findsOneWidget);

      // POS Register / Shifts: still blocked without bound register
      await pumpGate(allowTopManagement: false);
      expect(find.text('PROTECTED_CONTENT'), findsNothing);
      expect(find.byKey(const ValueKey('device-gate-unbound-cashier')), findsOneWidget);
    });

    testWidgets(
      'permissionSyncLifecycleProvider transitions user state without ConcurrentModificationError',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final userState = StateProvider<User?>((_) => null);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWith((ref) => ref.watch(userState)),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                ref.watch(permissionSyncLifecycleProvider);
                ref.watch(storePolicyProvider);
                return const MaterialApp(home: Scaffold(body: Text('OK')));
              },
            ),
          ),
        );
        await tester.pump();
        final container = ProviderScope.containerOf(tester.element(find.text('OK')));
        container.read(userState.notifier).state = const User(
          id: 1,
          email: 'owner@kaknnea.local',
          fullName: 'Owner',
          roles: <String>['OWNER'],
          permissions: <String>['SYSTEM_GLOBAL_ACCESS'],
        );
        await tester.pump();
        container.read(userState.notifier).state = null;
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
      },
    );
  });
}
