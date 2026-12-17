import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/inventory/screens/inventory_hub_screen.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/product_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/order_notifications_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/product_provider.dart';
import 'package:frontend_flutter_pos/features/pos/screens/pos_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/demo_product_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/product_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/waiting_number_service.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/product_grid.dart';

import 'test_l10n_helper.dart';

const int _page = ProductNotifier.gridPageSize;

Product _product(int i) => Product.sample().copyWith(
      id: i,
      nameEn: 'Item ${i.toString().padLeft(3, '0')}',
      nameKm: 'Item ${i.toString().padLeft(3, '0')}',
      sku: 'SKU-$i',
      barcode: 'BC-$i',
    );

/// A catalog of [count] products behind the same rules as the real backend:
/// the unpaged unfiltered call is the WHOLE catalog (page/size ignored);
/// `getCatalogPage` and filtered searches honour page/size.
class _CatalogService extends ProductService {
  _CatalogService(int count, {this.ignorePaging = false})
      : products = [for (var i = 1; i <= count; i++) _product(i)];

  List<Product> products;

  /// Behave like a backend that predates paging: `pos-catalog` ignores
  /// page/size and always answers with everything.
  final bool ignorePaging;

  final List<String> calls = [];
  Object? failNext;

  /// When set, the next `getCatalogPage` waits for it (to interleave requests).
  Completer<void>? holdNextCatalogPage;

  /// One gate per upcoming `getCatalogPage` call, consumed in call order —
  /// each call waits for its own gate (to force which response arrives first).
  final List<Completer<void>> gates = [];

  /// If this is the gate a call was waiting on, that call throws when released.
  Completer<void>? failGate;

  @override
  Future<List<Product>> getProducts({
    String? query,
    int? categoryId,
    int page = 0,
    int size = 100,
  }) async {
    final filtered = query != null && query.isNotEmpty || categoryId != null;
    calls.add(filtered
        ? 'getProducts(q=$query, cat=$categoryId, page=$page, size=$size)'
        : 'getProducts()');
    var results = [...products];
    if (query != null && query.isNotEmpty) {
      results = results
          .where((p) => p.nameEn.toLowerCase().contains(query.toLowerCase()))
          .toList();
    }
    if (categoryId != null) {
      results = results.where((p) => p.categoryId == categoryId).toList();
    }
    if (!filtered) return results; // whole catalog, page/size ignored
    final start = page * size;
    if (start >= results.length) return const [];
    return results.sublist(
        start, (start + size).clamp(0, results.length).toInt());
  }

  @override
  Future<List<Product>> getCatalogPage({int page = 0, int size = 24}) async {
    calls.add('getCatalogPage(page=$page, size=$size)');
    final hold = holdNextCatalogPage;
    if (hold != null) {
      holdNextCatalogPage = null;
      await hold.future;
    }
    if (gates.isNotEmpty) {
      final gate = gates.removeAt(0);
      await gate.future;
      if (identical(gate, failGate)) throw Exception('refresh failed');
    }
    final error = failNext;
    if (error != null) {
      failNext = null;
      throw error;
    }
    if (ignorePaging) return [...products];
    final start = page * size;
    if (start >= products.length) return const [];
    return products.sublist(
        start, (start + size).clamp(0, products.length).toInt());
  }

  @override
  Future<List<Category>> getCategories() async => [];
  @override
  Future<List<Product>> getPopularProducts({int limit = 10}) async => [];
  @override
  Future<List<Product>> getLowStockProducts() async => [];
  @override
  Future<Product> createProduct(Product product) async => product;
  @override
  Future<Product> updateProduct(Product product) async => product;
  @override
  Future<void> deleteProduct(int id) async {}
}

ProviderContainer _container(_CatalogService service) {
  final container = ProviderContainer(overrides: [
    productServiceProvider.overrideWithValue(service),
  ]);
  addTearDown(container.dispose);
  return container;
}

ProductNotifier _notifier(ProviderContainer c) =>
    c.read(productsProvider.notifier);
