import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/department_model.dart';
import '../services/department_service.dart';

/// The department pick list for the employee form. Invalidate it after adding one.
final FutureProvider<List<Department>> departmentsProvider =
    FutureProvider<List<Department>>((final Ref ref) => ref.watch(departmentServiceProvider).listDepartments());
