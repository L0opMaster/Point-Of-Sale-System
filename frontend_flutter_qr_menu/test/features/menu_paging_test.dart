import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_qr_menu/core/models/category.dart';
import 'package:frontend_flutter_qr_menu/core/models/product.dart';
import 'package:frontend_flutter_qr_menu/core/models/table_info.dart';
import 'package:frontend_flutter_qr_menu/core/providers/catalog_events_provider.dart';
import 'package:frontend_flutter_qr_menu/core/providers/catalog_provider.dart';
import 'package:frontend_flutter_qr_menu/core/providers/services_providers.dart';
import 'package:frontend_flutter_qr_menu/core/providers/table_session_provider.dart';
import 'package:frontend_flutter_qr_menu/core/services/api_service.dart';
import 'package:frontend_flutter_qr_menu/core/services/qr_menu_api.dart';
import 'package:frontend_flutter_qr_menu/features/menu/screens/menu_screen.dart';
import 'package:frontend_flutter_qr_menu/l10n/generated/app_localizations.dart';

/// Covers the customer menu's paged product grid — the QR-menu counterpart
/// of `frontend-flutter-pos`'s `product_catalog_paging_test.dart`: a small
/// first page, more on scroll, server-side search/category, stale responses
/// discarded, and a silent refresh that keeps the scroll position.
const int _page = MenuProductsNotifier.pageSize;

Product _product(int i) => Product(
  id: i,
  // Odd ids are in category 1, even ids in category 2.
  categoryId: i.isEven ? 2 : 1,
  nameEn: 'Item ${i.toString().padLeft(3, '0')}',
  nameKm: '',
  description: null,
  imageUrl: null,
  price: 1000,
  modifierGroups: const [],
  trackInventory: false,
  availableSaleQty: null,
  outOfStock: false,
  lowStock: false,
);

typedef _Call = ({int? page, int? size, String? query, int? categoryId});

/// A menu of [count] products behind the same rules as the backend's
/// `/api/public/qr/products`: filtered by `q` (name, case-insensitive) and
/// category, then sliced by page/size (no page/size → everything).
class _FakeQrMenuApi extends QrMenuApi {
  _FakeQrMenuApi(int count)
    : products = [for (var i = 1; i <= count; i++) _product(i)],
      super(ApiService());

  List<Product> products;
  final List<_Call> calls = [];

  /// One gate per upcoming call, consumed in call order — each call waits
  /// for its own gate (to force which response arrives first).
  final List<Completer<void>> gates = [];
  Object? failNext;

  @override
  Future<List<Product>> getProducts({
    int? page,
    int? size,
    String? query,
    int? categoryId,
    String? tableToken,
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
          .where((p) => p.nameEn.toLowerCase().contains(query.toLowerCase()))
          .toList();
    }
    if (categoryId != null) {
      results = results.where((p) => p.categoryId == categoryId).toList();
    }
    if (page == null && size == null) return results;
    final pageSize = size ?? 20;
    final start = (page ?? 0) * pageSize;
    if (start >= results.length) return const [];
    return results.sublist(start, (start + pageSize).clamp(0, results.length));
  }
}

ProviderContainer _container(_FakeQrMenuApi api) {
  final container = ProviderContainer(
    overrides: [qrMenuApiProvider.overrideWithValue(api)],
  );
  addTearDown(container.dispose);
  return container;
}

MenuProductsNotifier _notifier(ProviderContainer c) =>
    c.read(menuProductsProvider.notifier);
MenuProductsState _state(ProviderContainer c) => c.read(menuProductsProvider);

/// Creates the provider (which starts the first load) and lets it finish.
Future<ProviderContainer> _loaded(_FakeQrMenuApi api) async {
  final container = _container(api);
  container.read(menuProductsProvider);
  await pumpEventQueue();
  return container;
}

class _FixedTableSessionNotifier extends TableSessionNotifier {
  _FixedTableSessionNotifier(TableSessionState initial)
    : super(QrMenuApi(ApiService())) {
    state = initial;
  }
}

