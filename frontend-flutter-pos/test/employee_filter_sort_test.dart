// The Employee List screen's new toolbar controls: an Active/Inactive
// status filter (server-side, reusing employeeProvider's existing but
// previously-unused `status` param) and a salary sort chip that cycles
// none -> ascending -> descending -> none on each tap.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/widgets/pos_filter_dropdown.dart';
import 'package:frontend_flutter_pos/features/pos/models/employee_model.dart';
import 'package:frontend_flutter_pos/features/pos/screens/employee_management_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/employee_service.dart';

import 'test_l10n_helper.dart';

EmployeeResponse _employee(int id, String name, double salary) =>
    EmployeeResponse(
      id: id,
      fullName: name,
      baseSalary: salary,
      payType: 'MONTHLY',
      status: 'ACTIVE',
    );

class _RecordingEmployeeService extends EmployeeService {
  _RecordingEmployeeService(this.all);

  /// Every employee the "backend" holds, regardless of status — listed
  /// only lets the ones matching the last requested [statusCalls] entry
  /// through, so a test can tell whether the screen asked the server to
  /// filter, not just whether it filtered client-side.
  final List<EmployeeResponse> all;

  /// Every `status` value the screen has asked for, in order — including
  /// `null` for "all". The bug this test set guards against: a screen
  /// action (refresh/search/create/edit) that calls `load()` without
  /// re-passing the current filter, which silently drops it from the next
  /// request even though the dropdown still shows it selected.
  final List<String?> statusCalls = [];

  @override
  Future<List<EmployeeResponse>> listEmployees({
    String query = '',
    String? status,
    String? department,
  }) async {
    statusCalls.add(status);
    if (status == null) return all;
    return all.where((e) => e.status == status).toList();
  }

  @override
  Future<EmployeeResponse> createEmployee(EmployeeRequest request) async =>
      _employee(99, request.fullName, request.baseSalary);

  @override
  Future<EmployeeResponse> updateEmployee(
          int id, EmployeeRequest request) async =>
      _employee(id, request.fullName, request.baseSalary);

  @override
  Future<void> deleteEmployee(int id) async {}
}

void main() {
  Widget buildScreen(_RecordingEmployeeService service) => ProviderScope(
        overrides: [
          employeeServiceProvider.overrideWithValue(service),
          currentUserProvider.overrideWithValue(const User(id: 1, email: 'hr@k', fullName: 'HR', roles: ['X'], permissions: ['HR_EMPLOYEES_VIEW', 'HR_EMPLOYEES_SALARY_VIEW', 'HR_EMPLOYEES_CREATE', 'HR_EMPLOYEES_EDIT', 'HR_EMPLOYEES_DELETE'])),
        ],
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: const EmployeeManagementScreen(),
        ),
      );

  testWidgets(
      'picking Active in the status dropdown asks the server for ACTIVE, '
      'and a later refresh keeps asking for it (not silently dropped)',
      (tester) async {
    final active = _employee(1, 'Ann', 1000);
    final inactive = EmployeeResponse(
      id: 2,
      fullName: 'Bo',
      baseSalary: 2000,
      payType: 'MONTHLY',
      status: 'INACTIVE',
    );
    final service = _RecordingEmployeeService([active, inactive]);

    await tester.pumpWidget(buildScreen(service));
    await tester.pumpAndSettle();

    expect(find.text('Ann'), findsOneWidget);
    expect(find.text('Bo'), findsOneWidget);

    // Open the status dropdown and pick "Active".
    await tester.tap(find.byType(PosFilterDropdown<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Active').last);
    await tester.pumpAndSettle();

    expect(find.text('Ann'), findsOneWidget);
    expect(find.text('Bo'), findsNothing);
    expect(service.statusCalls.last, 'ACTIVE');

    // Pull to refresh — the filter must still be sent, not reset to "all".
    await tester.fling(
        find.byType(RefreshIndicator), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();

    expect(service.statusCalls.last, 'ACTIVE');
    expect(find.text('Bo'), findsNothing);
  });

  testWidgets(
      'the salary sort chip cycles none -> ascending -> descending -> none, '
      'reordering the list each time', (tester) async {
    final service = _RecordingEmployeeService([
      _employee(1, 'Low', 500),
      _employee(2, 'High', 5000),
      _employee(3, 'Mid', 2000),
    ]);

    await tester.pumpWidget(buildScreen(service));
    await tester.pumpAndSettle();

    List<String> namesInOrder() => tester
        .widgetList<Text>(find.textContaining(RegExp(r'^(Low|High|Mid)$')))
        .map((t) => t.data!)
        .toList();

    // Loaded order, untouched.
    expect(namesInOrder(), ['Low', 'High', 'Mid']);

    await tester.tap(find.text('Salary'));
    await tester.pumpAndSettle();
    expect(namesInOrder(), ['Low', 'Mid', 'High']); // ascending
    expect(find.text('Salary ▲'), findsOneWidget);

    await tester.tap(find.text('Salary ▲'));
    await tester.pumpAndSettle();
    expect(namesInOrder(), ['High', 'Mid', 'Low']); // descending
    expect(find.text('Salary ▼'), findsOneWidget);

    await tester.tap(find.text('Salary ▼'));
    await tester.pumpAndSettle();
    expect(namesInOrder(), ['Low', 'High', 'Mid']); // back to loaded order
    expect(find.text('Salary'), findsOneWidget);
  });
}
