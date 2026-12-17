import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/product_models.dart';
import '../services/product_service.dart';
import '../services/demo_product_service.dart';

/// Paginated product state with loading flags.
class ProductState {
  final List<Product> products;
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasMore;
  final int currentPage;
  final int totalCount;
  final String? error;

  /// Set when loading a LATER page failed: the pages already loaded stay, [hasMore] stays true so the user can retry,
  /// and nothing retries by itself. Cleared by the next successful page or a fresh load.
  final String? loadMoreError;

  const ProductState({
    this.products = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.currentPage = 0,
    this.totalCount = 0,
    this.error,
    this.loadMoreError,
  });

  ProductState copyWith({
    List<Product>? products,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasMore,
    int? currentPage,
    int? totalCount,
    String? error,
    String? loadMoreError,
    bool clearError = false,
    bool clearLoadMoreError = false,
  }) {
    return ProductState(
      products: products ?? this.products,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
      currentPage: currentPage ?? this.currentPage,
      totalCount: totalCount ?? this.totalCount,
      error: clearError ? null : (error ?? this.error),
      loadMoreError: clearLoadMoreError ? null : (loadMoreError ?? this.loadMoreError),
    );
  }
}

/// Provider exposing the product notifier.
final productsProvider = StateNotifierProvider<ProductNotifier, ProductState>((
  ref,
) {
  final service = ref.watch(productServiceProvider);
  return ProductNotifier(service);
});

/// Typed alias for the provider (sugar).
class ProductNotifier extends StateNotifier<ProductState> {
  final ProductService _service;

  /// Page size of the sale screen's product grid ([loadProducts] with
  /// `paged: true`): a small first page so the grid appears fast, then more
  /// as the cashier scrolls near the bottom. 24 divides evenly into 2, 3, 4
  /// and 6 columns, so a page never ends on a ragged row.
  static const int gridPageSize = 24;

  /// Page size for every other screen ([loadProducts] without `paged`):
  /// those want the whole matching set (they loop [loadMore] until
  /// [ProductState.hasMore] is false), so fewer, bigger requests suit them.
  static const int _bulkPageSize = 48;

  /// Most a paged [refresh] re-fetches in one request when the grid has
  /// scrolled far — kept under the backend's 500-item page cap.
  static const int _maxRefreshSize = 20 * gridPageSize;

  String? _currentQuery;
  int? _currentCategoryId;
  bool _paged = false;

  // Bumped on every loadProducts() call. loadProducts and loadMore capture
  // it before their network await and discard their result if it no longer
  // matches by the time the response comes back — otherwise overlapping
  // calls (e.g. one per keystroke while searching, with no debounce/
  // cancellation upstream) race on this shared state: a stale loadMore can
  // append pages onto a list a newer loadProducts already reset, and the
  // two keep leapfrogging hasMore/currentPage, so products never converges
  // and instead grows without bound across a session.
  int _requestId = 0;

  ProductNotifier(this._service) : super(const ProductState(isLoading: true));

  List<Product> get currentProducts => state.products;

  int get _pageSize => _paged ? gridPageSize : _bulkPageSize;

  /// One page of the current query/category. The unfiltered "All" view of a
  /// paged load asks the catalog endpoint for just that slice; filtered
  /// views (and every non-paged load) go through [ProductService.getProducts].
  Future<List<Product>> _fetch({required int page, required int size}) {
    if (_paged && _currentQuery == null && _currentCategoryId == null) {
      return _service.getCatalogPage(page: page, size: size);
    }
    return _service.getProducts(
      query: _currentQuery,
      categoryId: _currentCategoryId,
      page: page,
      size: size,
    );
  }

