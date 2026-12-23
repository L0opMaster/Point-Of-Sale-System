import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/category.dart';
import '../models/product.dart';
import 'cart_provider.dart';
import 'services_providers.dart';
import 'table_session_provider.dart';

/// Categories of the table being ordered for: the table's token is sent so
/// the server knows which branch the menu is for, and they reload if the
/// token changes. A handful of chips, so no paging. Refetched on a live
/// `CATALOG_UPDATED` event (see `catalog_events_provider.dart`). Products are
/// paged separately: see [menuProductsProvider].
final categoriesProvider = FutureProvider<List<Category>>((ref) {
  final tableToken = ref.watch(tableSessionProvider.select((s) => s.token));
  return ref
      .watch(qrMenuApiProvider)
      .getCategories(tableToken: tableToken);
});

/// Free-text search query typed into the menu search field. Applied on the
/// server once typing pauses — see [MenuProductsNotifier.onSearchChanged].
final menuSearchQueryProvider = StateProvider<String>((ref) => '');

/// Currently selected category chip; `null` means "All".
final selectedCategoryIdProvider = StateProvider<int?>((ref) => null);

/// Paged menu state for `menu_screen.dart`'s grid — same shape as
/// `frontend-flutter-pos`'s `ProductState`.
class MenuProductsState {
  const MenuProductsState({
    this.products = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.currentPage = 0,
    this.error,
  });

  final List<Product> products;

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

  MenuProductsState copyWith({
    List<Product>? products,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasMore,
    int? currentPage,
    Object? error,
    bool clearError = false,
  }) => MenuProductsState(
    products: products ?? this.products,
    isLoading: isLoading ?? this.isLoading,
    isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    hasMore: hasMore ?? this.hasMore,
    currentPage: currentPage ?? this.currentPage,
    error: clearError ? null : (error ?? this.error),
  );
}

/// Loads the menu a page at a time — a small first page so it appears fast
/// on a phone's mobile connection, then more as the customer scrolls near
/// the bottom — the way `frontend-flutter-pos`'s `ProductNotifier` does for
/// the sale grid. Search text and the category chip are applied on the
/// server (see `QrMenuApi.getProducts`), so paging keeps working while
/// filtered.
class MenuProductsNotifier extends StateNotifier<MenuProductsState> {
  MenuProductsNotifier(
    this._ref, {
    Duration searchDebounce = const Duration(milliseconds: 300),
  }) : _searchDebounce = searchDebounce,
       super(const MenuProductsState(isLoading: true)) {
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

  Future<List<Product>> _fetch({required int page, required int size}) => _ref
      .read(qrMenuApiProvider)
      .getProducts(
        page: page,
        size: size,
        query: _query.isEmpty ? null : _query,
        categoryId: _categoryId,
        tableToken: _ref.read(tableSessionProvider).token,
      );

  /// Whether another page may follow a fetch that asked for [requested]
  /// products and got [returned]: exactly [requested] means a full page, so
  /// there may be more; fewer means that was the last page.
  bool _moreAfter(int returned, int requested) => returned == requested;

  /// Called when the search text changes: applies it once typing pauses.
  void onSearchChanged() {
    _searchTimer?.cancel();
    if (_ref.read(menuSearchQueryProvider).trim() == _query) return;
    _searchTimer = Timer(_searchDebounce, load);
  }

  /// Loads page 0 of the current search + category, replacing what is shown.
  Future<void> load() async {
    _searchTimer?.cancel();
    final requestId = ++_requestId;
    _query = _ref.read(menuSearchQueryProvider).trim();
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
      state = MenuProductsState(
        products: List.of(list),
        hasMore: _moreAfter(list.length, pageSize),
      );
    } catch (error) {
      if (requestId != _requestId) return;
      // Drop the previous results: they belong to a different search/category.
      state = MenuProductsState(hasMore: false, error: error);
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
      final existingIds = state.products.map((p) => p.id).toSet();
      state = state.copyWith(
        products: [
          ...state.products,
          ...list.where((p) => !existingIds.contains(p.id)),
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

  /// Re-fetches what is on screen after the menu changed elsewhere (a
  /// product or modifier edit, or the live feed reconnecting), without
  /// undoing the customer's scrolling: everything loaded so far comes back
  /// in ONE request (rounded up to whole pages, capped at
  /// [_maxRefreshSize]), and silently — no `isLoading`, which would swap the
  /// grid for a spinner and drop the scroll position.
  /// [MenuProductsState.currentPage] is set to the last page covered so
  /// [loadMore] carries on from the right offset.
  Future<void> refresh() async {
    // A load (the first one, or a search/category change) may still be in
    // flight — the live feed connects right after the menu's own first
    // load. Bumping the id below discards that load's answer, so THIS
    // request has to finish the job: it fetches the same thing, and must
    // clear `isLoading`, or the grid stays on its spinner.
    final finishesALoad = state.isLoading;
    final requestId = ++_requestId;
    final pagesLoaded = max(1, (state.products.length / pageSize).ceil());
    final size = min(pagesLoaded * pageSize, _maxRefreshSize);

    try {
      final list = await _fetch(page: 0, size: size);
      if (requestId != _requestId) return;
      state = MenuProductsState(
        products: List.of(list),
        hasMore: _moreAfter(list.length, size),
        currentPage: size ~/ pageSize - 1,
      );
      _ref.read(cartProvider.notifier).reconcileProducts(state.products);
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

final menuProductsProvider =
    StateNotifierProvider<MenuProductsNotifier, MenuProductsState>((ref) {
      final notifier = MenuProductsNotifier(ref);
      ref
        ..listen<String>(
          menuSearchQueryProvider,
          (_, _) => notifier.onSearchChanged(),
        )
        ..listen<int?>(
          selectedCategoryIdProvider,
          (_, _) => unawaited(notifier.load()),
        )
        ..listen<String?>(
          tableSessionProvider.select((s) => s.token),
          (_, _) {
            ref.read(selectedCategoryIdProvider.notifier).state = null;
            ref.read(menuSearchQueryProvider.notifier).state = '';
            unawaited(notifier.load());
          },
        );
      return notifier;
    });
