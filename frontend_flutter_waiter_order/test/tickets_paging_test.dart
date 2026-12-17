import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_waiter_order/core/widgets/pos_filter_chip.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/models/kitchen_status_event.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/models/waiter_ticket.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/providers/kitchen_status_events_provider.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/providers/waiter_tickets_provider.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/screens/order_ticket_list_screen.dart';
import 'package:frontend_flutter_waiter_order/features/waiter/services/waiter_ticket_service.dart';
import 'package:frontend_flutter_waiter_order/l10n/generated/app_localizations.dart';

/// Covers the order-ticket list's paging — the waiter counterpart of
/// `products_paging_test.dart`: a first page, more on scroll, the status chip
/// applied on the server, stale responses discarded, and a silent refresh
/// that keeps the scroll position.
const int _page = WaiterTicketsNotifier.pageSize;

String _wire(final WaiterTicketStatus status) {
  switch (status) {
    case WaiterTicketStatus.waiting:
      return 'WAITING';
    case WaiterTicketStatus.cooking:
      return 'COOKING';
    case WaiterTicketStatus.finished:
      return 'FINISHED';
    case WaiterTicketStatus.customerReceived:
      return 'CUSTOMER_RECEIVED';
    case WaiterTicketStatus.submitted:
      return 'SUBMITTED';
    case WaiterTicketStatus.accepted:
      return 'ACCEPTED';
    case WaiterTicketStatus.unknown:
      return 'UNKNOWN';
  }
}

/// A kitchen ticket [i] with the sale number `K-NNN`.
WaiterTicket _kitchen(final int i, final WaiterTicketStatus status) =>
    WaiterTicket(
      kitchenTicketId: i,
      saleId: 1000 + i,
      saleNumber: 'K-${i.toString().padLeft(3, '0')}',
      tableNumber: 'T$i',
      orderSource: 'WAITER',
      status: status,
      time: '2026-09-25T10:00:00Z',
      lines: const [],
    );

/// An order with no kitchen ticket yet, sale number `S-NNN`.
WaiterTicket _awaiting(final int i, final WaiterTicketStatus status) =>
    WaiterTicket(
      kitchenTicketId: null,
      saleId: 2000 + i,
      saleNumber: 'S-${i.toString().padLeft(3, '0')}',
      tableNumber: 'T$i',
      orderSource: 'CUSTOMER',
      status: status,
      time: '2026-09-25T10:00:00Z',
      lines: const [],
    );

typedef _KitchenCall = ({List<String> statuses, int page, int size});

/// Behind the same rules as the backend: awaiting orders come back whole,
/// kitchen tickets are filtered by status then sliced by page/size, in the
/// order [kitchen] lists them (the backend's own page order).
class _FakeTicketService implements WaiterTicketService {
  _FakeTicketService({
    this.awaiting = const [],
    this.kitchen = const [],
  });

  List<WaiterTicket> awaiting;
  List<WaiterTicket> kitchen;

  int awaitingCalls = 0;
  final List<_KitchenCall> kitchenCalls = [];

  /// One gate per upcoming kitchen call, consumed in call order — each call
  /// waits for its own gate (to force which response arrives first).
  final List<Completer<void>> gates = [];
  Object? failNext;

  @override
  Future<List<WaiterTicket>> listAwaitingKitchen() async {
    awaitingCalls++;
    return [...awaiting];
  }

  @override
  Future<List<WaiterTicket>> listKitchenTickets({
    required final List<String> statuses,
    final int page = 0,
    final int size = 20,
  }) async {
    kitchenCalls.add((statuses: statuses, page: page, size: size));
    if (gates.isNotEmpty) await gates.removeAt(0).future;
    final error = failNext;
    if (error != null) {
      failNext = null;
      throw error;
    }
    final matching = kitchen
        .where((final t) => statuses.contains(_wire(t.status)))
        .toList();
    final start = page * size;
    if (start >= matching.length) return const [];
    return matching.sublist(start, (start + size).clamp(0, matching.length));
  }

  @override
  Future<WaiterTicket> markCustomerReceived(final int kitchenTicketId) async {
    final index = kitchen.indexWhere((final t) => t.kitchenTicketId == kitchenTicketId);
    final updated =
        kitchen[index].copyWith(status: WaiterTicketStatus.customerReceived);
    kitchen = [...kitchen]..[index] = updated;
    return updated;
  }
}

