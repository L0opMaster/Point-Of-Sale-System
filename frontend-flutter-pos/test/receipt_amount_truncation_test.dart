// Verifies that receipt AMOUNTS are never truncated.
//
// Reported from the shop floor: a printed receipt showed `៛7,5` and `៛16,5`
// instead of `៛7,500` and `៛16,500`. The amount column was a fixed 68px and
// `_Text` ellipsized, so a slightly-too-wide amount — e.g. after the
// printer-only Khmer size boost — was silently cut mid-number.
//
// A wrong number on a financial document is a correctness bug, not a cosmetic
// one.
//
// ## Why this measures geometry instead of matching text
//
// `find.text('៛16,500')` still matches when the widget *paints* `៛16,5`:
// `Text.data` holds the full string regardless of how it is rendered, so a
// text-matching assertion passes straight through the bug. That was verified
// by reverting the fix and watching a text-matching version of this file still
// pass.
//
// So the assertions compare the space the text was *given* against the space
// its full string *needs*. If the latter exceeds the former, the renderer must
// have dropped characters.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/currency_utils.dart';
import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/core/services/printing/print_typography.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_profile.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_layout_spec.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_view_model.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/receipt_paper_view.dart';

ReceiptViewModel _receipt() {
  final lines = <ReceiptLineViewModel>[
    const ReceiptLineViewModel(
        name: 'ABC ស្ករ', qty: 1, unitPrice: 7500, lineTotal: 7500),
    const ReceiptLineViewModel(
        name: 'ABC ស្ករ', qty: 1, unitPrice: 9000, lineTotal: 9000),
    // A large amount plus a long name: the combination that squeezed the
    // amount column and truncated it.
    const ReceiptLineViewModel(
        name: 'Long product name ភេសជ្ជៈដបធំ',
        qty: 12,
        unitPrice: 12550,
        lineTotal: 150600),
  ];
  final subtotal = lines.fold(0.0, (s, l) => s + l.lineTotal);
  return ReceiptViewModel(
    language: AppLanguage.km,
    businessName: 'KAKNNEA POS System',
    address: 'Phnom Penh, Cambodia',
    phone: '+855 23 123 456',
    invoiceNumber: 'SR-2026-00021',
    date: '30/09/2026',
    time: '14:21:00',
    cashierName: 'Owner User',
    lines: lines,
    subtotal: subtotal,
    total: subtotal,
    paidAmount: subtotal,
    currencyCode: 'KHR',
    footer: 'Thank you for your purchase!',
  );
}

