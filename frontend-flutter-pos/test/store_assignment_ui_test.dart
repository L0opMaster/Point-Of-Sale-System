// Store Assignment for user accounts and employees: one store for an ordinary role, "All stores" for an Owner / Admin, saved as
// memberships (PUT / DELETE /api/users/{id}/stores/{storeId}).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/models/permitted_store.dart';
import 'package:frontend_flutter_pos/core/providers/my_stores_provider.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/features/pos/utils/role_limits.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/services/store_admin_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/employee_model.dart';
import 'package:frontend_flutter_pos/features/pos/models/role_model.dart';
import 'package:frontend_flutter_pos/features/pos/models/user_account_model.dart';
import 'package:frontend_flutter_pos/features/pos/screens/create_employee.dart';
import 'package:frontend_flutter_pos/features/pos/screens/employee_management_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/user_account_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/employee_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/role_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/user_account_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/user_store_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

const _s1 = StoreRecord(id: 1, name: 'Store 1');
const _s2 = StoreRecord(id: 2, name: 'Store 2');
const _s3 = StoreRecord(id: 3, name: 'Store 3');
const _all = [_s1, _s2, _s3];

/// Scripted memberships; records the membership calls.
class _FakeApi extends ApiService {
  _FakeApi(this.active, {this.stores = _all});