/// Stands in for the `/ws/qr-orders` connection: never connects, and hands
/// the notifier a stream the test controls.
class _FakeEvents extends KitchenStatusEventsNotifier {
  _FakeEvents(this._stream);
  final Stream<KitchenStatusEvent> _stream;

  @override
  Stream<KitchenStatusEvent> get events => _stream;
}

KitchenStatusEvent _event(final KitchenStatusEventType type) =>
    KitchenStatusEvent(
      type: type,
      saleId: 1,
      status: 'FINISHED',
      timestamp: DateTime(2026, 9, 25),
    );

class _Harness {
  _Harness(this.service) {
    container = ProviderContainer(overrides: [
      waiterTicketServiceProvider.overrideWithValue(service),
      kitchenStatusEventsProvider
          .overrideWith((final ref) => _FakeEvents(events.stream)),
    ]);
    addTearDown(container.dispose);
    addTearDown(events.close);
  }

  final _FakeTicketService service;
  final StreamController<KitchenStatusEvent> events =
      StreamController<KitchenStatusEvent>.broadcast();
  late final ProviderContainer container;

  WaiterTicketsNotifier get notifier =>
      container.read(waiterTicketsProvider.notifier);
  WaiterTicketsState get state => container.read(waiterTicketsProvider);

  void selectStatus(final WaiterTicketStatus? status) =>
      container.read(selectedTicketStatusProvider.notifier).state = status;
}

/// Creates the provider (which starts the first load) and lets it finish.
Future<_Harness> _loaded(final _FakeTicketService service) async {
  final harness = _Harness(service);
  harness.container.read(waiterTicketsProvider);
  await pumpEventQueue();
  return harness;
}

/// [count] kitchen tickets, all WAITING except as [status] says.
List<WaiterTicket> _kitchenTickets(
  final int count, {
  final WaiterTicketStatus status = WaiterTicketStatus.waiting,
}) =>
    [for (var i = 1; i <= count; i++) _kitchen(i, status)];

