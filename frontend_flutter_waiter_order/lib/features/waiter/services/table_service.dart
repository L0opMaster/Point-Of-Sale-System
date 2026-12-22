import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../models/waiter_table.dart';

/// `GET /api/tables/active` — returns only active tables for the current store.
class TableService {
  TableService(this._apiService);
  final ApiService _apiService;

  Future<List<WaiterTable>> listTables() async {
    final dynamic data = await _apiService.get<dynamic>('/api/tables/active');
    final List<dynamic> rows;
    if (data is List) {
      rows = data;
    } else if (data is Map<String, dynamic>) {
      rows = (data['content'] as List<dynamic>?) ?? const <dynamic>[];
    } else {
      rows = const <dynamic>[];
    }
    return rows
        .map((final t) => WaiterTable.fromJson(t as Map<String, dynamic>))
        .toList();
  }
}

final Provider<TableService> tableServiceProvider = Provider<TableService>(
    (final Ref ref) => TableService(ref.watch(apiServiceProvider)));
