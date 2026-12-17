import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/store_context_provider.dart';
import '../../../core/services/api_service.dart';
import '../models/product_models.dart';
import '../services/category_service.dart';
import '../services/product_service.dart';
import '../services/demo_product_service.dart';

/// A notifier that holds an asynchronous list of available product
/// categories.  Separating this from [productsProvider] keeps the code
/// easier to test and also makes it simple to refresh or cache categories
/// independently if the UX grows more sophisticated.
///
/// This is the ONE shared, cached category list the whole POS reads — the
/// sale screen's category filter tabs (`pos_screen.dart`) and every
/// category picker watch it. That is exactly why the write methods below
/// ([createCategory]/[updateCategory]) must go through this notifier rather
/// than straight to [CategoryService]: a screen that called the service
/// directly refreshed only its own local list, leaving this cached state
/// stale for every other watcher until an app restart or a manual refresh —
/// which is what made a newly created category "not fetch immediately" on
/// the sale screen.
final categoriesProvider =
    StateNotifierProvider<CategoryNotifier, AsyncValue<List<Category>>>((ref) {
  final service = ref.watch(productServiceProvider);
  final categoryService = ref.watch(categoryServiceProvider);
  final notifier = CategoryNotifier(service, categoryService);
  // A different store (the owner's switcher, or the device moved to another register): read the list again, no restart.
  ref.listen<int?>(activeStoreIdProvider, (previous, next) {
    if (previous != null && next != null && previous != next) notifier.loadCategories();
  });
  return notifier;
});

class CategoryNotifier extends StateNotifier<AsyncValue<List<Category>>> {
  final ProductService _service;

  /// Used only by [createCategory]/[updateCategory] — [loadCategories]
  /// deliberately keeps reading through [ProductService] (unchanged from
  /// before this class had write support), since other screens already
  /// depend on that read path.
  final CategoryService _categoryService;

  CategoryNotifier(this._service, [CategoryService? categoryService])
      : _categoryService = categoryService ?? CategoryService(apiService),
        super(const AsyncValue.loading()) {
    loadCategories();
  }

  Future<void> loadCategories() async {
    try {
      state = const AsyncValue.loading();
      final list = await _service.getCategories();
      state = AsyncValue.data(List.of(list));
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  /// Creates a category, then reloads the shared list so every watcher —
  /// including the sale screen's filter tabs — sees it immediately, with no
  /// manual refresh. Rethrows on failure so the calling form can surface the
  /// error and stay open.
  Future<void> createCategory(Map<String, dynamic> data) async {
    await _categoryService.create(data);
    await loadCategories();
  }

  /// Updates a category (rename, re-colour, active/inactive toggle), then
  /// reloads the shared list. Rethrows on failure — see [createCategory].
  Future<void> updateCategory(int id, Map<String, dynamic> data) async {
    await _categoryService.update(id, data);
    await loadCategories();
  }
}
