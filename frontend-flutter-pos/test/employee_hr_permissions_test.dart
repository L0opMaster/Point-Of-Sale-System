// Employees (RBAC step 10): the V198 rights on the Employee List and the employee form - the salary field and sort, Add / Edit / Delete, and the inline
// "add new position / department" items - each with the granular permission or its legacy equivalent.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/features/pos/models/department_model.dart';
import 'package:frontend_flutter_pos/features/pos/models/employee_model.dart';
import 'package:frontend_flutter_pos/features/pos/models/position_model.dart';
import 'package:frontend_flutter_pos/features/pos/models/user_account_model.dart';
import 'package:frontend_flutter_pos/features/pos/screens/create_employee.dart';
import 'package:frontend_flutter_pos/features/pos/screens/employee_management_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/department_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/employee_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/position_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/user_account_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';

import 'test_l10n_helper.dart';

final _l10n = AppLocalizationsEn();

/// What the server answers a caller WITHOUT the salary right: the employee, with the salary left out (null).
EmployeeResponse _employee({required double salary}) =>
    EmployeeResponse(id: 7, fullName: 'Sok Dara', baseSalary: salary, payType: 'MONTHLY', status: 'ACTIVE', position: 'Chef');

class _Employees extends EmployeeService {
  @override
  Future<List<EmployeeResponse>> listEmployees({String query = '', String? status, String? department}) async => [_employee(salary: 1200)];
  @override
  Future<EmployeeResponse> createEmployee(EmployeeRequest request) async => _employee(salary: 0);
  @override
  Future<EmployeeResponse> updateEmployee(int id, EmployeeRequest request) async => _employee(salary: 0);
  @override
  Future<void> deleteEmployee(int id) async {}
}

class _Departments extends DepartmentService {
  @override
  Future<List<Department>> listDepartments() async => [const Department(id: 1, name: 'BOH')];
  @override
  Future<Department> createDepartment(DepartmentRequest request) async => Department(id: 2, name: request.name);
}

class _Positions extends PositionService {
  @override
  Future<List<Position>> listPositions() async => [const Position(id: 1, title: 'Chef', departmentId: 1, departmentName: 'BOH')];
  @override
  Future<Position> createPosition(PositionRequest request) async => Position(id: 2, title: request.title);
}

class _Users extends UserAccountService {
  @override
  Future<List<UserAccountResponse>> listUsers() async => [];
  @override
  Future<UserAccountResponse> createUser(UserAccountCreateRequest request) async => throw UnimplementedError();
  @override
  Future<UserAccountResponse> setUserStatus(int id, bool active) async => throw UnimplementedError();
}

User _user(List<String> permissions) => User(id: 5, email: 'hr@k', fullName: 'HR', roles: const ['X'], permissions: permissions);