ProductState _state(ProviderContainer c) => c.read(productsProvider);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('paged loading (the sale screen grid)', () {
    test('the first load is ONE small page of $_page — not the whole catalog',
        () async {
      final service = _CatalogService(100);
      final c = _container(service);

      await _notifier(c).loadProducts(paged: true);

      expect(service.calls, ['getCatalogPage(page=0, size=$_page)']);
      expect(_state(c).products, hasLength(_page));
      expect(_state(c).hasMore, isTrue);
      expect(_state(c).isLoading, isFalse);
    });

    test(
        'a catalog with fewer items than a page loads once and stops — no '
        'spinner, no further requests', () async {
      final service = _CatalogService(10);
      final c = _container(service);

      await _notifier(c).loadProducts(paged: true);
      expect(_state(c).products, hasLength(10));
      expect(_state(c).hasMore, isFalse);

      await _notifier(c).loadMore();
      await _notifier(c).loadMore();

      expect(service.calls, ['getCatalogPage(page=0, size=$_page)'],
          reason: 'loadMore() must not hit the server when there is no more');
    });

    test('scrolling loads the next pages, in order, until a SHORT page ends it',
        () async {
      final service = _CatalogService(60); // 24 + 24 + 12
      final c = _container(service);
      final notifier = _notifier(c);

      await notifier.loadProducts(paged: true);
      await notifier.loadMore();
      expect(_state(c).products, hasLength(48));
      expect(_state(c).hasMore, isTrue);

      await notifier.loadMore(); // the 12-item last page
      expect(_state(c).products, hasLength(60));
      expect(_state(c).hasMore, isFalse, reason: '12 < 24: the last page');
      expect(_state(c).products.map((p) => p.id),
          [for (var i = 1; i <= 60; i++) i],
          reason: 'catalog order, nothing skipped or repeated');

      await notifier.loadMore();
      expect(service.calls, [
        'getCatalogPage(page=0, size=$_page)',
        'getCatalogPage(page=1, size=$_page)',
        'getCatalogPage(page=2, size=$_page)',
      ]);
    });

    test(
        'a catalog that is an exact multiple of a page needs one empty '
        'request to know it is over — and then stops', () async {
      final service = _CatalogService(_page * 2);
      final c = _container(service);
      final notifier = _notifier(c);

      await notifier.loadProducts(paged: true);
      await notifier.loadMore();
      expect(_state(c).hasMore, isTrue,
          reason: 'a full page might be followed by more');

      await notifier.loadMore(); // empty
      expect(_state(c).products, hasLength(_page * 2));
      expect(_state(c).hasMore, isFalse);
    });

    test(
        'a page that overlaps the previous one (catalog changed while '
        'scrolling) never shows a product twice', () async {
      final service = _CatalogService(60);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadProducts(paged: true);

      // Something was deleted from the front: page 1 now starts one item earlier.
      service.products = service.products.sublist(1);
      await notifier.loadMore();

      final ids = _state(c).products.map((p) => p.id).toList();
      expect(ids.toSet(), hasLength(ids.length));
    });

    test(
        'a backend that predates paging (ignores page/size and returns '
        'everything) is treated as complete — no endless refetching', () async {
      final service = _CatalogService(100, ignorePaging: true);
      final c = _container(service);
      final notifier = _notifier(c);

      await notifier.loadProducts(paged: true);
      expect(_state(c).products, hasLength(100));
      expect(_state(c).hasMore, isFalse);

      await notifier.loadMore();
      expect(service.calls, hasLength(1));
    });

    test('a search is paged too, through the search endpoint', () async {
      final service = _CatalogService(100);
      final c = _container(service);
      final notifier = _notifier(c);

      await notifier.searchProducts('item', paged: true);
      expect(service.calls,
          ['getProducts(q=item, cat=null, page=0, size=$_page)']);
      expect(_state(c).products, hasLength(_page));
      expect(_state(c).hasMore, isTrue);

      await notifier.loadMore();
      expect(service.calls.last,
          'getProducts(q=item, cat=null, page=1, size=$_page)');
      expect(_state(c).products, hasLength(_page * 2));
    });

    test('a failed page leaves the list intact and can simply be retried',
        () async {
      final service = _CatalogService(100);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadProducts(paged: true);

      service.failNext = Exception('network down');
      await notifier.loadMore();
      expect(_state(c).products, hasLength(_page));
      expect(_state(c).isLoadingMore, isFalse, reason: 'not stuck loading');
      expect(_state(c).hasMore, isTrue);
      expect(_state(c).currentPage, 0,
          reason: 'the failed page is not skipped');

      await notifier.loadMore(); // retry
      expect(_state(c).products, hasLength(_page * 2));
      expect(service.calls.last, 'getCatalogPage(page=1, size=$_page)');
    });

    test(
        'changing the search while a page is still in flight neither '
        'corrupts the list nor leaves loading stuck on (so the grid can '
        'load again)', () async {
      final service = _CatalogService(100);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadProducts(paged: true);

      // The cashier scrolls (page 1 is requested but slow) ...
      final gate = Completer<void>();
      service.holdNextCatalogPage = gate;
      final slowPage = notifier.loadMore();
      expect(_state(c).isLoadingMore, isTrue);

      // ... and types a search before it arrives.
      await notifier.searchProducts('Item 05', paged: true); // Item 050..059
      gate.complete();
      await slowPage;

      expect(_state(c).products.map((p) => p.nameEn),
          everyElement(startsWith('Item 05')),
          reason: 'the stale page must not be appended to the search results');
      expect(_state(c).isLoadingMore, isFalse,
          reason: 'a stale response must not leave the flag stuck on');
    });
  });

  group('refresh() on the paged grid', () {
    test(
        're-fetches everything scrolled so far in ONE silent request, so a '
        'catalog event does not undo the scrolling', () async {
      final service = _CatalogService(100);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadProducts(paged: true);
      await notifier.loadMore();
      await notifier.loadMore();
      expect(_state(c).products, hasLength(_page * 3));

      // Someone renames a product on another device; the app is told.
      service.products = [
        for (final p in service.products)
          p.id == 5 ? p.copyWith(nameEn: 'Renamed') : p,
      ];
      final history = <ProductState>[];
      c.listen(productsProvider, (_, next) => history.add(next));
      service.calls.clear();

      await notifier.refresh();

      expect(service.calls, ['getCatalogPage(page=0, size=${_page * 3})']);
      expect(_state(c).products, hasLength(_page * 3),
          reason: 'still showing all 72 — the list did not collapse to a page');
      expect(_state(c).products[4].nameEn, 'Renamed');
      expect(history.any((s) => s.isLoading), isFalse,
          reason:
              'isLoading would swap the grid for a skeleton and lose the scroll position');

      // ... and scrolling carries on from the right place.
      expect(_state(c).hasMore, isTrue);
      await notifier.loadMore();
      expect(service.calls.last, 'getCatalogPage(page=3, size=$_page)');
      expect(_state(c).products.map((p) => p.id),
          [for (var i = 1; i <= _page * 4; i++) i]);
    });

    test('with only the first page loaded it re-fetches just that page',
        () async {
      final service = _CatalogService(100);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadProducts(paged: true);
      service.calls.clear();

      await notifier.refresh();

      expect(service.calls, ['getCatalogPage(page=0, size=$_page)']);
    });

    test('when the catalog shrank, hasMore follows the new size', () async {
      final service = _CatalogService(100);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadProducts(paged: true);
      await notifier.loadMore(); // 48 loaded

      service.products = service.products.sublist(0, 30); // now only 30 exist
      await notifier.refresh();

      expect(_state(c).products, hasLength(30));
      expect(_state(c).hasMore, isFalse);
    });

    test(
        'a very long scroll is refreshed in one capped request, then '
        'scrolling continues after it', () async {
      final service = _CatalogService(2000);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadProducts(paged: true);
      for (var i = 0; i < 20; i++) {
        await notifier.loadMore(); // 21 pages = 504 products
      }
      expect(_state(c).products, hasLength(21 * _page));
      service.calls.clear();

      await notifier.refresh();

      expect(service.calls, ['getCatalogPage(page=0, size=480)'],
          reason: 'stays under the backend\'s 500-item page cap');
      expect(_state(c).products, hasLength(480));
      expect(_state(c).hasMore, isTrue);
      await notifier.loadMore();
      expect(service.calls.last, 'getCatalogPage(page=20, size=$_page)');
      expect(_state(c).products.last.id, 504);
    });

    test('a failed refresh keeps what is on screen', () async {
      final service = _CatalogService(100);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadProducts(paged: true);
      await notifier.loadMore();

      service.failNext = Exception('offline');
      await notifier.refresh();

      expect(_state(c).products, hasLength(_page * 2));
      expect(_state(c).error, isNull);
      expect(_state(c).isLoadingMore, isFalse);
    });
  });

  group('a catalog refresh that lands while the first load is still in flight',
      () {
    // At startup the register loads its grid AND the live socket connecting
    // triggers refresh() — two requests, the second superseding the first.
    // The grid used to be left on its loading skeleton for good.
    for (final refreshFirst in [false, true]) {
      test('the grid finishes loading ('
          '${refreshFirst ? "refresh answers first" : "load answers first"})',
          () async {
        final service = _CatalogService(100);
        final c = _container(service);
        final notifier = _notifier(c);

        final loadGate = Completer<void>();
        final refreshGate = Completer<void>();
        service.gates.addAll([loadGate, refreshGate]);

        final load = notifier.loadProducts(paged: true);
        final refresh = notifier.refresh();
        expect(_state(c).isLoading, isTrue);

        if (refreshFirst) {
          refreshGate.complete();
          loadGate.complete();
        } else {
          loadGate.complete();
          refreshGate.complete();
        }
        await Future.wait([load, refresh]);

        expect(_state(c).isLoading, isFalse,
            reason: 'stuck on the skeleton = products never appear');
        expect(_state(c).products, hasLength(_page));
        expect(_state(c).error, isNull);
        expect(_state(c).hasMore, isTrue);
      });
    }

    test('if that refresh FAILS, the load is not left spinning forever — the '
        'screen shows its error/retry state', () async {
      final service = _CatalogService(100);
      final c = _container(service);
      final notifier = _notifier(c);

      final loadGate = Completer<void>();
      final refreshGate = Completer<void>();
      service.gates.addAll([loadGate, refreshGate]);

      final load = notifier.loadProducts(paged: true);
      final refresh = notifier.refresh();
      service.failGate = refreshGate; // the refresh (2nd request) will throw
      loadGate.complete();
      refreshGate.complete();
      await Future.wait([load, refresh]);

      expect(_state(c).isLoading, isFalse);
      expect(_state(c).error, isNotNull);
    });
  });

  group('every other screen still gets what it always got', () {
    test(
        'a plain loadProducts() is the WHOLE catalog in one call, with '
        'nothing more to load (purchase orders, recipes, stock pickers…)',
        () async {
      final service = _CatalogService(100);
      final c = _container(service);
      final notifier = _notifier(c);

      await notifier.loadProducts();

      expect(service.calls, ['getProducts()']);
      expect(_state(c).products, hasLength(100));
      expect(_state(c).hasMore, isFalse);
      await notifier.loadMore();
      expect(service.calls, hasLength(1));
    });

    test('a plain filtered load keeps its own (bigger) page size', () async {
      final service = _CatalogService(200);
      final c = _container(service);

      await _notifier(c).loadProducts(query: 'item');

      expect(service.calls, ['getProducts(q=item, cat=null, page=0, size=48)']);
      expect(_state(c).hasMore, isTrue);
    });

    test('refresh() after a plain load reloads the whole catalog like before',
        () async {
      final service = _CatalogService(100);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadProducts();
      service.calls.clear();

      await notifier.refresh();

      expect(service.calls, ['getProducts()']);
      expect(_state(c).products, hasLength(100));
    });
  });

  group('ProductService.getCatalogPage', () {
    test('the default slices the whole catalog (demo mode, fakes)', () async {
      final service = _CatalogService(60);
      // Use the base-class default, not the fake's override.
      final base = _DefaultPagingService(service.products);

      expect((await base.getCatalogPage(page: 0, size: 24)).map((p) => p.id),
          [for (var i = 1; i <= 24; i++) i]);
      expect((await base.getCatalogPage(page: 2, size: 24)).map((p) => p.id),
          [for (var i = 49; i <= 60; i++) i]);
      expect(await base.getCatalogPage(page: 3, size: 24), isEmpty);
    });

    test('the API service asks pos-catalog for just that page', () async {
      final api = _RecordingApi();
      final service = ApiProductService(api);

      final page = await service.getCatalogPage(page: 3, size: 24);

      expect(api.paths, ['/api/products/pos-catalog']);
      expect(api.queries.single, {'page': 3, 'size': 24});
      expect(page.map((p) => p.id), [1, 2]);
    });

    test(
        'the unpaged call is untouched — still no page/size, still the whole '
        'catalog (inventory PDF, modifier assignment)', () async {
      final api = _RecordingApi();
      final service = ApiProductService(api);

      await service.getProducts();

      expect(api.paths, ['/api/products/pos-catalog']);
      expect(api.queries.single, isNull);
    });
  });

  group('ProductGrid', () {
    testWidgets(
        'a first page too short to scroll keeps loading until the '
        'screen is full — no scroll event would ever ask otherwise',
        (tester) async {
      final harness = _GridHarness(initial: 4, pageSize: 4, total: 400);
      await harness.pump(tester);

      // Loaded page by page (4 → 8 → 12 …), stopping once the grid overflows
      // the screen — not draining the whole catalog.
      expect(harness.loadMoreCalls, greaterThan(1));
      expect(harness.count, lessThan(60));
      expect(harness.hasMore, isTrue);
      final scrollable =
          tester.state<ScrollableState>(find.byType(Scrollable).first);
      expect(scrollable.position.maxScrollExtent, greaterThan(200),
          reason: 'the grid now scrolls, so scrolling can ask for the rest');

      final callsWhenFull = harness.loadMoreCalls;
      await tester.pump(const Duration(milliseconds: 300));
      expect(harness.loadMoreCalls, callsWhenFull, reason: 'it stopped');
    });

    testWidgets('a short list with nothing more to load never asks',
        (tester) async {
      final harness = _GridHarness(initial: 4, pageSize: 4, total: 4);
      await harness.pump(tester);

      expect(harness.loadMoreCalls, 0);
    });

    testWidgets('a failing request is not retried in a tight loop',
        (tester) async {
      // Requests "fail": the list never grows, but loading flips on and off.
      final harness =
          _GridHarness(initial: 4, pageSize: 4, total: 400, failing: true);
      await harness.pump(tester);
      await tester.pump(const Duration(milliseconds: 500));

      expect(harness.loadMoreCalls, 1);
    });

    testWidgets(
        'a long list asks for more only when scrolled near the '
        'bottom', (tester) async {
      final harness = _GridHarness(initial: 60, pageSize: 4, total: 400);
      await harness.pump(tester);
      expect(harness.loadMoreCalls, 0,
          reason: 'top of a long list: nothing to load yet');

      await tester.fling(find.byType(GridView), const Offset(0, -6000), 6000);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(harness.loadMoreCalls, greaterThanOrEqualTo(1));
    });
  });

  group('screens that count the whole catalog', () {
    testWidgets(
        'the inventory summary loads the WHOLE catalog itself — it '
        'must not inherit the sale grid\'s first page', (tester) async {
      final service = _CatalogService(100);
      final container = _container(service);
      await tester.binding.setSurfaceSize(const Size(900, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // The sale grid was open first and left only its first page behind.
      await _notifier(container).loadProducts(paged: true);
      expect(_state(container).products, hasLength(_page));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: testLocalizationsDelegates,
            supportedLocales: testSupportedLocales,
            home: InventoryHubScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(_state(container).products, hasLength(100));
      expect(find.text('100'), findsWidgets, reason: 'the Total card');
    });
  });

  group('sale screen', () {
    testWidgets(
        'opens with the first $_page products, then loads the next '
        'page as the grid is scrolled to the bottom', (tester) async {
      final service = _CatalogService(100);
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            productServiceProvider.overrideWithValue(service),
            cartProvider.overrideWith(
              (ref) =>
                  CartNotifier(_FakeCartService(), WaitingNumberService(), ref),
            ),
            orderNotificationsProvider.overrideWith(
              (ref) => OrderNotificationsNotifier(ref,
                  eventsOverride: const Stream.empty()),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: testLocalizationsDelegates,
            supportedLocales: testSupportedLocales,
            home: PosScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final container =
          ProviderScope.containerOf(tester.element(find.byType(PosScreen)));
      expect(container.read(productsProvider).products, hasLength(_page));
      expect(service.calls.where((c) => c.startsWith('getCatalogPage')),
          ['getCatalogPage(page=0, size=$_page)']);

      // Scroll to the bottom → the next page arrives.
      await tester.fling(
          find.byType(GridView).first, const Offset(0, -6000), 6000);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      expect(service.calls, contains('getCatalogPage(page=1, size=$_page)'));
      expect(
          container.read(productsProvider).products.length, greaterThan(_page));
    });
  });
}

// ---------------------------------------------------------------------------

/// Only implements what the base-class `getCatalogPage` default needs.
class _DefaultPagingService extends ProductService {
  _DefaultPagingService(this._all);
  final List<Product> _all;

  @override
  Future<List<Product>> getProducts({
    String? query,
    int? categoryId,
    int page = 0,
    int size = 100,
  }) async =>
      [..._all];

  @override
  Future<List<Category>> getCategories() async => [];
  @override
  Future<List<Product>> getPopularProducts({int limit = 10}) async => [];
  @override
  Future<List<Product>> getLowStockProducts() async => [];
  @override
  Future<Product> createProduct(Product product) async => product;
  @override
  Future<Product> updateProduct(Product product) async => product;
  @override
  Future<void> deleteProduct(int id) async {}
}

class _RecordingApi extends ApiService {
  final List<String> paths = [];
  final List<Map<String, dynamic>?> queries = [];

  @override
  Future<T> get<T>(String path,
      {Map<String, dynamic>? queryParameters,
      T Function(Object? data)? fromJson}) async {
    paths.add(path);
    queries.add(queryParameters);
    return [
      _product(1).toJson(),
      _product(2).toJson(),
    ] as T;
  }
}

class _FakeCartService extends CartService {
  @override
  Future<void> clearCart() async {}
  @override
  Future<List<CartItem>> getCartItems() async => [];
  @override
  Future<void> removeCartItem(String id) async {}
  @override
  Future<void> saveCartItems(List<CartItem> items) async {}
}

/// A ProductGrid whose parent behaves like the sale screen: `onLoadMore`
/// appends the next page (synchronously here — the timing under test is the
/// grid's, not the network's) until [total] products exist.
class _GridHarness {
  _GridHarness({
    required int initial,
    required this.pageSize,
    required this.total,
    this.failing = false,
  }) : _products = [for (var i = 1; i <= initial; i++) _product(i)];

  final int pageSize;
  final int total;
  final bool failing;
  final List<Product> _products;
  int loadMoreCalls = 0;
  bool _loading = false;
  late void Function(void Function()) _setState;

  int get count => _products.length;
  bool get hasMore => _products.length < total;

  Future<void> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final container = ProviderContainer(overrides: [
      cartServiceProvider.overrideWithValue(_FakeCartService()),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                _setState = setState;
                return ProductGrid(
                  products: List.of(_products),
                  hasMore: hasMore,
                  isLoadingMore: _loading,
                  onLoadMore: _onLoadMore,
                );
              },
            ),
          ),
        ),
      ),
    );
    // Not pumpAndSettle: the "loading more" cell spins forever.
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  void _onLoadMore() {
    loadMoreCalls++;
    if (failing) {
      // Loading flips on then off with no new products — like a failed request.
      _setState(() => _loading = true);
      scheduleMicrotask(() => _setState(() => _loading = false));
      return;
    }
    _setState(() {
      final next = _products.length;
      for (var i = next + 1; i <= (next + pageSize).clamp(0, total); i++) {
        _products.add(_product(i));
      }
    });
  }
}
