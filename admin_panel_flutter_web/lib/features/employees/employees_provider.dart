import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';

/// An employee as `GET /api/employees` returns it (the POS's `EmployeeResponse`, the fields the list shows).
class Employee {
  const Employee({
    required this.id,
    required this.fullName,
    this.employeeCode,
    this.phone,
    this.email,
    this.position,
    this.department,
    this.hireDate,
    this.baseSalary = 0,
    this.status = '',
    this.payType = 'MONTHLY',
    this.linkedUserId,
    this.linkedUserName,
    this.storeId,
    this.storeName,
    this.notes,
  });

  factory Employee.fromJson(final Map<String, dynamic> json) => Employee(
        id: (json['id'] as num?)?.toInt() ?? 0,
        fullName: json['fullName'] as String? ?? '',
        employeeCode: json['employeeCode'] as String?,
        phone: json['phone'] as String?,
        email: json['email'] as String?,
        position: json['position'] as String?,
        department: json['department'] as String?,
        hireDate: json['hireDate'] as String?,
        baseSalary: (json['baseSalary'] as num?)?.toDouble() ?? 0,
        status: json['status'] as String? ?? '',
        payType: json['payType'] as String? ?? 'MONTHLY',
        linkedUserId: (json['linkedUserId'] as num?)?.toInt(),
        linkedUserName: json['linkedUserName'] as String?,
        storeId: (json['storeId'] as num?)?.toInt(),
        storeName: json['storeName'] as String?,
        notes: json['notes'] as String?,
      );

  final int id;
  final String fullName;
  final String? employeeCode;
  final String? phone;
  final String? email;
  final String? position;
  final String? department;
  final String? hireDate;
  final double baseSalary;
  final String status;
  final String payType;
  final int? linkedUserId;
  final String? linkedUserName;
  final int? storeId;
  final String? storeName;
  final String? notes;

  bool get isActive => status.toUpperCase() == 'ACTIVE';
}

/// What the server filters the list by: the search text and the status (null = every status). The store filter is applied on the client
/// (the endpoint has no store parameter: top management gets every store's employees, anyone else their own store's).
class EmployeeQuery {
  const EmployeeQuery({this.search = '', this.status});

  final String search;
  final String? status;

  @override
  bool operator ==(Object other) => other is EmployeeQuery && other.search == search && other.status == status;

  @override
  int get hashCode => Object.hash(search, status);
}

/// `GET /api/employees?q=&status=` (HR_EMPLOYEES_VIEW).
final employeesProvider = FutureProvider.autoDispose.family<List<Employee>, EmployeeQuery>((ref, query) async {
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>('/api/employees', queryParameters: {
    if (query.search.isNotEmpty) 'q': query.search,
    if (query.status != null) 'status': query.status,
  });
  return [for (final e in response.data ?? const []) Employee.fromJson(e as Map<String, dynamic>)];
});

/// The HR rights of the list (V198), checked by the server too.
class HrAccess {
  const HrAccess._();

  static bool canSeeSalary(final AdminUser? user) => user?.can('HR_EMPLOYEES_SALARY_VIEW') ?? false;
  static bool canAdd(final AdminUser? user) => user?.can('HR_EMPLOYEES_CREATE') ?? false;
  static bool canEdit(final AdminUser? user) => user?.can('HR_EMPLOYEES_EDIT') ?? false;
  static bool canDelete(final AdminUser? user) => user?.can('HR_EMPLOYEES_DELETE') ?? false;
  static bool canManagePositions(final AdminUser? user) => user?.can('HR_POSITIONS_MANAGE') ?? false;
  static bool canManageDepartments(final AdminUser? user) => user?.can('HR_DEPARTMENTS_MANAGE') ?? false;
}

/// `DELETE /api/employees/{id}` for each of [ids], one by one (as the POS does), returning how many were deleted. A refusal stops there
/// and is rethrown; the employees deleted before it stay deleted (the caller reloads the list either way).
Future<int> deleteEmployees(final AuthService auth, final Iterable<int> ids) async {
  var done = 0;
  for (final int id in ids) {
    await auth.client.delete<void>('/api/employees/$id');
    done++;
  }
  return done;
}

/// A position of the managed list (`GET /api/positions`), with the department it belongs to.
class PositionRef {
  const PositionRef(this.title, this.departmentName);

  final String title;
  final String? departmentName;
}

final positionsProvider = FutureProvider.autoDispose<List<PositionRef>>((ref) async {
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>('/api/positions');
  return [
    for (final p in response.data ?? const [])
      if (p is Map) PositionRef(p['title'] as String? ?? '', p['departmentName'] as String?),
  ];
});

/// The managed departments (`GET /api/departments`): id and name.
final departmentsProvider = FutureProvider.autoDispose<List<(int, String)>>((ref) async {
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>('/api/departments');
  return [
    for (final d in response.data ?? const [])
      if (d is Map) ((d['id'] as num?)?.toInt() ?? 0, d['name'] as String? ?? ''),
  ];
});

/// Every employee (no filter): which user accounts are already linked to one.
final allEmployeesProvider = FutureProvider.autoDispose<List<Employee>>((ref) => ref.watch(employeesProvider(const EmployeeQuery()).future));
