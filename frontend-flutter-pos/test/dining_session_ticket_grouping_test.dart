import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/dining_session_models.dart';
import 'package:frontend_flutter_pos/features/pos/utils/held_ticket_session_grouping.dart';

HeldOrder _ticket(int id, {String status = 'open'}) =>
    HeldOrder(id: id, status: status);

DiningSessionOrderSummary _order(int saleId, {String status = 'HOLD'}) =>
    DiningSessionOrderSummary(
      saleId: saleId,
      saleNumber: 'TKT-$saleId',
      status: status,
      grandTotal: 5.0,
    );

DiningSession _session(int id, List<int> saleIds) => DiningSession(
      id: id,
      tableId: id,
      tableNumber: 'T$id',
      status: 'OPEN',
      orders: saleIds.map(_order).toList(),
      openBill: DiningSessionOpenBill(
        items: const [],
        tickets: const [],
        subtotal: 0,
        taxAmount: 0,
        grandTotal: 0,
        paidAmount: 0,
        balanceDue: 0,
      ),
    );

void main() {
  group('groupHeldTicketsBySession', () {
    test('a table session with 3 Sales renders as one session, not three cards', () {
      final tickets = [_ticket(101), _ticket(102), _ticket(103)];
      final sessions = [_session(50, [101, 102, 103])];

      final grouped = groupHeldTicketsBySession(tickets, sessions);

      expect(grouped.sessions, hasLength(1));
      expect(grouped.sessions.single.id, 50);
      expect(
        grouped.sessions.single.orders.map((o) => o.saleId),
        containsAll([101, 102, 103]),
      );
      // Every grouped order dropped out of the individual/per-ticket list —
      // otherwise the same order would render twice (once combined, once alone).
      expect(grouped.individual, isEmpty);
    });

    test('a walk-in ticket (no table/session) stays on the old per-ticket path', () {
      final walkIn = _ticket(200);
      final tickets = [_ticket(101), _ticket(102), walkIn];
      final sessions = [_session(50, [101, 102])];

      final grouped = groupHeldTicketsBySession(tickets, sessions);

      expect(grouped.sessions, hasLength(1));
      expect(grouped.individual, hasLength(1));
      expect(grouped.individual.single.id, 200);
    });

    test('a table ticket whose session has not loaded yet is never hidden', () {
      // order 300 belongs to a table, but no session for it is in the list
      // yet (e.g. still pending review, nothing billable) — it must still
      // show up somewhere, not disappear.
      final tickets = [_ticket(300)];
      final grouped = groupHeldTicketsBySession(tickets, const []);

      expect(grouped.sessions, isEmpty);
      expect(grouped.individual, hasLength(1));
      expect(grouped.individual.single.id, 300);
    });

    test('multiple independent table sessions each render as their own card', () {
      final tickets = [_ticket(101), _ticket(102), _ticket(201), _ticket(202)];
      final sessions = [
        _session(50, [101, 102]),
        _session(60, [201, 202]),
      ];

      final grouped = groupHeldTicketsBySession(tickets, sessions);

      expect(grouped.sessions, hasLength(2));
      expect(grouped.individual, isEmpty);
    });

    test('a session with nothing currently in the open-ticket list contributes no card', () {
      // e.g. every order on it was already settled through some other means
      // — nothing here for the cashier to act on via Held Tickets.
      final tickets = [_ticket(101)];
      final sessions = [_session(50, [999])];

      final grouped = groupHeldTicketsBySession(tickets, sessions);

      expect(grouped.sessions, isEmpty);
      expect(grouped.individual, hasLength(1));
    });
  });

  group('heldOrderForSale', () {
    test('finds the still-open ticket for a given saleId', () {
      final tickets = [_ticket(101), _ticket(102)];
      final found = heldOrderForSale(tickets, 102);
      expect(found, isNotNull);
      expect(found!.id, 102);
    });

    test('returns null for an order that is no longer open (already settled)', () {
      final tickets = [_ticket(101)];
      expect(heldOrderForSale(tickets, 999), isNull);
    });
  });
}