  /// Whether another page may follow a fetch that asked for [requested]
  /// products and got [returned].
  ///
  /// Only a paged request can have a next page. An unpaged unfiltered load
  /// already returned the ENTIRE catalog (ApiProductService hits the
  /// unpaginated /api/products/pos-catalog and ignores page/size), so
  /// comparing its length with the page size would keep hasMore true
  /// forever once the catalog outgrows it, and loadMore() would re-fetch
  /// the whole catalog in an endless loop.
  ///
  /// For a paged request: exactly [requested] means a full page, so there
  /// may be more; FEWER means that was the last page (this is how a
  /// catalog smaller than a page ends up with no more loading); MORE means
  /// the server ignored page/size — an older backend — and already sent
  /// everything, so there is nothing further to fetch either.
  bool _moreAfter(int returned, int requested) {
    final pagedRequest =
        _paged || _currentQuery != null || _currentCategoryId != null;
    return pagedRequest && returned == requested;
  }

  /// Initial load (page 0). Resets pagination.
  ///
  /// [paged] is for the sale screen's grid: load [gridPageSize] products
  /// now and the rest on demand through [loadMore]. Every other caller
  /// (purchase orders, recipes, stock pickers, item management, …) leaves
  /// it off and, unfiltered, gets the whole catalog in one call as before.
  Future<void> loadProducts({
    String? query,
    int? categoryId,
    bool paged = false,
  }) async {
    final requestId = ++_requestId;
    _currentQuery = query;
    _currentCategoryId = categoryId;
    _paged = paged;
    final size = _pageSize;

    state = state.copyWith(
      isLoading: true,
      clearError: true,
      clearLoadMoreError: true,
      currentPage: 0,
      hasMore: true,
      // A loadMore still in flight is about to be discarded as stale (see
      // _requestId) — and that early return is the only thing that would
      // have cleared this flag. Clear it here, or the grid could never
      // load another page after a search/filter change mid-scroll.
      isLoadingMore: false,
    );

    try {
      final list = await _fetch(page: 0, size: size);
      if (requestId != _requestId) return;
      state = state.copyWith(
        products: List.of(list),
        isLoading: false,
        hasMore: _moreAfter(list.length, size),
        currentPage: 0,
        totalCount: list.length,
      );
    } catch (e) {
      if (requestId != _requestId) return;
      // A first page that failed has no next page: leaving hasMore true made every caller that pages until hasMore is
      // false (Item Management) re-request forever.
      state = state.copyWith(isLoading: false, hasMore: false, error: e.toString());
    }
  }

  /// Loads the next page and appends products. Called on scroll-to-bottom.
  ///
  /// Returns false when the page could not be loaded (the failure is in [ProductState.loadMoreError]) or the request
  /// was superseded by a newer load, so a caller that pages in a loop must stop; true otherwise (also when there was
  /// nothing to do).
  Future<bool> loadMore() async {
    if (state.isLoadingMore || !state.hasMore) return true;

    final requestId = _requestId;
    state = state.copyWith(isLoadingMore: true);
    final nextPage = state.currentPage + 1;
    final size = _pageSize;

    try {
      final list = await _fetch(page: nextPage, size: size);
      if (requestId != _requestId) return false;
      final existingIds = state.products.map((p) => p.id).toSet();
      final updatedProducts = [
        ...state.products,
        ...list.where((p) => !existingIds.contains(p.id)),
      ];
      state = state.copyWith(
        products: updatedProducts,
        isLoadingMore: false,
        hasMore: _moreAfter(list.length, size),
        currentPage: nextPage,
        totalCount: updatedProducts.length,
        clearLoadMoreError: true,
      );
      return true;
    } catch (e) {
      if (requestId != _requestId) return false;
      state = state.copyWith(isLoadingMore: false, loadMoreError: e.toString());
      return false;
    }
  }

  /// Search helper. [paged]: see [loadProducts].
  Future<void> searchProducts(String query, {bool paged = false}) async {
    await loadProducts(query: query.isEmpty ? null : query, paged: paged);
  }

  /// Finds one exact barcode match without replacing the product grid state.
  ///
  /// This reuses the backend's existing GET /api/products?q=... search endpoint.
  Future<Product?> findByBarcode(String barcode) {
    return _service.findByBarcode(barcode);
  }

