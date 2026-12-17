// The Administration fixtures shared by the admin tests: a backend that answers every Administration read, and the helpers to open a page,
// pick a dropdown option and read what a request sent.
import 'package:admin_panel_flutter_web/core/auth/session_provider.dart';
import 'package:admin_panel_flutter_web/core/auth/session_store.dart';
import 'package:admin_panel_flutter_web/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_backend.dart';

const List<String> adminPermissions = [
  ...ownerPermissions,
  'HR_EMPLOYEES_VIEW', 'HR_EMPLOYEES_CREATE', 'HR_EMPLOYEES_EDIT', 'HR_EMPLOYEES_SALARY_VIEW', 'HR_POSITIONS_MANAGE', //
  'USERS_CREATE', 'USERS_STATUS_MANAGE', 'USERS_ROLE_ASSIGN', 'USERS_PERMISSIONS_MANAGE', 'USERS_STORES_MANAGE',
  'ROLES_VIEW', 'ROLES_PERMISSIONS_EDIT', 'ROLES_CATALOG_VIEW',
];

const adminStores = [
  {'id': 1, 'name': 'Central'},
  {'id': 2, 'name': 'Riverside'},
];

const adminEmployees = [
  {'id': 1, 'fullName': 'Alice', 'employeeCode': 'E-001', 'position': 'Cashier', 'storeId': 1, 'storeName': 'Central', 'status': 'ACTIVE', 'payType': 'MONTHLY', 'baseSalary': 500},
];

const adminUsers = [
  {'id': 1, 'email': 'owner@k', 'fullName': 'Owner', 'roles': ['OWNER'], 'allStoresAccess': true},
  {'id': 5, 'email': 'sok@k', 'fullName': 'Sok', 'roles': ['CASHIER'], 'active': true},
];

const adminRoles = [
  {'id': 1, 'name': 'OWNER', 'permissions': [{'name': 'POS_REGISTER_VIEW'}]},
  {'id': 2, 'name': 'CASHIER', 'permissions': [{'name': 'POS_REGISTER_VIEW'}, {'name': 'POS_SALE'}]},
  {'id': 3, 'name': 'MANAGER', 'permissions': <Object>[]},
];

const adminCatalogue = [
  {'name': 'POS_REGISTER_VIEW'},
  {'name': 'POS_REGISTER_SELL'},
  {'name': 'POS_RECEIPTS_VIEW'},
  {'name': 'REPORTS_SALES_VIEW'},
  {'name': 'CUSTOM_THING', 'description': 'A custom permission'},
  {'name': 'POS_SALE'},
];

Map<String, Object> adminRoutes({List<String> permissions = adminPermissions, bool allStoresAccess = true, List<Map<String, Object>>? myStores, List<String> roles = const ['OWNER']}) => {
      ...backendRoutes(permissions: permissions, allStoresAccess: allStoresAccess, roles: roles),
      '/api/users/me/stores': myStores ?? adminStores,
      '/api/stores': adminStores,
      'GET /api/employees': adminEmployees,
      'POST /api/employees': {'id': 9},
      'PUT /api/employees/1': {'id': 1},
      '/api/positions': [{'title': 'Cashier', 'departmentName': 'Front'}],
      '/api/departments': [[1, 'Front']].map((d) => {'id': d[0], 'name': d[1]}).toList(),
      'GET /api/users': adminUsers,
      'POST /api/users': {'id': 7, 'email': 'new@k', 'fullName': 'New', 'roles': ['CASHIER']},
      '/api/users/assignable-roles': ['CASHIER', 'MANAGER'],
      '/api/roles': adminRoles,
      '/api/roles/access': {'editable': ['CASHIER', 'MANAGER'], 'assignable': ['CASHIER', 'MANAGER']},
      '/api/permissions': adminCatalogue,
      'GET /api/users/1/stores': <Object>[],
      'GET /api/users/5/stores': [{'storeId': 1, 'active': true}],
      'GET /api/users/7/stores': <Object>[],
      '/api/users/7/stores/1': <String, Object>{},
      '/api/users/7/stores/2': <String, Object>{},
      '/api/users/5/stores/2': <String, Object>{},
      '/api/users/5/stores/1': <String, Object>{},
      '/api/users/5/roles': {'id': 5},
      '/api/users/5/status': {'id': 5},
      'GET /api/users/5/permissions': {
        'roles': ['CASHIER'],
        'rolePermissions': ['POS_REGISTER_VIEW'],
        'extraPermissions': ['SECRET_EXTRA'],
        'grantable': [{'name': 'POS_REGISTER_VIEW'}, {'name': 'POS_REGISTER_SELL'}, {'name': 'REPORTS_SALES_VIEW'}],
      },
      'PUT /api/users/5/permissions': <String, Object>{},
      'PUT /api/roles/2/permissions': {'id': 2, 'name': 'CASHIER', 'permissions': <Object>[]},
    };

Future<FakeBackend> pumpAdmin(WidgetTester tester,
    {List<String> permissions = adminPermissions, bool allStoresAccess = true, List<Map<String, Object>>? myStores, List<String> roles = const ['OWNER'], Map<String, Object> extra = const {}}) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final backend = FakeBackend({...adminRoutes(permissions: permissions, allStoresAccess: allStoresAccess, myStores: myStores, roles: roles), ...extra});
  final store = MemorySessionStore(SavedSession(validToken, userJson(permissions: permissions, allStoresAccess: allStoresAccess, roles: roles)));
  await tester.pumpWidget(ProviderScope(
    overrides: [authServiceProvider.overrideWithValue(authWith(backend, store))],
    child: const AdminPanelApp(),
  ));
  await tester.pumpAndSettle();
  return backend;
}

Future<void> openAdminPage(WidgetTester tester, String route) async {
  if (find.byKey(ValueKey('nav-$route')).evaluate().isEmpty) {
    final accessGroup = find.byKey(const ValueKey('nav-group-access-control'));
    if (accessGroup.evaluate().isNotEmpty) {
      await tester.tap(accessGroup);
      await tester.pumpAndSettle();
    }
  }
  await tester.tap(find.byKey(ValueKey('nav-$route')));
  await tester.pumpAndSettle();
}

Future<void> pickOption(WidgetTester tester, Finder field, String option) async {
  await tester.ensureVisible(field);
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

Map<dynamic, dynamic> lastBody(FakeBackend b, String method, String path) =>
    b.requests.lastWhere((r) => r.method == method && r.path == path).data as Map<dynamic, dynamic>;
