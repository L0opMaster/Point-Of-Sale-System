import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../models/waiter_category.dart';

/// `GET /api/categories` — the same staff category list endpoint the POS
/// app uses. The server accepts `CATALOG_CATEGORIES_VIEW` or any till
/// permission (`POS_REGISTER_VIEW`, `POS_REGISTER_SELL`, `POS_REGISTER_PAY`,
/// `POS_REGISTER_PAY_LATER`); the waiter's staff account normally gets it
/// through `POS_REGISTER_VIEW`. The legacy `POS_SALE` is no longer accepted.
/// Returns a flat list, not paginated.
class CategoryService {
  CategoryService(this._apiService);
  final ApiService _apiService;

  Future<List<WaiterCategory>> listCategories() async {
    final data = await _apiService.get<List<dynamic>>('/api/categories');
    return data
        .cast<Map<String, dynamic>>()
        .where((final c) => c['active'] as bool? ?? true)
        .map(WaiterCategory.fromJson)
        .toList();
  }
}

final Provider<CategoryService> categoryServiceProvider =
    Provider<CategoryService>(
        (final Ref ref) => CategoryService(ref.watch(apiServiceProvider)));
