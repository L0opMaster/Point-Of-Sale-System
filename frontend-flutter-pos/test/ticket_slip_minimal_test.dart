// The compact pre-payment ticket slip shows ONLY the table, the ticket number,
// the order status and the item/qty lines — and absolutely no prices.
//
// Requested plainly: "on print ticket before pay i want only table, ticket
// number, order status (dine in, take away, delivery), item and qty. everything
// don't descrip delete it".
//
// ## Why this test measures the RENDERED widget
//
// The risk here is a *deletion* regression: a price or total reappearing on a
// picking slip that is meant to carry no money at all. Asserting on the
// `ReceiptViewModel` would not catch that — the model still holds
// subtotal/total (it must, because `ReceiptViewModel` requires them), so a
// model-level assertion would pass while the printed slip showed a total. These
// tests render the real widget and assert on what is actually painted.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/currency_utils.dart';
import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_labels.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_view_model.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/receipt_paper_view.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';

late AppLocalizations _l10n;

ReceiptViewModel _slip({bool slip = true}) => ReceiptViewModel(
      language: AppLanguage.km,
      businessName: 'KAKNNEA POS',
      address: 'Phnom Penh, Cambodia',
      phone: '+855 23 123 456',
      website: 'kaknnea.com',
      invoiceNumber: 'TKT-2026-00038',
      date: '30/09/2026',
      time: '16:21:56',
      cashierName: 'Owner User',
      tableNumber: 'T1',
      orderMode: OrderMode.dineIn,
      lines: const [
        ReceiptLineViewModel(
            name: 'ABC Cola', qty: 2, unitPrice: 9000, lineTotal: 18000),
        ReceiptLineViewModel(
            name: 'ABC Water', qty: 1, unitPrice: 7500, lineTotal: 7500),
      ],
      subtotal: 25500,
      total: 25500,
      paidAmount: 0,
      currencyCode: 'USD',
      exchangeRateKhr: 4050,
      localKhrUsdRate: 4050,
      footer: 'Thank you for your purchase!',
      isBill: true,
      isDineIn: true,
      isTicketSlip: slip,
      labels: ReceiptLabels.fromL10n(_l10n),
    );

