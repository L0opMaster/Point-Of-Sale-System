// Department / position pick lists: the models, the services and the employee form's dropdowns.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/department_model.dart';
import 'package:frontend_flutter_pos/features/pos/models/employee_model.dart';
import 'package:frontend_flutter_pos/features/pos/models/position_model.dart';
import 'package:frontend_flutter_pos/features/pos/models/user_account_model.dart';
import 'package:frontend_flutter_pos/features/pos/screens/create_employee.dart';
import 'package:frontend_flutter_pos/features/pos/services/department_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/employee_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/position_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/user_account_service.dart';

import 'test_l10n_helper.dart';

class _FakeApi extends ApiService {
  final List<String> calls = [];
  Object? postBody;

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    calls.add('GET $path');
    if (path == '/api/departments') {
      return [
        {'id': 1, 'name': 'BOH', 'code': 'BOH', 'active': true},
        {'id': 2, 'name': 'FOH', 'active': true},
      ] as T;
    }
    return [
      {'id': 1, 'title': 'Cashier', 'departmentId': 2, 'departmentName': 'FOH', 'active': true},
      {'id': 2, 'title': 'Chef', 'departmentId': 1, 'departmentName': 'BOH', 'active': true},
      {'id': 3, 'title': 'Driver', 'active': true},
    ] as T;
  }

  @override
  Future<T> post<T>(String path,
      {Object? data, Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson,
      Map<String, dynamic>? headers}) async {
    calls.add('POST $path');
    postBody = data;
    return {'id': 9, 'name': 'Delivery', 'title': 'Delivery', 'active': true} as T;
  }
}

class _FakeDepartments extends DepartmentService {
  final List<Department> list = [const Department(id: 1, name: 'BOH'), const Department(id: 2, name: 'FOH')];
  final List<DepartmentRequest> created = [];
  Object? failWith;

  @override
  Future<List<Department>> listDepartments() async => List.of(list);

  @override
  Future<Department> createDepartment(DepartmentRequest request) async {
    if (failWith != null) throw failWith!;
    created.add(request);
    final d = Department(id: 10 + created.length, name: request.name);
    list.add(d);
    return d;
  }
}

class _FakePositions extends PositionService {
  final List<Position> list = [
    const Position(id: 1, title: 'Cashier', departmentId: 2, departmentName: 'FOH'),
    const Position(id: 2, title: 'Chef', departmentId: 1, departmentName: 'BOH'),
    const Position(id: 3, title: 'Driver'),
  ];
  final List<PositionRequest> created = [];
  Object? failWith;

  @override
  Future<List<Position>> listPositions() async => List.of(list);

  @override
  Future<Position> createPosition(PositionRequest request) async {
    if (failWith != null) throw failWith!;
    created.add(request);
    final dept = request.departmentId == null ? null : list.firstWhere((p) => p.departmentId == request.departmentId).departmentName;
    final p = Position(id: 20 + created.length, title: request.title, departmentId: request.departmentId, departmentName: dept);
    list.add(p);
    return p;
  }
}

