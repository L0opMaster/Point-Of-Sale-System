import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../models/waiter_table.dart';

/// `GET /api/tables` — same endpoint the POS app uses for table selection.
class TableService {
  TableService(this._apiService);
  final ApiService _apiService;

  Future<List<WaiterTable>> listTables() async {
    final data = await _apiService.get<Map<String, dynamic>>(
      '/api/tables',
      queryParameters: const {'size': 100},
    );
    return (data['content'] as List<dynamic>)
        .map((final t) => WaiterTable.fromJson(t as Map<String, dynamic>))
        .toList();
  }
}

final Provider<TableService> tableServiceProvider = Provider<TableService>(
    (final Ref ref) => TableService(ref.watch(apiServiceProvider)));
