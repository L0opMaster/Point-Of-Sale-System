import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/role_model.dart';
import 'package:frontend_flutter_pos/features/pos/models/user_account_model.dart';
import 'package:frontend_flutter_pos/features/pos/screens/role_audit_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/role_management_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/user_account_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/role_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/user_account_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

final _l10n = AppLocalizationsEn();

PermissionModel _p(int id, String name) => PermissionModel(id: id, name: name, description: '$name description');

final _permissions = [
  _p(1, 'VOID_SALE'),
  _p(2, 'CASH_EVENT'),
  _p(3, 'HELD_TICKET_RELEASE'),
  _p(4, 'SETTINGS_TAX_MANAGE'),
  _p(5, 'ROLES_VIEW'),
];

RoleModel _role(int id, String name, List<PermissionModel> p) => RoleModel(id: id, name: name, permissions: p);

class _FakeRoles extends RoleService {
  _FakeRoles({required this.access, this.saveError, this.audit = const []});

  final RoleAccess access;
  final Object? saveError;
  final List<RoleAuditEntry> audit;
  final List<(int, List<String>, String?)> saved = [];

  List<RoleModel> roles = [
    _role(1, 'OWNER', _permissions),
    _role(2, 'MANAGER', [_permissions[0], _permissions[1], _permissions[2]]),
    _role(3, 'SYSTEM_ADMIN', [_permissions[3], _permissions[4]]),
    _role(4, 'CASHIER', [_permissions[0]]),
  ];

  @override
  Future<List<RoleModel>> listRoles() async => roles;
  @override
  Future<List<PermissionModel>> listPermissions() async => _permissions;
  @override
  Future<RoleAccess> getAccess() async => access;
  @override
  Future<List<RoleAuditEntry>> listAudit({int limit = 200}) async => audit;
  @override
  Future<RoleModel> updateRolePermissions(int roleId, List<String> permissionNames, {String? reason}) async {
    if (saveError != null) throw saveError!;
    saved.add((roleId, permissionNames, reason));
    return roles.firstWhere((r) => r.id == roleId);
  }
}

const _ownerAccess = RoleAccess(
  known: true,
  editable: {'MANAGER', 'SYSTEM_ADMIN', 'CASHIER'},
  assignable: {'OWNER', 'MANAGER', 'SYSTEM_ADMIN', 'CASHIER'},
);
const _sysAdminAccess = RoleAccess(
  known: true,
  editable: {'MANAGER', 'CASHIER'},
  assignable: {'MANAGER', 'CASHIER'},
);

ApiService _deadApi() => ApiService.forTesting(Dio(BaseOptions(baseUrl: 'http://pos.test'))..httpClientAdapter = _Dead());

class _Dead implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(options, requestStream, cancelFuture) async => ResponseBody.fromString('{}', 500);
  @override
  void close({bool force = false}) {}
}