/// See `menu_screen_overflow_test.dart`: replaces the provider's builder so
/// no real `/ws/catalog` connection is attempted.
class _NoopCatalogEventsNotifier extends CatalogEventsNotifier {
  _NoopCatalogEventsNotifier(super.ref);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('MenuProductsNotifier', () {
    test(
      'the first load asks for one page and offers more when it was full',
      () async {
        final api = _FakeQrMenuApi(60);
        final c = await _loaded(api);

        expect(api.calls, [
          (page: 0, size: _page, query: null, categoryId: null),
        ]);
        expect(_state(c).products.map((p) => p.id), [
          for (var i = 1; i <= _page; i++) i,
        ]);
        expect(_state(c).isLoading, isFalse);
        expect(_state(c).hasMore, isTrue);
        expect(_state(c).currentPage, 0);
      },
    );

    test('a menu smaller than a page ends there', () async {
      final api = _FakeQrMenuApi(10);
      final c = await _loaded(api);

      expect(_state(c).products, hasLength(10));
      expect(_state(c).hasMore, isFalse);

      await _notifier(c).loadMore();
      expect(api.calls, hasLength(1), reason: 'nothing more to ask for');
    });

    test('loadMore appends page after page until a short page', () async {
      final api = _FakeQrMenuApi(60);
      final c = await _loaded(api);

      await _notifier(c).loadMore();
      expect(_state(c).products, hasLength(2 * _page));
      expect(_state(c).currentPage, 1);
      expect(_state(c).hasMore, isTrue);

      await _notifier(c).loadMore();
      expect(_state(c).products, hasLength(60));
      expect(_state(c).currentPage, 2);
      expect(_state(c).hasMore, isFalse, reason: '12 < 24: the last page');

      await _notifier(c).loadMore();
      expect(api.calls.map((c) => c.page), [0, 1, 2]);
      // In order, no repeats.
      expect(_state(c).products.map((p) => p.id), [
        for (var i = 1; i <= 60; i++) i,
      ]);
    });

    test(
      'a last page that is exactly full is followed by one empty page',
      () async {
        final api = _FakeQrMenuApi(2 * _page);
        final c = await _loaded(api);

        await _notifier(c).loadMore();
        expect(_state(c).products, hasLength(2 * _page));
        expect(_state(c).hasMore, isTrue);

        await _notifier(c).loadMore();
        expect(_state(c).products, hasLength(2 * _page));
        expect(_state(c).hasMore, isFalse);
      },
    );

    test('loadMore is ignored while another page is already loading', () async {
      final api = _FakeQrMenuApi(100);
      final c = await _loaded(api);

      final gate = Completer<void>();
      api.gates.add(gate);
      final first = _notifier(c).loadMore();
      await pumpEventQueue();
      expect(_state(c).isLoadingMore, isTrue);

      await _notifier(c).loadMore(); // ignored
      expect(api.calls, hasLength(2));

      gate.complete();
      await first;
      expect(_state(c).products, hasLength(2 * _page));
      expect(_state(c).isLoadingMore, isFalse);
    });

    test(
      'a page repeating a product already shown does not duplicate it',
      () async {
        final api = _FakeQrMenuApi(60);
        final c = await _loaded(api);

        // A product was removed meanwhile, so page 1 now starts one earlier.
        api.products = api.products.sublist(1);
        await _notifier(c).loadMore();

        final ids = _state(c).products.map((p) => p.id).toList();
        expect(ids.toSet(), hasLength(ids.length));
      },
    );

    test('picking a category reloads from page 0 with that category', () async {
      final api = _FakeQrMenuApi(100);
      final c = await _loaded(api);
      await _notifier(c).loadMore();

      c.read(selectedCategoryIdProvider.notifier).state = 2;
      await pumpEventQueue();

      expect(api.calls.last, (
        page: 0,
        size: _page,
        query: null,
        categoryId: 2,
      ));
      expect(_state(c).products, hasLength(_page));
      expect(_state(c).products.every((p) => p.categoryId == 2), isTrue);
      expect(_state(c).currentPage, 0);

      // Paging carries on inside that category.
      await _notifier(c).loadMore();
      expect(api.calls.last, (
        page: 1,
        size: _page,
        query: null,
        categoryId: 2,
      ));
      expect(_state(c).products.every((p) => p.categoryId == 2), isTrue);
    });

    test(
      'search is applied once typing pauses — one request, not one per key',
      () async {
        final api = _FakeQrMenuApi(100);
        final c = await _loaded(api);

        final search = c.read(menuSearchQueryProvider.notifier);
        search.state = 'i';
        search.state = 'it';
        search.state = 'item 05';
        await pumpEventQueue();
        expect(api.calls, hasLength(1), reason: 'still debouncing');

        await Future<void>.delayed(const Duration(milliseconds: 400));
        await pumpEventQueue();

        expect(api.calls, hasLength(2));
        expect(api.calls.last, (
          page: 0,
          size: _page,
          query: 'item 05',
          categoryId: null,
        ));
        expect(_state(c).products.map((p) => p.id), [
          for (var i = 50; i <= 59; i++) i,
        ]);
      },
    );

    test('search text and category are combined', () async {
      final api = _FakeQrMenuApi(100);
      final c = await _loaded(api);

      c.read(selectedCategoryIdProvider.notifier).state = 1;
      await pumpEventQueue();
      c.read(menuSearchQueryProvider.notifier).state = 'item 01';
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await pumpEventQueue();

      expect(api.calls.last, (
        page: 0,
        size: _page,
        query: 'item 01',
        categoryId: 1,
      ));
      expect(_state(c).products.map((p) => p.id), [11, 13, 15, 17, 19]);
    });

    test(
      'a change that leaves the trimmed search as it was does not reload',
      () async {
        final api = _FakeQrMenuApi(100);
        final c = await _loaded(api);

        c.read(menuSearchQueryProvider.notifier).state = '  ';
        await Future<void>.delayed(const Duration(milliseconds: 400));
        await pumpEventQueue();

        expect(api.calls, hasLength(1));
      },
    );

    test('a slow response for a superseded filter is discarded', () async {
      final api = _FakeQrMenuApi(100);
      final firstLoadGate = Completer<void>();
      api.gates.add(firstLoadGate); // the initial (unfiltered) load
      final c = _container(api);
      c.read(menuProductsProvider);
      await pumpEventQueue();

      // The customer taps a category while that first load is still running.
      c.read(selectedCategoryIdProvider.notifier).state = 2;
      await pumpEventQueue();
      expect(_state(c).products.every((p) => p.categoryId == 2), isTrue);

      // Now the old, unfiltered response arrives — it must not win.
      firstLoadGate.complete();
      await pumpEventQueue();

      expect(_state(c).products.every((p) => p.categoryId == 2), isTrue);
      expect(_state(c).isLoading, isFalse);
    });

    test(
      'a loadMore answered after the list was replaced is discarded',
      () async {
        final api = _FakeQrMenuApi(100);
        final c = await _loaded(api);

        final gate = Completer<void>();
        api.gates.add(gate);
        final staleLoadMore = _notifier(c).loadMore();
        await pumpEventQueue();

        c.read(selectedCategoryIdProvider.notifier).state = 2;
        await pumpEventQueue();
        gate.complete();
        await staleLoadMore;
        await pumpEventQueue();

        expect(_state(c).products, hasLength(_page));
        expect(_state(c).products.every((p) => p.categoryId == 2), isTrue);
        expect(
          _state(c).isLoadingMore,
          isFalse,
          reason: 'the discarded loadMore must not leave the flag stuck',
        );
      },
    );

    test(
      'a failed first load reports the error and drops the old results',
      () async {
        final api = _FakeQrMenuApi(100);
        final c = await _loaded(api);

        api.failNext = Exception('boom');
        c.read(selectedCategoryIdProvider.notifier).state = 2;
        await pumpEventQueue();

        expect(_state(c).error, isNotNull);
        expect(_state(c).isLoading, isFalse);
        expect(
          _state(c).products,
          isEmpty,
          reason: 'the old results belong to another category',
        );
      },
    );

    test(
      'a failed loadMore keeps the list, and scrolling again retries',
      () async {
        final api = _FakeQrMenuApi(100);
        final c = await _loaded(api);

        api.failNext = Exception('boom');
        await _notifier(c).loadMore();
        expect(_state(c).products, hasLength(_page));
        expect(_state(c).isLoadingMore, isFalse);
        expect(_state(c).error, isNull);
        expect(_state(c).hasMore, isTrue);

        await _notifier(c).loadMore();
        expect(_state(c).products, hasLength(2 * _page));
        expect(_state(c).currentPage, 1);
      },
    );

    group('refresh', () {
      test(
        're-fetches everything loaded so far in one silent request',
        () async {
          final api = _FakeQrMenuApi(100);
          final c = await _loaded(api);
          await _notifier(c).loadMore();

          api.products = [
            for (final p in api.products)
              p.id == 3
                  ? Product(
                      id: 3,
                      categoryId: 1,
                      nameEn: 'Renamed',
                      nameKm: '',
                      description: null,
                      imageUrl: null,
                      price: 9,
                      modifierGroups: const [],
                      trackInventory: false,
                      availableSaleQty: null,
                      outOfStock: false,
                      lowStock: false,
                    )
                  : p,
          ];
          final seen = <MenuProductsState>[];
          c.listen(menuProductsProvider, (_, next) => seen.add(next));

          await _notifier(c).refresh();

          expect(api.calls.last, (
            page: 0,
            size: 2 * _page,
            query: null,
            categoryId: null,
          ));
          expect(_state(c).products, hasLength(2 * _page));
          expect(
            _state(c).products.firstWhere((p) => p.id == 3).nameEn,
            'Renamed',
          );
          expect(_state(c).currentPage, 1);
          expect(_state(c).hasMore, isTrue);
          expect(
            seen.any((s) => s.isLoading),
            isFalse,
            reason: 'no spinner: it would drop the scroll position',
          );
        },
      );

      test('loadMore carries on from the page the refresh reached', () async {
        final api = _FakeQrMenuApi(100);
        final c = await _loaded(api);
        await _notifier(c).loadMore();
        await _notifier(c).refresh();

        await _notifier(c).loadMore();

        expect(api.calls.last, (
          page: 2,
          size: _page,
          query: null,
          categoryId: null,
        ));
        expect(_state(c).products, hasLength(3 * _page));
      });

      test('keeps the applied search and category', () async {
        final api = _FakeQrMenuApi(100);
        final c = await _loaded(api);
        c.read(selectedCategoryIdProvider.notifier).state = 2;
        await pumpEventQueue();

        await _notifier(c).refresh();

        expect(api.calls.last, (
          page: 0,
          size: _page,
          query: null,
          categoryId: 2,
        ));
      });

      test('a failing refresh leaves what is on screen alone', () async {
        final api = _FakeQrMenuApi(100);
        final c = await _loaded(api);

        api.failNext = Exception('boom');
        await _notifier(c).refresh();

        expect(_state(c).products, hasLength(_page));
        expect(_state(c).error, isNull);
        expect(_state(c).isLoading, isFalse);
      });

      test(
        'taking over a first load that was still running finishes it',
        () async {
          final api = _FakeQrMenuApi(100);
          final gate = Completer<void>();
          api.gates.add(gate); // the initial load hangs
          final c = _container(api);
          c.read(menuProductsProvider);
          await pumpEventQueue();
          expect(_state(c).isLoading, isTrue);

          // The live feed connects and asks for a refresh meanwhile.
          await _notifier(c).refresh();
          expect(_state(c).isLoading, isFalse);
          expect(_state(c).products, hasLength(_page));

          gate.complete(); // the superseded load answers late: ignored
          await pumpEventQueue();
          expect(_state(c).products, hasLength(_page));
        },
      );

      test('a failure while taking over a first load is surfaced', () async {
        final api = _FakeQrMenuApi(100);
        final gate = Completer<void>();
        api.gates.add(gate);
        final c = _container(api);
        c.read(menuProductsProvider);
        await pumpEventQueue();

        api.failNext = Exception('boom');
        await _notifier(c).refresh();

        expect(_state(c).isLoading, isFalse);
        expect(_state(c).error, isNotNull);
      });
    });
  });

