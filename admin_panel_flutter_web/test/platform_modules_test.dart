import 'package:admin_panel_flutter_web/core/auth/session_provider.dart';
import 'package:admin_panel_flutter_web/core/auth/session_store.dart';
import 'package:admin_panel_flutter_web/features/shell/nav_registry.dart';
import 'package:admin_panel_flutter_web/features/shell/nav_state.dart';
import 'package:admin_panel_flutter_web/features/shell/web_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Platform Modules nav entry is visible only to SUPER_ADMIN', () {
    final entry = NavRegistry.entryOf('platform-modules')!;
    expect(entry.superAdminOnly, isTrue);
  });

  testWidgets('PlatformModulesScreen lists modules and toggles INVENTORY via PUT /api/platform/modules/INVENTORY', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final modulesPayload = [
      {
        'moduleKey': 'INVENTORY',
        'displayName': 'Inventory Management',
        'category': 'BUSINESS',
        'enabled': true,
        'requires': null,
        'requiredBy': ['PURCHASING'],
      },
      {
        'moduleKey': 'PURCHASING',
        'displayName': 'Purchasing & Suppliers',
        'category': 'BUSINESS',
        'enabled': true,
        'requires': 'INVENTORY',
        'requiredBy': const [],
      },
      {
        'moduleKey': 'SELF_SERVICE_TERMINALS',
        'displayName': 'Allow Client Terminal Management',
        'category': 'SCALING',
        'enabled': false,
        'requires': null,
        'requiredBy': const [],
      },
    ];

    final superAdminUser = userJson(
      permissions: const ['ROLES_VIEW', 'USERS_VIEW'],
      roles: const ['SUPER_ADMIN'],
    );
    final backend = FakeBackend({
      ...backendRoutes(permissions: const ['ROLES_VIEW', 'USERS_VIEW'], roles: const ['SUPER_ADMIN']),
      'GET /api/platform/modules': modulesPayload,
      'PUT /api/platform/modules/INVENTORY': modulesPayload,
      'PUT /api/platform/modules/PURCHASING': modulesPayload,
      'POST /api/platform/cache/clear': {'cleared': ['categories', 'stores', 'authorities']},
      'POST /api/platform/rate-limits/reset': {'resetBuckets': 2, 'scope': 'ALL'},
    });
    final store = MemorySessionStore(SavedSession(validToken, superAdminUser));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authServiceProvider.overrideWithValue(authWith(backend, store)),
        currentRouteProvider.overrideWith((_) => 'platform-modules'),
      ],
      child: const MaterialApp(home: WebShell()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Inventory Management'), findsOneWidget);
    expect(find.text('Requires: INVENTORY'), findsOneWidget);
    expect(find.text('Allow Client Terminal Management'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('module-switch-INVENTORY')));
    await tester.pumpAndSettle();

    expect(backend.requests.where((r) => r.method == 'PUT' && r.path == '/api/platform/modules/INVENTORY'), hasLength(1));

    // Tap Reset Rate Limits -> POST /api/platform/rate-limits/reset
    await tester.tap(find.byKey(const ValueKey('platform-reset-rate-limits')));
    await tester.pumpAndSettle();
    expect(backend.requests.where((r) => r.method == 'POST' && r.path == '/api/platform/rate-limits/reset'), hasLength(1));

    // Tap Clear All Caches -> POST /api/platform/cache/clear
    await tester.tap(find.byKey(const ValueKey('platform-clear-cache')));
    await tester.pumpAndSettle();
    expect(backend.requests.where((r) => r.method == 'POST' && r.path == '/api/platform/cache/clear'), hasLength(1));

    // Verify 1-click Cafe Package Presets are visible
    expect(find.byKey(const ValueKey('preset-cafe-starter')), findsOneWidget);
    expect(find.byKey(const ValueKey('preset-cafe-inventory')), findsOneWidget);
    expect(find.byKey(const ValueKey('preset-full-restaurant')), findsOneWidget);

    // When /api/platform/security-policy fails (404), it shows an explicit error + Retry instead of a misleading OFF switch
    expect(find.byKey(const ValueKey('policy-error-require-device-placement')), findsOneWidget);
    expect(find.byKey(const ValueKey('policy-switch-require-device-placement')), findsNothing);
  });

  testWidgets('PlatformModulesScreen loads and toggles POS Device & Register Control Policy via PUT /api/platform/security-policy', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final superAdminUser = userJson(
      permissions: const ['ROLES_VIEW', 'USERS_VIEW'],
      roles: const ['SUPER_ADMIN'],
    );
    final routes = <String, Object>{
      ...backendRoutes(permissions: const ['ROLES_VIEW', 'USERS_VIEW'], roles: const ['SUPER_ADMIN']),
      'GET /api/platform/modules': [
        {
          'moduleKey': 'SELF_SERVICE_TERMINALS',
          'displayName': 'Allow Client Terminal Management',
          'category': 'SCALING',
          'enabled': false,
          'requires': null,
          'requiredBy': const [],
        },
      ],
      'PUT /api/platform/modules/SELF_SERVICE_TERMINALS': [
        {
          'moduleKey': 'SELF_SERVICE_TERMINALS',
          'displayName': 'Allow Client Terminal Management',
          'category': 'SCALING',
          'enabled': true,
          'requires': null,
          'requiredBy': const [],
        },
      ],
      'GET /api/platform/security-policy': {
        'requireDevicePlacement': true,
        'requireDeviceRegisterBinding': true,
        'showPosDeviceControls': true,
        'requireDeviceSecret': false,
        'source': 'SUPER_ADMIN_OVERRIDE',
      },
      'PUT /api/platform/security-policy': {
        'requireDevicePlacement': false,
        'requireDeviceRegisterBinding': false,
        'showPosDeviceControls': false,
        'requireDeviceSecret': false,
        'source': 'SUPER_ADMIN_OVERRIDE',
      },
    };
    final backend = FakeBackend(routes);
    final store = MemorySessionStore(SavedSession(validToken, superAdminUser));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authServiceProvider.overrideWithValue(authWith(backend, store)),
        currentRouteProvider.overrideWith((_) => 'platform-modules'),
      ],
      child: const MaterialApp(home: WebShell()),
    ));
    await tester.pumpAndSettle();

    // Since showPosDeviceControls is true while SELF_SERVICE_TERMINALS is false, warning banner shows
    expect(find.byKey(const ValueKey('policy-terminals-disabled-warning')), findsOneWidget);

    final switchTileFinder = find.byKey(const ValueKey('policy-switch-require-device-placement'));
    expect(switchTileFinder, findsOneWidget);
    expect(tester.widget<SwitchListTile>(switchTileFinder).value, isTrue);
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('policy-switch-require-device-register-binding'))).value, isTrue);
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('policy-switch-show-pos-device-controls'))).value, isTrue);
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('policy-switch-require-device-secret'))).value, isFalse);

    // Tap Standard Multi-Register preset -> enables SELF_SERVICE_TERMINALS too
    routes['GET /api/platform/security-policy'] = {
      'requireDevicePlacement': false,
      'requireDeviceRegisterBinding': true,
      'showPosDeviceControls': true,
      'requireDeviceSecret': false,
      'source': 'SUPER_ADMIN_OVERRIDE',
    };
    await tester.tap(find.byKey(const ValueKey('policy-preset-standard')));
    await tester.pumpAndSettle();

    expect(
      backend.requests.where((r) => r.method == 'PUT' && r.path == '/api/platform/modules/SELF_SERVICE_TERMINALS'),
      hasLength(1),
    );

    // Tap Simple / Easy Mode preset -> updates all 4 switches to false
    routes['GET /api/platform/security-policy'] = {
      'requireDevicePlacement': false,
      'requireDeviceRegisterBinding': false,
      'showPosDeviceControls': false,
      'requireDeviceSecret': false,
      'source': 'SUPER_ADMIN_OVERRIDE',
    };
    await tester.tap(find.byKey(const ValueKey('policy-preset-easy-mode')));
    await tester.pumpAndSettle();

    final putReqs = backend.requests.where((r) => r.method == 'PUT' && r.path == '/api/platform/security-policy').toList();
    expect(putReqs, hasLength(2));
    final body = putReqs.last.data as Map<String, dynamic>;
    expect(body['requireDevicePlacement'], isFalse);
    expect(body['requireDeviceRegisterBinding'], isFalse);
    expect(body['showPosDeviceControls'], isFalse);
    expect(body['requireDeviceSecret'], isFalse);
    expect(tester.widget<SwitchListTile>(switchTileFinder).value, isFalse);
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('policy-switch-require-device-register-binding'))).value, isFalse);
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('policy-switch-show-pos-device-controls'))).value, isFalse);
  });
}
