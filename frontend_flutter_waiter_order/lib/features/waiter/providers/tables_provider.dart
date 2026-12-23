import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../models/waiter_table.dart';
import '../services/table_service.dart';

class TablesNotifier extends StateNotifier<AsyncValue<List<WaiterTable>>> {
  TablesNotifier(this._ref) : super(const AsyncValue.loading()) {
    _ref.listen<bool>(isAuthenticatedProvider, (final prev, final isAuth) {
      if (prev == true && !isAuth) {
        state = const AsyncValue.data(<WaiterTable>[]);
      } else if (prev == false && isAuth) {
        unawaited(load());
      }
    });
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
