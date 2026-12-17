// The shift screen pages a shift's cash events the way the POS grid pages the
// catalog (see product_provider.dart): a first page, then loadMore() on
// scroll, with "a full page means there may be more, a short page is the
// end" deciding hasMore.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_pos/features/pos/models/cash_event_model.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cash_event_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/cash_event_service.dart';

const int _pageSize = CashEventNotifier.pageSize;

CashEvent _event(int i) => CashEvent(
      id: '$i',
      type: CashEventType.saleCash,
      amount: 1000.0 * i,
      reason: 'Event $i',
      createdAt: DateTime(2026, 9, 21, 12).subtract(Duration(minutes: i)),
    );

List<CashEvent> _events(int count) => List.generate(count, _event);

/// Serves [all] through the abstract class's own default paging (a slice of
/// `fetchByShift`), unless [onPage] is given to script a page request.
class _FakeCashEventService extends CashEventService {
  _FakeCashEventService(this.all, {this.onPage});

  final List<CashEvent> all;
  final Future<List<CashEvent>> Function(int page, int size)? onPage;
  final List<int> pagesRequested = [];

  @override
  Future<List<CashEvent>> fetchByShift(int shiftId) async => all;

  @override
  Future<List<CashEvent>> fetchPageByShift(
    int shiftId, {
    int page = 0,
    int size = 20,
  }) {
    pagesRequested.add(page);
    final scripted = onPage;
    if (scripted != null) return scripted(page, size);
    return super.fetchPageByShift(shiftId, page: page, size: size);
  }

  @override
  Future<CashEvent> createForShift({
    required int shiftId,
    required CashEventType type,
    required double amount,
    String? reason,
  }) =>
      throw UnimplementedError();
}

CashEventNotifier _notifier(CashEventService service) {
  final container = ProviderContainer(
    overrides: [cashEventServiceProvider.overrideWithValue(service)],
  );
  addTearDown(container.dispose);
  return container.read(cashEventProvider.notifier);
}

void main() {
  test('first page, then more on demand, until a short page ends it',
      () async {
    final service = _FakeCashEventService(_events(45));
    final notifier = _notifier(service);

    await notifier.loadByShift(7);
    expect(notifier.state.events, hasLength(_pageSize));
    expect(notifier.state.hasMore, isTrue);
    expect(notifier.state.loading, isFalse);

    await notifier.loadMore();
    expect(notifier.state.events, hasLength(2 * _pageSize));
    expect(notifier.state.hasMore, isTrue);

    await notifier.loadMore(); // 5 left: a short page
    expect(notifier.state.events, hasLength(45));
    expect(notifier.state.hasMore, isFalse);
    // Rows stay in the order the server sent them (newest first).
    expect(notifier.state.events.map((e) => e.id).toList(),
        _events(45).map((e) => e.id).toList());

    await notifier.loadMore(); // nothing left: must not hit the server again
    expect(service.pagesRequested, [0, 1, 2]);
    expect(notifier.state.events, hasLength(45));
  });

  test('a list that is an exact multiple of the page size ends on an empty page',
      () async {
    final service = _FakeCashEventService(_events(2 * _pageSize));
    final notifier = _notifier(service);

    await notifier.loadByShift(7);
    await notifier.loadMore();
    // A full page can't tell us it was the last one...
    expect(notifier.state.events, hasLength(2 * _pageSize));
    expect(notifier.state.hasMore, isTrue);

    // ...the next (empty) page does.
    await notifier.loadMore();
    expect(notifier.state.events, hasLength(2 * _pageSize));
    expect(notifier.state.hasMore, isFalse);
  });

  test('a short first page means there is nothing more to load', () async {
    final service = _FakeCashEventService(_events(3));
    final notifier = _notifier(service);

    await notifier.loadByShift(7);
    expect(notifier.state.events, hasLength(3));
    expect(notifier.state.hasMore, isFalse);

    await notifier.loadMore();
    expect(service.pagesRequested, [0]);
  });

  test(
      'a backend that ignores page/size (sends everything) is treated as '
      'fully loaded, not re-fetched forever', () async {
    final service = _FakeCashEventService(
      const [],
      onPage: (page, size) async => _events(45),
    );
    final notifier = _notifier(service);

    await notifier.loadByShift(7);
    expect(notifier.state.events, hasLength(45));
    expect(notifier.state.hasMore, isFalse);

    await notifier.loadMore();
    expect(service.pagesRequested, [0]);
  });

  test('a row repeated across a page boundary is not shown twice', () async {
    // A new event landing mid-scroll pushes every later row down one, so the
    // next page starts with the previous page's last row.
    final service = _FakeCashEventService(
      const [],
      onPage: (page, size) async => page == 0
          ? _events(_pageSize)
          : _events(_pageSize + 5).sublist(_pageSize - 1),
    );
    final notifier = _notifier(service);

    await notifier.loadByShift(7);
    await notifier.loadMore();

    final ids = notifier.state.events.map((e) => e.id).toList();
    expect(ids.toSet(), hasLength(ids.length));
    expect(ids, hasLength(_pageSize + 5));
  });

  test('a failed page keeps what is loaded and can be retried', () async {
    var failNext = true;
    final service = _FakeCashEventService(
      const [],
      onPage: (page, size) async {
        if (page == 1 && failNext) {
          failNext = false;
          throw Exception('network');
        }
        return _events(45).skip(page * size).take(size).toList();
      },
    );
    final notifier = _notifier(service);

    await notifier.loadByShift(7);
    await notifier.loadMore();
    expect(notifier.state.events, hasLength(_pageSize));
    expect(notifier.state.isLoadingMore, isFalse);
    expect(notifier.state.hasMore, isTrue);
    expect(notifier.state.error, isNotNull);

    await notifier.loadMore(); // the retry
    expect(notifier.state.events, hasLength(2 * _pageSize));
  });

  test(
      'a page still in flight when the list is reloaded is discarded, not '
      'appended onto the fresh list', () async {
    final stalePage = Completer<List<CashEvent>>();
    var loads = 0;
    final service = _FakeCashEventService(
      const [],
      onPage: (page, size) {
        if (page == 1) return stalePage.future;
        loads++;
        // The second first-page load (after e.g. recording a Cash In) has a
        // different set of rows from the first.
        return Future.value(loads == 1
            ? _events(_pageSize)
            : _events(_pageSize + 1).skip(1).toList());
      },
    );
    final notifier = _notifier(service);

    await notifier.loadByShift(7);
    final staleLoadMore = notifier.loadMore(); // stuck waiting on page 1
    await notifier.loadByShift(7); // reload while it's outstanding
    final freshIds = notifier.state.events.map((e) => e.id).toList();

    stalePage.complete(_events(_pageSize + 5).sublist(_pageSize));
    await staleLoadMore;

    expect(notifier.state.events.map((e) => e.id).toList(), freshIds);
    expect(notifier.state.isLoadingMore, isFalse);
  });

  test('loadMore before any shift is loaded does nothing', () async {
    final service = _FakeCashEventService(_events(45));
    final notifier = _notifier(service);

    await notifier.loadMore();

    expect(service.pagesRequested, isEmpty);
    expect(notifier.state.events, isEmpty);
  });
}