  final Map<int, Set<int>> active;
  final List<StoreRecord> stores;
  final List<String> calls = [];

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    calls.add('GET $path');
    final m = RegExp(r'/api/users/(\d+)/stores').firstMatch(path);
    if (m != null) {
      final id = int.parse(m.group(1)!);
      return [
        for (final s in active[id] ?? <int>{}) {'storeId': s, 'storeName': 'Store $s', 'active': true},
        {'storeId': 99, 'storeName': 'Old', 'active': false}, // revoked: ignored
      ] as T;
    }
    if (path == '/api/stores') return [for (final s in stores) {'id': s.id, 'name': s.name}] as T;
    return <dynamic>[] as T;
  }

  @override
  Future<T> put<T>(String path,
      {Object? data, Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    calls.add('PUT $path');
    final m = RegExp(r'/api/users/(\d+)/stores/(\d+)').firstMatch(path)!;
    (active[int.parse(m.group(1)!)] ??= {}).add(int.parse(m.group(2)!));
    return <String, dynamic>{} as T;
  }

  @override
  Future<T> delete<T>(String path,
      {Object? data, Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    calls.add('DELETE $path');
    final m = RegExp(r'/api/users/(\d+)/stores/(\d+)').firstMatch(path)!;
    active[int.parse(m.group(1)!)]?.remove(int.parse(m.group(2)!));
    return null as T;
  }
}

UserAccountResponse _user(int id, String name, String role, {bool allStores = false}) =>
    UserAccountResponse(id: id, email: '$name@k', fullName: name, active: true, roles: [role], allStoresAccess: allStores);

class _FakeUsers extends UserAccountService {
  _FakeUsers(this.users, {this.assignable});
  final List<UserAccountResponse> users;

  /// What `GET /api/users/assignable-roles` answers; null = the endpoint is not available.
  final List<String>? assignable;
  @override
  Future<List<String>> listAssignableRoles() async => assignable ?? (throw ApiException('Forbidden', statusCode: 403));
  final List<(int, String)> roleChanges = [];
  final List<UserAccountCreateRequest> created = [];

  @override
  Future<List<UserAccountResponse>> listUsers() async => users;
  @override
  Future<UserAccountResponse> createUser(UserAccountCreateRequest request) async {
    created.add(request);
    return _user(50, request.fullName, request.roles.first);
  }

  @override
  Future<UserAccountResponse> setUserStatus(int id, bool active) async => users.first;
  @override
  Future<UserAccountResponse> assignRole(int id, String role, {String? reason}) async {
    roleChanges.add((id, role));
    return users.first;
  }
}

class _FakeRoles extends RoleService {
  RoleModel role(int id, String name) => RoleModel(id: id, name: name, permissions: const []);
  @override
  Future<List<RoleModel>> listRoles() async => [role(1, 'OWNER'), role(2, 'ADMIN'), role(3, 'MANAGER'), role(4, 'CASHIER')];
  @override
  Future<List<PermissionModel>> listPermissions() async => [];
  @override
  Future<RoleAccess> getAccess() async =>
      const RoleAccess(known: true, assignable: {'OWNER', 'ADMIN', 'MANAGER', 'CASHIER'}, editable: {'ADMIN', 'MANAGER', 'CASHIER'});
  @override
  Future<List<RoleAuditEntry>> listAudit({int limit = 200}) async => const [];
  @override
  Future<RoleModel> updateRolePermissions(int roleId, List<String> permissionNames, {String? reason}) async =>
      role(roleId, 'X');
}

/// A branch manager cannot read the role catalogue: role management is a separate right, so these answer 403.
class _NoRoleCatalogue extends _FakeRoles {
  @override
  Future<List<RoleModel>> listRoles() async => throw ApiException('Forbidden', statusCode: 403);
  @override
  Future<List<PermissionModel>> listPermissions() async => throw ApiException('Forbidden', statusCode: 403);
  @override
  Future<RoleAccess> getAccess() async => throw ApiException('Forbidden', statusCode: 403);
}

/// Every role is assignable and listed, so only the caller-based limit decides what is offered.
class _AllAssignableRoles extends _FakeRoles {
  @override
  Future<List<RoleModel>> listRoles() async => [
        role(1, 'OWNER'),
        role(2, 'SYSTEM_ADMIN'),
        role(3, 'MANAGER'),
        role(4, 'CASHIER'),
      ];
  @override
  Future<RoleAccess> getAccess() async => const RoleAccess(
      known: true, assignable: {'OWNER', 'SYSTEM_ADMIN', 'MANAGER', 'CASHIER'}, editable: {'MANAGER', 'CASHIER'});
}

class _FakeEmployees extends EmployeeService {
  _FakeEmployees([this.rows = const []]);
  final List<EmployeeResponse> rows;
  final List<EmployeeRequest> saved = [];
  @override
  Future<List<EmployeeResponse>> listEmployees({String query = '', String? status, String? department}) async => rows;
  @override
  Future<EmployeeResponse> createEmployee(EmployeeRequest request) async {
    saved.add(request);
    return EmployeeResponse(id: 1, fullName: request.fullName, baseSalary: 0, payType: 'MONTHLY', status: 'ACTIVE');
  }

  @override
  Future<EmployeeResponse> updateEmployee(int id, EmployeeRequest request) async {
    saved.add(request);
    return EmployeeResponse(id: id, fullName: request.fullName, baseSalary: 0, payType: 'MONTHLY', status: 'ACTIVE');
  }

  @override
  Future<void> deleteEmployee(int id) async {}
}

Future<void> _pump(WidgetTester tester, Widget home, List<Override> overrides) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1500, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      currentUserProvider.overrideWithValue(User(
          id: 1, email: 'boss@k', fullName: 'Boss', roles: const ['OWNER'], permissions: kOwnerPermissions)),
      storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
      ...overrides,
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: home,
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _pick(WidgetTester tester, Finder field, String option) async {
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

final _storeField = find.widgetWithText(DropdownButtonFormField<int>, 'Store Assignment');

void main() {
  group('UserStoreService', () {
    test('a single store grants it and revokes the others', () async {
      final api = _FakeApi({7: {1, 3}});
      await UserStoreService(api).assign(7, 2, _all);
      expect(api.active[7], {2});
      expect(api.calls, containsAll(['PUT /api/users/7/stores/2', 'DELETE /api/users/7/stores/1', 'DELETE /api/users/7/stores/3']));
    });

    test('All stores grants every missing store and revokes none', () async {
      final api = _FakeApi({7: {2}});
      await UserStoreService(api).assign(7, kAllStores, _all);
      expect(api.active[7], {1, 2, 3});
      expect(api.calls.where((c) => c.startsWith('DELETE')), isEmpty);
    });

    test('selection and label from active store ids; revoked memberships are ignored', () async {
      expect(UserStoreService.selectionFrom({1, 2, 3}, _all), kAllStores);
      expect(UserStoreService.selectionFrom({2}, _all), 2);
      expect(UserStoreService.selectionFrom({1, 2}, _all), isNull);
      expect(UserStoreService.selectionFrom({1}, const [_s1]), 1, reason: 'a one-store shop has no "all"');
      expect(UserStoreService.label({1, 2, 3}, _all, 'All stores'), 'All stores');
      expect(UserStoreService.label({2}, _all, 'All stores'), 'Store 2');
      expect(UserStoreService.label({}, _all, 'All stores'), isNull);
      expect(await UserStoreService(_FakeApi({7: {1}})).activeStoreIds(7), {1});
    });
  });

  group('User accounts screen', () {
    late _FakeApi api;
    late _FakeUsers users;

    Future<void> pumpScreen(WidgetTester tester) async {
      api = _FakeApi({5: {1}, 6: {1, 2, 3}});
      users = _FakeUsers([_user(5, 'Ann', 'CASHIER'), _user(6, 'Bo', 'ADMIN'), _user(7, 'Cy', 'OWNER', allStores: true), _user(8, 'Di', 'CASHIER'), _user(9, 'Ed', 'OWNER')]);
      await _pump(tester, const UserAccountScreen(), [
        userAccountServiceProvider.overrideWithValue(users),
        roleServiceProvider.overrideWithValue(_FakeRoles()),
        userStoreServiceProvider.overrideWithValue(UserStoreService(api)),
      ]);
    }

    String badge(WidgetTester tester, int id) =>
        tester.widget<Text>(find.descendant(of: find.byKey(ValueKey('store-badge-$id')), matching: find.byType(Text))).data!;

    testWidgets('each row shows [Store 1], [All stores] (admin and owner) or [No store]', (tester) async {
      await pumpScreen(tester);
      expect(badge(tester, 5), '[Store 1]');
      expect(badge(tester, 6), '[All stores]');
      expect(badge(tester, 7), '[All stores]', reason: 'the account the server flags allStoresAccess');
      expect(badge(tester, 8), '[No store]');
      expect(badge(tester, 9), '[No store]', reason: 'the role name OWNER alone does not decide it: the account\'s own allStoresAccess flag does');
    });

    testWidgets('the Change Role dialog has a Store Assignment section; a store-only change saves without touching the role',
        (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.byKey(const ValueKey('change-role-5')));
      await tester.pumpAndSettle();
      expect(_storeField, findsOneWidget);
      expect(tester.widget<DropdownButtonFormField<int>>(_storeField).initialValue, 1, reason: 'preselects the current store');

      await _pick(tester, _storeField, 'Store 2');
      await tester.tap(find.byKey(const ValueKey('change-role-submit')));
      await tester.pumpAndSettle();

      expect(users.roleChanges, isEmpty);
      expect(api.active[5], {2});
      expect(badge(tester, 5), '[Store 2]');
    });

    testWidgets('"All stores" is Top Management\'s choice for any role (no role name decides it)', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.byKey(const ValueKey('change-role-5')));
      await tester.pumpAndSettle();

      // "All stores" in the dialog's store menu (the list's own store filter, behind the dialog, says it too)
      int inMenu(String text) =>
          find.text(text).evaluate().length -
          find.descendant(of: find.byKey(const ValueKey('store-filter')), matching: find.text(text)).evaluate().length;
      await tester.tap(_storeField);
      await tester.pumpAndSettle();
      expect(inMenu('All stores'), 1, reason: 'offered to the king whatever the role');
      await tester.tap(find.text('Store 1').last);
      await tester.pumpAndSettle();

      await _pick(tester, find.byKey(const ValueKey('change-role-dropdown')), 'ADMIN');
      await tester.tap(_storeField);
      await tester.pumpAndSettle();
      expect(inMenu('All stores'), 1);
    });

    testWidgets('changing the role and the store together saves both (after confirming the role)', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.byKey(const ValueKey('change-role-5')));
      await tester.pumpAndSettle();
      await _pick(tester, find.byKey(const ValueKey('change-role-dropdown')), 'ADMIN');
      await _pick(tester, _storeField, 'All stores');
      await tester.tap(find.byKey(const ValueKey('change-role-submit')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('change-role-submit'))); // confirm the role change
      await tester.pumpAndSettle();

      expect(users.roleChanges, [(5, 'ADMIN')]);
      expect(api.active[5], {1, 2, 3});
    });

    testWidgets('creating a user requires a store and assigns it to the new account', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.byType(ElevatedButton).first);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Full Name *'), 'Eve');
      await tester.enterText(find.widgetWithText(TextField, 'Email *'), 'eve@k');
      await tester.enterText(find.widgetWithText(TextField, 'Password *'), 'Secret123!');

      await tester.tap(find.text('CREATE'));
      await tester.pumpAndSettle();
      expect(users.created, isEmpty, reason: 'no store chosen yet');
      expect(find.text('Choose a store'), findsWidgets);

      await _pick(tester, _storeField, 'Store 3');
      await tester.tap(find.text('CREATE'));
      await tester.pumpAndSettle();
      expect(users.created.single.email, 'eve@k');
      expect(users.created.single.storeId, 3, reason: 'the chosen store travels in the create call itself');
      expect(api.active[50], isNull, reason: 'no separate membership call for a single store');
    });
  });

  group('Employee form', () {
    late _FakeApi api;
    late _FakeEmployees employees;
    late _FakeUsers users;

    EmployeeResponse emp({int? userId}) => EmployeeResponse(
        id: 5, fullName: 'Ann', baseSalary: 1, payType: 'MONTHLY', status: 'ACTIVE', linkedUserId: userId, linkedUserName: 'Ann');

    Future<void> pumpForm(WidgetTester tester, {EmployeeResponse? initial, Map<int, Set<int>>? memberships}) async {
      api = _FakeApi(memberships ?? {});
      employees = _FakeEmployees();
      users = _FakeUsers([_user(10, 'Ann', 'CASHIER')]);
      await _pump(tester, CreateEmployee(initialEmployee: initial), [
        employeeServiceProvider.overrideWithValue(employees),
        userAccountServiceProvider.overrideWithValue(users),
        roleServiceProvider.overrideWithValue(_FakeRoles()),
        userStoreServiceProvider.overrideWithValue(UserStoreService(api)),
      ]);
    }

    testWidgets('a king sees the Store Assignment dropdown on the employee form, with or without a login', (tester) async {
      await pumpForm(tester);
      expect(_storeField, findsOneWidget);
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(_storeField, findsOneWidget);
    });

    testWidgets('editing an employee with a login preselects its store; changing it saves the membership', (tester) async {
      await pumpForm(tester, initial: emp(userId: 10), memberships: {10: {1}});
      expect(tester.widget<DropdownButtonFormField<int>>(_storeField).initialValue, 1);

      await _pick(tester, _storeField, 'Store 3');
      await tester.tap(find.text('Save Changes').last);
      await tester.pumpAndSettle();

      expect(employees.saved, hasLength(1));
      expect(api.active[10], {3}, reason: 'moved from Store 1 to Store 3 on the linked user account');
    });

    testWidgets('an unchanged store is not rewritten on save', (tester) async {
      await pumpForm(tester, initial: emp(userId: 10), memberships: {10: {1}});
      await tester.tap(find.text('Save Changes').last);
      await tester.pumpAndSettle();
      expect(api.calls.where((c) => c.startsWith('PUT') || c.startsWith('DELETE')), isEmpty);
    });

    testWidgets('a new login needs a store: saving without one is refused and creates nothing', (tester) async {
      await pumpForm(tester);
      await tester.enterText(find.widgetWithText(TextFormField, 'Full Name *'), 'Zed');
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Login Email *'), 'zed@k');
      await tester.enterText(find.widgetWithText(TextFormField, 'Password *'), 'Secret123!');
      await _pick(tester, find.widgetWithText(DropdownButtonFormField<String>, 'Role *'), 'CASHIER');

      await tester.tap(find.text('Create Employee').last);
      await tester.pumpAndSettle();
      expect(users.created, isEmpty);
      expect(employees.saved, isEmpty);
      expect(find.text('Choose a store'), findsWidgets);
    });
  });

  group('Employee list', () {
    testWidgets('each row shows the employee\'s own store (storeName): [Store 1], [Store 2], [No store]', (tester) async {
      EmployeeResponse e(int id, String name, {int? userId, int? storeId, String? storeName}) => EmployeeResponse(
          id: id, fullName: name, baseSalary: 1, payType: 'MONTHLY', status: 'ACTIVE', linkedUserId: userId, storeId: storeId, storeName: storeName);
      final api = _FakeApi({10: {1}, 11: {1, 2, 3}});
      await _pump(tester, const EmployeeManagementScreen(), [
        employeeServiceProvider.overrideWithValue(_FakeEmployees([
          e(1, 'Ann', userId: 10, storeId: 1, storeName: 'Store 1'),
          e(2, 'Bo', userId: 11, storeId: 2, storeName: 'Store 2'),
          e(3, 'Cy', userId: 12),
          e(4, 'Di'),
        ])),
        userAccountServiceProvider.overrideWithValue(_FakeUsers([
          _user(10, 'Ann', 'CASHIER'),
          _user(11, 'Bo', 'ADMIN'),
          _user(12, 'Cy', 'OWNER'),
        ])),
        userStoreServiceProvider.overrideWithValue(UserStoreService(api)),
      ]);
      String badge(int id) => tester
          .widget<Text>(find.descendant(of: find.byKey(ValueKey('employee-store-badge-$id')), matching: find.byType(Text)))
          .data!;
      expect(badge(1), '[Store 1]');
      expect(badge(2), '[Store 2]', reason: 'the employee\'s store, not the linked login\'s memberships (Bo\'s login has all three)');
      expect(badge(3), '[No store]', reason: 'no store on the employee; a role name does not make it "All stores"');
      expect(badge(4), '[No store]');
    });

    testWidgets('a branch manager (locked to their store) sees no store column: every row would be their own store', (tester) async {
      await _pump(tester, const EmployeeManagementScreen(), [
        currentUserProvider.overrideWithValue(User(id: 2, email: 'mgr@k', fullName: 'Mgr', roles: const ['MANAGER'], permissions: kManagerPermissions)),
        storePolicyProvider.overrideWith((ref) => const StorePolicy()),
        employeeServiceProvider.overrideWithValue(_FakeEmployees([
          EmployeeResponse(
              id: 1, fullName: 'Ann', baseSalary: 1, payType: 'MONTHLY', status: 'ACTIVE', linkedUserId: 10, storeId: 2, storeName: 'Store 2'),
        ])),
        userAccountServiceProvider.overrideWithValue(_FakeUsers(const [])),
        userStoreServiceProvider.overrideWithValue(UserStoreService(_DeniedApi())),
      ]);
      expect(find.text('Ann'), findsOneWidget);
      expect(find.byKey(const ValueKey('employee-store-badge-1')), findsNothing);
      expect(find.byKey(const ValueKey('store-filter')), findsNothing);
    });
  });

  group('Store filter (top management only)', () {
    Future<void> pickStore(WidgetTester tester, String label) async {
      await tester.tap(find.byKey(const ValueKey('store-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    List<String> shown(WidgetTester tester, List<String> names) => [for (final n in names) if (find.text(n).evaluate().isNotEmpty) n];

    testWidgets('employees: the filter offers the stores on the list and narrows it; "No store" shows the unplaced ones', (tester) async {
      EmployeeResponse e(int id, String name, {int? storeId, String? storeName}) =>
          EmployeeResponse(id: id, fullName: name, baseSalary: 1, payType: 'MONTHLY', status: 'ACTIVE', storeId: storeId, storeName: storeName);
      await _pump(tester, const EmployeeManagementScreen(), [
        employeeServiceProvider.overrideWithValue(_FakeEmployees([
          e(1, 'Ann', storeId: 1, storeName: 'Store 1'),
          e(2, 'Bo', storeId: 2, storeName: 'Store 2'),
          e(3, 'Cy'),
        ])),
        userAccountServiceProvider.overrideWithValue(_FakeUsers(const [])),
        userStoreServiceProvider.overrideWithValue(UserStoreService(_FakeApi({}))),
      ]);
      const all = ['Ann', 'Bo', 'Cy'];
      expect(shown(tester, all), all);
      expect(find.byKey(const ValueKey('employee-store-badge-1')), findsOneWidget, reason: 'the Store column');
      await pickStore(tester, 'Store 2');
      expect(shown(tester, all), ['Bo']);
      await pickStore(tester, 'No store');
      expect(shown(tester, all), ['Cy']);
      await pickStore(tester, 'All stores');
      expect(shown(tester, all), all);
    });

    testWidgets('user accounts: a store shows its members and the all-stores accounts; "No store" the unplaced ones', (tester) async {
      await _pump(tester, const UserAccountScreen(), [
        userAccountServiceProvider.overrideWithValue(
            _FakeUsers([_user(5, 'Ann', 'CASHIER'), _user(6, 'Bo', 'ADMIN'), _user(7, 'Cy', 'OWNER', allStores: true), _user(8, 'Di', 'CASHIER')])),
        roleServiceProvider.overrideWithValue(_FakeRoles()),
        userStoreServiceProvider.overrideWithValue(UserStoreService(_FakeApi({5: {1}, 6: {2}}))),
      ]);
      const all = ['Ann', 'Bo', 'Cy', 'Di'];
      expect(shown(tester, all), all);
      await pickStore(tester, 'Store 2');
      expect(shown(tester, all), ['Bo', 'Cy']);
      await pickStore(tester, 'No store');
      expect(shown(tester, all), ['Di']);
    });

    testWidgets('user accounts, a branch manager: no Store column and no filter', (tester) async {
      await _pump(tester, const UserAccountScreen(), [
        currentUserProvider.overrideWithValue(const User(id: 2, email: 'mgr@k', fullName: 'Mgr', roles: ['MANAGER'], permissions: kManagerPermissions)),
        storePolicyProvider.overrideWith((ref) => const StorePolicy()),
        userAccountServiceProvider.overrideWithValue(_FakeUsers([_user(5, 'Ann', 'CASHIER')])),
        roleServiceProvider.overrideWithValue(_FakeRoles()),
        userStoreServiceProvider.overrideWithValue(UserStoreService(_FakeApi({5: {1}}))),
      ]);
      expect(find.text('Ann'), findsOneWidget);
      expect(find.byKey(const ValueKey('store-badge-5')), findsNothing);
      expect(find.byKey(const ValueKey('store-filter')), findsNothing);
    });

    testWidgets('employees, single-store owner: no Store badge and no filter', (tester) async {
      await _pump(tester, const EmployeeManagementScreen(), [
        employeeServiceProvider.overrideWithValue(_FakeEmployees([
          EmployeeResponse(
              id: 1, fullName: 'Ann', baseSalary: 1, payType: 'MONTHLY', status: 'ACTIVE', storeId: 1, storeName: 'Store 1'),
        ])),
        userAccountServiceProvider.overrideWithValue(_FakeUsers(const [])),
        userStoreServiceProvider.overrideWithValue(UserStoreService(_FakeApi({}, stores: const [_s1]))),
      ]);
      expect(find.text('Ann'), findsOneWidget);
      expect(find.byKey(const ValueKey('employee-store-badge-1')), findsNothing);
      expect(find.byKey(const ValueKey('store-filter')), findsNothing);
    });

    testWidgets('user accounts, single-store owner: no Store badge and no filter', (tester) async {
      await _pump(tester, const UserAccountScreen(), [
        userAccountServiceProvider.overrideWithValue(_FakeUsers([_user(5, 'Ann', 'CASHIER')])),
        roleServiceProvider.overrideWithValue(_FakeRoles()),
        userStoreServiceProvider.overrideWithValue(UserStoreService(_FakeApi({5: {1}}, stores: const [_s1]))),
      ]);
      expect(find.text('Ann'), findsOneWidget);
      expect(find.byKey(const ValueKey('store-badge-5')), findsNothing);
      expect(find.byKey(const ValueKey('store-filter')), findsNothing);
    });
  });

  group('King vs General', () {
    final manager = User(id: 2, email: 'mgr@k', fullName: 'Mgr', roles: const ['MANAGER'], permissions: kManagerPermissions);

    Future<_FakeEmployees> pumpAs(WidgetTester tester, User user, {Widget? home, int? deviceStore, _FakeApi? api}) async {
      StoreScopedReads.reset();
      StoreScopedReads.deviceStoreId = deviceStore;
      addTearDown(StoreScopedReads.reset);
      final employees = _FakeEmployees();
      await _pump(tester, home ?? const CreateEmployee(), [
        currentUserProvider.overrideWithValue(user),
        storePolicyProvider.overrideWith((ref) => StorePolicy(allStoresAccess: user.roles.contains('OWNER'))),
        myStoresProvider.overrideWith((ref) async => const [PermittedStore(id: 2, name: 'Store 2')]),
        employeeServiceProvider.overrideWithValue(employees),
        userAccountServiceProvider.overrideWithValue(_FakeUsers(const [])),
        roleServiceProvider.overrideWithValue(_FakeRoles()),
        userStoreServiceProvider.overrideWithValue(UserStoreService(api ?? _FakeApi({}))),
      ]);
      return employees;
    }

    testWidgets('a general gets a fixed "Assigned Store" line instead of the dropdown, and it is what gets saved', (tester) async {
      final employees = await pumpAs(tester, manager, deviceStore: 2);
      expect(_storeField, findsNothing);
      expect(find.byKey(const ValueKey('store-assignment-locked')), findsOneWidget);
      expect(find.text('Assigned Store: Store 2'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextFormField, 'Full Name *'), 'Zed');
      await tester.tap(find.text('Create Employee').last);
      await tester.pumpAndSettle();
      expect(employees.saved.single.storeId, 2, reason: 'the general\'s own store is sent, they cannot pick another');
    });

    testWidgets('a king picks the store and it is sent as storeId', (tester) async {
      final employees = await pumpAs(tester, User(id: 1, email: 'boss@k', fullName: 'B', roles: const ['OWNER'], permissions: kOwnerPermissions));
      expect(find.byKey(const ValueKey('store-assignment-locked')), findsNothing);
      await _pick(tester, _storeField, 'Store 3');
      await tester.enterText(find.widgetWithText(TextFormField, 'Full Name *'), 'Zed');
      await tester.tap(find.text('Create Employee').last);
      await tester.pumpAndSettle();
      expect(employees.saved.single.storeId, 3);
    });

    testWidgets('a general editing an employee cannot move them: the locked store is shown, not the dropdown', (tester) async {
      await pumpAs(tester, manager,
          deviceStore: 2,
          home: CreateEmployee(
              initialEmployee: EmployeeResponse(
                  id: 5, fullName: 'Ann', baseSalary: 1, payType: 'MONTHLY', status: 'ACTIVE', storeId: 2, storeName: 'Store 2')));
      expect(_storeField, findsNothing);
      expect(find.text('Assigned Store: Store 2'), findsOneWidget);
    });

    testWidgets('the existing-account list copes with no available accounts (the server scopes it)', (tester) async {
      await pumpAs(tester, manager, deviceStore: 2);
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Link Existing'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No unlinked user accounts available'), findsWidgets);
    });

    testWidgets('the employee payload carries storeId, and reads storeId / storeName back', (tester) async {
      expect(EmployeeRequest(fullName: 'A', baseSalary: 0, payType: 'MONTHLY', status: 'ACTIVE', storeId: 4).toJson()['storeId'], 4);
      expect(EmployeeRequest(fullName: 'A', baseSalary: 0, payType: 'MONTHLY', status: 'ACTIVE').toJson().containsKey('storeId'), isFalse);
      final r = EmployeeResponse.fromJson({'id': 1, 'fullName': 'A', 'storeId': 4, 'storeName': 'Store 4'});
      expect([r.storeId, r.storeName], [4, 'Store 4']);
    });
  });

  group('Role limits', () {
    final manager = User(id: 2, email: 'mgr@k', fullName: 'Mgr', roles: const ['MANAGER'], permissions: kManagerPermissions);
    final owner = User(id: 1, email: 'boss@k', fullName: 'B', roles: const ['OWNER'], permissions: kOwnerPermissions);
    final sysAdmin = User(id: 3, email: 'sys@k', fullName: 'S', roles: const ['SYSTEM_ADMIN'], permissions: kOwnerPermissions);

    test('only an OWNER or SYSTEM_ADMIN is offered OWNER and SYSTEM_ADMIN', () {
      const all = ['OWNER', 'SYSTEM_ADMIN', 'ADMIN', 'MANAGER', 'CASHIER'];
      expect(selectableRoleNames(manager, all), ['ADMIN', 'MANAGER', 'CASHIER']);
      expect(selectableRoleNames(null, all), ['ADMIN', 'MANAGER', 'CASHIER']);
      expect(selectableRoleNames(owner, all), all);
      expect(selectableRoleNames(sysAdmin, all), all);
    });

    testWidgets('the Add User dialog of a non-owner does not list OWNER or SYSTEM_ADMIN', (tester) async {
      await _pump(tester, const UserAccountScreen(), [
        // a manager who may add users (this fixture's manager does not hold the user rights, so they are added here)
        currentUserProvider.overrideWithValue(User(id: 2, email: 'mgr@k', fullName: 'Mgr', roles: const ['MANAGER'], permissions: [...kManagerPermissions, 'USERS_VIEW', 'USERS_CREATE'])),
        userAccountServiceProvider.overrideWithValue(_FakeUsers([_user(5, 'Ann', 'CASHIER')])),
        roleServiceProvider.overrideWithValue(_AllAssignableRoles()),
        userStoreServiceProvider.overrideWithValue(UserStoreService(_FakeApi({}))),
      ]);
      await tester.tap(find.byType(ElevatedButton).first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Role *'));
      await tester.pumpAndSettle();
      expect(find.text('MANAGER'), findsWidgets);
      expect(find.text('OWNER'), findsNothing);
      expect(find.text('SYSTEM_ADMIN'), findsNothing);
    });

    testWidgets('the Change Role dialog of a non-owner does not list them either; an owner still does', (tester) async {
      Future<void> open(User caller) async {
        await _pump(tester, const UserAccountScreen(), [
          currentUserProvider.overrideWithValue(caller),
          userAccountServiceProvider.overrideWithValue(_FakeUsers([_user(5, 'Ann', 'CASHIER')])),
          roleServiceProvider.overrideWithValue(_AllAssignableRoles()),
          userStoreServiceProvider.overrideWithValue(UserStoreService(_FakeApi({}))),
        ]);
        await tester.tap(find.byKey(const ValueKey('change-role-5')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('change-role-dropdown')));
        await tester.pumpAndSettle();
      }

      // a non-owner who does hold the role-management permissions, so the dialog is reachable at all
      final delegate = User(id: 2, email: 'mgr@k', fullName: 'Mgr', roles: const ['MANAGER'], permissions: kOwnerPermissions);
      await open(delegate);
      expect(find.text('OWNER'), findsNothing);
      expect(find.text('SYSTEM_ADMIN'), findsNothing);
      expect(find.text('MANAGER'), findsWidgets);

      await tester.pumpWidget(const SizedBox());
      await open(owner);
      expect(find.text('OWNER'), findsWidgets);
      expect(find.text('SYSTEM_ADMIN'), findsWidgets);
    });

    testWidgets('the employee form\'s new-login Role list is limited the same way', (tester) async {
      await _pump(tester, const CreateEmployee(), [
        currentUserProvider.overrideWithValue(manager),
        employeeServiceProvider.overrideWithValue(_FakeEmployees()),
        userAccountServiceProvider.overrideWithValue(_FakeUsers(const [])),
        roleServiceProvider.overrideWithValue(_AllAssignableRoles()),
        userStoreServiceProvider.overrideWithValue(UserStoreService(_FakeApi({}))),
      ]);
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Role *'));
      await tester.pumpAndSettle();
      expect(find.text('CASHIER'), findsWidgets);
      expect(find.text('OWNER'), findsNothing);
      expect(find.text('SYSTEM_ADMIN'), findsNothing);
    });
  });

  group('Add User Account as a branch manager', () {
    // user management only: no role management, so the role catalogue is not readable
    final branchManager = User(
        id: 2, email: 'mgr@k', fullName: 'Mgr', roles: const ['MANAGER'], permissions: const ['USERS_VIEW', 'USERS_CREATE', 'USERS_ROLE_ASSIGN', 'USERS_STORES_MANAGE', 'POS_REGISTER_VIEW']);

    late _FakeApi api;
    late _FakeUsers users;

    Future<void> openDialog(WidgetTester tester, {List<String>? assignable, int? deviceStore = 2}) async {
      StoreScopedReads.reset();
      StoreScopedReads.deviceStoreId = deviceStore;
      addTearDown(StoreScopedReads.reset);
      api = _FakeApi({});
      // the server never lists OWNER / SYSTEM_ADMIN for a non-owner; the client drops them as well if it is ever sent them
      users = _FakeUsers([_user(5, 'Ann', 'CASHIER')],
          assignable: assignable ?? ['ACCOUNTANT', 'CASHIER', 'MANAGER', 'OWNER', 'SYSTEM_ADMIN']);
      await _pump(tester, const UserAccountScreen(), [
        currentUserProvider.overrideWithValue(branchManager),
        storePolicyProvider.overrideWith((ref) => const StorePolicy()), // locked to their own store: no allStoresAccess
        myStoresProvider.overrideWith((ref) async => const [PermittedStore(id: 2, name: 'Store 2')]),
        userAccountServiceProvider.overrideWithValue(users),
        roleServiceProvider.overrideWithValue(_NoRoleCatalogue()),
        userStoreServiceProvider.overrideWithValue(UserStoreService(api)),
      ]);
      await tester.tap(find.byType(ElevatedButton).first);
      await tester.pumpAndSettle();
    }

    final roleField = find.widgetWithText(DropdownButtonFormField<String>, 'Role *');

    testWidgets('the Role dropdown is filled and selectable even though the role catalogue is not readable', (tester) async {
      await openDialog(tester);
      final dropdown = tester.widget<DropdownButtonFormField<String>>(roleField);
      expect(dropdown.onChanged, isNotNull, reason: 'enabled');
      expect(dropdown.initialValue, isNotNull, reason: 'a role is preselected');

      await tester.tap(roleField);
      await tester.pumpAndSettle();
      for (final role in ['ACCOUNTANT', 'CASHIER', 'MANAGER']) {
        expect(find.text(role), findsWidgets, reason: role);
      }
      expect(find.text('OWNER'), findsNothing);
      expect(find.text('SYSTEM_ADMIN'), findsNothing);

      await tester.tap(find.text('ACCOUNTANT').last);
      await tester.pumpAndSettle();
      expect(tester.widget<DropdownButtonFormField<String>>(roleField).initialValue, 'ACCOUNTANT');
    });

    testWidgets('the store is fixed to the manager\'s own: a locked line, no dropdown, and that store is saved', (tester) async {
      await openDialog(tester);
      expect(_storeField, findsNothing);
      expect(find.byKey(const ValueKey('store-assignment-locked')), findsOneWidget);
      expect(find.text('Assigned Store: Store 2'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Full Name *'), 'Eve');
      await tester.enterText(find.widgetWithText(TextField, 'Email *'), 'eve@k');
      await tester.enterText(find.widgetWithText(TextField, 'Password *'), 'Secret123!');
      await tester.tap(find.text('CREATE'));
      await tester.pumpAndSettle();

      expect(users.created.single.roles, ['ACCOUNTANT'], reason: 'the preselected (first) role');
      expect(users.created.single.email, 'eve@k');
      expect(users.created.single.storeId, 2, reason: 'forced to the manager\'s active store and sent with the create call');
      expect(api.active[50], isNull, reason: 'a branch manager makes no membership call (those endpoints are Top Management only)');
    });

    testWidgets('when neither role source answers (an older backend), the standard roles are still offered', (tester) async {
      StoreScopedReads.reset();
      StoreScopedReads.deviceStoreId = 2;
      addTearDown(StoreScopedReads.reset);
      await _pump(tester, const UserAccountScreen(), [
        currentUserProvider.overrideWithValue(branchManager),
        myStoresProvider.overrideWith((ref) async => const [PermittedStore(id: 2, name: 'Store 2')]),
        userAccountServiceProvider.overrideWithValue(_FakeUsers([_user(5, 'Ann', 'CASHIER')])),
        roleServiceProvider.overrideWithValue(_NoRoleCatalogue()),
        userStoreServiceProvider.overrideWithValue(UserStoreService(_FakeApi({}))),
      ]);
      await tester.tap(find.byType(ElevatedButton).first);
      await tester.pumpAndSettle();
      expect(find.text('Add User Account'), findsOneWidget);
      final dropdown = tester.widget<DropdownButtonFormField<String>>(roleField);
      expect(dropdown.onChanged, isNotNull);
      expect(dropdown.initialValue, 'ACCOUNTANT');
      await tester.tap(roleField);
      await tester.pumpAndSettle();
      expect(find.text('MANAGER'), findsWidgets);
      expect(find.text('CASHIER'), findsWidgets);
      expect(find.text('OWNER'), findsNothing);
      expect(find.text('SYSTEM_ADMIN'), findsNothing);
    });

    testWidgets('the employee form\'s new-login Role list fills the same way for a branch manager', (tester) async {
      StoreScopedReads.reset();
      StoreScopedReads.deviceStoreId = 2;
      addTearDown(StoreScopedReads.reset);
      await _pump(tester, const CreateEmployee(), [
        currentUserProvider.overrideWithValue(branchManager),
        myStoresProvider.overrideWith((ref) async => const [PermittedStore(id: 2, name: 'Store 2')]),
        employeeServiceProvider.overrideWithValue(_FakeEmployees()),
        userAccountServiceProvider.overrideWithValue(_FakeUsers(const [], assignable: ['CASHIER', 'MANAGER', 'OWNER'])),
        roleServiceProvider.overrideWithValue(_NoRoleCatalogue()),
        userStoreServiceProvider.overrideWithValue(UserStoreService(_FakeApi({}))),
      ]);
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Role *'));
      await tester.pumpAndSettle();
      expect(find.text('CASHIER'), findsWidgets);
      expect(find.text('MANAGER'), findsWidgets);
      expect(find.text('OWNER'), findsNothing);
    });
  });

  testWidgets('a king still picks the store in the Add User Account dialog', (tester) async {
    final api = _FakeApi({});
    await _pump(tester, const UserAccountScreen(), [
      userAccountServiceProvider.overrideWithValue(_FakeUsers([_user(5, 'Ann', 'CASHIER')])),
      roleServiceProvider.overrideWithValue(_FakeRoles()),
      userStoreServiceProvider.overrideWithValue(UserStoreService(api)),
    ]);
    await tester.tap(find.byType(ElevatedButton).first);
    await tester.pumpAndSettle();
    expect(_storeField, findsOneWidget);
    expect(find.byKey(const ValueKey('store-assignment-locked')), findsNothing);
  });

  testWidgets('a one-store shop does not offer "All stores" in Store Assignment', (tester) async {
    await _pump(tester, const UserAccountScreen(), [
      userAccountServiceProvider.overrideWithValue(_FakeUsers([_user(5, 'Ann', 'CASHIER')])),
      roleServiceProvider.overrideWithValue(_FakeRoles()),
      userStoreServiceProvider.overrideWithValue(UserStoreService(_FakeApi({5: {1}}, stores: const [_s1]))),
    ]);
    await tester.tap(find.byType(ElevatedButton).first);
    await tester.pumpAndSettle();
    await tester.tap(_storeField);
    await tester.pumpAndSettle();
    expect(find.text('Store 1'), findsWidgets);
    expect(find.text('All stores'), findsNothing);
  });
}

class _DeniedApi extends ApiService {
  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    if (path == '/api/stores') return [for (final s in _all) {'id': s.id, 'name': s.name}] as T;
    throw ApiException('Forbidden', statusCode: 403);
  }
}
