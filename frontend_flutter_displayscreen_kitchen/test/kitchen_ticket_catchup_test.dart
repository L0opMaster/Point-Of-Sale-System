// Regression coverage for the "kitchen display missed an order because it
// wasn't open/connected yet" bug: the live `/ws/qr-orders` feed has no
// queue/replay (see QrOrderBroadcastService's class doc comment on the
// backend), so a ticket created while this display was closed never fires
// KITCHEN_TICKET_CREATED for it and, before this fix, would simply never
// appear here — full stop. kitchen_tickets_provider.dart now fetches
// GET /api/pos/kitchen-tickets?status=WAITING&status=COOKING every time the
// socket (re)connects and backfills anything missing. This file locks in
// that behavior: the catch-up actually runs on connect, doesn't duplicate a
// ticket already known from a live event, and never asks for (or shows)
// already-FINISHED tickets.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend_flutter_displayscreen_kitchen/core/services/api_service.dart';
import 'package:frontend_flutter_displayscreen_kitchen/features/kitchen/models/kitchen_ticket.dart';
import 'package:frontend_flutter_displayscreen_kitchen/features/kitchen/models/kitchen_ticket_event.dart';
import 'package:frontend_flutter_displayscreen_kitchen/features/kitchen/providers/kitchen_ticket_events_provider.dart';
import 'package:frontend_flutter_displayscreen_kitchen/features/kitchen/providers/kitchen_tickets_provider.dart';
import 'package:frontend_flutter_displayscreen_kitchen/features/kitchen/services/kitchen_ticket_events_client.dart';
import 'package:frontend_flutter_displayscreen_kitchen/features/kitchen/services/kitchen_ticket_service.dart';

/// Stands in for the real `/ws/qr-orders` connection — exposes a plain
/// `StreamController` for events, and lets the test directly drive the
/// connection-state transitions [KitchenTicketsNotifier] listens to.
class _FakeKitchenTicketEventsNotifier extends KitchenTicketEventsNotifier {
  final StreamController<KitchenTicketEvent> controller =
      StreamController<KitchenTicketEvent>.broadcast();

  @override
  Stream<KitchenTicketEvent> get events => controller.stream;

  void simulateConnected() {
    state = KitchenTicketEventsConnectionState.connected;
  }
}

/// Serves fixed tickets by id (for the live `getById` hydration path) and
/// records every `list(status: ...)` call so a test can assert exactly what
/// was requested, without a real backend.
class _FakeKitchenTicketService extends KitchenTicketService {
  _FakeKitchenTicketService({
    this.ticketsById = const {},
    this.pendingTickets = const [],
  }) : super(ApiService());

  final Map<int, KitchenTicket> ticketsById;
  final List<KitchenTicket> pendingTickets;
  final List<List<String>?> listCalls = [];

  @override
  Future<KitchenTicket> getById(int kitchenTicketId) async {
    final ticket = ticketsById[kitchenTicketId];
    if (ticket == null) {
      throw StateError('No fake ticket registered for id $kitchenTicketId');
    }
    return ticket;
  }

  @override
  Future<List<KitchenTicket>> list({List<String>? status}) async {
    listCalls.add(status);
    return pendingTickets;
  }
}

const _missedTicket = KitchenTicket(
  id: 201,
  saleNumber: 'TKT-2026-00201',
  tableNumber: '3',
  orderSource: 'WAITER',
  status: 'WAITING',
  createdAt: '2026-08-27T09:00:00Z',
  lines: [
    KitchenTicketLine(
      productNameEn: 'Fried Rice',
      productNameKm: null,
      quantity: 1,
      modifierSummary: null,
      note: null,
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      'a ticket created while this display was disconnected is backfilled '
      'once the socket (re)connects', () async {
    final fakeEvents = _FakeKitchenTicketEventsNotifier();
    final fakeService =
        _FakeKitchenTicketService(pendingTickets: [_missedTicket]);
    final container = ProviderContainer(overrides: [
      kitchenTicketEventsProvider.overrideWith((ref) => fakeEvents),
      kitchenTicketServiceProvider.overrideWith((ref) => fakeService),
    ]);
    addTearDown(container.dispose);

    // Instantiate the notifier so it subscribes — mirrors app startup,
    // before any live event has ever arrived.
    container.read(kitchenTicketsProvider);
    expect(container.read(kitchenTicketsProvider), isEmpty,
        reason: 'nothing should appear before the socket ever connects');

    fakeEvents.simulateConnected();
    await pumpEventQueue();

    expect(container.read(kitchenTicketsProvider).map((t) => t.id), [201],
        reason: 'the missed ticket must be backfilled once connected');
    expect(fakeService.listCalls, [
      ['WAITING', 'COOKING']
    ], reason: 'catch-up must only ask for actionable statuses');
  });

  test(
      'a ticket already known from a live event is not duplicated when '
      'catch-up later returns it too', () async {
    final fakeEvents = _FakeKitchenTicketEventsNotifier();
    final fakeService = _FakeKitchenTicketService(
      ticketsById: {201: _missedTicket},
      pendingTickets: [_missedTicket],
    );
    final container = ProviderContainer(overrides: [
      kitchenTicketEventsProvider.overrideWith((ref) => fakeEvents),
      kitchenTicketServiceProvider.overrideWith((ref) => fakeService),
    ]);
    addTearDown(container.dispose);
    container.read(kitchenTicketsProvider);

    fakeEvents.controller.add(KitchenTicketEvent(
      type: KitchenTicketEventType.created,
      kitchenTicketId: 201,
      saleId: 201,
      saleNumber: 'TKT-2026-00201',
      tableNumber: '3',
      status: null,
      timestamp: DateTime.utc(2026, 8, 27, 9),
    ));
    await pumpEventQueue();

    fakeEvents.simulateConnected();
    await pumpEventQueue();

    expect(container.read(kitchenTicketsProvider).map((t) => t.id), [201],
        reason: 'must not appear twice just because catch-up also saw it');
  });
}
