import '../models/auth_models.dart';
import 'permissions.dart';

/// What the Employees screens offer a user: level 2 (the Employee List opens with `HR_EMPLOYEES_VIEW`) and level 3 (the buttons and the salary
/// field need their own right).
///
/// Every rule is the granular permission the server's guards on `EmployeeController`, `PositionController` and `DepartmentController` (V198)
/// accept. The server decides every request, and it also scrubs the salary from the response of a caller without the right; this is the
/// "what is offered" rule. Permissions only: no role name is consulted.
class HrAccess {
  const HrAccess._();

  static const String viewPermission = 'HR_EMPLOYEES_VIEW';

  static const List<String> employeesView = <String>[viewPermission];
  static const List<String> salaryView = <String>['HR_EMPLOYEES_SALARY_VIEW'];
  static const List<String> create = <String>['HR_EMPLOYEES_CREATE'];
  static const List<String> edit = <String>['HR_EMPLOYEES_EDIT'];
  static const List<String> delete = <String>['HR_EMPLOYEES_DELETE'];
  /// Adding a position / department from the employee form.
  static const List<String> positionsManage = <String>['HR_POSITIONS_MANAGE'];
  static const List<String> departmentsManage = <String>['HR_DEPARTMENTS_MANAGE'];

  static bool canViewEmployees(final User? user) => Permissions.hasAny(user, employeesView);
  static bool canSeeSalary(final User? user) => Permissions.hasAny(user, salaryView);
  static bool canAddEmployee(final User? user) => Permissions.hasAny(user, create);
  static bool canEditEmployee(final User? user) => Permissions.hasAny(user, edit);
  static bool canDeleteEmployee(final User? user) => Permissions.hasAny(user, delete);
  static bool canManagePositions(final User? user) => Permissions.hasAny(user, positionsManage);
  static bool canManageDepartments(final User? user) => Permissions.hasAny(user, departmentsManage);
}
