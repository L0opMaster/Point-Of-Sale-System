import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../models/waiter_product.dart';
import '../services/product_service.dart';
import 'categories_provider.dart';
import 'waiter_cart_provider.dart';

/// Paged product state for `product_selection_screen.dart`'s grid — same
/// shape as `frontend-flutter-pos`'s `ProductState`.
class WaiterProductsState {
  const WaiterProductsState({
    this.products = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.currentPage = 0,
    this.error,
  });

  final List<WaiterProduct> products;

  /// The first page of the current search/category is loading (the grid
  /// shows a spinner instead of the previous results).
  final bool isLoading;

  /// A further page is loading (the grid shows a spinner tile at its end).
  final bool isLoadingMore;

  /// Whether another page may follow [products].
  final bool hasMore;

  /// Zero-based index of the last page fetched.
  final int currentPage;

  /// Why the first page failed to load; null otherwise.
  final Object? error;

  WaiterProductsState copyWith({
    final List<WaiterProduct>? products,
    final bool? isLoading,
    final bool? isLoadingMore,
    final bool? hasMore,
    final int? currentPage,
    final Object? error,
    final bool clearError = false,
  }) =>
      WaiterProductsState(
        products: products ?? this.products,
        isLoading: isLoading ?? this.isLoading,
        isLoadingMore: isLoadingMore ?? this.isLoadingMore,
        hasMore: hasMore ?? this.hasMore,
        currentPage: currentPage ?? this.currentPage,
        error: clearError ? null : (error ?? this.error),
      );
}

/// Loads the order screen's products a page at a time — a small first page
/// so the grid appears fast, then more as the waiter scrolls near the
/// bottom — the way `frontend-flutter-pos`'s `ProductNotifier` does for the
/// sale grid. Search text and the category chip are applied on the server
/// (see `ProductService.listProducts`), so paging keeps working while
/// filtered.
class ProductsNotifier extends StateNotifier<WaiterProductsState> {
  ProductsNotifier(
    this._ref, {
    final Duration searchDebounce = const Duration(milliseconds: 300),
  })  : _searchDebounce = searchDebounce,
        super(const WaiterProductsState(isLoading: true)) {
    _ref.listen<bool>(isAuthenticatedProvider, (final prev, final isAuth) {
      if (prev == true && !isAuth) {
        _requestId++;
        state = const WaiterProductsState();
      } else if (prev == false && isAuth) {
        unawaited(load());
      }
    });
    load();
  }

  /// Products per page. 24 divides evenly into 2, 3, 4 and 6 columns (the
  /// grid's column count follows the screen width), so a page never ends on
  /// a ragged row.
  static const int pageSize = 24;

  /// Most a [refresh] re-fetches in one request when the grid has scrolled
  /// far — kept under the backend's 500-item page cap.
  static const int _maxRefreshSize = 20 * pageSize;

  final Ref _ref;
  final Duration _searchDebounce;
  Timer? _searchTimer;

  // The search/category the products currently on screen were loaded with.
  // loadMore and refresh keep using these rather than re-reading the
  // providers, so a search typed but not yet applied (still debouncing)
  // can't leak into a page of the previous results.
  String _query = '';
  int? _categoryId;

  // Bumped on every load()/refresh(). Each request captures it before its
  // network await and discards its response if it no longer matches —
  // otherwise a slow response for a superseded search/category (or a
  // loadMore for a list that has since been replaced) would land on top of
  // the newer one.
  int _requestId = 0;

  Future<List<WaiterProduct>> _fetch({
    required final int page,
    required final int size,
  }) =>
      _ref.read(productServiceProvider).listProducts(
            page: page,
            size: size,
            query: _query.isEmpty ? null : _query,
            categoryId: _categoryId,
            tableId: _ref.read(selectedTableIdProvider),
          );

  /// Whether another page may follow a fetch that asked for [requested]
  /// products and got [returned]: exactly [requested] means a full page, so
  /// there may be more; fewer means that was the last page.
  bool _moreAfter(final int returned, final int requested) =>
      returned == requested;

  /// Called when the search text changes: applies it once typing pauses.
  void onSearchChanged() {
    _searchTimer?.cancel();
    if (_ref.read(searchQueryProvider).trim() == _query) return;
    _searchTimer = Timer(_searchDebounce, load);
  }

