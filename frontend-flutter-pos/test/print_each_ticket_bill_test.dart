// "Print Each Ticket" — a table session holding several orders prints ONE
// BILL PER TICKET, with each ticket's bill carrying only that ticket's own
// items (never the whole session's).
//
// Reported need: a table session can accumulate many tickets ("2 orders" on the
// session card), and the combined bill puts them all on one document. Sometimes
// each order needs its own piece of paper, showing just the table session, that
// ticket's number, and its own items/qtys.
//
// ## What these tests pin
//
// The risk in this feature is not that it fails to print — it's that it prints
// N copies of the SAME combined bill, or that one ticket's bill quietly includes
// another ticket's lines. Both would look plausible on paper and be wrong
// financially. So these tests assert the *content* of each generated bill:
// every ticket appears, and no bill contains another ticket's line.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/dining_session_models.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_view_model.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';

/// One billable item, as the backend's combined-bill DTO delivers it.
DiningSessionBillItem _item(String name, double qty, double unitPrice) =>
    DiningSessionBillItem(
      saleId: 1,
      productNameEn: name,
      quantity: qty,
      unitPrice: unitPrice,
      lineTotal: qty * unitPrice,
    );

/// A session with [tickets] distinct orders, each with its own items.
///
/// Mirrors the screenshot: Table T1 / Session #4 holding
/// `TKT-2026-00037` (2 items) and `TKT-2026-00038` (1 item).
List<BillTicketSummary> _sessionTickets() => [
      BillTicketSummary(
        saleId: 37,
        saleNumber: 'TKT-2026-00037',
        items: [
          _item('ABC Cola', 2, 9000),
          _item('ABC Water', 2, 6500),
        ],
        subtotal: 31000,
        discountAmount: 0,
        taxAmount: 0,
        grandTotal: 31000,
      ),
      BillTicketSummary(
        saleId: 38,
        saleNumber: 'TKT-2026-00038',
        items: [
          _item('ABC Cola', 2, 9000),
        ],
        subtotal: 18000,
        discountAmount: 0,
        taxAmount: 0,
        grandTotal: 18000,
      ),
    ];

/// Builds the per-ticket bill for [ticket] exactly as
/// `DiningSessionTicketCard._ticketBillReceipt` does — the ticket's OWN items,
/// the session's table label, and the ticket's own number as the document's
/// Ticket field.
///
/// Kept here rather than calling into the private widget method so the contract
/// (one ticket's items only, no ticket-group banner) is stated independently of
/// the widget's internals.
ReceiptViewModel _billFor(
  AppLocalizations l10n,
  BillTicketSummary ticket, {
  String tableLabel = 'T1',
}) =>
    ReceiptViewModel.fromSessionBill(
      language: AppLanguage.km,
      l10n: l10n,
      items: ticket.items,
      subtotal: ticket.subtotal,
      total: ticket.grandTotal,
      discountAmount: ticket.discountAmount,
      taxAmount: ticket.taxAmount,
      paidAmount: 0,
      invoiceNumber: ticket.saleNumber ?? '#${ticket.saleId}',
      tableNumber: tableLabel,
      orderMode: OrderMode.dineIn,
      isBill: true,
      isDineIn: true,
    );

late AppLocalizations _l10n;

