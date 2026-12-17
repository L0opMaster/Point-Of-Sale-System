// The last Administration views: New role (POST /api/roles), Grant all (only ROLES_GRANT_ALL or OWNER), the Permission Catalog and the Role
// Audit History.
import 'package:admin_panel_flutter_web/core/auth/auth_service.dart';
import 'package:admin_panel_flutter_web/features/access/access_api.dart';
import 'package:admin_panel_flutter_web/features/access/permission_catalog_screen.dart';
import 'package:admin_panel_flutter_web/features/access/role_dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/admin_fixtures.dart';
import 'support/fake_backend.dart';

const List<String> _roleAdmin = [...adminPermissions, 'ROLES_CREATE', 'ROLES_AUDIT_VIEW', 'ROLES_GRANT_ALL'];

const _audit = [
  {'id': 3, 'createdAt': '2026-10-29T09:30:00', 'action': 'REVOKE', 'roleName': 'CASHIER', 'permission': 'POS_RECEIPTS_VOID', 'changedBy': 'owner@k', 'reason': 'too risky'},
  {'id': 2, 'createdAt': '2026-10-29T09:00:00', 'action': 'ASSIGN_ROLE', 'roleName': 'MANAGER', 'userEmail': 'sok@k', 'changedBy': 'owner@k'},
  {'id': 1, 'createdAt': '2026-10-28T17:00:00', 'action': 'CREATE', 'roleName': 'AUDITOR', 'changedBy': 'owner@k'},
];

AdminUser _user(List<String> permissions, {List<String> roles = const [], bool allStores = true}) =>
    AdminUser(id: 1, email: 'u@k', fullName: 'U', roles: roles, permissions: permissions, allStoresAccess: allStores);

