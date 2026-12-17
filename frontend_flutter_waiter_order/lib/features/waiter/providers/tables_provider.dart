import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/waiter_table.dart';
import '../services/table_service.dart';

class TablesNotifier extends StateNotifier<AsyncValue<List<WaiterTable>>> {
  TablesNotifier(this._ref) : super(const AsyncValue.loading()) {
    load();
  }

  final Ref _ref;

  Future<void> load() async {
    state = const AsyncValue.loading();
    try {
      final tables = await _ref.read(tableServiceProvider).listTables();
      state = AsyncValue.data(tables);
    } catch (error, stackTrace) {
      state = AsyncValue.error(error, stackTrace);
    }
  }
}

final StateNotifierProvider<TablesNotifier, AsyncValue<List<WaiterTable>>>
    tablesProvider =
    StateNotifierProvider<TablesNotifier, AsyncValue<List<WaiterTable>>>(
        (final Ref ref) => TablesNotifier(ref));
