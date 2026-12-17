import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../models/department_model.dart';

abstract class DepartmentService {
  /// The active departments, A-Z (`GET /api/departments`).
  Future<List<Department>> listDepartments();

  /// Adds a department (`POST /api/departments`; needs settings or user management). A name that already exists is refused.
  Future<Department> createDepartment(DepartmentRequest request);
}

class ApiDepartmentService extends DepartmentService {
  ApiDepartmentService(this._api);

  final ApiService _api;

  @override
  Future<List<Department>> listDepartments() async {
    final response = await _api.get<List<dynamic>>('/api/departments');
    return response.cast<Map<String, dynamic>>().map(Department.fromJson).toList();
  }

  @override
  Future<Department> createDepartment(DepartmentRequest request) async {
    final response = await _api.post<Map<String, dynamic>>('/api/departments', data: request.toJson());
    return Department.fromJson(response);
  }
}

final Provider<DepartmentService> departmentServiceProvider =
    Provider<DepartmentService>((final Ref ref) => ApiDepartmentService(ref.read(apiServiceProvider)));