class _FakeEmployees extends EmployeeService {
  final List<EmployeeRequest> saved = [];
  @override
  Future<List<EmployeeResponse>> listEmployees({String query = '', String? status, String? department}) async => [];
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

class _FakeUsers extends UserAccountService {
  @override
  Future<List<UserAccountResponse>> listUsers() async => [];
  @override
  Future<UserAccountResponse> createUser(UserAccountCreateRequest request) async => throw UnimplementedError();
  @override
  Future<UserAccountResponse> setUserStatus(int id, bool active) async => throw UnimplementedError();
}

void main() {
  group('models', () {
    test('Department round-trips through JSON', () {
      final d = Department.fromJson({'id': 3, 'name': 'Inventory', 'code': 'INV', 'description': 'Stock', 'active': false});
      expect([d.id, d.name, d.code, d.description, d.active], [3, 'Inventory', 'INV', 'Stock', false]);
      expect(Department.fromJson(d.toJson()).name, 'Inventory');
      expect(const DepartmentRequest(name: 'X', code: '').toJson(), {'name': 'X'}, reason: 'a blank code is not sent');
    });

    test('Position carries its department and round-trips through JSON', () {
      final p = Position.fromJson({'id': 1, 'title': 'Cashier', 'departmentId': 2, 'departmentName': 'FOH'});
      expect([p.title, p.departmentId, p.departmentName, p.active], ['Cashier', 2, 'FOH', true]);
      expect(Position.fromJson(p.toJson()).departmentName, 'FOH');
      expect(Position.fromJson({'id': 3, 'title': 'Driver'}).departmentId, isNull);
      expect(const PositionRequest(title: 'Rider', departmentId: 4).toJson(), {'title': 'Rider', 'departmentId': 4});
    });
  });

  group('services', () {
    test('list and create hit /api/departments and /api/positions', () async {
      final api = _FakeApi();
      final departments = await ApiDepartmentService(api).listDepartments();
      final positions = await ApiPositionService(api).listPositions();
      expect(departments.map((d) => d.name), ['BOH', 'FOH']);
      expect(positions.map((p) => p.title), ['Cashier', 'Chef', 'Driver']);

      await ApiDepartmentService(api).createDepartment(const DepartmentRequest(name: 'Delivery'));
      expect(api.calls, contains('POST /api/departments'));
      expect((api.postBody as Map)['name'], 'Delivery');
      await ApiPositionService(api).createPosition(const PositionRequest(title: 'Rider', departmentId: 1));
      expect(api.calls, contains('POST /api/positions'));
      expect((api.postBody as Map)['departmentId'], 1);
    });
  });

  group('employee form', () {
    late _FakeDepartments departments;
    late _FakePositions positions;
    late _FakeEmployees employees;

    Future<void> pump(WidgetTester tester, {EmployeeResponse? initial}) async {
      tester.view.physicalSize = const Size(1000, 3600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      departments = _FakeDepartments();
      positions = _FakePositions();
      employees = _FakeEmployees();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          departmentServiceProvider.overrideWithValue(departments),
          positionServiceProvider.overrideWithValue(positions),
          employeeServiceProvider.overrideWithValue(employees),
          userAccountServiceProvider.overrideWithValue(_FakeUsers()),
          // a signed-in employee manager (not an owner: no store picker to load) with the rights the add-new items and the salary field need
          currentUserProvider.overrideWithValue(const User(id: 1, email: 'hr@k', fullName: 'HR', roles: ['X'], permissions: ['HR_EMPLOYEES_VIEW', 'HR_EMPLOYEES_CREATE', 'HR_EMPLOYEES_EDIT', 'HR_POSITIONS_MANAGE', 'HR_DEPARTMENTS_MANAGE'])),
        ],
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: CreateEmployee(initialEmployee: initial),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> choose(WidgetTester tester, String label, String option) async {
      await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
    }

    String? value(WidgetTester tester, String label) =>
        tester.widget<DropdownButtonFormField<String>>(find.widgetWithText(DropdownButtonFormField<String>, label)).initialValue;

    EmployeeResponse emp({String? position, String? department}) => EmployeeResponse(
        id: 5, fullName: 'Ann', baseSalary: 1, payType: 'MONTHLY', status: 'ACTIVE', position: position, department: department);

    testWidgets('the position and department fields offer the lists from the server', (tester) async {
      await pump(tester);
      await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Position'));
      await tester.pumpAndSettle();
      for (final title in ['Cashier', 'Chef', 'Driver']) {
        expect(find.text(title), findsWidgets);
      }
      expect(find.text('Add new position…'), findsOneWidget);
    });

    testWidgets('editing preselects the employee\'s position and department, even an older free-text one', (tester) async {
      await pump(tester, initial: emp(position: 'Chef', department: 'Kitchen crew'));
      expect(value(tester, 'Position'), 'Chef');
      expect(value(tester, 'Department'), 'Kitchen crew', reason: 'not in the list, but not lost');
    });

    testWidgets('choosing a position fills in its department, and saving sends both as text', (tester) async {
      await pump(tester);
      await tester.enterText(find.widgetWithText(TextFormField, 'Full Name *'), 'Bo');
      await choose(tester, 'Position', 'Cashier');
      expect(value(tester, 'Department'), 'FOH');

      await tester.tap(find.text('Create Employee').last);
      await tester.pumpAndSettle();
      expect(employees.saved.single.position, 'Cashier');
      expect(employees.saved.single.department, 'FOH');
    });

    testWidgets('"Not set" clears the choice', (tester) async {
      await pump(tester, initial: emp(position: 'Chef', department: 'BOH'));
      await choose(tester, 'Department', 'Not set');
      expect(value(tester, 'Department'), isNot('BOH'));
      await tester.tap(find.text('Save Changes').last);
      await tester.pumpAndSettle();
      expect(employees.saved.single.department, isNull);
      expect(employees.saved.single.position, 'Chef');
    });

    testWidgets('Add new department creates it on the server and selects it', (tester) async {
      await pump(tester);
      await choose(tester, 'Department', 'Add new department…');
      await tester.enterText(find.byKey(const ValueKey('org-name-field')), 'Delivery');
      await tester.tap(find.byKey(const ValueKey('org-save')));
      await tester.pumpAndSettle();

      expect(departments.created.single.name, 'Delivery');
      expect(value(tester, 'Department'), 'Delivery');
    });

    testWidgets('Add new position creates it (with its department) and selects it', (tester) async {
      await pump(tester);
      await choose(tester, 'Position', 'Add new position…');
      await tester.enterText(find.byKey(const ValueKey('org-name-field')), 'Rider');
      await tester.tap(find.byKey(const ValueKey('org-department-field')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('FOH').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('org-save')));
      await tester.pumpAndSettle();

      expect(positions.created.single.title, 'Rider');
      expect(positions.created.single.departmentId, 2);
      expect(value(tester, 'Position'), 'Rider');
      expect(value(tester, 'Department'), 'FOH');
    });

    testWidgets('a refused add (duplicate or no permission) shows the error and selects nothing', (tester) async {
      await pump(tester);
      positions.failWith = ApiException('Position already exists: Cashier', statusCode: 400);
      await choose(tester, 'Position', 'Add new position…');
      await tester.enterText(find.byKey(const ValueKey('org-name-field')), 'cashier');
      await tester.tap(find.byKey(const ValueKey('org-save')));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(value(tester, 'Position'), '\u0000none');
    });

    testWidgets('cancelling the add dialog creates nothing', (tester) async {
      await pump(tester);
      await choose(tester, 'Department', 'Add new department…');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(departments.created, isEmpty);
    });
  });
}
