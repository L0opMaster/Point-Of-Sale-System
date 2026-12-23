import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../models/waiter_category.dart';
import '../services/category_service.dart';

class CategoriesNotifier extends StateNotifier<AsyncValue<List<WaiterCategory>>> {
  CategoriesNotifier(this._ref) : super(const AsyncValue.loading()) {
    _ref.listen<bool>(isAuthenticatedProvider, (final prev, final isAuth) {
      if (prev == true && !isAuth) {
        state = const AsyncValue.data(<WaiterCategory>[]);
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
      final categories = await _ref.read(categoryServiceProvider).listCategories();
      state = AsyncValue.data(categories);
    } catch (error, stackTrace) {
      state = AsyncValue.error(error, stackTrace);
    }
  }
}

final StateNotifierProvider<CategoriesNotifier, AsyncValue<List<WaiterCategory>>>
    categoriesProvider = StateNotifierProvider<CategoriesNotifier,
        AsyncValue<List<WaiterCategory>>>((final Ref ref) => CategoriesNotifier(ref));

/// The currently-selected category filter on the product screen — `null`
/// means "All categories". Plain `StateProvider` since this is pure
/// client-side UI state, not server data.
final StateProvider<int?> selectedCategoryIdProvider =
    StateProvider<int?>((final Ref ref) => null);
