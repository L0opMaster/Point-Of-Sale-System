import '../models/cart_models.dart';
import '../models/dining_session_models.dart';

/// Splits the flat list of open tickets (`GET /api/pos/open-tickets`, one
/// row per Sale) into the walk-in/standalone ones and the open dining
/// sessions that group the rest — "Table 1: #101/#102/#103" collapses into
/// one [sessions] entry here instead of three separate [individual] cards.
///
/// A ticket only ever "belongs" to a session if its own id appears in that
/// session's [DiningSession.orders] list. A table ticket whose session
/// hasn't shown up in [sessions] yet (e.g. the session has nothing billable
/// right now — still pending review) falls through to [individual] instead
/// of being hidden, so nothing a cashier needs to act on ever disappears —
/// see `DiningSessionService.listEligibleOpenBills` (backend) for exactly
/// when a session qualifies for that list.
///
/// This never merges, splits, or mutates any [HeldOrder]/Sale — it's a pure
/// read-side regrouping of what's already loaded, exactly like
/// [DiningSession] itself never touches the underlying Sales.
class GroupedHeldTickets {
  const GroupedHeldTickets({required this.individual, required this.sessions});

  /// Walk-in tickets, plus any table ticket whose session isn't (yet)
  /// reflected in the loaded [DiningSession] list — rendered exactly like
  /// today, one card per ticket.
  final List<HeldOrder> individual;

  /// Every open dining session that has at least one of [individual]'s
  /// sibling tickets grouped under it — rendered as one combined card each.
  final List<DiningSession> sessions;
}

GroupedHeldTickets groupHeldTicketsBySession(
  List<HeldOrder> tickets,
  List<DiningSession> sessions,
) {
  final Set<int> groupedSaleIds = {
    for (final session in sessions)
      for (final order in session.orders) order.saleId,
  };

  final individual = tickets
      .where((ticket) => !groupedSaleIds.contains(ticket.id))
      .toList();

  final ticketIds = tickets.map((t) => t.id).toSet();
  final relevantSessions = sessions
      .where(
        (session) =>
            session.orders.any((order) => ticketIds.contains(order.saleId)),
      )
      .toList();

  return GroupedHeldTickets(individual: individual, sessions: relevantSessions);
}

/// The still-open [HeldOrder] for [saleId] among [tickets], if any — used to
/// let tapping an individual order inside a session card resume it via the
/// existing single-Sale `HeldTicketNotifier.restoreTicket` flow. Returns
/// null for an order that's no longer open (already PAID/CREDIT/VOID, so it
/// dropped out of `GET /api/pos/open-tickets`) — callers should render such
/// an order as a plain, non-interactive row instead of a broken tap target.
HeldOrder? heldOrderForSale(List<HeldOrder> tickets, int saleId) {
  for (final ticket in tickets) {
    if (ticket.id == saleId) return ticket;
  }
  return null;
}
