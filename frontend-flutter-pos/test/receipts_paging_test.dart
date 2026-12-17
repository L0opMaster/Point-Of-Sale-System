import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/providers/receipt_provider.dart';
import 'package:frontend_flutter_pos/features/pos/screens/receipts_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/sale_service.dart';

import 'test_l10n_helper.dart';

const int _page = 30; // ReceiptNotifier._pageSize, mirrored here.

SaleResponse _sale(int id) => SaleResponse(
      id: id,
      invoiceNumber: 'SR-${id.toString().padLeft(3, '0')}',
      status: 'PAID',
      grandTotal: 10,
      paidAmount: 10,
      customerName: 'Customer $id',
    );

/// Newest-first, like the real `/active-shift` endpoint: the sale created
/// LAST (highest id) is returned FIRST.
List<SaleResponse> _shift(int count) =>
    [for (var i = count; i >= 1; i--) _sale(i)];

/// Mirrors the real backend's active-shift paging contract: unpaged is the
/// WHOLE shift; paged honours page/size.
class _ShiftService extends SaleService {
  _ShiftService(int count, {this.ignorePaging = false})
      : sales = _shift(count),
        super(ApiService());

  List<SaleResponse> sales;
  final List<String> calls = [];
  Object? failNext;
  Completer<void>? holdNext;

  /// Behave like a backend that predates paging: /active-shift ignores
  /// page/size and always answers with the whole (status-filtered) shift.
  final bool ignorePaging;

  @override
  Future<List<SaleResponse>> getActiveShiftSales({
    String status = 'PAID',
    int? page,
    int? size,
  }) async {
    calls.add(page == null && size == null
        ? 'whole(status=$status)'
        : 'page($page, size=$size, status=$status)');
    final hold = holdNext;
    if (hold != null) {
      holdNext = null;
      await hold.future;
    }
    final error = failNext;
    if (error != null) {
      failNext = null;
      throw error;
    }
    final matching = sales.where((s) => s.status == status).toList();
    if ((page == null && size == null) || ignorePaging) return matching;
    final start = page! * size!;
    if (start >= matching.length) return const [];
    return matching.sublist(start, (start + size).clamp(0, matching.length));
  }

  @override
  Future<List<SaleResponse>> listSales({String? query, String? status, DateTime? dateFrom, DateTime? dateTo}) async {
    calls.add(dateFrom != null
        ? 'listSales(dateFrom=${dateFrom.toUtc().toIso8601String()}, dateTo=${dateTo!.toUtc().toIso8601String()})'
        : 'listSales(status=$status)');
    return status == null
        ? sales
        : sales.where((s) => s.status == status).toList();
  }

  @override
  Future<Map<String, dynamic>> getReceipt(int saleId) async =>
      {'saleId': saleId, 'status': 'PAID'};
}

ProviderContainer _container(_ShiftService service) {
  final c = ProviderContainer(overrides: [
    saleServiceProvider.overrideWithValue(service),
  ]);
  addTearDown(c.dispose);
  return c;
}

ReceiptNotifier _notifier(ProviderContainer c) =>
    c.read(receiptProvider.notifier);
ReceiptState _state(ProviderContainer c) => c.read(receiptProvider);