Future<void> _openRole(WidgetTester tester, String role) async {
  await openAdminPage(tester, 'accessRole');
  await tester.tap(find.byKey(ValueKey('role-open-$role')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('role names', () {
    test('normalised as the server stores them', () {
      expect(normalizeRoleName(' store supervisor '), 'STORE_SUPERVISOR');
      expect(normalizeRoleName('Night-Shift lead'), 'NIGHT_SHIFT_LEAD');
    });

    test('checked before sending: shape, protected names, authority prefixes', () {
      expect(roleNameProblem('STORE_SUPERVISOR'), isNull);
      for (final bad in ['', 'X', '9LIVES', 'BAD!', 'OWNER', 'SYSTEM_ADMIN', 'ROLE_X', 'PERM_X', 'A' * 51]) {
        expect(roleNameProblem(bad), isNotNull, reason: bad);
      }
    });
  });

  group('who may', () {
    test('create a role: ROLES_CREATE and the all-stores scope', () {
      expect(UserAccess.canCreateRoles(_user(['ROLES_CREATE'])), isTrue);
      expect(UserAccess.canCreateRoles(_user(['ROLES_CREATE'], allStores: false)), isFalse, reason: 'a branch manager');
      expect(UserAccess.canCreateRoles(_user(['ROLES_PERMISSIONS_EDIT'])), isFalse);
    });

    test('grant all: ROLES_GRANT_ALL or OWNER only, never on OWNER, SYSTEM_ADMIN for an owner only', () {
      expect(UserAccess.canGrantAll(_user(['ROLES_GRANT_ALL']), 'CASHIER'), isTrue);
      expect(UserAccess.canGrantAll(_user(const [], roles: ['OWNER']), 'CASHIER'), isTrue);
      expect(UserAccess.canGrantAll(_user(['ROLES_PERMISSIONS_EDIT', 'ROLES_VIEW']), 'CASHIER'), isFalse);
      expect(UserAccess.canGrantAll(_user(['ROLES_GRANT_ALL'], allStores: false), 'CASHIER'), isFalse);
      expect(UserAccess.canGrantAll(_user(const [], roles: ['OWNER']), 'OWNER'), isFalse);
      expect(UserAccess.canGrantAll(_user(['ROLES_GRANT_ALL']), 'SYSTEM_ADMIN'), isFalse);
      expect(UserAccess.canGrantAll(_user(const [], roles: ['OWNER']), 'SYSTEM_ADMIN'), isTrue);
    });
  });

  group('New role', () {
    testWidgets('only with ROLES_CREATE and the all-stores scope', (tester) async {
      await pumpAdmin(tester);
      await openAdminPage(tester, 'accessRole');
      expect(find.byKey(const ValueKey('roles-new')), findsNothing, reason: 'no ROLES_CREATE');
    });

    testWidgets('a branch manager holding ROLES_CREATE gets no button (templates are top management\'s)', (tester) async {
      await pumpAdmin(tester, permissions: _roleAdmin, allStoresAccess: false, myStores: [adminStores.first]);
      await openAdminPage(tester, 'accessRole');
      expect(find.byKey(const ValueKey('roles-new')), findsNothing);
    });

    testWidgets('creates the role under its normalised name from a copy, then opens it', (tester) async {
      final backend = await pumpAdmin(tester, permissions: _roleAdmin, extra: {
        'POST /api/roles': {'id': 9, 'name': 'STORE_SUPERVISOR', 'permissions': [{'name': 'POS_REGISTER_VIEW'}, {'name': 'POS_SALE'}]},
      });
      await openAdminPage(tester, 'accessRole');
      await tester.tap(find.byKey(const ValueKey('roles-new')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('new-role-name')), 'store supervisor');
      await tester.pump();
      expect(find.text('Saved as STORE_SUPERVISOR'), findsOneWidget);
      await pickOption(tester, find.byKey(const ValueKey('new-role-copy-from')), 'A copy of CASHIER (2)');
      await tester.tap(find.byKey(const ValueKey('new-role-create')));
      await tester.pumpAndSettle();

      expect(lastBody(backend, 'POST', '/api/roles'), {
        'name': 'STORE_SUPERVISOR',
        'permissions': ['POS_REGISTER_VIEW', 'POS_SALE'],
        'reason': 'copied from CASHIER',
      });
      expect(tester.widget<Text>(find.byKey(const ValueKey('form-title'))).data, 'Role · STORE_SUPERVISOR', reason: 'straight on to its permissions');
    });

    testWidgets('a protected or existing name is caught before sending; the server\'s 409 shows at the field', (tester) async {
      final backend = await pumpAdmin(tester, permissions: _roleAdmin, extra: {
        'POST /api/roles': const FakeReply(409, {'code': 'ROLE_NAME_TAKEN', 'message': 'A role named AUDITOR already exists'}),
      });
      await openAdminPage(tester, 'accessRole');
      await tester.tap(find.byKey(const ValueKey('roles-new')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('new-role-name')), 'owner');
      await tester.tap(find.byKey(const ValueKey('new-role-create')));
      await tester.pumpAndSettle();
      expect(find.text('OWNER is a protected role'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('new-role-name')), 'cashier');
      await tester.tap(find.byKey(const ValueKey('new-role-create')));
      await tester.pumpAndSettle();
      expect(find.text('A role named CASHIER already exists'), findsOneWidget);
      expect(backend.requests.where((r) => r.method == 'POST' && r.path == '/api/roles'), isEmpty);

      await tester.enterText(find.byKey(const ValueKey('new-role-name')), 'auditor');
      await tester.tap(find.byKey(const ValueKey('new-role-create')));
      await tester.pumpAndSettle();
      expect(find.text('A role named AUDITOR already exists'), findsOneWidget, reason: "someone else's new role");
      expect(find.byKey(const ValueKey('new-role-dialog')), findsOneWidget, reason: 'the dialog stays open');
    });
  });

  group('Grant all', () {
    testWidgets('an owner grants a role every permission after confirming', (tester) async {
      final backend = await pumpAdmin(tester, extra: {
        'PUT /api/roles/2/permissions/grant-all': {
          'id': 2,
          'name': 'CASHIER',
          'permissions': [for (final p in adminCatalogue) {'name': p['name']}],
        },
      });
      await _openRole(tester, 'CASHIER');
      await tester.tap(find.byKey(const ValueKey('role-grant-all')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('grant-all-confirm')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('grant-all-go')));
      await tester.pumpAndSettle();
      expect(backend.requests.where((r) => r.method == 'PUT' && r.path == '/api/roles/2/permissions/grant-all'), hasLength(1));
      expect(find.text('5 of 5 permissions on'), findsOneWidget, reason: 'the tree shows the new state');
      expect(find.text('CASHIER now has every permission'), findsOneWidget);
    });

    testWidgets('cancelling sends nothing', (tester) async {
      final backend = await pumpAdmin(tester);
      await _openRole(tester, 'CASHIER');
      await tester.tap(find.byKey(const ValueKey('role-grant-all')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(backend.requests.where((r) => r.path.endsWith('/grant-all')), isEmpty);
    });

    testWidgets('no button without ROLES_GRANT_ALL for a non-owner, and never on OWNER', (tester) async {
      await pumpAdmin(tester, roles: const ['MANAGER']);
      await _openRole(tester, 'CASHIER');
      expect(find.byKey(const ValueKey('role-grant-all')), findsNothing);
    });

    testWidgets('a holder of ROLES_GRANT_ALL who is not an owner gets it', (tester) async {
      await pumpAdmin(tester, permissions: _roleAdmin, roles: const ['MANAGER']);
      await _openRole(tester, 'CASHIER');
      expect(find.byKey(const ValueKey('role-grant-all')), findsOneWidget);
    });

    testWidgets('the OWNER role never offers it', (tester) async {
      await pumpAdmin(tester);
      await _openRole(tester, 'OWNER');
      expect(find.byKey(const ValueKey('role-grant-all')), findsNothing);
    });
  });

  group('Permission Catalog', () {
    test('each permission placed on its menu, actions under their screen, the rest in Other, legacy apart', () {
      final entries = buildCatalog([for (final p in adminCatalogue) PermissionInfo('${p['name']}', p['description'])]);
      final sell = entries.firstWhere((e) => e.name == 'POS_REGISTER_SELL');
      expect((sell.groupId, sell.kind, sell.screen), ('pos', 'Action', 'Register'));
      expect(entries.firstWhere((e) => e.name == 'POS_REGISTER_VIEW').kind, 'Screen');
      expect(entries.firstWhere((e) => e.name == 'CUSTOM_THING').groupId, 'other');
      expect(entries.firstWhere((e) => e.name == 'POS_SALE').legacy, isTrue);
    });

    testWidgets('grouped tables with what each permission does and who holds it; legacy on request; searchable', (tester) async {
      await pumpAdmin(tester);
      await openAdminPage(tester, 'permission');
      expect(find.byKey(const ValueKey('catalog-index-pos')), findsOneWidget);
      expect(find.byKey(const ValueKey('catalog-index-other')), findsOneWidget);
      expect(find.byKey(const ValueKey('catalog-index-legacy')), findsNothing);
      expect(find.text('A custom permission'), findsOneWidget);
      expect(find.text('OWNER, CASHIER'), findsOneWidget, reason: 'who holds POS_REGISTER_VIEW');
      expect(find.text('Action · Register'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('catalog-legacy')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('catalog-row-POS_SALE')), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('catalog-search')), 'custom');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('catalog-row-POS_REGISTER_VIEW')), findsNothing);
      expect(find.byKey(const ValueKey('catalog-row-CUSTOM_THING')), findsOneWidget);
      expect(find.text('1 of 6 permissions'), findsOneWidget);
    });
  });

  group('Role Audit History', () {
    testWidgets('opened from Roles: a table of changes, filterable, with how many lines to read', (tester) async {
      final backend = await pumpAdmin(tester, permissions: _roleAdmin, extra: {'/api/roles/audit': _audit});
      await openAdminPage(tester, 'accessRole');
      await tester.tap(find.byKey(const ValueKey('roles-audit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('audit-table')), findsOneWidget);
      expect(find.text('Revoked POS_RECEIPTS_VOID from CASHIER'), findsOneWidget);
      expect(find.text('Gave sok@k the role MANAGER'), findsOneWidget);
      expect(find.text('Created the role AUDITOR'), findsOneWidget);
      expect(find.text('too risky'), findsOneWidget);
      expect(backend.to('/api/roles/audit').last.queryParameters['limit'], 200);

      await pickOption(tester, find.byKey(const ValueKey('audit-action')), 'REVOKE');
      expect(find.text('1 of 3 changes'), findsOneWidget);

      await pickOption(tester, find.byKey(const ValueKey('audit-limit')), 'Newest 500');
      expect(backend.to('/api/roles/audit').last.queryParameters['limit'], 500);

      await tester.tap(find.byKey(const ValueKey('audit-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('roles-table')), findsOneWidget);
    });

    testWidgets('no Audit history button without ROLES_AUDIT_VIEW', (tester) async {
      await pumpAdmin(tester);
      await openAdminPage(tester, 'accessRole');
      expect(find.byKey(const ValueKey('roles-audit')), findsNothing);
    });
  });
}