  /// Loads page 0 of the current search + category, replacing what is shown.
  Future<void> load() async {
    _searchTimer?.cancel();
    final requestId = ++_requestId;
    _query = _ref.read(searchQueryProvider).trim();
    _categoryId = _ref.read(selectedCategoryIdProvider);

    state = state.copyWith(
      isLoading: true,
      // A loadMore still in flight is about to be discarded as stale (see
      // _requestId) — and that early return is the only thing that would
      // have cleared this flag.
      isLoadingMore: false,
      hasMore: true,
      currentPage: 0,
      clearError: true,
    );

    try {
      final list = await _fetch(page: 0, size: pageSize);
      if (requestId != _requestId) return;
      _ref.read(waiterCartProvider.notifier).reconcileProducts(list);
      state = WaiterProductsState(
        products: List.of(list),
        hasMore: _moreAfter(list.length, pageSize),
      );
    } catch (error) {
      if (requestId != _requestId) return;
      // Drop the previous results: they belong to a different search/category.
      state = WaiterProductsState(hasMore: false, error: error);
    }
  }

  /// Loads the next page and appends it. Called on scroll-to-bottom.
  Future<void> loadMore() async {
    if (state.isLoading || state.isLoadingMore || !state.hasMore) return;

    final requestId = _requestId;
    state = state.copyWith(isLoadingMore: true);
    final nextPage = state.currentPage + 1;

    try {
      final list = await _fetch(page: nextPage, size: pageSize);
      if (requestId != _requestId) return;
      final existingIds = state.products.map((final p) => p.id).toSet();
      state = state.copyWith(
        products: [
          ...state.products,
          ...list.where((final p) => !existingIds.contains(p.id)),
        ],
        isLoadingMore: false,
        hasMore: _moreAfter(list.length, pageSize),
        currentPage: nextPage,
      );
    } catch (_) {
      if (requestId != _requestId) return;
      // Keep what is shown; scrolling again retries.
      state = state.copyWith(isLoadingMore: false);
    }
  }

  /// Re-fetches what is on screen after the catalog changed elsewhere (a
  /// product or modifier edit, or the live feed reconnecting), without
  /// undoing the waiter's scrolling: everything loaded so far comes back in
  /// ONE request (rounded up to whole pages, capped at [_maxRefreshSize]),
  /// and silently — no `isLoading`, which would swap the grid for a spinner
  /// and drop the scroll position. [WaiterProductsState.currentPage] is set
  /// to the last page covered so [loadMore] carries on from the right offset.
  Future<void> refresh() async {
    // A load (the first one, or a search/category change) may still be in
    // flight — at startup the live feed connecting fires this right after the
    // grid's own first load. Bumping the id below discards that load's
    // answer, so THIS request has to finish the job: it fetches the same
    // thing, and must clear `isLoading`, or the grid stays on its spinner.
    final finishesALoad = state.isLoading;
    final requestId = ++_requestId;
    final pagesLoaded = max(1, (state.products.length / pageSize).ceil());
    final size = min(pagesLoaded * pageSize, _maxRefreshSize);

    try {
      final list = await _fetch(page: 0, size: size);
      if (requestId != _requestId) return;
      _ref.read(waiterCartProvider.notifier).reconcileProducts(list);
      state = WaiterProductsState(
        products: List.of(list),
        hasMore: _moreAfter(list.length, size),
        currentPage: size ~/ pageSize - 1,
      );
    } catch (error) {
      if (requestId != _requestId) return;
      // A silent refresh keeps what is on screen (the next catalog event
      // retries). But if it took over a load that was still spinning, that
      // load can no longer report — surface the failure instead of spinning
      // forever.
      state = state.copyWith(
        isLoading: false,
        isLoadingMore: false,
        error: finishesALoad ? error : null,
      );
    }
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    // Invalidates any request still in flight, so its answer can't set state
    // on a disposed notifier.
    _requestId++;
    super.dispose();
  }
}

final StateNotifierProvider<ProductsNotifier, WaiterProductsState>
    productsProvider =
    StateNotifierProvider<ProductsNotifier, WaiterProductsState>(
        (final Ref ref) {
  final notifier = ProductsNotifier(ref);
  ref
    ..listen<String>(
      searchQueryProvider,
      (final _, final _) => notifier.onSearchChanged(),
    )
    ..listen<int?>(
      selectedCategoryIdProvider,
      (final _, final _) => unawaited(notifier.load()),
    )
    ..listen<int?>(
      selectedTableIdProvider,
      (final _, final _) => unawaited(notifier.load()),
    );
  return notifier;
});

/// The table the waiter is ordering for. Sent with the catalog request so the stock shown is that table's store's.
final StateProvider<int?> selectedTableIdProvider =
    StateProvider<int?>((final Ref ref) => null);

/// Free-text product search on `product_selection_screen.dart`'s grid.
/// Applied on the server (English/Khmer name or description, see
/// `ProductService.listProducts`) once typing pauses — see
/// [ProductsNotifier.onSearchChanged] — and combined with
/// [selectedCategoryIdProvider] rather than replacing it: both filters
/// apply together.
final StateProvider<String> searchQueryProvider =
    StateProvider<String>((final Ref ref) => '');
