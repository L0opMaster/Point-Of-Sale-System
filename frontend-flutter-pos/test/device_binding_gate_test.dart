import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/device_register_context.dart';
import 'package:frontend_flutter_pos/core/models/register_option.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/device_register_provider.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/device_register_service.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/device_binding_gate.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inventory_store_support.dart';

const _cashier = User(id: 1, email: 'c@k', fullName: 'C', roles: ['CASHIER'], permissions: ['POS_REGISTER_VIEW', 'SHIFTS_CURRENT_OPEN']);
const _manager = User(
    id: 2, email: 'm@k', fullName: 'M', roles: ['MANAGER'], permissions: ['POS_REGISTER_VIEW', 'SHIFTS_CURRENT_OPEN', 'SHIFTS_REGISTERS_BIND_DEVICE']);

Future<List<String>> _pump(WidgetTester tester, User? user, FakeDeviceService service) async {
  SharedPreferences.setMockInitialValues({});
  final pushed = <String>[];
  await tester.pumpWidget(ProviderScope(
    overrides: [
      currentUserProvider.overrideWith((ref) => user),
      deviceRegisterServiceProvider.overrideWithValue(service),
    ],
    child: MaterialApp(
      localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate],
      supportedLocales: const [Locale('en')],
      onGenerateRoute: (settings) {
        pushed.add(settings.name!);
        return MaterialPageRoute<void>(settings: settings, builder: (_) => Scaffold(body: Text('ROUTE ${settings.name}')));
      },
      home: const DeviceBindingGate(child: Scaffold(body: Text('CART AND SHIFT CONTROLS'))),
    ),
  ));
  await tester.pumpAndSettle();
  return pushed;
}