Future<void> _pump(WidgetTester tester, Widget screen, List<String> permissions) async {
  tester.view.physicalSize = const Size(1200, 3600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [
      employeeServiceProvider.overrideWithValue(_Employees()),
      departmentServiceProvider.overrideWithValue(_Departments()),
      positionServiceProvider.overrideWithValue(_Positions()),
      userAccountServiceProvider.overrideWithValue(_Users()),
      currentUserProvider.overrideWithValue(_user(permissions)),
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

final _salaryField = find.byKey(const ValueKey('employee-base-salary'));

Future<bool> _addNewOffered(WidgetTester tester, String dropdownLabel, String addLabel) async {
  await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, dropdownLabel));
  await tester.pumpAndSettle();
  final offered = find.text(addLabel).evaluate().isNotEmpty;
  await tester.tap(find.text('Not set').last);
  await tester.pumpAndSettle();
  return offered;
}

void main() {
  group('the employee form: the salary field', () {
    testWidgets('is hidden without HR_EMPLOYEES_SALARY_VIEW (the purged EMPLOYEE_VIEW / EMPLOYEE_MANAGE do not show it), on an edit as well as a new employee', (tester) async {
      await _pump(tester, CreateEmployee(initialEmployee: _employee(salary: 0)), const ['HR_EMPLOYEES_VIEW', 'HR_EMPLOYEES_EDIT']);
      expect(find.text('Sok Dara'), findsWidgets, reason: 'the rest of the form is there');
      expect(_salaryField, findsNothing);
      expect(find.text(_l10n.createEmployeeBaseSalaryLabel), findsNothing);

      await _pump(tester, const CreateEmployee(), const ['HR_EMPLOYEES_VIEW', 'HR_EMPLOYEES_CREATE']);
      expect(_salaryField, findsNothing);

      for (final purged in const ['EMPLOYEE_MANAGE', 'EMPLOYEE_VIEW']) {
        await _pump(tester, CreateEmployee(initialEmployee: _employee(salary: 1200)), [purged]);
        expect(_salaryField, findsNothing, reason: purged);
      }
    });

    testWidgets('is there with the salary right', (tester) async {
      for (final permissions in [
        const ['HR_EMPLOYEES_VIEW', 'HR_EMPLOYEES_EDIT', 'HR_EMPLOYEES_SALARY_VIEW'],
      ]) {
        await _pump(tester, CreateEmployee(initialEmployee: _employee(salary: 1200)), permissions);
        expect(_salaryField, findsOneWidget, reason: '$permissions');
        expect(find.widgetWithText(TextFormField, '1200.0'), findsOneWidget, reason: '$permissions: the figure');
      }
    });
  });

  group('the employee form: inline add position / department', () {
    testWidgets('the "add new" items follow HR_POSITIONS_MANAGE / HR_DEPARTMENTS_MANAGE', (tester) async {
      await _pump(tester, const CreateEmployee(), const ['HR_EMPLOYEES_CREATE', 'HR_EMPLOYEES_SALARY_VIEW']);
      expect(await _addNewOffered(tester, _l10n.createEmployeePositionLabel, _l10n.createEmployeeAddNewPosition), isFalse);
      expect(await _addNewOffered(tester, _l10n.createEmployeeDepartmentLabel, _l10n.createEmployeeAddNewDepartment), isFalse);

      await _pump(tester, const CreateEmployee(), const ['HR_EMPLOYEES_CREATE', 'HR_POSITIONS_MANAGE']);
      expect(await _addNewOffered(tester, _l10n.createEmployeePositionLabel, _l10n.createEmployeeAddNewPosition), isTrue);
      expect(await _addNewOffered(tester, _l10n.createEmployeeDepartmentLabel, _l10n.createEmployeeAddNewDepartment), isFalse, reason: 'each has its own right');

      await _pump(tester, const CreateEmployee(), const ['HR_EMPLOYEES_CREATE', 'HR_DEPARTMENTS_MANAGE']);
      expect(await _addNewOffered(tester, _l10n.createEmployeePositionLabel, _l10n.createEmployeeAddNewPosition), isFalse);
      expect(await _addNewOffered(tester, _l10n.createEmployeeDepartmentLabel, _l10n.createEmployeeAddNewDepartment), isTrue);
    });

    testWidgets('the purged SETTINGS_MANAGE and USERS_MANAGE offer neither item (the endpoints refuse them)', (tester) async {
      for (final legacy in ['SETTINGS_MANAGE', 'USERS_MANAGE']) {
        await _pump(tester, const CreateEmployee(), ['HR_EMPLOYEES_CREATE', legacy]);
        expect(await _addNewOffered(tester, _l10n.createEmployeePositionLabel, _l10n.createEmployeeAddNewPosition), isFalse, reason: legacy);
        expect(await _addNewOffered(tester, _l10n.createEmployeeDepartmentLabel, _l10n.createEmployeeAddNewDepartment), isFalse, reason: legacy);
      }
    });
  });

  group('the employee list: Add, Edit, Delete and the salary sort', () {
    final add = find.byKey(const ValueKey('employee-add'));
    final delete = find.byKey(const ValueKey('employee-delete-selected'));
    final salarySort = find.text(_l10n.employeeManagementSortSalary);

    testWidgets('the view alone lists the employees: no Add, no Delete, no checkboxes, a tap opens nothing, and no salary sort', (tester) async {
      await _pump(tester, const EmployeeManagementScreen(), const ['HR_EMPLOYEES_VIEW']);
      expect(find.text('Sok Dara'), findsOneWidget);
      expect(add, findsNothing);
      expect(delete, findsNothing);
      expect(find.byType(Checkbox), findsNothing);
      expect(salarySort, findsNothing);
      await tester.tap(find.text('Sok Dara'));
      await tester.pumpAndSettle();
      expect(find.byType(CreateEmployee), findsNothing);
    });

    testWidgets('CREATE alone brings Add; DELETE alone brings the delete button and the checkboxes; EDIT alone makes a row open its form', (tester) async {
      await _pump(tester, const EmployeeManagementScreen(), const ['HR_EMPLOYEES_VIEW', 'HR_EMPLOYEES_CREATE']);
      expect(add, findsOneWidget);
      expect(delete, findsNothing);
      expect(find.byType(Checkbox), findsNothing);

      await _pump(tester, const EmployeeManagementScreen(), const ['HR_EMPLOYEES_VIEW', 'HR_EMPLOYEES_DELETE']);
      expect(add, findsNothing);
      expect(delete, findsOneWidget);
      expect(find.byType(Checkbox), findsWidgets);

      await _pump(tester, const EmployeeManagementScreen(), const ['HR_EMPLOYEES_VIEW', 'HR_EMPLOYEES_EDIT']);
      expect(add, findsNothing);
      expect(delete, findsNothing);
      await tester.tap(find.text('Sok Dara'));
      await tester.pumpAndSettle();
      expect(find.byType(CreateEmployee), findsOneWidget);
    });

    testWidgets('the purged EMPLOYEE_MANAGE and EMPLOYEE_VIEW give no Add, Delete or salary sort', (tester) async {
      for (final purged in const ['EMPLOYEE_MANAGE', 'EMPLOYEE_VIEW']) {
        await _pump(tester, const EmployeeManagementScreen(), [purged]);
        expect(add, findsNothing, reason: purged);
        expect(delete, findsNothing, reason: purged);
        expect(salarySort, findsNothing, reason: purged);
      }
    });

    testWidgets('the salary sort follows the salary right, not the view', (tester) async {
      await _pump(tester, const EmployeeManagementScreen(), const ['HR_EMPLOYEES_VIEW', 'HR_EMPLOYEES_SALARY_VIEW']);
      expect(salarySort, findsOneWidget);
      await _pump(tester, const EmployeeManagementScreen(), const ['HR_EMPLOYEES_VIEW']);
      expect(salarySort, findsNothing);
    });
  });
}