  /// Updates in-memory tracked stock counts immediately after an offline sale
  /// so the register grid and cart cap enforcement stay accurate without a
  /// network round-trip.
  void decrementLocalStock(Map<int, double> soldQtyByProduct) {
    if (soldQtyByProduct.isEmpty || state.products.isEmpty) return;
    final updated = state.products.map((p) {
      final sold = soldQtyByProduct[p.id];
      if (sold == null || sold <= 0 || !p.trackInventory) return p;
      final current = p.availableSaleQty ?? p.stock;
      final next = (current - sold).clamp(0.0, double.infinity);
      return p.copyWith(
        stock: next,
        availableSaleQty: next,
        outOfStock: next <= 0,
        lowStock: next > 0 && next <= p.lowStockThreshold,
      );
    }).toList();
    state = state.copyWith(products: updated);
  }

  /// Category filter helper. [paged]: see [loadProducts].
  Future<void> filterByCategory(int? categoryId, {bool paged = false}) async {
    await loadProducts(categoryId: categoryId, paged: paged);
  }

  /// Re-fetches the current products with the active search/filter, so cached
  /// products (e.g. their `modifierGroups`) pick up changes made elsewhere,
  /// such as assigning products to a modifier group.
  ///
  /// Fired by every `catalogUpdated` event and socket reconnect, so on the
  /// sale screen's paged grid it must not undo the cashier's scrolling: it
  /// re-fetches everything loaded so far in ONE request (rounded up to whole
  /// pages, capped at [_maxRefreshSize]) and does it silently — no
  /// `isLoading`, which would swap the grid for its skeleton and drop the
  /// scroll position. [ProductState.currentPage] is set to the last page
  /// covered so [loadMore] carries on from the right offset.
  Future<void> refresh() async {
    if (!_paged) {
      await loadProducts(query: _currentQuery, categoryId: _currentCategoryId);
      return;
    }

    // A load (the grid's first one, or a search/filter) may still be in
    // flight — at startup the socket connecting fires this right after the
    // grid's own first load. Bumping the id below discards that load's
    // answer, so THIS request has to finish the job: it fetches the same
    // thing (same query/category/mode), and must clear `isLoading`, or the
    // grid stays on its skeleton for good.
    final finishesALoad = state.isLoading;
    final requestId = ++_requestId;
    final pagesLoaded = max(1, (state.products.length / gridPageSize).ceil());
    final size = min(pagesLoaded * gridPageSize, _maxRefreshSize);
    try {
      final list = await _fetch(page: 0, size: size);
      if (requestId != _requestId) return;
      state = state.copyWith(
        products: List.of(list),
        isLoading: false,
        hasMore: _moreAfter(list.length, size),
        currentPage: size ~/ gridPageSize - 1,
        totalCount: list.length,
        // The bump above discarded any loadMore that was in flight.
        isLoadingMore: false,
      );
    } catch (e) {
      if (requestId != _requestId) return;
      // A silent refresh keeps what is on screen (the next catalog event
      // retries). But if it took over a load that was still spinning, that
      // load can no longer report — surface the failure so the screen shows
      // its error/retry state instead of loading forever.
      state = state.copyWith(
        isLoading: false,
        isLoadingMore: false,
        error: finishesALoad ? e.toString() : null,
      );
    }
  }

  /// Creates product and refreshes.
  Future<void> addProduct(Product product) async {
    try {
      await _service.createProduct(product);
      await loadProducts(
        query: _currentQuery,
        categoryId: _currentCategoryId,
        paged: _paged,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Updates product and refreshes.
  Future<void> updateProduct(Product product) async {
    try {
      await _service.updateProduct(product);
      await loadProducts(
        query: _currentQuery,
        categoryId: _currentCategoryId,
        paged: _paged,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Deletes product and refreshes.
  Future<void> deleteProduct(int id) async {
    try {
      await _service.deleteProduct(id);
      await loadProducts(
        query: _currentQuery,
        categoryId: _currentCategoryId,
        paged: _paged,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }
}
