import 'dart:math';

import '../models/product_models.dart';
import '../../../core/services/api_service.dart';

const String _skuAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
final Random _generatorRandom = Random.secure();

String _randomSkuSuffix(int length) => List.generate(
  length,
  (_) => _skuAlphabet[_generatorRandom.nextInt(_skuAlphabet.length)],
).join();

/// 12 random digits + the standard EAN-13 check digit — same algorithm as
/// the backend's `ProductService.randomEan13` (Java), used here only as a
/// demo-mode fallback with no server to check real uniqueness against.
String _randomEan13() {
  final digits = List.generate(
    12,
    (_) => _generatorRandom.nextInt(10).toString(),
  );
  var sum = 0;
  for (var i = 0; i < 12; i++) {
    final digit = int.parse(digits[i]);
    sum += (i % 2 == 0) ? digit : digit * 3;
  }
  final checkDigit = (10 - (sum % 10)) % 10;
  return '${digits.join()}$checkDigit';
}

/// Abstract service for product operations in POS.
/// Extend this class to provide concrete implementations.
///
/// Consider returning a Result/Either type for error handling.
abstract class ProductService {
  Future<List<Product>> getProducts({
    String? query,
    int? categoryId,
    int page = 0,
    int size = 100,
  });

  /// One page of the whole POS catalog (the sale screen's "All" tab), for
  /// the product grid's load-a-little-then-more-on-scroll behaviour. A page
  /// shorter than [size] means the end of the catalog.
  ///
  /// [getProducts] with no query/category returns the WHOLE catalog in one
  /// call and ignores `page`/`size` — the inventory PDF and the modifier
  /// assignment picker depend on that — so paging is a separate method
  /// instead of a change to it. This default slices that whole catalog
  /// client-side (right for demo mode and test fakes); [ApiProductService]
  /// overrides it to ask the backend for just the page.
  Future<List<Product>> getCatalogPage({int page = 0, int size = 24}) async {
    final all = await getProducts(page: 0, size: 1000000);
    final start = page * size;
    if (start >= all.length) return const [];
    return all.sublist(start, min(start + size, all.length));
  }

  Future<List<Category>> getCategories();

  /// Looks up a product through the existing product-search flow, then requires
  /// an exact barcode match.
  ///
  /// The default implementation also lets demo/local product services support
  /// barcode scanning without adding a separate cart API.
  Future<Product?> findByBarcode(String barcode) async {
    final String normalizedBarcode = barcode.trim().toLowerCase();
    if (normalizedBarcode.isEmpty) {
      return null;
    }

    final List<Product> matches = await getProducts(
      query: normalizedBarcode,
      page: 0,
      size: 50,
    );

    for (final Product product in matches) {
      if (product.barcode.trim().toLowerCase() == normalizedBarcode) {
        return product;
      }
    }

    return null;
  }

  Future<List<Product>> getPopularProducts({int limit = 10});

  Future<List<Product>> getLowStockProducts();

  /// A fresh, unused SKU — see item_management_screen.dart's "Generate"
  /// button next to the SKU field. Default implementation (used by any
  /// non-API service, e.g. demo mode) has no backend to check real
  /// uniqueness against, so it's just a random value; [ApiProductService]
  /// overrides this to call the backend, which verifies uniqueness against
  /// the actual DB before returning (see `ProductService.generateSku`,
  /// backend — sku is a genuine UNIQUE column there).
  Future<String> generateSku() async => 'SKU-${_randomSkuSuffix(6)}';

  /// A fresh, unused EAN-13 barcode — same reasoning as [generateSku].
  Future<String> generateBarcode() async => _randomEan13();

  /// Creates a new product and returns the created entity (with id).
  Future<Product> createProduct(Product product);

  /// Updates an existing product; returns the updated entity.
  Future<Product> updateProduct(Product product);

  /// Sets the cost of an EXISTING product (`PUT /api/products/{id}/cost`): the only way to change it, because a normal save
  /// never writes the cost (receipts own it). A reason is required and is kept in the audit log. Returns the updated product.
  Future<Product> adjustCost(int id, double newCost, String reason) =>
      throw UnsupportedError('adjustCost is not supported by this ProductService');

