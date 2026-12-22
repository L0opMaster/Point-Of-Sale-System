import 'package:admin_panel_flutter_web/core/auth/auth_service.dart';
import 'package:admin_panel_flutter_web/core/auth/session_provider.dart';
import 'package:admin_panel_flutter_web/features/access/access_api.dart';
import 'package:admin_panel_flutter_web/features/access/permission_catalog_screen.dart';
import 'package:admin_panel_flutter_web/features/shell/nav_registry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

void main() {
  testWidgets('PermissionCatalogScreen renders row index, quick-index chips, and pagination bar', (tester) async {
    tester.view.physicalSize = const Size(1440, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final perms = <PermissionInfo>[
      for (int i = 1; i <= 30; i++)
        PermissionInfo('CUSTOM_PERM_${i.toString().padLeft(2, '0')}', 'Desc $i'),
    ];
    const owner = AdminUser(
      id: 1,
      email: 'owner@kaknnea.local',
      fullName: 'Owner',
      roles: ['OWNER'],
      permissions: ['ROLES_CATALOG_VIEW', 'ROLES_VIEW'],
      enabledModules: [ModuleKeys.finance],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(owner),
          permissionCatalogProvider.overrideWith((_) async => perms),
          rolesProvider.overrideWith((_) async => const []),
        ],
        child: const MaterialApp(home: Scaffold(body: PermissionCatalogScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('catalog-index-all')), findsOneWidget);
    expect(find.byKey(const ValueKey('pagination-summary')), findsOneWidget);
    expect(find.text('Showing 1–25 of 30'), findsOneWidget);
    expect(find.text('Page 1 of 2'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('pagination-next')));
    await tester.tap(find.byKey(const ValueKey('pagination-next')));
    await tester.pumpAndSettle();

    expect(find.text('Showing 26–30 of 30'), findsOneWidget);
    expect(find.text('Page 2 of 2'), findsOneWidget);
  });

  test('NavRegistry hides disabled module routes even if user holds permissions', () {
    const ownerNoInventory = AdminUser(
      id: 1,
      email: 'owner@kaknnea.local',
      fullName: 'Owner',
      roles: ['OWNER'],
      permissions: ['INV_STOCK_LEVELS_VIEW', 'INV_PURCHASES_VIEW', 'ROLES_CATALOG_VIEW'],
      enabledModules: [ModuleKeys.finance],
    );
    final routes = NavRegistry.visibleFor(ownerNoInventory).expand((s) => s.routes).toSet();
    expect(routes.contains('inventory'), isFalse);
    expect(routes.contains('purchase-orders'), isFalse);
    expect(routes.contains('permission'), isTrue);
  });

  test('NavRegistry keeps devices & stores-registers in Admin Web when showPosDeviceControls is false', () {
    final ownerNoPosControls = AdminUser.fromJson({
      'id': 1,
      'email': 'owner@kaknnea.local',
      'fullName': 'Owner',
      'roles': ['OWNER'],
      'permissions': ['SHIFTS_REGISTERS_VIEW', 'SHIFTS_REGISTERS_MANAGE', 'SHIFTS_REGISTERS_BIND_DEVICE'],
      'enabledModules': [ModuleKeys.selfServiceTerminals],
      'showPosDeviceControls': false,
      'requireDevicePlacement': false,
      'requireDeviceRegisterBinding': false,
      'requireDeviceSecret': false,
    });
    expect(ownerNoPosControls.showPosDeviceControls, isFalse);
    expect(ownerNoPosControls.requireDeviceSecret, isFalse);
    final routes = NavRegistry.visibleFor(ownerNoPosControls).expand((s) => s.routes).toSet();
    expect(routes.contains('devices'), isTrue);
    expect(routes.contains('stores-registers'), isTrue);

    final ownerNoTerminalsModule = AdminUser.fromJson({
      ...ownerNoPosControls.toJson(),
      'enabledModules': const <String>[],
    });
    final hiddenRoutes = NavRegistry.visibleFor(ownerNoTerminalsModule).expand((s) => s.routes).toSet();
    expect(hiddenRoutes.contains('devices'), isFalse);
    expect(hiddenRoutes.contains('stores-registers'), isFalse);

    final withBranches = AdminUser.fromJson({
      ...ownerNoPosControls.toJson(),
      'enabledModules': [ModuleKeys.selfServiceBranches],
    });
    final branchRoutes = NavRegistry.visibleFor(withBranches).expand((s) => s.routes).toSet();
    expect(branchRoutes.contains('devices'), isFalse);
    expect(branchRoutes.contains('stores-registers'), isTrue);
  });
}
