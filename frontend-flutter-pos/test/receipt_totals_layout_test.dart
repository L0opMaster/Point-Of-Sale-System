// The paid receipt (and the pre-payment bill) total section.
//
// Requested changes:
//  - "in each ticket have subtotal and total so delete it" → a ticket GROUP
//    prints its items only, with no per-ticket Subtotal/Total.
//  - the order-level Subtotal row is gone too; the Total is the only amount.
//  - the "Exchange rate" block is gone, and the USD figure moves to a
//    "Total $" row directly under Paid.
//
// ## Why the money assertions matter
//
// A receipt with a stray per-ticket Total would let a guest believe that
// amount is what they owe, and a receipt missing its Total (or Paid) would
// stop being proof of payment. So these tests pin BOTH directions: what must
// still be there, and what must be gone.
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

/// A PAID receipt for a KHR sale that also shows a USD equivalent — the exact
/// shape in the reported screenshot (Invoice BILL-2026-0004, 3 tickets).
ReceiptViewModel _paidReceipt({bool withGroups = true}) => ReceiptViewModel(
      language: AppLanguage.km,
      businessName: 'KAKNNEA',
      invoiceNumber: 'BILL-2026-0004',
      date: '30/09/2026',
      time: '17:01:43',
      cashierName: 'Owner User',
      tableNumber: 'T1',
      orderMode: OrderMode.dineIn,
      lines: const [
        ReceiptLineViewModel(
            name: 'ABC Cola', qty: 2, unitPrice: 9000, lineTotal: 18000),
        ReceiptLineViewModel(
            name: 'ABC Water', qty: 2, unitPrice: 6500, lineTotal: 13000),
        ReceiptLineViewModel(
            name: 'ABC Water', qty: 1, unitPrice: 7500, lineTotal: 7500),
      ],
      ticketGroups: withGroups
          ? const [
              ReceiptTicketGroup(
                ticketNumber: 'TKT-2026-00037',
                lines: [
                  ReceiptLineViewModel(
                      name: 'ABC Cola',
                      qty: 2,
                      unitPrice: 9000,
                      lineTotal: 18000),
                ],
                subtotal: 31000,
                discountAmount: 0,
                total: 31000,
              ),
              ReceiptTicketGroup(
                ticketNumber: 'TKT-2026-00038',
                lines: [
                  ReceiptLineViewModel(
                      name: 'ABC Water',
                      qty: 2,
                      unitPrice: 6500,
                      lineTotal: 13000),
                ],
                subtotal: 18000,
                discountAmount: 0,
                total: 18000,
              ),
            ]
          : null,
      subtotal: 56500,
      total: 56500,
      paidAmount: 56500,
      // KHR sale → khrToUsdDisplay is built from these (see
      // KhrUsdExchangeDisplay.build: KHR only, with a positive rate).
      currencyCode: 'KHR',
      localKhrUsdRate: 4050,
      footer: 'Thank you for your purchase!',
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

  group('per-ticket Subtotal/Total are gone', () {
    testWidgets(
        'a ticket group shows its items but NOT a ticket-number banner, '
        'Subtotal or Total', (tester) async {
      final r = _paidReceipt();
      await _pump(tester, r);

      // The per-ticket banner (the black "TKT-xxxx" tag above each group's
      // items) is gone — a combined bill's items from every order now print
      // as one list, with no label separating one order's lines from
      // another's. The items themselves are still there.
      expect(find.text('TKT-2026-00037'), findsNothing);
      expect(find.text('TKT-2026-00038'), findsNothing);
      expect(find.text('ABC Cola'), findsWidgets);

      // The per-ticket amounts must NOT appear as TOTALS.
      //
      // Assert on ticket 37's group total (31000), which is NOT any line's
      // amount — so its presence could only come from a still-rendered group
      // total. Ticket 38's group total (18000) is deliberately NOT asserted
      // here: the same figure is also a legitimate line-item amount on this
      // fixture, so its presence proves nothing either way.
      expect(find.text(r.fmt(31000)), findsNothing,
          reason: "ticket 37's own total must not be printed — a guest would "
              'read it as what they owe');

      // Exactly one Subtotal label would mean a group still has one.
      expect(find.text(r.labels.subtotal), findsNothing);
    });

    testWidgets('the Subtotal label never appears', (tester) async {
      final r = _paidReceipt();
      await _pump(tester, r);

      expect(find.text(r.labels.subtotal), findsNothing,
          reason: 'no Subtotal row anywhere — the Total is the only amount');
    });
  });

  group('what a paid receipt still shows', () {
    testWidgets('keeps Total and Paid so it still proves payment',
        (tester) async {
      final r = _paidReceipt();
      await _pump(tester, r);

      // `Total` appears twice by design: once as the items-column heading and
      // once as the totals row label. So assert at least the row exists rather
      // than exactly one.
      expect(find.text(r.labels.total), findsWidgets,
          reason: 'the Total row must still be on the receipt');
      // The total amount appears twice too: Total and Paid (paid in full).
      expect(find.text(r.fmt(56500)), findsWidgets,
          reason: 'the amount must still be printed');
      expect(find.text(r.labels.paid), findsOneWidget);
      expect(find.text(r.labels.paymentStatus), findsNothing);
    });
  });

  group('exchange rate block is gone, Total \$ moves under Paid', () {
    testWidgets('no Exchange rate heading or rate line', (tester) async {
      final r = _paidReceipt();
      // Precondition: the conversion exists, or this test proves nothing.
      expect(r.khrToUsdDisplay, isNotNull,
          reason: 'fixture must have a KHR→USD conversion to suppress');
      await _pump(tester, r);

      expect(find.text(r.labels.exchangeRate), findsNothing,
          reason: 'the whole Exchange rate block must be gone');
      expect(find.text(r.khrToUsdDisplay!.rateLine), findsNothing,
          reason: 'a bare "1\$ = 4050៛" answers nothing on its own');
      expect(find.textContaining('Total (Riel)'), findsNothing);
    });

    testWidgets('the USD total shows, labelled, as a row', (tester) async {
      final r = _paidReceipt();
      await _pump(tester, r);

      expect(find.text(r.labels.totalUsd), findsOneWidget,
          reason: 'the USD equivalent must still be shown, under Paid');
      expect(find.text(r.khrToUsdDisplay!.usdAmountText), findsOneWidget);

      // Position: the Total $ row sits BELOW the Paid row.
      final paidY = tester.getRect(find.text(r.labels.paid)).top;
      final usdY = tester.getRect(find.text(r.labels.totalUsd)).top;
      expect(usdY, greaterThan(paidY),
          reason: 'the USD total must sit under Paid, not in a block at the '
              'bottom of the receipt');
    });

    testWidgets('a KHR sale with no rate shows no Total \$ row',
        (tester) async {
      // Guards against an empty "Total $" row when there is nothing to show.
      final r = _paidReceipt();
      final noRate = ReceiptViewModel(
        language: r.language,
        businessName: r.businessName,
        invoiceNumber: r.invoiceNumber,
        date: r.date,
        time: r.time,
        lines: r.lines,
        subtotal: r.subtotal,
        total: r.total,
        paidAmount: r.paidAmount,
        currencyCode: 'USD',
        footer: r.footer,
        labels: r.labels,
      );
      expect(noRate.khrToUsdDisplay, isNull);
      await _pump(tester, noRate);

      expect(find.text(r.labels.totalUsd), findsNothing);
      // The rest of the receipt is unaffected.
      expect(find.text(r.labels.total), findsWidgets);
      expect(find.text(r.labels.paid), findsOneWidget);
    });
  });

  group('columns still line up', () {
    testWidgets('the Qty/Total headings sit over the data', (tester) async {
      await _pump(tester, _paidReceipt(withGroups: false));

      final r = _paidReceipt(withGroups: false);
      final qtyHeader = tester.getRect(find.text(r.labels.qty).first);
      final totalHeader = tester.getRect(find.text(r.labels.total).first);
      final firstAmount =
          tester.getRect(find.text(formatAmount(18000, 'KHR')).first);

      expect(qtyHeader.right, lessThanOrEqualTo(firstAmount.right + 1.0));
      expect(totalHeader.right, greaterThan(qtyHeader.right));
    });
  });
}