const List<String> _allKitchenStatuses = [
  'WAITING',
  'COOKING',
  'FINISHED',
  'CUSTOMER_RECEIVED',
];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('WaiterTicketsNotifier', () {
    test('the first load reads the awaiting orders and one kitchen page, awaiting first',
        () async {
      final service = _FakeTicketService(
        awaiting: [_awaiting(1, WaiterTicketStatus.submitted)],
        kitchen: _kitchenTickets(30),
      );
      final h = await _loaded(service);

      expect(service.awaitingCalls, 1);
      expect(service.kitchenCalls,
          [(statuses: _allKitchenStatuses, page: 0, size: _page)]);
      expect(h.state.tickets.first.saleNumber, 'S-001');
      expect(h.state.tickets, hasLength(1 + _page));
      expect(h.state.isLoading, isFalse);
      expect(h.state.hasMore, isTrue);
      expect(h.state.currentPage, 0);
    });

    test('fewer tickets than a page ends there', () async {
      final service = _FakeTicketService(kitchen: _kitchenTickets(5));
      final h = await _loaded(service);

      expect(h.state.tickets, hasLength(5));
      expect(h.state.hasMore, isFalse);

      await h.notifier.loadMore();
      expect(service.kitchenCalls, hasLength(1), reason: 'nothing more to ask for');
    });

    test('loadMore appends page after page until a short page, in order, without repeats',
        () async {
      final service = _FakeTicketService(kitchen: _kitchenTickets(50));
      final h = await _loaded(service);

      await h.notifier.loadMore();
      expect(h.state.tickets, hasLength(2 * _page));
      expect(h.state.currentPage, 1);
      expect(h.state.hasMore, isTrue);

      await h.notifier.loadMore();
      expect(h.state.tickets, hasLength(50));
      expect(h.state.hasMore, isFalse, reason: '10 < 20: the last page');

      await h.notifier.loadMore();
      expect(service.kitchenCalls.map((final c) => c.page), [0, 1, 2]);
      expect(h.state.tickets.map((final t) => t.kitchenTicketId),
          [for (var i = 1; i <= 50; i++) i]);
    });

    test('a page that repeats a row already shown does not duplicate it', () async {
      final service = _FakeTicketService(kitchen: _kitchenTickets(30));
      final h = await _loaded(service);

      // A new ticket landed ahead of the loaded ones, so ticket 20 slid onto
      // the next page and the next request returns it again.
      service.kitchen = [_kitchen(99, WaiterTicketStatus.waiting), ..._kitchenTickets(30)];
      await h.notifier.loadMore();

      final ids = h.state.tickets.map((final t) => t.kitchenTicketId).toList();
      expect(ids.where((final id) => id == 20), hasLength(1));
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('a status chip is applied on the server, and skips the awaiting source when it cannot match',
        () async {
      final service = _FakeTicketService(
        awaiting: [_awaiting(1, WaiterTicketStatus.submitted)],
        kitchen: [
          ..._kitchenTickets(3),
          _kitchen(10, WaiterTicketStatus.cooking),
        ],
      );
      final h = await _loaded(service);
      final awaitingBefore = service.awaitingCalls;

      h.selectStatus(WaiterTicketStatus.cooking);
      await pumpEventQueue();

      expect(service.kitchenCalls.last,
          (statuses: const ['COOKING'], page: 0, size: _page));
      expect(service.awaitingCalls, awaitingBefore,
          reason: 'a Cooking ticket always has a kitchen ticket already');
      expect(h.state.tickets.map((final t) => t.kitchenTicketId), [10]);
    });

    test('Submitted and Accepted show only their awaiting orders, and never ask for kitchen tickets',
        () async {
      final service = _FakeTicketService(
        awaiting: [
          _awaiting(1, WaiterTicketStatus.submitted),
          _awaiting(2, WaiterTicketStatus.accepted),
          _awaiting(3, WaiterTicketStatus.submitted),
        ],
        kitchen: _kitchenTickets(30),
      );
      final h = await _loaded(service);
      final kitchenCallsBefore = service.kitchenCalls.length;

      h.selectStatus(WaiterTicketStatus.submitted);
      await pumpEventQueue();
      expect(h.state.tickets.map((final t) => t.saleNumber), ['S-001', 'S-003']);
      expect(h.state.hasMore, isFalse);

      h.selectStatus(WaiterTicketStatus.accepted);
      await pumpEventQueue();
      expect(h.state.tickets.map((final t) => t.saleNumber), ['S-002']);

      expect(service.kitchenCalls, hasLength(kitchenCallsBefore));
      await h.notifier.loadMore();
      expect(service.kitchenCalls, hasLength(kitchenCallsBefore));
    });

    test('back to All shows both sources again', () async {
      final service = _FakeTicketService(
        awaiting: [_awaiting(1, WaiterTicketStatus.submitted)],
        kitchen: _kitchenTickets(3),
      );
      final h = await _loaded(service);

      h.selectStatus(WaiterTicketStatus.waiting);
      await pumpEventQueue();
      expect(h.state.tickets, hasLength(3));

      h.selectStatus(null);
      await pumpEventQueue();
      expect(h.state.tickets, hasLength(4));
      expect(h.state.tickets.first.saleNumber, 'S-001');
    });

    test('a response for a superseded status is discarded', () async {
      final service = _FakeTicketService(kitchen: [
        _kitchen(1, WaiterTicketStatus.waiting),
        _kitchen(2, WaiterTicketStatus.cooking),
      ]);
      final h = await _loaded(service);

      // The Waiting request is slow; the Cooking one, sent after, is fast.
      final slow = Completer<void>();
      service.gates.add(slow);
      h.selectStatus(WaiterTicketStatus.waiting);
      await pumpEventQueue();
      h.selectStatus(WaiterTicketStatus.cooking);
      await pumpEventQueue();
      expect(h.state.tickets.map((final t) => t.kitchenTicketId), [2]);

      slow.complete();
      await pumpEventQueue();

      expect(h.state.tickets.map((final t) => t.kitchenTicketId), [2],
          reason: 'the late Waiting answer must not land on top of Cooking');
      expect(h.state.isLoading, isFalse);
    });

    test('a failed first load reports the error and drops the old rows', () async {
      final service = _FakeTicketService(kitchen: _kitchenTickets(30));
      final h = await _loaded(service);

      service.failNext = StateError('boom');
      await h.notifier.load();

      expect(h.state.error, isA<StateError>());
      expect(h.state.tickets, isEmpty);
      expect(h.state.isLoading, isFalse);
    });

    test('a failed loadMore keeps what is shown, and the next attempt retries',
        () async {
      final service = _FakeTicketService(kitchen: _kitchenTickets(50));
      final h = await _loaded(service);

      service.failNext = StateError('boom');
      await h.notifier.loadMore();
      expect(h.state.tickets, hasLength(_page));
      expect(h.state.isLoadingMore, isFalse);
      expect(h.state.hasMore, isTrue);
      expect(h.state.error, isNull);

      await h.notifier.loadMore();
      expect(h.state.tickets, hasLength(2 * _page));
      expect(service.kitchenCalls.map((final c) => c.page), [0, 1, 1]);
    });

    group('refresh', () {
      test('re-fetches everything loaded in one request, without a spinner', () async {
        final service = _FakeTicketService(kitchen: _kitchenTickets(100));
        final h = await _loaded(service);
        await h.notifier.loadMore();
        expect(h.state.tickets, hasLength(2 * _page));

        final loadingStates = <bool>[];
        h.container.listen<WaiterTicketsState>(
          waiterTicketsProvider,
          (final _, final next) => loadingStates.add(next.isLoading),
        );

        await h.notifier.refresh();

        expect(service.kitchenCalls.last,
            (statuses: _allKitchenStatuses, page: 0, size: 2 * _page));
        expect(h.state.tickets, hasLength(2 * _page));
        expect(h.state.currentPage, 1);
        expect(h.state.hasMore, isTrue);
        expect(loadingStates, everyElement(isFalse),
            reason: 'a spinner would swap the list out and lose the scroll position');

        // Paging carries on from the right offset.
        await h.notifier.loadMore();
        expect(service.kitchenCalls.last.page, 2);
        expect(h.state.tickets, hasLength(3 * _page));
      });

      test('picks up a ticket that changed, keeping the pages already loaded', () async {
        final service = _FakeTicketService(kitchen: _kitchenTickets(30));
        final h = await _loaded(service);

        service.kitchen = [
          _kitchen(1, WaiterTicketStatus.cooking),
          ..._kitchenTickets(30).sublist(1),
        ];
        await h.notifier.refresh();

        expect(h.state.tickets.first.status, WaiterTicketStatus.cooking);
        expect(h.state.tickets.length, _page,
            reason: 'one page was on screen, so one page comes back');
      });

      test('a failed refresh keeps what is on screen', () async {
        final service = _FakeTicketService(kitchen: _kitchenTickets(30));
        final h = await _loaded(service);

        service.failNext = StateError('boom');
        await h.notifier.refresh();

        expect(h.state.tickets, hasLength(_page));
        expect(h.state.error, isNull);
        expect(h.state.isLoading, isFalse);
      });

      test('takes over a first load that is still in flight', () async {
        final service = _FakeTicketService(kitchen: _kitchenTickets(30));
        final gate = Completer<void>();
        service.gates.add(gate);
        final h = _Harness(service);
        h.container.read(waiterTicketsProvider);
        await pumpEventQueue();
        expect(h.state.isLoading, isTrue);

        await h.notifier.refresh();
        gate.complete();
        await pumpEventQueue();

        expect(h.state.isLoading, isFalse,
            reason: 'the refresh finished the load, or the list would spin forever');
        expect(h.state.tickets, hasLength(_page));
      });

      test('a created or status-changed ticket event refreshes; others do not', () async {
        final service = _FakeTicketService(kitchen: _kitchenTickets(5));
        final h = await _loaded(service);
        final before = service.kitchenCalls.length;

        h.events.add(_event(KitchenStatusEventType.catalogUpdated));
        await pumpEventQueue();
        expect(service.kitchenCalls, hasLength(before));

        h.events.add(_event(KitchenStatusEventType.created));
        await pumpEventQueue();
        expect(service.kitchenCalls, hasLength(before + 1));

        h.events.add(_event(KitchenStatusEventType.statusChanged));
        await pumpEventQueue();
        expect(service.kitchenCalls, hasLength(before + 2));
      });
    });

    group('markCustomerReceived', () {
      test('updates the row in place under All', () async {
        final service = _FakeTicketService(
          kitchen: [_kitchen(1, WaiterTicketStatus.finished)],
        );
        final h = await _loaded(service);

        await h.notifier.markCustomerReceived(1);

        expect(h.state.tickets, hasLength(1));
        expect(h.state.tickets.single.status, WaiterTicketStatus.customerReceived);
      });

      test('drops the row when the status chip no longer matches it', () async {
        final service = _FakeTicketService(kitchen: [
          _kitchen(1, WaiterTicketStatus.finished),
          _kitchen(2, WaiterTicketStatus.finished),
        ]);
        final h = await _loaded(service);
        h.selectStatus(WaiterTicketStatus.finished);
        await pumpEventQueue();
        expect(h.state.tickets, hasLength(2));

        await h.notifier.markCustomerReceived(1);

        expect(h.state.tickets.map((final t) => t.kitchenTicketId), [2]);
      });
    });
  });

  group('OrderTicketListScreen', () {
    Future<_Harness> pumpScreen(
      final WidgetTester tester,
      final _FakeTicketService service,
    ) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = _Harness(service);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: harness.container,
          child: const MaterialApp(
            locale: Locale('en'),
            supportedLocales: [Locale('en'), Locale('km')],
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: OrderTicketListScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      return harness;
    }

    Finder listScrollable() => find.descendant(
          of: find.byType(RefreshIndicator),
          matching: find.byType(Scrollable),
        );

    testWidgets('shows the first page, and scrolling near the bottom loads more',
        (final tester) async {
      final service = _FakeTicketService(kitchen: _kitchenTickets(30));
      await pumpScreen(tester, service);

      expect(service.kitchenCalls, hasLength(1));
      expect(find.text('Order K-001'), findsOneWidget);
      expect(find.text('Order K-030'), findsNothing);

      await tester.scrollUntilVisible(find.text('Order K-020'), 400,
          scrollable: listScrollable());
      await tester.pump();
      await tester.pump();
      expect(service.kitchenCalls, hasLength(2),
          reason: 'scrolling near the bottom asked for page 1');
      expect(service.kitchenCalls.last.page, 1);

      await tester.scrollUntilVisible(find.text('Order K-030'), 400,
          scrollable: listScrollable());
      await tester.pump();
      expect(find.text('Order K-030'), findsOneWidget);
      // That was the last (short) page: no more requests, no spinner row.
      expect(service.kitchenCalls, hasLength(2));
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('a first page that does not fill the screen loads no further',
        (final tester) async {
      final service = _FakeTicketService(kitchen: _kitchenTickets(2));
      await pumpScreen(tester, service);

      expect(find.text('Order K-002'), findsOneWidget);
      expect(service.kitchenCalls, hasLength(1),
          reason: 'a short page is the last one');
    });

    testWidgets('tapping a status chip asks the server for that status',
        (final tester) async {
      final service = _FakeTicketService(kitchen: [
        _kitchen(1, WaiterTicketStatus.waiting),
        _kitchen(2, WaiterTicketStatus.cooking),
      ]);
      await pumpScreen(tester, service);
      expect(find.text('Order K-001'), findsOneWidget);
      expect(find.text('Order K-002'), findsOneWidget);

      // The chip row scrolls sideways and builds lazily, so bring the chip
      // into view first (a ticket's own "Cooking" pill would match otherwise).
      final cookingChip = find.widgetWithText(PosFilterChip, 'Cooking');
      await tester.scrollUntilVisible(cookingChip, 100,
          scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(cookingChip);
      await tester.pump();
      await tester.tap(cookingChip);
      await tester.pump();
      await tester.pump();

      expect(service.kitchenCalls.last.statuses, ['COOKING']);
      expect(find.text('Order K-001'), findsNothing);
      expect(find.text('Order K-002'), findsOneWidget);
    });

    testWidgets('shows the empty message when nothing matches', (final tester) async {
      final service = _FakeTicketService();
      await pumpScreen(tester, service);

      expect(find.text('No orders in this status'), findsOneWidget);
    });

    testWidgets('a ticket event refreshes quietly, keeping the scroll position',
        (final tester) async {
      final service = _FakeTicketService(kitchen: _kitchenTickets(100));
      final h = await pumpScreen(tester, service);

      await tester.scrollUntilVisible(find.text('Order K-020'), 400,
          scrollable: listScrollable());
      await tester.pump();
      await tester.pump();
      expect(h.state.tickets, hasLength(2 * _page));

      double offset() =>
          tester.state<ScrollableState>(listScrollable()).position.pixels;
      final before = offset();
      expect(before, greaterThan(0));

      final gate = Completer<void>();
      service.gates.add(gate);
      h.events.add(_event(KitchenStatusEventType.statusChanged));
      await tester.pump();
      expect(find.text('Order K-020'), findsOneWidget,
          reason: 'the list stays on screen while the refresh is in flight');
      expect(offset(), before);

      gate.complete();
      await tester.pump();
      await tester.pump();

      expect(h.state.tickets, hasLength(2 * _page));
      expect(offset(), before, reason: 'no spinner swap, no jump to the top');
    });
  });
}
