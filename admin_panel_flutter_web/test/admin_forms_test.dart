// The Administration forms: the Employee form (desktop layout, the Top Management store rule), User Accounts (table, create / change /
// extra-permission dialogs) and Roles (table, the permission tree editor and what a save sends).
import 'package:admin_panel_flutter_web/features/access/access_api.dart';
import 'package:admin_panel_flutter_web/features/access/permission_tree.dart';
import 'package:admin_panel_flutter_web/features/access/permission_tree_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/admin_fixtures.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the permission tree (generated from the POS)', () {
    test('ten menus, every permission placed once', () {
      expect(PermissionTree.groups.length, 10);
      final all = [for (final g in PermissionTree.groups) for (final c in g.children) ...[c.permission, for (final a in c.actions) a.permission]];
      expect(all.toSet().length, all.length);
      expect(PermissionTree.screenOf('POS_REGISTER_SELL'), 'POS_REGISTER_VIEW');
    });

    test('ticking an action ticks its screen; clearing the screen clears its actions, never a locked one', () {
      const offered = {'POS_REGISTER_VIEW', 'POS_REGISTER_SELL', 'POS_REGISTER_PAY'};
      final on = togglePermission({}, 'POS_REGISTER_SELL', true, offered: offered);
      expect(on, {'POS_REGISTER_SELL', 'POS_REGISTER_VIEW'});
      final off = togglePermission({'POS_REGISTER_VIEW', 'POS_REGISTER_SELL', 'POS_REGISTER_PAY'}, 'POS_REGISTER_VIEW', false,
          offered: offered, locked: {'POS_REGISTER_PAY'});
      expect(off, {'POS_REGISTER_PAY'});
    });

    test('legacy rows are never offered; what the tree does not place is under "Other permissions"', () {
      final offered = offeredPermissions([('PERM_POS_SALE', null), ('POS_REGISTER_VIEW', null), ('CUSTOM_THING', 'A custom permission')]);
      expect(offered.keys, unorderedEquals(['POS_REGISTER_VIEW', 'CUSTOM_THING']));
      final groups = buildPermissionGroups(offered);
      expect(groups.map((g) => g.id), ['pos', 'other']);
      expect(groups.last.rows.single.title, 'A custom permission');
    });

    test('extra permissions the caller cannot grant are sent back unchanged', () {
      const info = UserPermissions(extraPermissions: ['SECRET_EXTRA', 'REPORTS_SALES_VIEW'], grantable: [PermissionInfo('REPORTS_SALES_VIEW')]);
      expect(extraPermissionsToSend(info, {'POS_REGISTER_SELL'}), unorderedEquals(['POS_REGISTER_SELL', 'SECRET_EXTRA']));
    });

    test('screen blocks: three across a 1080p monitor, two on a laptop, one in a narrow window', () {
      expect(PermissionTreeEditor.columnsFor(1500), 3);
      expect(PermissionTreeEditor.columnsFor(800), 2);
      expect(PermissionTreeEditor.columnsFor(500), 1);
    });
  });

  group('Employee form', () {
    testWidgets('a desktop layout: basic information on the left, position & payroll beside it', (tester) async {
      await pumpAdmin(tester);
      await openAdminPage(tester, 'employeelist');
      await tester.tap(find.byKey(const ValueKey('employees-add')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const ValueKey('form-title'))).data, 'New employee');
      final basic = tester.getTopLeft(find.text('Basic information'));
      final payroll = tester.getTopLeft(find.text('Position & payroll'));
      expect(payroll.dx, greaterThan(basic.dx + 400), reason: 'side by side');
      expect((payroll.dy - basic.dy).abs(), lessThan(5));
      // two fields per row in the basic card
      expect(tester.getTopLeft(find.byKey(const ValueKey('employee-code'))).dy, tester.getTopLeft(find.byKey(const ValueKey('employee-full-name'))).dy);
      expect(find.byKey(const ValueKey('employee-salary')), findsOneWidget);
    });

    testWidgets('top management picks the store from a dropdown with "All stores", and it is saved', (tester) async {
      final backend = await pumpAdmin(tester);
      await openAdminPage(tester, 'employeelist');
      await tester.tap(find.byKey(const ValueKey('employees-add')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('store-assignment-locked')), findsNothing);

      await tester.enterText(find.byKey(const ValueKey('employee-full-name')), 'Bora');
      await pickOption(tester, find.byType(DropdownButtonFormField<int>).first, 'Riverside');
      expect(find.text('All stores'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();

      final body = lastBody(backend, 'POST', '/api/employees');
      expect(body['fullName'], 'Bora');
      expect(body['storeId'], 2);
      expect(find.byKey(const ValueKey('employees-table')), findsOneWidget, reason: 'back on the list');
    });

    testWidgets('a branch manager gets a read-only store field naming their own store, and that store is saved', (tester) async {
      final backend = await pumpAdmin(tester, allStoresAccess: false, myStores: [adminStores.first]);
      await openAdminPage(tester, 'employeelist');
      await tester.tap(find.byKey(const ValueKey('employees-add')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('store-assignment-locked')), findsOneWidget);
      expect(find.text('Assigned to Central'), findsOneWidget);
      expect(find.text('Store assignment'), findsOneWidget, reason: 'the label of the locked field, no dropdown');
      expect(find.byType(DropdownButtonFormField<int>), findsNothing);

      await tester.enterText(find.byKey(const ValueKey('employee-full-name')), 'Kanha');
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      expect(lastBody(backend, 'POST', '/api/employees')['storeId'], 1);
    });

    testWidgets('editing prefills the form and saves with PUT; no salary field without the salary right', (tester) async {
      final backend = await pumpAdmin(tester, permissions: adminPermissions.where((p) => p != 'HR_EMPLOYEES_SALARY_VIEW').toList());
      await openAdminPage(tester, 'employeelist');
      await tester.tap(find.byKey(const ValueKey('employee-edit-1')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const ValueKey('form-title'))).data, 'Edit employee · Alice');
      expect(tester.widget<TextFormField>(find.byKey(const ValueKey('employee-code'))).controller!.text, 'E-001');
      expect(find.byKey(const ValueKey('employee-salary')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();
      final body = lastBody(backend, 'PUT', '/api/employees/1');
      expect(body['fullName'], 'Alice');
      expect(body['storeId'], 1);
    });

    testWidgets('a new login for "All stores" is created without a store, then granted every store', (tester) async {
      final backend = await pumpAdmin(tester);
      await openAdminPage(tester, 'employeelist');
      await tester.tap(find.byKey(const ValueKey('employees-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('employee-full-name')), 'New');
      await pickOption(tester, find.byType(DropdownButtonFormField<int>).first, 'All stores');
      await tester.ensureVisible(find.byKey(const ValueKey('employee-has-account')));
      await tester.tap(find.byKey(const ValueKey('employee-has-account')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('employee-login-email')), 'new@k');
      await tester.enterText(find.byKey(const ValueKey('employee-login-password')), 'pw-123456');
      await pickOption(tester, find.byType(DropdownButtonFormField<String>).last, 'MANAGER');
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();

      final login = lastBody(backend, 'POST', '/api/users');
      expect(login['roles'], ['MANAGER']);
      expect(login.containsKey('storeId'), isFalse, reason: '"All stores" is no single store');
      expect(lastBody(backend, 'POST', '/api/employees')['linkedUserId'], 7);
      expect(backend.requests.where((r) => r.method == 'PUT' && r.path.startsWith('/api/users/7/stores/')).map((r) => r.path),
          unorderedEquals(['/api/users/7/stores/1', '/api/users/7/stores/2']));
    });
  });

  group('User Accounts', () {
    testWidgets('a table with roles, store and status; nobody changes their own account', (tester) async {
      await pumpAdmin(tester);
      await openAdminPage(tester, 'useraccount');
      expect(find.byKey(const ValueKey('users-table')), findsOneWidget);
      expect(find.text('Store'), findsOneWidget);
      expect(find.text('Owner (you)'), findsOneWidget);
      expect(find.text('All stores'), findsWidgets, reason: "the owner's account");
      expect(find.text('Central'), findsWidgets, reason: "Sok's membership");
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('user-change-1'))).onPressed, isNull);
      expect(tester.widget<Switch>(find.byKey(const ValueKey('user-active-1'))).onChanged, isNull);
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('user-change-5'))).onPressed, isNotNull);
    });

    testWidgets('a new account goes out with its one store', (tester) async {
      final backend = await pumpAdmin(tester);
      await openAdminPage(tester, 'useraccount');
      await tester.tap(find.byKey(const ValueKey('users-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('user-name')), 'Lina');
      await tester.enterText(find.byKey(const ValueKey('user-email')), 'lina@k');
      await tester.enterText(find.byKey(const ValueKey('user-password')), 'pw-123456');
      await pickOption(tester, find.byType(DropdownButtonFormField<int>), 'Central');
      await tester.tap(find.byKey(const ValueKey('dialog-action')));
      await tester.pumpAndSettle();
      final body = lastBody(backend, 'POST', '/api/users');
      expect(body, {'email': 'lina@k', 'fullName': 'Lina', 'password': 'pw-123456', 'roles': ['CASHIER'], 'storeId': 1});
      expect(find.text('User account created'), findsOneWidget);
    });

    testWidgets('a branch manager creates an account in their own store, without a store dropdown', (tester) async {
      final backend = await pumpAdmin(tester, allStoresAccess: false, myStores: [adminStores.first]);
      await openAdminPage(tester, 'useraccount');
      expect(find.text('Store'), findsNothing, reason: 'no Store column for a branch manager');
      await tester.tap(find.byKey(const ValueKey('users-add')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('store-assignment-locked')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('user-name')), 'Lina');
      await tester.enterText(find.byKey(const ValueKey('user-email')), 'lina@k');
      await tester.enterText(find.byKey(const ValueKey('user-password')), 'pw-123456');
      await tester.tap(find.byKey(const ValueKey('dialog-action')));
      await tester.pumpAndSettle();
      expect(lastBody(backend, 'POST', '/api/users')['storeId'], 1);
    });

    testWidgets('a role change asks for confirmation, then saves', (tester) async {
      final backend = await pumpAdmin(tester);
      await openAdminPage(tester, 'useraccount');
      await tester.tap(find.byKey(const ValueKey('user-change-5')));
      await tester.pumpAndSettle();
      await pickOption(tester, find.byType(DropdownButtonFormField<String>), 'MANAGER');
      await tester.tap(find.byKey(const ValueKey('dialog-action')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('change-role-confirm-text')), findsOneWidget);
      expect(backend.requests.where((r) => r.path == '/api/users/5/roles'), isEmpty);
      await tester.tap(find.byKey(const ValueKey('dialog-action')));
      await tester.pumpAndSettle();
      expect(lastBody(backend, 'PUT', '/api/users/5/roles')['roles'], ['MANAGER']);
    });

    testWidgets('extra permissions: the role\'s are locked, what the caller cannot grant is kept', (tester) async {
      final backend = await pumpAdmin(tester);
      await openAdminPage(tester, 'useraccount');
      await tester.tap(find.byKey(const ValueKey('user-permissions-5')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('user-permissions-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('perm-expand-all')));
      await tester.pumpAndSettle();
      final roleRow = tester.widget<CheckboxListTile>(find.byKey(const ValueKey('perm-POS_REGISTER_VIEW')));
      expect(roleRow.value, isTrue);
      expect(roleRow.onChanged, isNull, reason: 'from the role');

      await tester.tap(find.byKey(const ValueKey('perm-POS_REGISTER_SELL')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('dialog-action')));
      await tester.pumpAndSettle();
      expect(lastBody(backend, 'PUT', '/api/users/5/permissions')['permissions'], unorderedEquals(['POS_REGISTER_SELL', 'SECRET_EXTRA']));
    });
  });

  group('Roles', () {
    testWidgets('a table of roles: permissions, users and whether the caller may edit them', (tester) async {
      await pumpAdmin(tester);
      await openAdminPage(tester, 'accessRole');
      expect(find.byKey(const ValueKey('roles-table')), findsOneWidget);
      expect(find.text('Edit permissions'), findsNWidgets(2));
      expect(find.text('View permissions'), findsOneWidget, reason: 'OWNER is always read-only');
      expect(find.text('New role'), findsNothing, reason: 'the server has no endpoint that creates a role');
    });

    testWidgets('editing a role saves the ticked permissions and keeps the legacy ones the tree hides', (tester) async {
      final backend = await pumpAdmin(tester);
      await openAdminPage(tester, 'accessRole');
      await tester.tap(find.byKey(const ValueKey('role-open-CASHIER')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const ValueKey('form-title'))).data, 'Role · CASHIER');
      expect(find.byKey(const ValueKey('role-hidden-kept')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('perm-expand-all')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('perm-CUSTOM_THING')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('role-editor-reason')), 'new duty');
      await tester.tap(find.byKey(const ValueKey('form-save')));
      await tester.pumpAndSettle();

      final body = lastBody(backend, 'PUT', '/api/roles/2/permissions');
      expect(body['permissions'], unorderedEquals(['POS_REGISTER_VIEW', 'CUSTOM_THING', 'POS_SALE']));
      expect(body['reason'], 'new duty');
      expect(find.byKey(const ValueKey('roles-table')), findsOneWidget, reason: 'back on the list');
    });

    testWidgets('screens of a menu sit side by side on the desktop', (tester) async {
      await pumpAdmin(tester);
      await openAdminPage(tester, 'accessRole');
      await tester.tap(find.byKey(const ValueKey('role-open-CASHIER')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('perm-expand-all')));
      await tester.pumpAndSettle();
      final register = tester.getTopLeft(find.byKey(const ValueKey('perm-POS_REGISTER_VIEW')));
      final receipts = tester.getTopLeft(find.byKey(const ValueKey('perm-POS_RECEIPTS_VIEW')));
      expect(receipts.dy, register.dy, reason: 'one row');
      expect(receipts.dx, greaterThan(register.dx));
    });

    testWidgets('a role the caller may not edit opens read-only with the reason, and no Save', (tester) async {
      await pumpAdmin(tester);
      await openAdminPage(tester, 'accessRole');
      await tester.tap(find.byKey(const ValueKey('role-open-OWNER')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('role-locked-banner')), findsOneWidget);
      expect(find.byKey(const ValueKey('form-save')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('perm-expand-all')));
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(find.byKey(const ValueKey('perm-POS_REGISTER_VIEW'))).onChanged, isNull);
    });
  });
}