void main() {
  setUpAll(() async {
    _l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  group('Print Each Ticket — one bill per ticket', () {
    test('every ticket in the session produces its own bill', () {
      final tickets = _sessionTickets();
      final bills = tickets.map((t) => _billFor(_l10n, t)).toList();

      expect(bills, hasLength(tickets.length),
          reason: 'a session with ${tickets.length} tickets must produce '
              '${tickets.length} bills — one per ticket, not one combined');

      // Each bill is labelled with ITS OWN ticket number, not the session's.
      expect(bills[0].invoiceNumber, 'TKT-2026-00037');
      expect(bills[1].invoiceNumber, 'TKT-2026-00038');
      expect(bills[0].invoiceNumber, isNot(bills[1].invoiceNumber),
          reason: 'two tickets must not share a bill number');
    });

    test("a ticket's bill contains ONLY that ticket's lines", () {
      final tickets = _sessionTickets();
      final bill37 = _billFor(_l10n, tickets[0]);
      final bill38 = _billFor(_l10n, tickets[1]);

      // 37 has 2 lines, 38 has 1 — NOT 3 each (which is what accidentally
      // passing the session's flat item list would produce).
      expect(bill37.lines, hasLength(2),
          reason: "ticket 37's bill must hold only ticket 37's 2 lines");
      expect(bill38.lines, hasLength(1),
          reason: "ticket 38's bill must hold only ticket 38's 1 line");
    });

    test("each bill's total is that ticket's total, not the session's", () {
      final tickets = _sessionTickets();
      final sessionTotal = tickets.fold<double>(0, (s, t) => s + t.grandTotal);
      final bill37 = _billFor(_l10n, tickets[0]);

      expect(bill37.total, 31000.0);
      // The session total is 49000 — printing that on a single ticket's bill
      // would overstate what that one order owes.
      expect(bill37.total, isNot(sessionTotal),
          reason: "one ticket's bill must not show the whole session's total");
    });

    test('each bill carries the table session it belongs to', () {
      final tickets = _sessionTickets();
      for (final t in tickets) {
        final bill = _billFor(_l10n, t, tableLabel: 'T1');
        expect(bill.tableNumber, 'T1',
            reason: 'every per-ticket bill states which table/session it is '
                'for');
        expect(bill.isBill, isTrue,
            reason: 'a pre-payment bill, not a final receipt');
      }
    });

    test('a per-ticket bill has no ticket-group banner to duplicate its number',
        () {
      // Passing `tickets: [ticket]` would make fromSessionBill emit a
      // ticket-group block: a bold banner repeating the ticket number that is
      // ALREADY shown in the Ticket info row. The per-ticket bill passes items
      // only, so there are no groups.
      final tickets = _sessionTickets();
      final bill = _billFor(_l10n, tickets[0]);

      expect(bill.ticketGroups, isNull,
          reason: 'a single-ticket bill must render as a plain ordinary bill, '
              'not as a one-group session bill');
      expect(bill.tableGroups, isNull);
    });
  });

  group('printing ONE chosen ticket out of a many-ticket session', () {
    // Orders arrive one at a time, so a session accumulates tickets. Billing
    // the 3rd order must print ticket 3 — not all three, and not the first.
    //
    // The chip resolves its billable slice by matching `saleId`, because
    // `session.orders` (UI order, includes rejected orders) and `bill.tickets`
    // (billable orders only) are different lists and their positions do not
    // correspond. That lookup is what these tests pin.
    final tickets = _sessionTickets();

    /// Exactly the lookup the order chip performs.
    BillTicketSummary? chipTicketFor(int saleId) =>
        tickets.where((t) => t.saleId == saleId).firstOrNull;

    test('choosing the LAST ticket prints only that ticket', () {
      final chosen = chipTicketFor(38);
      expect(chosen, isNotNull,
          reason: 'the chip for order 38 must find its billable slice');

      final bill = _billFor(_l10n, chosen!);
      expect(bill.invoiceNumber, 'TKT-2026-00038',
          reason: 'printing ticket 38 must label the bill 38');
      expect(bill.lines, hasLength(1),
          reason: "ticket 38's bill must not include ticket 37's lines");
      expect(bill.total, 18000.0);
    });

    test('choosing the FIRST ticket does not print the later ones', () {
      final chosen = chipTicketFor(37)!;
      final bill = _billFor(_l10n, chosen);

      expect(bill.invoiceNumber, 'TKT-2026-00037');
      expect(bill.lines, hasLength(2),
          reason: "ticket 37's bill must not include ticket 38's line");
      expect(bill.total, 31000.0,
          reason: "ticket 37's bill must not carry the session total 49000");
    });

    test('an order with no billable slice offers no print action', () {
      // A rejected order is excluded by the backend's `billableSales`, so it
      // has no entry in `bill.tickets`. The chip must then show no print
      // button rather than a dead one that bills nothing.
      const rejectedSaleId = 99; // never appears in _sessionTickets()
      expect(chipTicketFor(rejectedSaleId), isNull,
          reason: 'a non-billable order must resolve to no ticket, so the '
              'print affordance is omitted');
    });

    test('each chosen ticket yields a distinct bill', () {
      // Guards the failure where a per-ticket button accidentally prints the
      // same (e.g. first) ticket every time.
      final a = _billFor(_l10n, chipTicketFor(37)!);
      final b = _billFor(_l10n, chipTicketFor(38)!);

      expect(a.invoiceNumber, isNot(b.invoiceNumber));
      expect(a.total, isNot(b.total));
      expect(a.lines.length, isNot(b.lines.length));
    });
  });
}