void main() {
  const cart = 'CART AND SHIFT CONTROLS';

  testWidgets('a bound device opens the page', (tester) async {
    await _pump(tester, _cashier, FakeDeviceService((_) => boundDeviceJson()));
    expect(find.text(cart), findsOneWidget);
    expect(find.byKey(const ValueKey('device-gate-unbound-cashier')), findsNothing);
  });

  testWidgets('an unbound device, a cashier: blocked, "ask a manager", no cart, no setup button', (tester) async {
    await _pump(tester, _cashier, FakeDeviceService((_) => unboundDeviceJson));
    expect(find.text(cart), findsNothing);
    expect(find.byKey(const ValueKey('device-gate-unbound-cashier')), findsOneWidget);
    expect(find.text('This device is not registered to a POS terminal. Please ask a system administrator.'), findsOneWidget);
    expect(find.byKey(const ValueKey('device-gate-open-setup')), findsNothing);
    expect(find.byKey(const ValueKey('device-gate-refresh')), findsOneWidget);
    expect(find.byKey(const ValueKey('device-gate-logout')), findsOneWidget);
  });

  testWidgets('an unbound device, a holder of SHIFTS_REGISTERS_BIND_DEVICE: "Device Not Bound" with a button to Register & POS Device', (tester) async {
    final pushed = await _pump(tester, _manager, FakeDeviceService((_) => unboundDeviceJson));
    expect(find.text(cart), findsNothing);
    expect(find.text('Device Not Bound'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('device-gate-open-setup')));
    await tester.pumpAndSettle();
    expect(pushed, contains('/register-device'));
  });

  testWidgets('Check again reloads the device: once a manager has bound it, the page opens', (tester) async {
    final service = FakeDeviceService((call) => call == 0 ? unboundDeviceJson : boundDeviceJson());
    await _pump(tester, _cashier, service);
    expect(find.text(cart), findsNothing);
    await tester.tap(find.byKey(const ValueKey('device-gate-refresh')));
    await tester.pumpAndSettle();
    expect(find.text(cart), findsOneWidget);
    expect(service.calls, 2);
  });

  testWidgets('a device that could not be checked stays closed, with a retry', (tester) async {
    final service = FakeDeviceService((call) => call == 0 ? throw Exception('offline') : boundDeviceJson());
    await _pump(tester, _cashier, service);
    expect(find.text(cart), findsNothing);
    expect(find.byKey(const ValueKey('device-gate-load-failed')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('device-gate-refresh')));
    await tester.pumpAndSettle();
    expect(find.text(cart), findsOneWidget);
  });

  testWidgets('nobody signed in: the gate stays out of the way', (tester) async {
    await _pump(tester, null, FakeDeviceService((_) => unboundDeviceJson));
    expect(find.text(cart), findsOneWidget);
  });

  group('approved exception: the Dashboard lets top management through on any device', () {
    Future<void> pumpDashboardGate(WidgetTester tester, User user, {required bool allStores}) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => user),
          deviceRegisterServiceProvider.overrideWithValue(FakeDeviceService((_) => unboundDeviceJson)),
          storePolicyProvider.overrideWith((ref) => StorePolicy(allStoresAccess: allStores)),
        ],
        child: const MaterialApp(
          localizationsDelegates: [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate],
          supportedLocales: [Locale('en')],
          home: DeviceBindingGate(allowTopManagement: true, child: Scaffold(body: Text('DASHBOARD'))),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('top management (all-stores access) on an unbound device: the page opens', (tester) async {
      await pumpDashboardGate(tester, _manager, allStores: true);
      expect(find.text('DASHBOARD'), findsOneWidget);
    });

    testWidgets('a branch manager (one store) on an unbound device: still the gate, with the setup button', (tester) async {
      await pumpDashboardGate(tester, _manager, allStores: false);
      expect(find.text('DASHBOARD'), findsNothing);
      expect(find.byKey(const ValueKey('device-gate-open-setup')), findsOneWidget);
    });

    testWidgets('without allowTopManagement (the Register) top management is gated like everyone', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => _manager),
          deviceRegisterServiceProvider.overrideWithValue(FakeDeviceService((_) => unboundDeviceJson)),
          storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
        ],
        child: const MaterialApp(
          localizationsDelegates: [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate],
          supportedLocales: [Locale('en')],
          home: DeviceBindingGate(child: Scaffold(body: Text(cart))),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text(cart), findsNothing);
    });
  });

  group('Owner Open Register UX (Back navigation & 1-tap Quick Bind)', () {
    testWidgets('pushed over Dashboard: shows Back button that returns to Dashboard', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => _manager),
          deviceRegisterServiceProvider.overrideWithValue(FakeDeviceService((_) => unboundDeviceJson)),
        ],
        child: MaterialApp(
          localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate],
          supportedLocales: const [Locale('en')],
          routes: {
            '/pos': (_) => const DeviceBindingGate(child: Scaffold(body: Text(cart))),
          },
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => Navigator.of(ctx).pushNamed('/pos'),
                child: const Text('GO_POS'),
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('GO_POS'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('device-gate-unbound-manager')), findsOneWidget);
      expect(find.byKey(const ValueKey('device-gate-appbar')), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('GO_POS'), findsOneWidget);
    });

    testWidgets('Bind Register & Open binds selected register inline and unlocks POS screen', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final bindService = _BindableFakeDeviceService();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => _manager),
          deviceRegisterServiceProvider.overrideWithValue(bindService),
        ],
        child: const MaterialApp(
          localizationsDelegates: [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate],
          supportedLocales: [Locale('en')],
          home: DeviceBindingGate(child: Scaffold(body: Text(cart))),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text(cart), findsNothing);
      await tester.tap(find.byKey(const ValueKey('device-gate-quick-bind')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('device-gate-quick-bind-dialog')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('quick-bind-register-10')));
      await tester.pumpAndSettle();

      expect(bindService.boundRegisterId, 10);
      expect(find.text(cart), findsOneWidget);
    });
  });

  group('Flexible / Easy Mode (requireDeviceRegisterBinding = false)', () {
    testWidgets('when StorePolicy.requireDeviceRegisterBinding is false, unbound cashier opens POS immediately', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => _cashier),
          deviceRegisterServiceProvider.overrideWithValue(FakeDeviceService((_) => unboundDeviceJson)),
          storePolicyProvider.overrideWith((ref) => const StorePolicy(requireDeviceRegisterBinding: false)),
        ],
        child: const MaterialApp(
          localizationsDelegates: [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate],
          supportedLocales: [Locale('en')],
          home: DeviceBindingGate(child: Scaffold(body: Text(cart))),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text(cart), findsOneWidget);
      expect(find.byKey(const ValueKey('device-gate-unbound-cashier')), findsNothing);
    });

    testWidgets('when /api/devices/current says requireRegisterBinding=false, unbound cashier opens POS immediately', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => _cashier),
          deviceRegisterServiceProvider.overrideWithValue(FakeDeviceService((_) => <String, dynamic>{
                'terminalId': 'term-easy-1',
                'knownDevice': true,
                'bound': false,
                'requireRegisterBinding': false,
              })),
        ],
        child: const MaterialApp(
          localizationsDelegates: [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate],
          supportedLocales: [Locale('en')],
          home: DeviceBindingGate(child: Scaffold(body: Text(cart))),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text(cart), findsOneWidget);
    });

    testWidgets('when binding is required but showPosDeviceControls=false, Open Setup link is hidden to avoid No Access', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => _manager),
          deviceRegisterServiceProvider.overrideWithValue(FakeDeviceService((_) => unboundDeviceJson)),
          storePolicyProvider.overrideWith((ref) => const StorePolicy(
                requireDeviceRegisterBinding: true,
                showPosDeviceControls: false,
              )),
        ],
        child: const MaterialApp(
          localizationsDelegates: [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate],
          supportedLocales: [Locale('en')],
          home: DeviceBindingGate(child: Scaffold(body: Text(cart))),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('device-gate-unbound-manager')), findsOneWidget);
      expect(find.byKey(const ValueKey('device-gate-quick-bind')), findsOneWidget);
      expect(find.byKey(const ValueKey('device-gate-open-setup')), findsNothing);
    });
  });
}

class _BindableFakeDeviceService extends DeviceRegisterService {
  _BindableFakeDeviceService() : super(ApiService());

  int? boundRegisterId;

  @override
  Future<DeviceRegisterContext> fetchCurrent() async {
    if (boundRegisterId != null) {
      return DeviceRegisterContext.fromJson(boundDeviceJson());
    }
    return DeviceRegisterContext.fromJson(<String, dynamic>{
      'terminalId': 'term-owner-1',
      'knownDevice': true,
      'bound': false,
      'device': <String, dynamic>{'deviceId': 42, 'terminalId': 'term-owner-1'},
    });
  }

  @override
  Future<List<RegisterOption>> listRegisters() async => const <RegisterOption>[
        RegisterOption(id: 10, code: 'REG-1', name: 'Front Counter', storeId: 1, storeName: 'Main Store', active: true, inUse: false),
      ];

  @override
  Future<void> bind(final int deviceId, final int registerId) async {
    boundRegisterId = registerId;
  }
}
