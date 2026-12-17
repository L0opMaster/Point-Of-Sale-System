import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_waiter_order/core/providers/currency_provider.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/models/waiter_category.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/models/waiter_product.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/models/waiter_table.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/providers/categories_provider.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/providers/products_provider.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/screens/product_selection_screen.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/services/category_service.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/services/product_service.dart';
import 'package:frontend_flutter_waiter_order/l10n/generated/app_localizations.dart';

/// Covers the order screen's paged product grid — the waiter counterpart of
/// `frontend-flutter-pos`'s `product_catalog_paging_test.dart`: a small first
/// page, more on scroll, server-side search/category, stale responses
/// discarded, and a silent refresh that keeps the scroll position.
const int _page = ProductsNotifier.pageSize;

WaiterProduct _product(final int i) => WaiterProduct(
      id: i,
      nameEn: 'Item ${i.toString().padLeft(3, '0')}',
      nameKm: null,
      price: 1,
      // Odd ids are in category 1, even ids in category 2.
      categoryId: i.isEven ? 2 : 1,
      categoryNameEn: null,
      categoryNameKm: null,
      modifierGroups: const [],
    );

typedef _Call = ({int page, int size, String? query, int? categoryId});

/// A catalog of [count] products behind the same rules as the backend's
/// `pos-catalog`: filtered by `q` (name, case-insensitive) and category,
/// then sliced by page/size.
class _FakeProductService implements ProductService {
  _FakeProductService(final int count)
      : products = [for (var i = 1; i <= count; i++) _product(i)];

  List<WaiterProduct> products;
  final List<_Call> calls = [];

  /// One gate per upcoming call, consumed in call order — each call waits
  /// for its own gate (to force which response arrives first).
  final List<Completer<void>> gates = [];
  Object? failNext;

  @override
  Future<List<WaiterProduct>> listProducts({
    final int page = 0,
    final int size = 24,
    final String? query,
    final int? categoryId,
    final int? tableId,
  }) async {
    calls.add((page: page, size: size, query: query, categoryId: categoryId));
    if (gates.isNotEmpty) await gates.removeAt(0).future;
    final error = failNext;
    if (error != null) {
      failNext = null;
      throw error;
    }
    var results = [...products];
    if (query != null && query.isNotEmpty) {
      results = results
          .where((final p) =>
              p.nameEn.toLowerCase().contains(query.toLowerCase()))
          .toList();
    }
    if (categoryId != null) {
      results = results.where((final p) => p.categoryId == categoryId).toList();
    }
    final start = page * size;
    if (start >= results.length) return const [];
    return results.sublist(start, (start + size).clamp(0, results.length));
  }
}

class _NoCategories implements CategoryService {
  @override
  Future<List<WaiterCategory>> listCategories() async => const [];
}

ProviderContainer _container(final _FakeProductService service) {
  final container = ProviderContainer(overrides: [
    productServiceProvider.overrideWithValue(service),
  ]);
  addTearDown(container.dispose);
  return container;
}

ProductsNotifier _notifier(final ProviderContainer c) =>
    c.read(productsProvider.notifier);
WaiterProductsState _state(final ProviderContainer c) =>
    c.read(productsProvider);

