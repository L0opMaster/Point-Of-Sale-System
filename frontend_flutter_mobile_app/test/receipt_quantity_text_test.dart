// A receipt must show the quantity that was sold. Quantities used to be printed with toStringAsFixed(0), so a 0.375 kg
// line printed "0" and 1.5 printed "2". The native ESC/POS text path is used for an all-ASCII receipt, so the quantity
// text can be read from the bytes it produces.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/providers/language_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/printing/escpos_receipt_builder.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/printing/printer_profile.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/printing/receipt_bitmap_renderer.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/printing/receipt_view_model.dart';

class _NoBitmap extends ReceiptBitmapRenderer {}

ReceiptViewModel _receipt(double qty) => ReceiptViewModel(
      language: AppLanguage.en,
      businessName: 'KAKNNEA POS',
      invoiceNumber: 'INV-1',
      date: '2031-01-01',
      time: '10:00',
      tableNumber: 'B1',
      currencyCode: 'USD',
      lines: [
        ReceiptLineViewModel(name: 'Rice', qty: qty, unitPrice: 4000, lineTotal: 4000),
      ],
      subtotal: 4000,
      total: 4000,
      footer: 'Thank you',
      isBill: true,
      isDineIn: true,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<String> printed(WidgetTester tester, double qty) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        ctx = context;
        return const SizedBox();
      }),
    ));
    final builder = EscPosReceiptBuilder(bitmapRenderer: _NoBitmap());
    final bytes = await tester.runAsync(() => builder.build(ctx, _receipt(qty), PrinterPaperSize.mm80));
    return String.fromCharCodes(bytes!.where((b) => b >= 32 && b < 127));
  }

  testWidgets('a fractional quantity is printed in full', (tester) async {
    final text = await printed(tester, 0.375);
    expect(text.contains('0.375'), isTrue, reason: 'the receipt should show 0.375');
  });

  testWidgets('1.5 is printed as 1.5, not rounded to 2', (tester) async {
    final text = await printed(tester, 1.5);
    expect(text.contains('1.5 x') || text.contains('1.5'), isTrue);
    expect(text.contains(' 2 x'), isFalse);
  });

  testWidgets('a whole quantity is still printed without decimals', (tester) async {
    final text = await printed(tester, 3);
    expect(text.contains('3 x') || text.contains('3'), isTrue);
    expect(text.contains('3.0'), isFalse);
  });
}