  /// Deletes the product identified by [id].
  Future<void> deleteProduct(int id);
}

/// Concrete implementation of ProductService using API calls.
/// Matches backend Kaknnea REST API.
class ApiProductService extends ProductService {
  final ApiService _api;

  ApiProductService(this._api);

  @override
  Future<List<Product>> getProducts({
    String? query,
    int? categoryId,
    int page = 0,
    int size = 100,
  }) async {
    // For POS, use the dedicated pos-catalog endpoint (returns flat list)
    // which is optimized for the POS screen (no pagination wrapper).
    if (query == null && categoryId == null) {
      final resp = await _api.get<List<dynamic>>('/api/products/pos-catalog');
      return resp
          .cast<Map<String, dynamic>>()
          .map((e) => Product.fromJson(e))
          .toList();
    }

    // For filtered searches, use the paginated search endpoint.
    final params = <String, dynamic>{};
    if (query != null && query.isNotEmpty) params['q'] = query;
    if (categoryId != null) params['categoryId'] = categoryId;
    params['page'] = page;
    params['size'] = size;

    final resp = await _api.get<Map<String, dynamic>>(
      '/api/products',
      queryParameters: params,
    );
    final items = (resp['content'] as List<dynamic>?) ?? [];
    return items
        .map((e) => Product.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<List<Product>> getCatalogPage({int page = 0, int size = 24}) async {
    // Same endpoint (and active + sellable, by-name result) as the unpaged
    // call above; with page/size the backend returns just that slice.
    final resp = await _api.get<List<dynamic>>(
      '/api/products/pos-catalog',
      queryParameters: {'page': page, 'size': size},
    );
    return resp
        .cast<Map<String, dynamic>>()
        .map((e) => Product.fromJson(e))
        .toList();
  }

  @override
  Future<List<Category>> getCategories() async {
    final resp = await _api.get<List<dynamic>>('/api/categories');
    return resp
        .cast<Map<String, dynamic>>()
        .map((e) => Category.fromJson(e))
        .toList();
  }

  @override
  Future<List<Product>> getPopularProducts({int limit = 10}) async {
    final resp = await _api.get<List<dynamic>>('/api/products/pos-catalog');
    final all = resp
        .cast<Map<String, dynamic>>()
        .map((e) => Product.fromJson(e))
        .toList();
    return all.take(limit).toList();
  }

  @override
  Future<List<Product>> getLowStockProducts() async {
    final resp = await _api.get<List<dynamic>>('/api/products/pos-catalog');
    return resp
        .cast<Map<String, dynamic>>()
        .map((e) => Product.fromJson(e))
        .where(
          (p) =>
              p.lowStock ||
              (p.trackInventory && p.stock <= p.lowStockThreshold),
        )
        .toList();
  }

  @override
  Future<String> generateSku() async {
    final resp = await _api.get<Map<String, dynamic>>(
      '/api/products/generate-sku',
    );
    return resp['sku'] as String;
  }

  @override
  Future<String> generateBarcode() async {
    final resp = await _api.get<Map<String, dynamic>>(
      '/api/products/generate-barcode',
    );
    return resp['barcode'] as String;
  }

  @override
  Future<Product> createProduct(Product product) async {
    final resp = await _api.post<Map<String, dynamic>>(
      '/api/products',
      data: product.toJson(),
    );
    return Product.fromJson(resp);
  }

  @override
  Future<Product> updateProduct(Product product) async {
    final resp = await _api.put<Map<String, dynamic>>(
      '/api/products/${product.id}',
      data: product.toJson(),
    );
    return Product.fromJson(resp);
  }

  @override
  Future<Product> adjustCost(int id, double newCost, String reason) async {
    final resp = await _api.put<Map<String, dynamic>>(
      '/api/products/$id/cost',
      data: {'newCost': newCost, 'reason': reason},
    );
    return Product.fromJson(resp);
  }

  @override
  Future<void> deleteProduct(int id) async {
    await _api.delete<void>('/api/products/$id');
  }
}

// Provider moved to demo_product_service.dart