Future<void> _pump(WidgetTester tester, double width) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: SizedBox(
          width: width,
          child: ReceiptContent(
            receipt: _receipt(),
            forPrint: true,
            typography: ReceiptTypography.forPrint(ReceiptFontSizes.mm80),
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

/// Rendered width available to the [Text] showing [label].
double _givenWidth(WidgetTester tester, String label) {
  final finder = find.text(label);
  expect(finder, findsWidgets, reason: 'no Text widget holds "$label"');
  final box = tester.renderObject<RenderBox>(finder.first);
  return box.size.width;
}

/// Width the full string [label] actually needs, measured with the same
/// [TextStyle] the widget uses.
double _neededWidth(WidgetTester tester, String label) {
  final widget = tester.widget<Text>(find.text(label).first);
  final painter = TextPainter(
    text: TextSpan(text: label, style: widget.style),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  return painter.width;
}

void _expectFits(WidgetTester tester, String label) {
  final given = _givenWidth(tester, label);
  final needed = _neededWidth(tester, label);
  expect(needed, lessThanOrEqualTo(given + 0.5),
      reason: '"$label" needs ${needed.toStringAsFixed(1)}px but was given '
          '${given.toStringAsFixed(1)}px — it is being truncated mid-number '
          '(e.g. "៛16,5" for "៛16,500")');
}

void main() {
  group('receipt amounts are never truncated', () {
    testWidgets('every line amount has enough width at 300 logical px',
        (tester) async {
      await _pump(tester, kReceiptContentWidth);
      for (final line in _receipt().lines) {
        _expectFits(tester, formatAmount(line.lineTotal, 'KHR'));
      }
    });

    testWidgets('amounts survive every plausible content width',
        (tester) async {
      // The columns are proportional precisely so this holds: the receipt is
      // rasterized at [kReceiptContentWidth], but a theme change or a future
      // paper size could render it at a different logical width. A hardcoded
      // pixel column would only be correct at one of these.
      for (final width in <double>[240, 280, 300, 320, 380]) {
        await _pump(tester, width);
        for (final line in _receipt().lines) {
          _expectFits(tester, formatAmount(line.lineTotal, 'KHR'));
        }
      }
    });

    testWidgets('the amount column is wide enough for the WIDEST amount',
        (tester) async {
      // Exercises the column at its design maximum rather than only with the
      // modest amounts of the default fixture.
      await _pump(tester, kReceiptContentWidth);
      _expectFits(tester, formatAmount(150600, 'KHR'));
    });

    testWidgets('totals have enough width too', (tester) async {
      await _pump(tester, kReceiptContentWidth);
      final r = _receipt();
      _expectFits(tester, formatAmount(r.subtotal, 'KHR'));
      _expectFits(tester, formatAmount(r.total, 'KHR'));
      _expectFits(tester, formatAmount(r.paidAmount, 'KHR'));
    });

    testWidgets('metadata values are not truncated either', (tester) async {
      // Reported from the shop floor: `Cashier: Owner User` printed as
      // `Owner U` and `Order Type: Dine In` as `Dine`.
      await _pump(tester, kReceiptContentWidth);
      final r = _receipt();
      _expectFits(tester, r.cashierName!);
      _expectFits(tester, r.invoiceNumber);
      _expectFits(tester, r.date);
      _expectFits(tester, r.time);
    });

    testWidgets('the Qty/Total headings sit over their data columns',
        (tester) async {
      // The headings used to be laid out independently of the data rows (a
      // bare `Spacer` in the header, an `Expanded` in each row), so `Qty` and
      // `Total` did not line up with the numbers beneath them and there were
      // large uneven gaps. Both are now built by the same `_itemColumns`.
      await _pump(tester, kReceiptContentWidth);
      final r = _receipt();
      final labels = r.labels;

      final qtyHeader = tester.getRect(find.text(labels.qty).first);
      final totalHeader = tester.getRect(find.text(labels.total).first);
      final firstQty = tester.getRect(find.text('1').first);
      final firstAmount = tester.getRect(
          find.text(formatAmount(r.lines.first.lineTotal, 'KHR')).first);

      // Right edges align: both columns are right-aligned, so the heading and
      // the value must share a right edge.
      expect(qtyHeader.right, closeTo(firstQty.right, 1.0),
          reason: 'Qty heading is not aligned over the quantity column');
      expect(totalHeader.right, closeTo(firstAmount.right, 1.0),
          reason: 'Total heading is not aligned over the amount column');
    });

    testWidgets('the Item column starts at the left edge', (tester) async {
      // The item name (and the `Item` heading) must stay flush with the left
      // edge of the paper — the columns were tightened by moving Qty and Total
      // toward the middle, not by indenting the left column.
      await _pump(tester, kReceiptContentWidth);
      final r = _receipt();
      final contentLeft = tester.getRect(find.text(r.businessName).first).left;

      final itemHeader = tester.getRect(find.text(r.labels.item).first);
      expect(itemHeader.left, closeTo(contentLeft, 1.0),
          reason: 'the Item column no longer starts at the left edge');
    });

    testWidgets('Qty and Total sit close to the Item column', (tester) async {
      // Not a large uneven gap: Qty is a few px from the item name's box and
      // Total a few px from Qty.
      await _pump(tester, kReceiptContentWidth);
      final r = _receipt();
      final labels = r.labels;

      final qtyHeader = tester.getRect(find.text(labels.qty).first);
      final totalHeader = tester.getRect(find.text(labels.total).first);

      // The gap between the Qty heading's right edge and the Total heading's
      // left edge is the inter-column gutter — small and equal to the constant.
      final gutter = totalHeader.left - qtyHeader.right;
      expect(gutter, lessThan(12.0),
          reason: 'excessive gap between Qty and Total headings: $gutter');
    });

    testWidgets('the Item/Qty/Total header labels are not truncated',
        (tester) async {
      // `Total` printed as `T` — the header reused the same fixed 68px column
      // the amounts did.
      await _pump(tester, kReceiptContentWidth);
      final labels = _receipt().labels;
      _expectFits(tester, labels.total);
      _expectFits(tester, labels.qty);
      _expectFits(tester, labels.item);
    });

    testWidgets('the Qty column width is set by the header, not the values',
        (tester) async {
      // Documents the tightest constraint on the Qty column so a future
      // "make the Qty column narrower" change has a number to check against.
      //
      // MEASURED at the print size: the `Qty` header is 33.6px wide and the
      // column is 37px (34 + 1% of 300), so there is only ~3.4px of slack —
      // which is why `_qtyColumnMinWidth` cannot simply be lowered. This test
      // fails if the header is given less than it needs, which is what a drop
      // to 30 (a 33px column) does.
      await _pump(tester, kReceiptContentWidth);
      final qty = _receipt().labels.qty;
      _expectFits(tester, qty);
    });

    testWidgets('a 3-digit quantity overflows the Qty column (known limit)',
        (tester) async {
      // NOT a regression — a pre-existing, deliberate boundary.
      //
      // The Qty column is sized for the `Qty` header + a normal 1-2 digit
      // quantity. A 3-digit quantity (`999`) measures ~48px at the item size,
      // wider than the ~37px column, so it overflows to the left of its box.
      //
      // This test exists so that behaviour is *recorded* rather than
      // discovered on a printed receipt, and so that nobody "fixes" it by
      // shrinking `_qtyColumnMinWidth` — that only clips the header while the
      // 3-digit number still overflows. Widening the column for real would mean
      // taking width from the item name.
      await _pump(tester, kReceiptContentWidth);
      final qtyColumnWidth = _givenWidth(tester, '1');

      final painter = TextPainter(
        text: TextSpan(
          text: '999',
          style: tester.widget<Text>(find.text('1').first).style,
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();

      expect(painter.width, greaterThan(qtyColumnWidth),
          reason: 'if a 3-digit quantity now fits, this note and '
              '`_qtyColumnMinWidth`\'s doc comment are stale — the column can '
              'be narrowed');
    });

    testWidgets('amounts have enough width at a narrow 58mm-equivalent size',
        (tester) async {
      await _pump(tester, 220);
      for (final line in _receipt().lines) {
        _expectFits(tester, formatAmount(line.lineTotal, 'KHR'));
      }
    });

    testWidgets('no content sits on the paper edge', (tester) async {
      // The bug: amounts were laid out flush to the paper edge (right=300 on a
      // 300px-wide receipt), where an 80mm thermal head cannot print — its
      // outer ~4mm is mechanically unreachable. The final digit of every amount
      // was therefore clipped (`៛16,500` → `៛16,5`).
      //
      // The print container now insets the content by [kReceiptEdgeInset] on
      // both sides, matching the ~4mm border `PrinterPaperSize
      // .printableWidthMm` already accounts for on the ESC/POS path.
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Container(
            width: kReceiptContentWidth,
            color: Colors.white,
            padding: const EdgeInsets.only(
              left: kReceiptLeftInset,
              right: kReceiptEdgeInset,
              top: 4,
              bottom: 4,
            ),
            child: ReceiptContent(
              receipt: _receipt(),
              forPrint: true,
              typography: ReceiptTypography.forPrint(ReceiptFontSizes.mm80),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final r = _receipt();

      // The rightmost amount must end at least [kReceiptEdgeInset] short of the
      // paper edge, not on it.
      final amountRect = tester.getRect(
          find.text(formatAmount(r.lines.last.lineTotal, 'KHR')).first);
      expect(amountRect.right,
          lessThanOrEqualTo(kReceiptContentWidth - kReceiptEdgeInset + 0.5),
          reason: 'an amount still reaches the paper edge '
              '(right=${amountRect.right}) — the head cannot print there and '
              'the last digit is clipped');

      // The left column gets only the small left margin, so the narrow paper
      // is not wasted on a double-width gutter.
      final itemRect = tester.getRect(find.text(r.lines.first.name).first);
      expect(itemRect.left, closeTo(kReceiptLeftInset, 0.5),
          reason: 'the left margin is ${itemRect.left}px, not the intended '
              'small ${kReceiptLeftInset}px — a large gap before the item '
              'names wastes the 72mm paper');
    });

    testWidgets('the right-edge clearance is at least the head dead zone',
        (tester) async {
      // The inset only fixes the clipping if it actually clears the head's
      // unreachable border on PAPER — a value that looks fine in logical pixels
      // can still be a fraction of a millimetre once rasterized. Convert the
      // rendered clearance to millimetres at the print resolution and assert it
      // covers the ~4mm the ESC/POS path models as unreachable
      // (576 dots - 72mm printable, i.e. 4mm each side of an 80mm roll).
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Container(
            width: kReceiptContentWidth,
            color: Colors.white,
            padding: const EdgeInsets.only(
              left: kReceiptLeftInset,
              right: kReceiptEdgeInset,
              top: 4,
              bottom: 4,
            ),
            child: ReceiptContent(
              receipt: _receipt(),
              forPrint: true,
              typography: ReceiptTypography.forPrint(ReceiptFontSizes.mm80),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final r = _receipt();
      final amountRect = tester.getRect(
          find.text(formatAmount(r.lines.last.lineTotal, 'KHR')).first);

      // Rendered clearance, in logical px.
      final clearancePx = kReceiptContentWidth - amountRect.right;

      // dots per logical px at the print resolution, then mm at 8 dots/mm.
      final dotsPerPx = PrinterPaperSize.mm80.dotWidth / kReceiptContentWidth;
      const dotsPerMm = 8.0;
      final clearanceMm = clearancePx * dotsPerPx / dotsPerMm;

      expect(clearanceMm, greaterThanOrEqualTo(4.0),
          reason:
              'only ${clearanceMm.toStringAsFixed(2)}mm of clearance at the '
              'right edge (${clearancePx.toStringAsFixed(1)}px); an 80mm head '
              'cannot print its outer ~4mm, so the last character is still '
              'clipped');
    });

    testWidgets('no layout overflow is reported', (tester) async {
      await _pump(tester, kReceiptContentWidth);
      expect(tester.takeException(), isNull,
          reason: 'receipt layout overflowed — content does not fit');
    });
  });
}