Future<void> _pumpScreen(WidgetTester tester, Widget screen, List<Override> overrides) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1400, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(), // a fresh container each pump (one test pumps several callers)
    // the signed-in user: an owner, who holds every permission, unless a test sends its own (a later override wins)
    overrides: [
      apiServiceProvider.overrideWithValue(_deadApi()),
      currentUserProvider.overrideWithValue(const User(id: 9, email: 'owner@kaknnea.local', fullName: 'Owner', roles: ['OWNER'], permissions: kOwnerPermissions)),
      ...overrides,
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: screen,
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _openRole(WidgetTester tester, String name) async {
  await tester.tap(find.text(name));
  await tester.pumpAndSettle();
}

bool _switchEnabled(WidgetTester tester, String permission) =>
    tester.widget<SwitchListTile>(find.byKey(ValueKey('permission-switch-$permission'))).onChanged != null;

void main() {
  group('role screen: its buttons follow the V198 rights', () {
    testWidgets('ROLES_VIEW alone: the roles are listed, the editor is read only with its own reason, and there is no History button', (tester) async {
      final roles = _FakeRoles(access: _ownerAccess);
      await _pumpScreen(tester, const RoleManagementScreen(), [
        roleServiceProvider.overrideWithValue(roles),
        currentUserProvider.overrideWithValue(const User(id: 8, email: 'v@k', fullName: 'V', roles: ['X'], permissions: ['ROLES_VIEW'])),
      ]);
      expect(find.byKey(const ValueKey('role-audit-button')), findsNothing);
      await _openRole(tester, 'MANAGER');
      expect(find.text(_l10n.roleEditNeedsPermission), findsOneWidget);
      expect(_switchEnabled(tester, 'VOID_SALE'), isFalse);
      expect(find.byKey(const ValueKey('role-editor-save')), findsNothing);
    });

    testWidgets('ROLES_PERMISSIONS_EDIT edits; ROLES_AUDIT_VIEW alone brings the History button', (tester) async {
      for (final permissions in [const ['ROLES_VIEW', 'ROLES_PERMISSIONS_EDIT'], const ['ROLES_PERMISSIONS_EDIT']]) {
        await _pumpScreen(tester, const RoleManagementScreen(), [
          roleServiceProvider.overrideWithValue(_FakeRoles(access: _ownerAccess)),
          currentUserProvider.overrideWithValue(User(id: 8, email: 'e@k', fullName: 'E', roles: const ['X'], permissions: permissions)),
        ]);
        await _openRole(tester, 'MANAGER');
        expect(_switchEnabled(tester, 'VOID_SALE'), isTrue, reason: '$permissions');
        expect(find.text(_l10n.roleEditNeedsPermission), findsNothing);
      }
      await _pumpScreen(tester, const RoleManagementScreen(), [
        roleServiceProvider.overrideWithValue(_FakeRoles(access: _ownerAccess)),
        currentUserProvider.overrideWithValue(const User(id: 8, email: 'a@k', fullName: 'A', roles: ['X'], permissions: ['ROLES_VIEW', 'ROLES_AUDIT_VIEW'])),
      ]);
      expect(find.byKey(const ValueKey('role-audit-button')), findsOneWidget);
    });
  });

  group('role screen: OWNER is locked', () {
    testWidgets('the OWNER row says read only; its editor shows every switch but none can move, and there is no Save', (tester) async {
      final roles = _FakeRoles(access: _ownerAccess);
      await _pumpScreen(tester, const RoleManagementScreen(), [roleServiceProvider.overrideWithValue(roles)]);
      expect(find.byKey(const ValueKey('role-locked-OWNER')), findsOneWidget);
      expect(find.byKey(const ValueKey('role-locked-MANAGER')), findsNothing);
      await _openRole(tester, 'OWNER');
      expect(find.byKey(const ValueKey('role-locked-banner')), findsOneWidget);
      expect(find.text(_l10n.roleLockedOwner), findsOneWidget);
      for (final p in _permissions) {
        expect(find.byKey(ValueKey('permission-switch-${p.name}')), findsOneWidget);
        expect(_switchEnabled(tester, p.name), isFalse, reason: p.name);
      }
      expect(find.byKey(const ValueKey('role-editor-save')), findsNothing);
    });
  });

  group('role screen: a system administrator cannot edit OWNER or SYSTEM_ADMIN', () {
    testWidgets('both are read only, SYSTEM_ADMIN with the owner-only explanation; MANAGER and CASHIER are editable', (tester) async {
      final roles = _FakeRoles(access: _sysAdminAccess);
      await _pumpScreen(tester, const RoleManagementScreen(), [roleServiceProvider.overrideWithValue(roles)]);
      expect(find.byKey(const ValueKey('role-locked-OWNER')), findsOneWidget);
      expect(find.byKey(const ValueKey('role-locked-SYSTEM_ADMIN')), findsOneWidget);
      expect(find.byKey(const ValueKey('role-locked-MANAGER')), findsNothing);
      expect(find.byKey(const ValueKey('role-locked-CASHIER')), findsNothing);
      await _openRole(tester, 'SYSTEM_ADMIN');
      expect(find.text(_l10n.roleOwnerOnlyEdit), findsOneWidget);
      expect(find.byKey(const ValueKey('role-editor-save')), findsNothing);
      expect(_switchEnabled(tester, 'SETTINGS_TAX_MANAGE'), isFalse);
    });

    testWidgets('a branch manager (nothing editable) sees every role read only, with the Top Management explanation and no Save', (tester) async {
      final roles = _FakeRoles(access: const RoleAccess(editable: {}, assignable: {'CASHIER'}, known: true));
      await _pumpScreen(tester, const RoleManagementScreen(), [roleServiceProvider.overrideWithValue(roles)]);
      expect(find.byKey(const ValueKey('role-locked-MANAGER')), findsOneWidget);
      expect(find.byKey(const ValueKey('role-locked-CASHIER')), findsOneWidget);
      await _openRole(tester, 'CASHIER');
      expect(find.text(_l10n.roleTopManagementOnlyEdit), findsOneWidget);
      expect(find.byKey(const ValueKey('role-editor-save')), findsNothing);
      expect(_switchEnabled(tester, 'VOID_SALE'), isFalse);
    });

    testWidgets('an owner CAN edit SYSTEM_ADMIN', (tester) async {
      final roles = _FakeRoles(access: _ownerAccess);
      await _pumpScreen(tester, const RoleManagementScreen(), [roleServiceProvider.overrideWithValue(roles)]);
      expect(find.byKey(const ValueKey('role-locked-SYSTEM_ADMIN')), findsNothing);
      await _openRole(tester, 'SYSTEM_ADMIN');
      expect(find.byKey(const ValueKey('role-editor-save')), findsOneWidget);
    });
  });

  group('role screen: permissions grouped SALE / MANAGEMENT / BOTH with toggles', () {
    testWidgets('groups, a toggle, a reason, and Save sends exactly the chosen permissions', (tester) async {
      final roles = _FakeRoles(access: _ownerAccess);
      await _pumpScreen(tester, const RoleManagementScreen(), [roleServiceProvider.overrideWithValue(roles)]);
      await _openRole(tester, 'CASHIER');
      expect(find.byKey(const ValueKey('permission-group-sale')), findsOneWidget);
      expect(find.byKey(const ValueKey('permission-group-management')), findsOneWidget);
      expect(find.byKey(const ValueKey('permission-group-both')), findsOneWidget);
      expect(find.text(_l10n.roleGroupSale), findsOneWidget);
      // order: sale, then management, then both
      final saleY = tester.getTopLeft(find.byKey(const ValueKey('permission-group-sale'))).dy;
      final mgmtY = tester.getTopLeft(find.byKey(const ValueKey('permission-group-management'))).dy;
      final bothY = tester.getTopLeft(find.byKey(const ValueKey('permission-group-both'))).dy;
      expect(saleY < mgmtY && mgmtY < bothY, isTrue);
      // CASH_EVENT is a sale permission, SETTINGS_TAX_MANAGE management, HELD_TICKET_RELEASE both
      expect(tester.getTopLeft(find.byKey(const ValueKey('permission-switch-CASH_EVENT'))).dy, lessThan(mgmtY));
      expect(tester.getTopLeft(find.byKey(const ValueKey('permission-switch-SETTINGS_TAX_MANAGE'))).dy, greaterThan(mgmtY));
      expect(tester.getTopLeft(find.byKey(const ValueKey('permission-switch-HELD_TICKET_RELEASE'))).dy, greaterThan(bothY));

      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('permission-switch-VOID_SALE'))).value, isTrue);
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('permission-switch-CASH_EVENT'))).value, isFalse);
      await tester.tap(find.byKey(const ValueKey('permission-switch-CASH_EVENT')));
      await tester.enterText(find.byKey(const ValueKey('role-editor-reason')), 'cashier needs cash events');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('role-editor-save')));
      await tester.pumpAndSettle();

      expect(roles.saved, hasLength(1));
      expect(roles.saved.single.$1, 4);
      expect(roles.saved.single.$2.toSet(), {'VOID_SALE', 'CASH_EVENT'});
      expect(roles.saved.single.$3, 'cashier needs cash events');
      expect(find.byKey(const ValueKey('role-editor-save')), findsNothing, reason: 'the editor closed');
      expect(find.text(_l10n.roleSaved), findsOneWidget);
    });

    testWidgets('a refusal from the server (last-owner protection and the like) is shown as it is, and the editor stays open', (tester) async {
      final roles = _FakeRoles(
        access: _ownerAccess,
        saveError: ApiException('The last active owner cannot be demoted', statusCode: 400),
      );
      await _pumpScreen(tester, const RoleManagementScreen(), [roleServiceProvider.overrideWithValue(roles)]);
      await _openRole(tester, 'MANAGER');
      await tester.tap(find.byKey(const ValueKey('permission-switch-HELD_TICKET_RELEASE')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('role-editor-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('role-editor-error')), findsOneWidget);
      expect(find.text('The last active owner cannot be demoted'), findsOneWidget);
      expect(find.byKey(const ValueKey('role-editor-save')), findsOneWidget);
    });

    testWidgets('a 403 FORBIDDEN from the server shows its explanation', (tester) async {
      final roles = _FakeRoles(
        access: _ownerAccess,
        saveError: ApiException('Only an owner can edit the SYSTEM_ADMIN role', statusCode: 403, code: 'FORBIDDEN'),
      );
      await _pumpScreen(tester, const RoleManagementScreen(), [roleServiceProvider.overrideWithValue(roles)]);
      await _openRole(tester, 'MANAGER');
      await tester.tap(find.byKey(const ValueKey('role-editor-save')));
      await tester.pumpAndSettle();
      expect(find.text('Only an owner can edit the SYSTEM_ADMIN role'), findsOneWidget);
    });
  });

  group('role screen: what only a system administrator may change', () {
    // the server names them (GET /api/roles/access), so the app holds no list of its own: any name serves here
    const locked = RoleAccess(known: true, editable: {'MANAGER', 'SYSTEM_ADMIN', 'CASHIER'}, assignable: {'MANAGER'}, lockedPermissions: {'SETTINGS_TAX_MANAGE'});

    testWidgets('a locked permission the role does not hold cannot be ticked, and is not added on save', (tester) async {
      final roles = _FakeRoles(access: locked);
      await _pumpScreen(tester, const RoleManagementScreen(), [roleServiceProvider.overrideWithValue(roles)]);
      await _openRole(tester, 'CASHIER');
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('permission-switch-SETTINGS_TAX_MANAGE'))).value, isFalse);
      expect(_switchEnabled(tester, 'SETTINGS_TAX_MANAGE'), isFalse);
      expect(find.text(_l10n.rolePermissionSystemAdminOnly), findsOneWidget);
      expect(_switchEnabled(tester, 'CASH_EVENT'), isTrue, reason: 'everything else moves as before');

      await tester.tap(find.byKey(const ValueKey('permission-switch-SETTINGS_TAX_MANAGE')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('role-editor-save')));
      await tester.pumpAndSettle();
      expect(roles.saved.single.$2.toSet(), {'VOID_SALE'});
    });

    testWidgets('a locked permission the role holds stays on it through a save', (tester) async {
      final roles = _FakeRoles(access: locked);
      await _pumpScreen(tester, const RoleManagementScreen(), [roleServiceProvider.overrideWithValue(roles)]);
      await _openRole(tester, 'SYSTEM_ADMIN');
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('permission-switch-SETTINGS_TAX_MANAGE'))).value, isTrue);
      expect(_switchEnabled(tester, 'SETTINGS_TAX_MANAGE'), isFalse);

      await tester.tap(find.byKey(const ValueKey('permission-switch-ROLES_VIEW')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('role-editor-save')));
      await tester.pumpAndSettle();
      expect(roles.saved.single.$2.toSet(), {'SETTINGS_TAX_MANAGE'});
    });

    testWidgets('with nothing locked (a system administrator) every switch moves', (tester) async {
      await _pumpScreen(tester, const RoleManagementScreen(), [roleServiceProvider.overrideWithValue(_FakeRoles(access: _sysAdminAccess))]);
      await _openRole(tester, 'CASHIER');
      expect(_switchEnabled(tester, 'SETTINGS_TAX_MANAGE'), isTrue);
      expect(find.text(_l10n.rolePermissionSystemAdminOnly), findsNothing);
    });

    test('the server names them; an older backend that does not simply locks nothing', () {
      expect(RoleAccess.fromJson(const {'editable': <String>[], 'assignable': <String>[], 'lockedPermissions': ['STORE_MANAGE']}).lockedPermissions, {'STORE_MANAGE'});
      expect(RoleAccess.fromJson(const {'editable': <String>[], 'assignable': <String>[]}).lockedPermissions, isEmpty);
    });
  });

  group('role change history', () {
    testWidgets('lists who changed what, when and why', (tester) async {
      final roles = _FakeRoles(access: _ownerAccess, audit: [
        RoleAuditEntry(id: 3, action: 'GRANT', createdAt: DateTime(2026, 10, 18, 9, 30), roleName: 'CASHIER', permission: 'CASH_EVENT', changedBy: 'owner@kaknnea.local', reason: 'needs it'),
        RoleAuditEntry(id: 2, action: 'ASSIGN_ROLE', createdAt: DateTime(2026, 10, 17, 9, 0), roleName: 'MANAGER', userEmail: 'cara@kaknnea.local', changedBy: 'owner@kaknnea.local'),
        RoleAuditEntry(id: 1, action: 'REVOKE', createdAt: DateTime(2026, 10, 16, 9, 0), roleName: 'MANAGER', permission: 'HELD_TICKET_RELEASE', changedBy: 'owner@kaknnea.local'),
      ]);
      await _pumpScreen(tester, const RoleAuditScreen(), [roleServiceProvider.overrideWithValue(roles)]);
      expect(find.text(_l10n.roleAuditGrant('CASH_EVENT', 'CASHIER')), findsOneWidget);
      expect(find.text(_l10n.roleAuditAssign('cara@kaknnea.local', 'MANAGER')), findsOneWidget);
      expect(find.text(_l10n.roleAuditRevoke('HELD_TICKET_RELEASE', 'MANAGER')), findsOneWidget);
      expect(find.textContaining('owner@kaknnea.local'), findsNWidgets(3));
      expect(find.textContaining('needs it'), findsOneWidget);
    });

    testWidgets('an empty history says so', (tester) async {
      await _pumpScreen(tester, const RoleAuditScreen(), [roleServiceProvider.overrideWithValue(_FakeRoles(access: _ownerAccess))]);
      expect(find.byKey(const ValueKey('role-audit-empty')), findsOneWidget);
    });

    testWidgets('the role screen opens it from the History button', (tester) async {
      await _pumpScreen(tester, const RoleManagementScreen(), [roleServiceProvider.overrideWithValue(_FakeRoles(access: _ownerAccess))]);
      await tester.tap(find.byKey(const ValueKey('role-audit-button')));
      await tester.pumpAndSettle();
      expect(find.text(_l10n.roleAuditTitle), findsOneWidget);
    });
  });

  group('assigning a role to a user', () {
    late _FakeUsers users;
    setUp(() => users = _FakeUsers());

    Future<void> pumpUsers(WidgetTester tester, User caller, RoleAccess access) => _pumpScreen(tester, const UserAccountScreen(), [
          roleServiceProvider.overrideWithValue(_FakeRoles(access: access)),
          userAccountServiceProvider.overrideWithValue(users),
          currentUserProvider.overrideWithValue(caller),
          // the store half of the dialog is Top Management's: the all-stores flag plus USERS_STORES_MANAGE
          storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
        ]);

    final sysAdmin = User(id: 50, email: 'sysadmin@kaknnea.local', fullName: 'Sys Admin', roles: const ['SYSTEM_ADMIN'], permissions: kSystemAdminPermissions);
    final owner = User(id: 51, email: 'owner@kaknnea.local', fullName: 'The Owner', roles: const ['OWNER'], permissions: kOwnerPermissions);

    testWidgets('a system administrator cannot touch an OWNER or SYSTEM_ADMIN account, and cannot hand those roles out', (tester) async {
      await pumpUsers(tester, sysAdmin, _sysAdminAccess);
      final ownerBtn = tester.widget<IconButton>(find.byKey(const ValueKey('change-role-1')));
      expect(ownerBtn.onPressed, isNull, reason: 'OWNER account');
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('change-role-2'))).onPressed, isNull, reason: 'SYSTEM_ADMIN account');
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('change-role-3'))).onPressed, isNotNull);

      await tester.tap(find.byKey(const ValueKey('change-role-3')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('change-role-dropdown')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(DropdownMenuItem<String>, 'MANAGER'), findsWidgets);
      expect(find.widgetWithText(DropdownMenuItem<String>, 'OWNER'), findsNothing, reason: 'OWNER cannot be given');
      expect(find.widgetWithText(DropdownMenuItem<String>, 'SYSTEM_ADMIN'), findsNothing, reason: 'SYSTEM_ADMIN cannot be given');
    });

    testWidgets('choose a role -> a confirmation names both roles -> confirm calls the server once with the reason', (tester) async {
      await pumpUsers(tester, sysAdmin, _sysAdminAccess);
      await tester.tap(find.byKey(const ValueKey('change-role-3')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('change-role-dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(DropdownMenuItem<String>, 'MANAGER').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('change-role-submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('change-role-confirm-text')), findsOneWidget);
      expect(find.text(_l10n.roleChangeConfirm('Cara Cashier', 'CASHIER', 'MANAGER')), findsOneWidget);
      expect(users.assigned, isEmpty, reason: 'nothing is sent before the confirmation');
      await tester.tap(find.byKey(const ValueKey('change-role-submit')));
      await tester.pumpAndSettle();
      expect(users.assigned, [(3, 'MANAGER')]);
      expect(find.byKey(const ValueKey('change-role-dialog')), findsNothing);
    });

    testWidgets('an owner may give any role, and the server\'s refusal (last owner) is shown clearly', (tester) async {
      users.error = ApiException('The last active owner cannot be demoted', statusCode: 400);
      await pumpUsers(tester, owner, _ownerAccess);
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('change-role-2'))).onPressed, isNotNull);
      await tester.tap(find.byKey(const ValueKey('change-role-2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('change-role-dropdown')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(DropdownMenuItem<String>, 'OWNER'), findsWidgets);
      await tester.tap(find.widgetWithText(DropdownMenuItem<String>, 'CASHIER').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('change-role-submit')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('change-role-submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('change-role-error')), findsOneWidget);
      expect(find.text('The last active owner cannot be demoted'), findsOneWidget);
    });

    testWidgets('nobody can change their own role (the server refuses it too)', (tester) async {
      await pumpUsers(tester, User(id: 3, email: 'cara@kaknnea.local', fullName: 'Cara Cashier', roles: const ['MANAGER'], permissions: kSystemAdminPermissions), _sysAdminAccess);
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('change-role-3'))).onPressed, isNull);
    });

    testWidgets('without a role or store right the change-role buttons are not there at all (V198: USERS_ROLE_ASSIGN / USERS_STORES_MANAGE)', (tester) async {
      await pumpUsers(tester, User(id: 60, email: 'x@k', fullName: 'X', roles: const ['MANAGER'], permissions: const ['USERS_VIEW', 'USERS_CREATE', 'ROLE_MANAGE', 'USERS_MANAGE']), _sysAdminAccess);
      expect(find.byKey(const ValueKey('change-role-3')), findsNothing, reason: 'the purged ROLE_MANAGE / USERS_MANAGE change no role'); 
    });

    testWidgets('USERS_ROLE_ASSIGN alone opens the dialog with the role picker', (tester) async {
      await pumpUsers(tester, User(id: 60, email: 'x@k', fullName: 'X', roles: const ['MANAGER'], permissions: const ['USERS_VIEW', 'USERS_ROLE_ASSIGN']), _sysAdminAccess);
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('change-role-3'))).onPressed, isNotNull);
      await tester.tap(find.byKey(const ValueKey('change-role-3')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('change-role-dropdown')), findsOneWidget);
    });

    testWidgets('USERS_STORES_MANAGE alone may not change a role: the dialog is for the stores only, with no role picker', (tester) async {
      await pumpUsers(tester, User(id: 60, email: 'x@k', fullName: 'X', roles: const ['MANAGER'], permissions: const ['USERS_VIEW', 'USERS_STORES_MANAGE']), _sysAdminAccess);
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('change-role-3'))).onPressed, isNotNull);
      await tester.tap(find.byKey(const ValueKey('change-role-3')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('change-role-dialog')), findsOneWidget);
      expect(find.byKey(const ValueKey('change-role-dropdown')), findsNothing);
    });

    testWidgets('the per-user permissions icon, the Add User button and the status switch each follow their own right', (tester) async {
      Future<void> pumpAs(List<String> permissions) => pumpUsers(
          tester, User(id: 60, email: 'x@k', fullName: 'X', roles: const ['MANAGER'], permissions: permissions), _sysAdminAccess);
      Switch firstSwitch() => tester.widget<Switch>(find.byType(Switch).first);

      await pumpAs(const ['USERS_VIEW']);
      expect(find.byKey(const ValueKey('user-add')), findsNothing);
      expect(find.byKey(const ValueKey('user-permissions-3')), findsNothing);
      expect(firstSwitch().onChanged, isNull, reason: 'the status switch is read only without USERS_STATUS_MANAGE');

      await pumpAs(const ['USERS_VIEW', 'USERS_CREATE']);
      expect(find.byKey(const ValueKey('user-add')), findsOneWidget);
      expect(find.byKey(const ValueKey('user-permissions-3')), findsNothing);
      expect(firstSwitch().onChanged, isNull);

      await pumpAs(const ['USERS_VIEW', 'USERS_PERMISSIONS_MANAGE', 'USERS_STATUS_MANAGE']);
      expect(find.byKey(const ValueKey('user-add')), findsNothing);
      expect(find.byKey(const ValueKey('user-permissions-3')), findsOneWidget);
      expect(firstSwitch().onChanged, isNotNull);

      await pumpAs(const ['USERS_VIEW', 'USERS_CREATE', 'USERS_PERMISSIONS_MANAGE', 'USERS_STATUS_MANAGE']);
      expect(find.byKey(const ValueKey('user-add')), findsOneWidget);
      expect(find.byKey(const ValueKey('user-permissions-3')), findsOneWidget);
      expect(firstSwitch().onChanged, isNotNull);

      await pumpAs(const ['USERS_VIEW', 'USERS_MANAGE']);
      expect(find.byKey(const ValueKey('user-add')), findsNothing, reason: 'USERS_MANAGE was purged');
      expect(find.byKey(const ValueKey('user-permissions-3')), findsNothing);
      expect(firstSwitch().onChanged, isNull);
    });
  });
}

class _FakeUsers extends UserAccountService {
  final List<(int, String)> assigned = [];
  Object? error;
  @override
  Future<List<UserAccountResponse>> listUsers() async => [
        UserAccountResponse(id: 1, email: 'owner@kaknnea.local', fullName: 'The Owner', active: true, roles: const ['OWNER']),
        UserAccountResponse(id: 2, email: 'sysadmin@kaknnea.local', fullName: 'Sys Admin', active: true, roles: const ['SYSTEM_ADMIN']),
        UserAccountResponse(id: 3, email: 'cara@kaknnea.local', fullName: 'Cara Cashier', active: true, roles: const ['CASHIER']),
      ];
  @override
  Future<UserAccountResponse> createUser(UserAccountCreateRequest request) => throw UnimplementedError();
  @override
  Future<UserAccountResponse> setUserStatus(int id, bool active) => throw UnimplementedError();
  @override
  Future<UserAccountResponse> assignRole(int id, String role, {String? reason}) async {
    if (error != null) throw error!;
    assigned.add((id, role));
    return UserAccountResponse(id: id, email: 'x', fullName: 'x', active: true, roles: [role]);
  }
}
