import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/api_service.dart';
import '../models/waiter_product.dart';

/// `GET /api/products/pos-catalog` — the same staff catalog endpoint the POS
/// sale grid pages through. The server accepts `CATALOG_ITEMS_VIEW` or any
/// till permission (`POS_REGISTER_VIEW`, `POS_REGISTER_SELL`, ...); the
/// waiter's staff account normally gets it through `POS_REGISTER_VIEW`. The
/// legacy `POS_SALE` is no longer accepted. Not the unauthenticated
/// `/api/public/qr/products` — that's for anonymous customers; this app is
/// an authenticated staff app.
class ProductService {
  ProductService(this._apiService);
  final ApiService _apiService;

  /// One page of the active, sellable products — the filter the customer QR
  /// menu and the POS grid apply before showing something to order — sorted
  /// by name, optionally narrowed by [query] (English/Khmer name or
  /// description) and/or [categoryId]. The endpoint answers with a plain
  /// list, so a page shorter than [size] is how the caller knows it reached
  /// the end.
  Future<List<WaiterProduct>> listProducts({
    final int page = 0,
    final int size = 24,
    final String? query,
    final int? categoryId,
    final int? tableId,
  }) async {
    final data = await _apiService.get<List<dynamic>>(
      '/api/products/pos-catalog',
      queryParameters: <String, dynamic>{
        'page': page,
        'size': size,
        if (query != null && query.isNotEmpty) 'q': query,
        'categoryId': ?categoryId,
        // The table being ordered for: the server shows the stock of that table's store.
        'tableId': ?tableId,
      },
    );
    return data
        .cast<Map<String, dynamic>>()
        .map(WaiterProduct.fromJson)
        .toList();
  }
}

final Provider<ProductService> productServiceProvider = Provider<ProductService>(
    (final Ref ref) => ProductService(ref.watch(apiServiceProvider)));