/// Creates the provider (which starts the first load) and lets it finish.
Future<ProviderContainer> _loaded(final _FakeProductService service) async {
  final container = _container(service);
  container.read(productsProvider);
  await pumpEventQueue();
  return container;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('ProductsNotifier', () {
    test('the first load asks for one page and offers more when it was full',
        () async {
      final service = _FakeProductService(60);
      final c = await _loaded(service);

      expect(service.calls,
          [(page: 0, size: _page, query: null, categoryId: null)]);
      expect(_state(c).products.map((final p) => p.id),
          [for (var i = 1; i <= _page; i++) i]);
      expect(_state(c).isLoading, isFalse);
      expect(_state(c).hasMore, isTrue);
      expect(_state(c).currentPage, 0);
    });

    test('a catalog smaller than a page ends there', () async {
      final service = _FakeProductService(10);
      final c = await _loaded(service);

      expect(_state(c).products, hasLength(10));
      expect(_state(c).hasMore, isFalse);

      await _notifier(c).loadMore();
      expect(service.calls, hasLength(1), reason: 'nothing more to ask for');
    });

    test('loadMore appends page after page until a short page', () async {
      final service = _FakeProductService(60);
      final c = await _loaded(service);

      await _notifier(c).loadMore();
      expect(_state(c).products, hasLength(2 * _page));
      expect(_state(c).currentPage, 1);
      expect(_state(c).hasMore, isTrue);

      await _notifier(c).loadMore();
      expect(_state(c).products, hasLength(60));
      expect(_state(c).currentPage, 2);
      expect(_state(c).hasMore, isFalse, reason: '12 < 24: the last page');

      await _notifier(c).loadMore();
      expect(service.calls.map((final c) => c.page), [0, 1, 2]);
      // In order, no repeats.
      expect(_state(c).products.map((final p) => p.id),
          [for (var i = 1; i <= 60; i++) i]);
    });

    test('a last page that is exactly full is followed by one empty page',
        () async {
      final service = _FakeProductService(2 * _page);
      final c = await _loaded(service);

      await _notifier(c).loadMore();
      expect(_state(c).products, hasLength(2 * _page));
      expect(_state(c).hasMore, isTrue, reason: 'a full page may have a next');

      await _notifier(c).loadMore();
      expect(_state(c).products, hasLength(2 * _page));
      expect(_state(c).hasMore, isFalse);
    });

    test('loadMore is ignored while another page is already loading', () async {
      final service = _FakeProductService(100);
      final c = await _loaded(service);

      final gate = Completer<void>();
      service.gates.add(gate);
      final first = _notifier(c).loadMore();
      await pumpEventQueue();
      expect(_state(c).isLoadingMore, isTrue);

      await _notifier(c).loadMore(); // ignored
      expect(service.calls, hasLength(2));

      gate.complete();
      await first;
      expect(_state(c).products, hasLength(2 * _page));
      expect(_state(c).isLoadingMore, isFalse);
    });

    test('a page repeating a product already shown does not duplicate it',
        () async {
      final service = _FakeProductService(60);
      final c = await _loaded(service);

      // A product was removed meanwhile, so page 1 now starts one earlier.
      service.products = service.products.sublist(1);
      await _notifier(c).loadMore();

      final ids = _state(c).products.map((final p) => p.id).toList();
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('picking a category reloads from page 0 with that category', () async {
      final service = _FakeProductService(100);
      final c = await _loaded(service);
      await _notifier(c).loadMore();

      c.read(selectedCategoryIdProvider.notifier).state = 2;
      await pumpEventQueue();

      expect(service.calls.last,
          (page: 0, size: _page, query: null, categoryId: 2));
      expect(_state(c).products, hasLength(_page));
      expect(_state(c).products.every((final p) => p.categoryId == 2), isTrue);
      expect(_state(c).currentPage, 0);

      // Paging carries on inside that category.
      await _notifier(c).loadMore();
      expect(service.calls.last,
          (page: 1, size: _page, query: null, categoryId: 2));
      expect(_state(c).products.every((final p) => p.categoryId == 2), isTrue);
    });

    test('search is applied once typing pauses — one request, not one per key',
        () async {
      final service = _FakeProductService(100);
      final c = await _loaded(service);

      final search = c.read(searchQueryProvider.notifier);
      search.state = 'i';
      search.state = 'it';
      search.state = 'item 05';
      await pumpEventQueue();
      expect(service.calls, hasLength(1), reason: 'still debouncing');

      await Future<void>.delayed(const Duration(milliseconds: 400));
      await pumpEventQueue();

      expect(service.calls, hasLength(2));
      expect(service.calls.last,
          (page: 0, size: _page, query: 'item 05', categoryId: null));
      expect(_state(c).products.map((final p) => p.nameEn),
          ['Item 050', 'Item 051', 'Item 052', 'Item 053', 'Item 054',
           'Item 055', 'Item 056', 'Item 057', 'Item 058', 'Item 059']);
    });

    test('search text and category are combined', () async {
      final service = _FakeProductService(100);
      final c = await _loaded(service);

      c.read(selectedCategoryIdProvider.notifier).state = 1;
      await pumpEventQueue();
      c.read(searchQueryProvider.notifier).state = 'item 01';
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await pumpEventQueue();

      expect(service.calls.last,
          (page: 0, size: _page, query: 'item 01', categoryId: 1));
      expect(_state(c).products.map((final p) => p.id),
          [11, 13, 15, 17, 19]);
    });

    test('a change that leaves the trimmed search as it was does not reload',
        () async {
      final service = _FakeProductService(100);
      final c = await _loaded(service);

      c.read(searchQueryProvider.notifier).state = '  ';
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await pumpEventQueue();

      expect(service.calls, hasLength(1));
    });

    test('a slow response for a superseded filter is discarded', () async {
      final service = _FakeProductService(100);
      final firstLoadGate = Completer<void>();
      service.gates.add(firstLoadGate); // the initial (unfiltered) load
      final c = _container(service);
      c.read(productsProvider);
      await pumpEventQueue();

      // The waiter taps a category while that first load is still running.
      c.read(selectedCategoryIdProvider.notifier).state = 2;
      await pumpEventQueue();
      expect(_state(c).products.every((final p) => p.categoryId == 2), isTrue);

      // Now the old, unfiltered response arrives — it must not win.
      firstLoadGate.complete();
      await pumpEventQueue();

      expect(_state(c).products.every((final p) => p.categoryId == 2), isTrue);
      expect(_state(c).isLoading, isFalse);
    });

    test('a loadMore answered after the list was replaced is discarded',
        () async {
      final service = _FakeProductService(100);
      final c = await _loaded(service);

      final gate = Completer<void>();
      service.gates.add(gate);
      final staleLoadMore = _notifier(c).loadMore();
      await pumpEventQueue();

      c.read(selectedCategoryIdProvider.notifier).state = 2;
      await pumpEventQueue();
      gate.complete();
      await staleLoadMore;
      await pumpEventQueue();

      expect(_state(c).products, hasLength(_page));
      expect(_state(c).products.every((final p) => p.categoryId == 2), isTrue);
      expect(_state(c).isLoadingMore, isFalse,
          reason: 'the discarded loadMore must not leave the flag stuck');
    });

    test('a failed first load reports the error and drops the old results',
        () async {
      final service = _FakeProductService(100);
      final c = await _loaded(service);

      service.failNext = Exception('boom');
      c.read(selectedCategoryIdProvider.notifier).state = 2;
      await pumpEventQueue();

      expect(_state(c).error, isNotNull);
      expect(_state(c).isLoading, isFalse);
      expect(_state(c).products, isEmpty,
          reason: 'the old results belong to another category');
    });

    test('a failed loadMore keeps the list, and scrolling again retries',
        () async {
      final service = _FakeProductService(100);
      final c = await _loaded(service);

      service.failNext = Exception('boom');
      await _notifier(c).loadMore();
      expect(_state(c).products, hasLength(_page));
      expect(_state(c).isLoadingMore, isFalse);
      expect(_state(c).error, isNull);
      expect(_state(c).hasMore, isTrue);

      await _notifier(c).loadMore();
      expect(_state(c).products, hasLength(2 * _page));
      expect(_state(c).currentPage, 1);
    });

    group('refresh', () {
      test('re-fetches everything loaded so far in one silent request',
          () async {
        final service = _FakeProductService(100);
        final c = await _loaded(service);
        await _notifier(c).loadMore();

        service.products = [
          for (final p in service.products)
            p.id == 3
                ? WaiterProduct(
                    id: 3,
                    nameEn: 'Renamed',
                    nameKm: null,
                    price: 9,
                    categoryId: 1,
                    categoryNameEn: null,
                    categoryNameKm: null,
                    modifierGroups: const [],
                  )
                : p,
        ];
        final seen = <WaiterProductsState>[];
        c.listen(productsProvider, (final _, final next) => seen.add(next));

        await _notifier(c).refresh();

        expect(service.calls.last,
            (page: 0, size: 2 * _page, query: null, categoryId: null));
        expect(_state(c).products, hasLength(2 * _page));
        expect(_state(c).products.firstWhere((final p) => p.id == 3).nameEn,
            'Renamed');
        expect(_state(c).currentPage, 1);
        expect(_state(c).hasMore, isTrue);
        expect(seen.any((final s) => s.isLoading), isFalse,
            reason: 'no spinner: it would drop the scroll position');
      });

      test('loadMore carries on from the page the refresh reached', () async {
        final service = _FakeProductService(100);
        final c = await _loaded(service);
        await _notifier(c).loadMore();
        await _notifier(c).refresh();

        await _notifier(c).loadMore();

        expect(service.calls.last,
            (page: 2, size: _page, query: null, categoryId: null));
        expect(_state(c).products, hasLength(3 * _page));
      });

      test('keeps the applied search and category', () async {
        final service = _FakeProductService(100);
        final c = await _loaded(service);
        c.read(selectedCategoryIdProvider.notifier).state = 2;
        await pumpEventQueue();

        await _notifier(c).refresh();

        expect(service.calls.last,
            (page: 0, size: _page, query: null, categoryId: 2));
      });

      test('a failing refresh leaves what is on screen alone', () async {
        final service = _FakeProductService(100);
        final c = await _loaded(service);

        service.failNext = Exception('boom');
        await _notifier(c).refresh();

        expect(_state(c).products, hasLength(_page));
        expect(_state(c).error, isNull);
        expect(_state(c).isLoading, isFalse);
      });

      test('taking over a first load that was still running finishes it',
          () async {
        final service = _FakeProductService(100);
        final gate = Completer<void>();
        service.gates.add(gate); // the initial load hangs
        final c = _container(service);
        c.read(productsProvider);
        await pumpEventQueue();
        expect(_state(c).isLoading, isTrue);

        // The live feed connects and asks for a refresh meanwhile.
        await _notifier(c).refresh();
        expect(_state(c).isLoading, isFalse);
        expect(_state(c).products, hasLength(_page));

        gate.complete(); // the superseded load answers late: ignored
        await pumpEventQueue();
        expect(_state(c).products, hasLength(_page));
      });

      test('a failure while taking over a first load is surfaced', () async {
        final service = _FakeProductService(100);
        final gate = Completer<void>();
        service.gates.add(gate);
        final c = _container(service);
        c.read(productsProvider);
        await pumpEventQueue();

        service.failNext = Exception('boom');
        await _notifier(c).refresh();

        expect(_state(c).isLoading, isFalse);
        expect(_state(c).error, isNotNull);
      });
    });
  });

  group('ProductSelectionScreen', () {
    const table = WaiterTable(
      id: 1,
      tableNumber: 'T1',
      displayName: null,
      status: 'AVAILABLE',
      section: null,
    );

    Future<ProviderContainer> pumpScreen(
      final WidgetTester tester,
      final _FakeProductService service, {
      final Size size = const Size(400, 800),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer(overrides: [
        productServiceProvider.overrideWithValue(service),
        categoryServiceProvider.overrideWithValue(_NoCategories()),
        currencyCodeProvider.overrideWith((final ref) async => 'USD'),
      ]);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('en'),
            supportedLocales: [Locale('en'), Locale('km')],
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: ProductSelectionScreen(table: table),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      return container;
    }

    testWidgets('shows the first page, and scrolling near the bottom loads more',
        (final tester) async {
      final service = _FakeProductService(30);
      await pumpScreen(tester, service);

      expect(service.calls, hasLength(1));
      expect(find.text('Item 001'), findsOneWidget);
      // 24 items overflow a 400x800 phone; item 30 is on the next page.
      expect(find.text('Item 030'), findsNothing);
      // Scroll to the end of the first page — within 200px of the bottom.
      await tester.scrollUntilVisible(find.text('Item 024'), 400,
          scrollable: find.byType(Scrollable).last);
      await tester.pump();
      await tester.pump();

      expect(service.calls, hasLength(2),
          reason: 'scrolling near the bottom asked for page 1');
      expect(service.calls.last.page, 1);

      await tester.scrollUntilVisible(find.text('Item 030'), 400,
          scrollable: find.byType(Scrollable).last);
      await tester.pump();
      expect(find.text('Item 030'), findsOneWidget);
      // That was the last (short) page: no more requests, no spinner tile.
      expect(service.calls, hasLength(2));
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('a first page that does not fill the screen keeps loading',
        (final tester) async {
      final service = _FakeProductService(60);
      // 8 columns x 3 rows = 24 tiles: far less than a 3000px-tall viewport.
      await pumpScreen(tester, service, size: const Size(1600, 3000));
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(service.calls.map((final c) => c.page), [0, 1, 2],
          reason: 'no scrolling possible, so it must ask on its own');
      expect(find.text('Item 060'), findsOneWidget);
    });

    testWidgets('searching asks the server, and shows what comes back',
        (final tester) async {
      final service = _FakeProductService(100);
      await pumpScreen(tester, service);

      await tester.enterText(find.byType(TextField), 'item 099');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.pump();

      expect(service.calls.last.query, 'item 099');
      expect(find.text('Item 099'), findsOneWidget);
      expect(find.text('Item 001'), findsNothing);
    });

    testWidgets('a catalog refresh keeps the scroll position and loaded pages',
        (final tester) async {
      final service = _FakeProductService(100);
      final container = await pumpScreen(tester, service);

      await tester.scrollUntilVisible(find.text('Item 024'), 400,
          scrollable: find.byType(Scrollable).last);
      await tester.pump();
      await tester.pump();
      expect(_state(container).products, hasLength(2 * _page));

      final scrollable = find.byType(Scrollable).last;
      double offset() =>
          tester.state<ScrollableState>(scrollable).position.pixels;
      final before = offset();
      expect(before, greaterThan(0));

      // A CATALOG_UPDATED event arrives, and its request is slow.
      final gate = Completer<void>();
      service.gates.add(gate);
      final refreshing = _notifier(container).refresh();
      await tester.pump();
      expect(find.text('Item 024'), findsOneWidget,
          reason: 'the grid stays on screen while the refresh is in flight');
      expect(offset(), before);

      gate.complete();
      await refreshing;
      await tester.pump();

      expect(_state(container).products, hasLength(2 * _page));
      expect(offset(), before, reason: 'no spinner swap, no jump to the top');
      expect(find.text('Item 024'), findsOneWidget);
    });

    testWidgets('shows the empty message when nothing matches',
        (final tester) async {
      final service = _FakeProductService(30);
      await pumpScreen(tester, service);

      await tester.enterText(find.byType(TextField), 'no-such-item');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.pump();

      expect(find.text('No products found'), findsOneWidget);
    });
  });
}
