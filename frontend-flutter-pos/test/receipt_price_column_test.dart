// The printed/previewed receipt shows Item | Qty | Price | Total.
//
// The money columns are measured from the receipt's own numbers and are never
// shrunk (a truncated number on a financial document is a wrong number — see
// receipt_amount_truncation_test.dart). When two money columns would leave the
// item name too little room, the receipt falls back to the 3-column layout
// instead of crushing the name.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_profile.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_labels.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_layout_spec.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_view_model.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/receipt_paper_view.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';

late AppLocalizations _l10n;

ReceiptViewModel _receipt(List<ReceiptLineViewModel> lines) {
  final total = lines.fold(0.0, (s, l) => s + l.lineTotal);
  return ReceiptViewModel(
    language: AppLanguage.en,
    businessName: 'KAKNNEA POS',
    invoiceNumber: 'SR-1',
    date: '02/10/2026',
    time: '10:00:00',
    lines: lines,
    subtotal: total,
    total: total,
    paidAmount: total,
    footer: 'Thank you',
    labels: ReceiptLabels.fromL10n(_l10n),
  );
}

/// [asPrinted] mounts it the way `ReceiptBitmapRenderer` does for a real print:
/// print typography, the Khmer size boost, and the 282px of usable width an
/// 80mm receipt has once the head's dead border is taken off the 300px page.
Future<void> _pump(WidgetTester tester, ReceiptViewModel r,
    {bool asPrinted = false}) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: SizedBox(
          width: asPrinted ? 282 : 300,
          child: ReceiptContent(
            receipt: r,
            forPrint: asPrinted,
            typography: asPrinted
                ? PrinterPaperSize.mm80
                    .receiptTypography(scaleOffset: 0, forPrint: true)
                : null,
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

double _neededWidth(WidgetTester tester, Finder finder) {
  final text = tester.widget<Text>(finder);
  final painter = TextPainter(
    text: TextSpan(text: text.data, style: text.style),
    textDirection: TextDirection.ltr,
  )..layout();
  return painter.width;
}

/// The test binding's default font has far wider glyphs than the bundled
/// NotoSans, which would make every number look too wide for the Price column.
Future<void> _loadReceiptFonts() async {
  for (final entry in {
    'NotoSans': [
      'assets/fonts/NotoSans-Regular.ttf',
      'assets/fonts/NotoSans-Bold.ttf'
    ],
    'NotoSansKhmer': [
      'assets/fonts/NotoSansKhmer-Regular.ttf',
      'assets/fonts/NotoSansKhmer-Bold.ttf'
    ],
  }.entries) {
    final loader = FontLoader(entry.key);
    for (final asset in entry.value) {
      loader.addFont(rootBundle.load(asset));
    }
    await loader.load();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _loadReceiptFonts();
    _l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  ReceiptViewModel normalReceipt() => _receipt(const [
    ReceiptLineViewModel(
        name: 'ABC Cola', qty: 2, unitPrice: 25000, lineTotal: 50000),
    ReceiptLineViewModel(
        name: 'ABC Water', qty: 1, unitPrice: 7500, lineTotal: 7500),
  ]);

  group('Price column', () {
    testWidgets('shows Item, Qty, Price and Total headings', (tester) async {
      await _pump(tester, normalReceipt());

      expect(find.text('Item'), findsOneWidget);
      expect(find.text('Qty'), findsOneWidget);
      expect(find.text('Price'), findsOneWidget);
      expect(find.text('Total'), findsWidgets);
    });

    testWidgets('shows each line\'s unit price and its line total',
        (tester) async {
      await _pump(tester, normalReceipt());

      expect(find.text('៛25,000'), findsOneWidget, reason: 'unit price');
      expect(find.text('៛50,000'), findsOneWidget, reason: 'line total');
      expect(find.text('៛7,500'), findsWidgets);
    });

    testWidgets('the Price and Total headings sit over their numbers',
        (tester) async {
      await _pump(tester, normalReceipt());

      expect(tester.getTopRight(find.text('Price')).dx,
          closeTo(tester.getTopRight(find.text('៛25,000')).dx, 0.5));
      expect(
          tester.getTopRight(find.text('Total').first).dx,
          closeTo(tester.getTopRight(find.text('៛50,000')).dx, 0.5));
    });

    testWidgets('Price is left of Total, and Qty left of Price',
        (tester) async {
      await _pump(tester, normalReceipt());

      final qty = tester.getTopRight(find.text('Qty')).dx;
      final price = tester.getTopRight(find.text('Price')).dx;
      final total = tester.getTopRight(find.text('Total').first).dx;
      expect(qty, lessThan(price));
      expect(price, lessThan(total));
    });

    testWidgets('no price or total is given less width than it needs',
        (tester) async {
      await _pump(tester, normalReceipt());

      for (final label in ['៛25,000', '៛50,000']) {
        final finder = find.text(label);
        expect(tester.getSize(finder).width,
            greaterThanOrEqualTo(_neededWidth(tester, finder)),
            reason: '$label would be clipped');
      }
    });

    testWidgets('Price x Qty equals the line total when a modifier adds cost',
        (tester) async {
      await _pump(
          tester,
          _receipt(const [
            ReceiptLineViewModel(
                name: 'Latte', qty: 2, unitPrice: 8000, lineTotal: 18000),
          ]));

      // 18,000 / 2 = 9,000 each, not the 8,000 base price.
      expect(find.text('៛9,000'), findsOneWidget);
      expect(find.text('៛8,000'), findsNothing);
    });
  });

  group('item name column', () {
    testWidgets('is limited so the money columns get the space',
        (tester) async {
      await _pump(
          tester,
          _receipt(const [
            ReceiptLineViewModel(
                name: 'ABC Cola', qty: 1, unitPrice: 25000, lineTotal: 25000),
            ReceiptLineViewModel(
                name: 'ABC Water', qty: 1, unitPrice: 28000, lineTotal: 28000),
          ]),
          asPrinted: true);

      // The Qty column starts right after the name column (5px gap).
      final nameWidth = tester.getTopLeft(find.text('Qty')).dx - 5;
      expect(nameWidth, lessThanOrEqualTo(282 * 0.35 + 1));
    });

    testWidgets('Total gets a wider column than Price', (tester) async {
      await _pump(
          tester,
          _receipt(const [
            ReceiptLineViewModel(
                name: 'ABC Cola', qty: 1, unitPrice: 25000, lineTotal: 25000),
            ReceiptLineViewModel(
                name: 'ABC Water', qty: 1, unitPrice: 28000, lineTotal: 28000),
          ]),
          asPrinted: true);

      expect(tester.getSize(find.text('Total').first).width,
          greaterThan(tester.getSize(find.text('Price')).width));
    });
  });

  group('at real print size', () {
    testWidgets('a typical receipt still gets the Price column',
        (tester) async {
      await _pump(
          tester,
          _receipt(const [
            ReceiptLineViewModel(
                name: 'ABC Cola', qty: 1, unitPrice: 25000, lineTotal: 25000),
            ReceiptLineViewModel(
                name: 'ABC Water', qty: 1, unitPrice: 28000, lineTotal: 28000),
          ]),
          asPrinted: true);

      expect(find.text('Price'), findsOneWidget);
    });
  });

  group('when the numbers are too wide for two money columns', () {
    testWidgets('falls back to the 3-column layout, keeping every amount',
        (tester) async {
      // At print size the riel symbol gets the printer-only Khmer boost, which
      // is what makes these numbers too wide for two columns.
      await _pump(
          tester,
          _receipt(const [
            ReceiptLineViewModel(
                name: 'Long product name ភេសជ្ជៈដបធំ',
                qty: 12,
                unitPrice: 99999999,
                lineTotal: 1199999988),
          ]),
          asPrinted: true);

      expect(find.text('Price'), findsNothing);
      expect(find.text('៛1,199,999,988'), findsWidgets,
          reason: 'the line total (and grand total) must still be printed');
      expect(find.text('Total'), findsWidgets);
    });
  });
}