  group('MenuScreen', () {
    const tableInfo = TableInfo(
      tableId: 15,
      tableNumber: 'T05',
      displayName: 'Table 5',
      section: 'First Floor',
      status: 'AVAILABLE',
      canOrder: true,
      businessName: 'KAKASHI',
      logoUrl: null,
      currencyCode: 'KHR',
      currencySymbol: '៛',
    );

    Future<ProviderContainer> pumpScreen(
      WidgetTester tester,
      _FakeQrMenuApi api, {
      Size size = const Size(400, 800),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer(
        overrides: [
          tableSessionProvider.overrideWith(
            (ref) => _FixedTableSessionNotifier(
              const TableSessionState(
                status: TableSessionStatus.ready,
                token: 'test-token',
                info: tableInfo,
              ),
            ),
          ),
          categoriesProvider.overrideWith(
            (ref) async => const <Category>[
              Category(id: 1, nameEn: 'Drinks', nameKm: 'ភេសជ្ជៈ'),
            ],
          ),
          qrMenuApiProvider.overrideWithValue(api),
          catalogEventsProvider.overrideWith(
            (ref) => _NoopCatalogEventsNotifier(ref),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            supportedLocales: const [Locale('en'), Locale('km')],
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: const MenuScreen(token: 'test-token'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      return container;
    }

    testWidgets(
      'shows the first page, and scrolling near the bottom loads more',
      (tester) async {
        final api = _FakeQrMenuApi(30);
        await pumpScreen(tester, api);

        expect(api.calls, hasLength(1));
        expect(find.text('Item 001'), findsOneWidget);
        // Item 30 is on the second page.
        expect(find.text('Item 030'), findsNothing);

        // Scroll to the end of the first page — within 200px of the bottom.
        await tester.scrollUntilVisible(
          find.text('Item 024'),
          400,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pump();
        await tester.pump();

        expect(
          api.calls,
          hasLength(2),
          reason: 'scrolling near the bottom asked for page 1',
        );
        expect(api.calls.last.page, 1);

        await tester.scrollUntilVisible(
          find.text('Item 030'),
          400,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pump();
        expect(find.text('Item 030'), findsOneWidget);
        // That was the last (short) page: no more requests, no spinner tile.
        expect(api.calls, hasLength(2));
        expect(find.byType(CircularProgressIndicator), findsNothing);
      },
    );

    testWidgets('a first page that does not fill the screen keeps loading', (
      tester,
    ) async {
      final api = _FakeQrMenuApi(60);
      // 8 columns x 3 rows = 24 tiles: far less than a 3000px-tall viewport.
      await pumpScreen(tester, api, size: const Size(1600, 3000));
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(
        api.calls.map((c) => c.page),
        [0, 1, 2],
        reason: 'no scrolling possible, so it must ask on its own',
      );
      expect(find.text('Item 060'), findsOneWidget);
    });

    testWidgets('searching asks the server, and shows what comes back', (
      tester,
    ) async {
      final api = _FakeQrMenuApi(100);
      await pumpScreen(tester, api);

      await tester.enterText(find.byType(TextField), 'item 099');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.pump();

      expect(api.calls.last.query, 'item 099');
      expect(find.text('Item 099'), findsOneWidget);
      expect(find.text('Item 001'), findsNothing);
    });

    testWidgets('a search with no match says so; an empty menu says that', (
      tester,
    ) async {
      final api = _FakeQrMenuApi(30);
      await pumpScreen(tester, api);

      await tester.enterText(find.byType(TextField), 'no-such-item');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.pump();

      expect(find.text('No items match your search.'), findsOneWidget);
      expect(find.text('The menu is empty right now.'), findsNothing);
    });

    testWidgets('an empty menu says the menu is empty', (tester) async {
      final api = _FakeQrMenuApi(0);
      await pumpScreen(tester, api);

      expect(find.text('The menu is empty right now.'), findsOneWidget);
    });

    testWidgets(
      'a catalog refresh keeps the scroll position and loaded pages',
      (tester) async {
        final api = _FakeQrMenuApi(100);
        final container = await pumpScreen(tester, api);

        await tester.scrollUntilVisible(
          find.text('Item 024'),
          400,
          scrollable: find.byType(Scrollable).last,
        );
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
        api.gates.add(gate);
        final refreshing = _notifier(container).refresh();
        await tester.pump();
        expect(
          find.text('Item 024'),
          findsOneWidget,
          reason: 'the grid stays on screen while the refresh is in flight',
        );
        expect(offset(), before);

        gate.complete();
        await refreshing;
        await tester.pump();

        expect(_state(container).products, hasLength(2 * _page));
        expect(offset(), before, reason: 'no spinner swap, no jump to the top');
        expect(find.text('Item 024'), findsOneWidget);
      },
    );
  });
}