void main() {
  group('paged loading (the receipts list)', () {
    test('the first load is ONE small page of $_page — not the whole shift',
        () async {
      final service = _ShiftService(100);
      final c = _container(service);

      await _notifier(c).loadActiveShiftSales(paged: true);

      expect(service.calls, ['page(0, size=$_page, status=PAID)']);
      expect(_state(c).sales, hasLength(_page));
      expect(_state(c).hasMore, isTrue);
      expect(_state(c).loading, isFalse);
      // Newest-first: sale #100 (created last) leads the first page.
      expect(_state(c).sales.first.id, 100);
    });

    test('a shift with fewer sales than a page loads once and stops', () async {
      final service = _ShiftService(10);
      final c = _container(service);

      await _notifier(c).loadActiveShiftSales(paged: true);
      expect(_state(c).sales, hasLength(10));
      expect(_state(c).hasMore, isFalse);

      await _notifier(c).loadMoreActiveShiftSales();
      expect(service.calls, ['page(0, size=$_page, status=PAID)'],
          reason: 'loadMore must not hit the server once there is no more');
    });

    test('scrolling loads the next pages in order until a SHORT page ends it',
        () async {
      final service = _ShiftService(70); // 30 + 30 + 10
      final c = _container(service);
      final notifier = _notifier(c);

      await notifier.loadActiveShiftSales(paged: true);
      await notifier.loadMoreActiveShiftSales();
      expect(_state(c).sales, hasLength(60));
      expect(_state(c).hasMore, isTrue);

      await notifier.loadMoreActiveShiftSales(); // the 10-item last page
      expect(_state(c).sales, hasLength(70));
      expect(_state(c).hasMore, isFalse);
      expect(
          _state(c).sales.map((s) => s.id), [for (var i = 70; i >= 1; i--) i],
          reason: 'newest-first order, nothing skipped or repeated');

      await notifier.loadMoreActiveShiftSales();
      expect(service.calls, [
        'page(0, size=$_page, status=PAID)',
        'page(1, size=$_page, status=PAID)',
        'page(2, size=$_page, status=PAID)',
      ]);
    });

    test(
        'an exact multiple of the page size needs one empty request to '
        'know it is over', () async {
      final service = _ShiftService(_page * 2);
      final c = _container(service);
      final notifier = _notifier(c);

      await notifier.loadActiveShiftSales(paged: true);
      await notifier.loadMoreActiveShiftSales();
      expect(_state(c).hasMore, isTrue);

      await notifier.loadMoreActiveShiftSales(); // empty
      expect(_state(c).sales, hasLength(_page * 2));
      expect(_state(c).hasMore, isFalse);
    });

    test('a failed page leaves the list intact and can simply be retried',
        () async {
      final service = _ShiftService(100);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadActiveShiftSales(paged: true);

      service.failNext = Exception('network down');
      await notifier.loadMoreActiveShiftSales();
      expect(_state(c).sales, hasLength(_page));
      expect(_state(c).isLoadingMore, isFalse);
      expect(_state(c).hasMore, isTrue);
      expect(_state(c).currentPage, 0);

      await notifier.loadMoreActiveShiftSales(); // retry
      expect(_state(c).sales, hasLength(_page * 2));
    });

    test(
        'a fresh load supersedes a loadMore still in flight — no leapfrog, '
        'not stuck loading', () async {
      final service = _ShiftService(100);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadActiveShiftSales(paged: true);

      final gate = Completer<void>();
      service.holdNext = gate;
      final stalePage = notifier.loadMoreActiveShiftSales();
      expect(_state(c).isLoadingMore, isTrue);

      await notifier.loadActiveShiftSales(paged: true); // a pull-to-refresh
      gate.complete();
      await stalePage;

      expect(_state(c).sales, hasLength(_page),
          reason: 'the stale page must not be appended after the refresh');
      expect(_state(c).isLoadingMore, isFalse);
    });

    test(
        'a plain (non-paged) load is the WHOLE shift in one call, with '
        'nothing more to load ("Show All Sales" toggling back)', () async {
      final service = _ShiftService(100);
      final c = _container(service);

      await _notifier(c).loadActiveShiftSales();

      expect(service.calls, ['whole(status=PAID)']);
      expect(_state(c).sales, hasLength(100));
      expect(_state(c).hasMore, isFalse);
    });

    test(
        'a backend that predates paging (ignores page/size and returns '
        'everything) is treated as complete — no endless refetching', () async {
      final service = _ShiftService(100, ignorePaging: true);
      final c = _container(service);
      final notifier = _notifier(c);

      await notifier.loadActiveShiftSales(paged: true);
      expect(_state(c).sales, hasLength(100));
      expect(_state(c).hasMore, isFalse);

      await notifier.loadMoreActiveShiftSales();
      expect(service.calls, hasLength(1));
    });

    test(
        'a page that overlaps the previous one (a new sale rang up while '
        'the cashier was scrolling, shifting the newest-first list down by '
        'one) never shows a sale twice', () async {
      final service = _ShiftService(70);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadActiveShiftSales(paged: true);
      final firstPageIds = _state(c).sales.map((s) => s.id).toSet();

      // A brand new sale is rung up (and paid) between page loads — it
      // leads the newest-first list, pushing every existing sale one
      // position later. Naively re-slicing by offset would now re-serve
      // whatever WAS the last id on page 0.
      service.sales = [_sale(999), ...service.sales];
      await notifier.loadMoreActiveShiftSales();

      final ids = _state(c).sales.map((s) => s.id).toList();
      expect(ids.toSet(), hasLength(ids.length), reason: 'no id appears twice');
      expect(ids.where(firstPageIds.contains), firstPageIds,
          reason: 'page 0\'s own ids are all still there, exactly once each');
    });
  });

  group('searching/filtering a partially-loaded shift', () {
    test(
        'typing a search falls back to loading the REST of the shift, so a '
        'sale on a not-yet-loaded page is still found', () async {
      final service = _ShiftService(100);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadActiveShiftSales(paged: true);
      expect(_state(c).sales, hasLength(_page));

      // Sale #5 is old — near the END of the newest-first list, well past
      // the first page.
      notifier.setSearchQuery('SR-005');
      await Future<void>.delayed(Duration.zero);

      expect(_state(c).sales, hasLength(100), reason: 'the rest was fetched');
      expect(_state(c).filteredSales.map((s) => s.id), [5]);
      expect(_state(c).hasMore, isFalse);
    });

    test(
        'the fallback fetch is SILENT — no loading flip, so the list and '
        'typed text stay on screen instead of flashing a skeleton', () async {
      final service = _ShiftService(100);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadActiveShiftSales(paged: true);

      final history = <bool>[];
      c.listen(receiptProvider, (_, next) => history.add(next.loading));
      notifier.setSearchQuery('SR-005');
      await Future<void>.delayed(Duration.zero);

      expect(history, everyElement(isFalse));
    });

    test(
        'rapid keystrokes trigger the fallback ONCE, not one request per '
        'character (the search box has no debounce)', () async {
      final service = _ShiftService(100);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadActiveShiftSales(paged: true);
      service.calls.clear();

      final gate = Completer<void>();
      service.holdNext = gate;
      notifier.setSearchQuery('S');
      notifier.setSearchQuery('SR');
      notifier.setSearchQuery('SR-');
      notifier.setSearchQuery('SR-0');
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(service.calls.where((c) => c.startsWith('whole')), hasLength(1));
    });

    test('a status filter also falls back to loading the rest', () async {
      final service = _ShiftService(100);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadActiveShiftSales(paged: true);

      notifier.setStatusFilter('PAID');
      await Future<void>.delayed(Duration.zero);

      expect(_state(c).sales, hasLength(100));
    });

    test(
        'once everything is loaded, clearing/retyping the search does not '
        're-fetch again', () async {
      final service = _ShiftService(100);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadActiveShiftSales(paged: true);
      notifier.setSearchQuery('SR-005');
      await Future<void>.delayed(Duration.zero);
      service.calls.clear();

      notifier.setSearchQuery('');
      notifier.setSearchQuery('SR-010');
      await Future<void>.delayed(Duration.zero);

      expect(service.calls, isEmpty);
    });

    test('a failed fallback keeps showing the pages already loaded', () async {
      final service = _ShiftService(100);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadActiveShiftSales(paged: true);

      service.failNext = Exception('offline');
      notifier.setSearchQuery('SR-005');
      await Future<void>.delayed(Duration.zero);

      expect(_state(c).sales, hasLength(_page));
      expect(_state(c).error, isNull,
          reason: 'a silent background fetch failing must not surface as a '
              'page-level error');
    });

    test(
        '"Show All Sales" (loadAllSales) is unaffected by paged mode, and '
        'switching to it stops the search fallback from firing', () async {
      final service = _ShiftService(100);
      final c = _container(service);
      final notifier = _notifier(c);
      await notifier.loadActiveShiftSales(paged: true);

      await notifier.loadAllSales(status: null);
      service.calls.clear();
      notifier.setSearchQuery('anything');
      await Future<void>.delayed(Duration.zero);

      expect(service.calls, isEmpty,
          reason: 'loadAllSales already fetched everything through a '
              'different endpoint — the active-shift fallback must not fire');
    });
  });

  group('ReceiptsScreen', () {
    Widget wrap(_ShiftService service) => ProviderScope(
          overrides: [saleServiceProvider.overrideWithValue(service)],
          child: const MaterialApp(
            localizationsDelegates: testLocalizationsDelegates,
            supportedLocales: testSupportedLocales,
            home: ReceiptsScreen(),
          ),
        );

    testWidgets(
        'opens with the first $_page tickets, then loads the next page '
        'once scrolled to the bottom', (tester) async {
      final service = _ShiftService(70);
      await tester.binding.setSurfaceSize(const Size(1000, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(wrap(service));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(service.calls.where((c) => c.startsWith('page')),
          ['page(0, size=$_page, status=PAID)']);

      await tester.fling(
          find.byType(ListView).first, const Offset(0, -8000), 8000);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(service.calls, contains('page(1, size=$_page, status=PAID)'));
    });

    testWidgets(
        'shows a spinner row at the bottom while a page is loading, gone '
        'once every page is in', (tester) async {
      final service = _ShiftService(70);
      await tester.binding.setSurfaceSize(const Size(1000, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(wrap(service));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Hold the next fetch open so the spinner row is observed reliably,
      // instead of racing a fake service that would otherwise resolve
      // (and replace the spinner with real rows) before this pump returns.
      final gate = Completer<void>();
      service.holdNext = gate;

      // Jump straight to the bottom so the trailing row — otherwise off the
      // 800px viewport with 30 loaded cards — is actually built. The status
      // filter chips are ALSO horizontally scrollable, so this goes through
      // the ticket ListView's own controller rather than `find.byType
      // (Scrollable).first`, which could match the wrong one.
      final controller =
          tester.widget<ListView>(find.byType(ListView).first).controller!;
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(service.calls, contains('page(1, size=$_page, status=PAID)'));

      // Once every page is in, no spinner exists anywhere in the tree
      // (hasMore is false, so the trailing item is never added at all —
      // this isn't a scroll-position/visibility check). Drives the final
      // (short) page directly through the notifier, rather than another
      // scroll-jump dance, for the same reason it fetches instantly above.
      final container = ProviderScope.containerOf(
          tester.element(find.byType(ReceiptsScreen)));
      await container.read(receiptProvider.notifier).loadMoreActiveShiftSales();
      await tester.pump(const Duration(milliseconds: 50));

      expect(service.calls.where((c) => c.startsWith('page')), hasLength(3));
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('a shift that fits on screen shows no spinner row',
        (tester) async {
      final service = _ShiftService(3);
      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets(
        'initialDate (drilling into a Sales Summary Daily Breakdown row) '
        'loads that single day instead of the current shift', (tester) async {
      final service = _ShiftService(3);
      await tester.pumpWidget(ProviderScope(
        overrides: [saleServiceProvider.overrideWithValue(service)],
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: ReceiptsScreen(initialDate: DateTime(2026, 9, 17)),
        ),
      ));
      await tester.pumpAndSettle();

      // The current-shift endpoint must never be hit for a date-filtered
      // open — only the date-ranged listSales call.
      expect(service.calls.where((c) => c.startsWith('whole') || c.startsWith('page')), isEmpty);
      // Expected value computed the same way (local midnight -> UTC), not
      // hardcoded, so this doesn't depend on the test machine's timezone.
      final expectedFrom = DateTime(2026, 9, 17).toUtc().toIso8601String();
      final expectedTo =
          DateTime(2026, 9, 18).toUtc().toIso8601String();
      expect(
        service.calls,
        contains('listSales(dateFrom=$expectedFrom, dateTo=$expectedTo)'),
      );
      // AppBar reflects which day is being shown.
      expect(find.textContaining('17/09/2026'), findsOneWidget);
    });

    testWidgets(
        'typing a search finds a ticket from a page never scrolled '
        'to', (tester) async {
      final service = _ShiftService(100);
      await tester.binding.setSurfaceSize(const Size(1000, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      expect(find.text('SR-005'), findsNothing);

      await tester.enterText(find.byType(TextField).first, 'SR-005');
      await tester.pumpAndSettle();

      // A search box that already shows "SR-005" as its own typed value
      // also matches find.text — scope to the ticket list itself.
      expect(
        find.descendant(
            of: find.byType(ListView), matching: find.text('SR-005')),
        findsOneWidget,
      );
    });
  });
}