Future<void> _pump(WidgetTester tester, ReceiptViewModel r) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: SizedBox(width: 300, child: ReceiptContent(receipt: r)),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    _l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  group('ticket slip — what it SHOWS', () {
    testWidgets('shows the table, ticket number, order status, items and qtys',
        (tester) async {
      await _pump(tester, _slip());

      // Table.
      expect(find.text('T1'), findsWidgets,
          reason: 'the table must be on the slip — it is how the runner '
              'identifies the order');

      // Ticket number.
      expect(find.text('TKT-2026-00038'), findsOneWidget,
          reason: 'the ticket number must be on the slip');

      // Order status (Dine In / Take Away / Delivery).
      expect(find.text(_slip().labels.dineIn), findsWidgets,
          reason: 'the order status must be on the slip');

      // Items and their quantities.
      expect(find.text('ABC Cola'), findsOneWidget);
      expect(find.text('ABC Water'), findsOneWidget);
      expect(find.text('2'), findsWidgets,
          reason: 'the quantity must be on the slip');
      expect(find.text('1'), findsWidgets);

      // Column headings.
      expect(find.text(_slip().labels.item), findsOneWidget);
      expect(find.text(_slip().labels.qty), findsOneWidget);
    });
  });

  group('ticket slip — what it must NOT show', () {
    testWidgets('shows NO prices, totals or subtotals', (tester) async {
      final r = _slip();
      await _pump(tester, r);

      // Every money string the full bill would render.
      final money = <String>{
        formatAmount(18000, 'USD'),
        formatAmount(7500, 'USD'),
        formatAmount(25500, 'USD'),
        r.fmt(18000),
        r.fmt(7500),
        r.fmt(25500),
      }.where((s) => s.isNotEmpty);

      for (final m in money) {
        expect(find.text(m), findsNothing,
            reason: 'a picking slip must carry no money at all, but "$m" '
                'was painted');
      }

      // The Total/Subtotal LABELS must be absent too — a bare "Total" heading
      // with no number is just as much of a bill as one with a number.
      expect(find.text(r.labels.total), findsNothing,
          reason: '"Total" must not appear on a slip with no total');
      expect(find.text(r.labels.subtotal), findsNothing);
    });

    testWidgets('shows NO business details', (tester) async {
      await _pump(tester, _slip());

      expect(find.text('KAKNNEA POS'), findsNothing,
          reason: 'no business name on a picking slip');
      expect(find.text('Phnom Penh, Cambodia'), findsNothing);
      expect(find.text('+855 23 123 456'), findsNothing,
          reason: 'no phone number on a picking slip');
      expect(find.text('kaknnea.com'), findsNothing);
    });

    testWidgets('shows NO date, time or cashier', (tester) async {
      await _pump(tester, _slip());

      expect(find.text('30/09/2026'), findsNothing);
      expect(find.text('16:21:56'), findsNothing);
      expect(find.text('Owner User'), findsNothing);
    });

    testWidgets('shows NO payment status, disclaimer, rate or footer',
        (tester) async {
      final r = _slip();
      await _pump(tester, r);

      // "UNPAID" would be nonsense next to no amount due.
      expect(find.text(r.labels.unpaid), findsNothing,
          reason: 'a slip with no total must not declare a payment status');
      expect(find.text(r.labels.paymentStatus), findsNothing);
      expect(find.text(r.labels.billDisclaimer), findsNothing);
      expect(find.text(r.labels.billCashierNotice), findsNothing);
      expect(find.text(r.labels.billHeaderTitle), findsNothing,
          reason: 'no PRE-PAYMENT BILL banner');
      expect(find.text(r.labels.poweredBy), findsNothing);
      expect(find.text('Thank you for your purchase!'), findsNothing);
    });

    testWidgets('the SAME receipt without the slip flag DOES show prices',
        (tester) async {
      // Guards against the slip assertions passing for the wrong reason — e.g.
      // because the money text never renders in this harness at all. The
      // identical model with `isTicketSlip: false` must show its total.
      final r = _slip(slip: false);
      await _pump(tester, r);

      expect(find.text(r.labels.total), findsWidgets,
          reason: 'the full bill must still show its Total — if this fails, '
              'the "no prices" assertions above prove nothing');
      expect(find.text('KAKNNEA POS'), findsOneWidget);
    });
  });

  group('ticket slip — a normal (non-session) ticket', () {
    // A plain held ticket has no table for a takeaway order, and its order
    // status comes from `orderMode` rather than a table. The slip must still
    // show the status and the item/qtys, with no prices.
    testWidgets('takeaway ticket shows status, items and qtys but no prices',
        (tester) async {
      final r = ReceiptViewModel(
        language: AppLanguage.km,
        businessName: 'KAKNNEA POS',
        invoiceNumber: '#028',
        date: '30/09/2026',
        time: '16:21:56',
        cashierName: 'Owner User',
        tableNumber: null, // takeaway — no table
        orderMode: OrderMode.takeaway,
        lines: const [
          ReceiptLineViewModel(
              name: 'ABC Cola', qty: 1, unitPrice: 7500, lineTotal: 7500),
          ReceiptLineViewModel(
              name: 'ABC Water', qty: 2, unitPrice: 9000, lineTotal: 18000),
        ],
        subtotal: 25500,
        total: 25500,
        paidAmount: 0,
        currencyCode: 'USD',
        footer: 'Thank you for your purchase!',
        isBill: true,
        isDineIn: false,
        isTicketSlip: true,
        labels: ReceiptLabels.fromL10n(_l10n),
      );
      await _pump(tester, r);

      // Required content.
      expect(find.text('#028'), findsOneWidget);
      expect(find.text(r.labels.takeaway), findsOneWidget,
          reason: 'the order status must appear on a takeaway slip');
      expect(find.text('ABC Cola'), findsOneWidget);
      expect(find.text('ABC Water'), findsOneWidget);
      expect(find.text(r.labels.item), findsOneWidget);
      expect(find.text(r.labels.qty), findsOneWidget);

      // No money, and no empty table line.
      expect(find.text(r.fmt(25500)), findsNothing);
      expect(find.text(r.labels.total), findsNothing);
      expect(find.text('T1'), findsNothing,
          reason: 'a takeaway slip must omit the table line entirely');
      expect(find.text('KAKNNEA POS'), findsNothing);
    });
  });

  group('ticket slip — a session slip holding several tickets', () {
    /// A session slip: several tickets, grouped, no prices anywhere.
    ReceiptViewModel sessionSlip() => ReceiptViewModel(
          language: AppLanguage.km,
          businessName: 'KAKNNEA POS',
          invoiceNumber: 'Session #4',
          date: '30/09/2026',
          time: '16:21:22',
          cashierName: 'Owner User',
          tableNumber: 'T1',
          orderMode: OrderMode.dineIn,
          lines: const [
            ReceiptLineViewModel(
                name: 'ABC Cola', qty: 2, unitPrice: 9000, lineTotal: 18000),
            ReceiptLineViewModel(
                name: 'ABC Water', qty: 1, unitPrice: 7500, lineTotal: 7500),
          ],
          ticketGroups: [
            ReceiptTicketGroup(
              ticketNumber: 'TKT-2026-00037',
              lines: const [
                ReceiptLineViewModel(
                    name: 'ABC Cola',
                    qty: 2,
                    unitPrice: 9000,
                    lineTotal: 18000),
              ],
              subtotal: 18000,
              discountAmount: 0,
              total: 18000,
            ),
            ReceiptTicketGroup(
              ticketNumber: 'TKT-2026-00038',
              lines: const [
                ReceiptLineViewModel(
                    name: 'ABC Water',
                    qty: 1,
                    unitPrice: 7500,
                    lineTotal: 7500),
              ],
              subtotal: 7500,
              discountAmount: 0,
              total: 7500,
            ),
          ],
          subtotal: 25500,
          total: 25500,
          paidAmount: 0,
          currencyCode: 'USD',
          footer: 'Thank you for your purchase!',
          isBill: true,
          isDineIn: true,
          isTicketSlip: true,
          labels: ReceiptLabels.fromL10n(_l10n),
        );

    testWidgets('labels every ticket it holds, with no prices', (tester) async {
      final r = sessionSlip();
      await _pump(tester, r);

      // Both ticket numbers, so a multi-order table stays readable.
      expect(find.text('TKT-2026-00037'), findsOneWidget);
      expect(find.text('TKT-2026-00038'), findsOneWidget);

      // Both tickets' items.
      expect(find.text('ABC Cola'), findsOneWidget);
      expect(find.text('ABC Water'), findsOneWidget);

      // Still no money at all.
      expect(find.text(r.labels.total), findsNothing);
      expect(find.text(r.labels.subtotal), findsNothing);
      expect(find.text(r.fmt(18000)), findsNothing);
      expect(find.text(r.fmt(7500)), findsNothing);
      expect(find.text(r.labels.unpaid), findsNothing);
    });

    testWidgets('each ticket gets its own Item/Qty heading', (tester) async {
      // With two tickets the headings repeat, so each block's columns are
      // self-describing rather than one ambiguous run of numbers.
      await _pump(tester, sessionSlip());

      expect(find.text(_slip().labels.item), findsNWidgets(2),
          reason: 'each of the 2 tickets needs its own Item heading');
      expect(find.text(_slip().labels.qty), findsNWidgets(2));
    });
  });

  group('an item name with no spaces to wrap at', () {
    // Reported from real hardware: a single unbroken run of characters with
    // nowhere to naturally break (a long SKU-like name, or a repeated
    // character like "aaaaaaaaaaaaaaaaaaa") printed with the Qty column
    // missing entirely — while a Khmer name, also one unbroken "word" by the
    // same definition, printed fine. Both go through the same bitmap
    // renderer; the difference was the item name wrapping across the
    // `_Text` widget's default 2 lines. Fixed by capping the ticket slip's
    // item name to a single line, same as its fixed-height Qty column
    // neighbor — see `_Text.maxLines`.
    ReceiptViewModel longNameSlip() => ReceiptViewModel(
          language: AppLanguage.en,
          businessName: 'KAKNNEA POS',
          invoiceNumber: 'TKT-2026-00099',
          date: '30/09/2026',
          time: '16:21:56',
          tableNumber: 'T1',
          orderMode: OrderMode.dineIn,
          lines: const [
            ReceiptLineViewModel(
                name: 'aaaaaaaaaaaaaaaaaaa', qty: 1, unitPrice: 1, lineTotal: 1),
          ],
          subtotal: 1,
          total: 1,
          footer: 'Thank you',
          isBill: true,
          isDineIn: true,
          isTicketSlip: true,
          labels: ReceiptLabels.fromL10n(_l10n),
        );

    testWidgets('still shows the Qty value next to it', (tester) async {
      await _pump(tester, longNameSlip());

      expect(find.textContaining('aaaaaaaaaaaaaaaaaaa'), findsOneWidget);
      expect(find.text('1'), findsOneWidget,
          reason: 'the quantity must survive a name with no wrap point');
    });

    testWidgets('the name itself is capped to a single line', (tester) async {
      await _pump(tester, longNameSlip());

      final nameFinder = find.textContaining('aaaaaaaaaaaaaaaaaaa');
      expect(tester.widget<Text>(nameFinder).maxLines, 1);
    });
  });
}
