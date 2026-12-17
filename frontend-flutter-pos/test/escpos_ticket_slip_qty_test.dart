// Regression coverage for a bug reported from real hardware: an all-English
// single-item kitchen ticket slip (the "+print" button on a cart row — see
// cart_items_list.dart's `_printItem`) printed with the "Qty" column header
// and the item's own quantity value both missing. A second, unrelated print
// from the same feature showed an item's name as garbled placeholder glyphs
// instead of the real characters.
//
// Both were specific to `EscPosReceiptBuilder`'s "fast native ESC/POS text"
// path, which a plain-English/ASCII ticket slip is eligible for the same as
// any other pure-Latin receipt:
//  - the Qty column used `generator.row()`/`PosColumn`, whose column
//    boundaries are fixed to a share of the *physical* paper width while
//    each column's character budget shrinks with the print-scale font
//    multiplier (`esc_pos_utils_plus`'s `Generator._getCharWidth`) — at a
//    large enough scale the narrow column's budget collapses and the
//    library silently defers/drops its content.
//  - the name corruption pointed at a Latin-1 encoding mismatch for some
//    character in the item name, printing placeholder glyphs instead of
//    throwing or falling back.
//
// Both only ever showed up on a ticket slip because every OTHER ticket slip
// in this app has always had Khmer content somewhere, which already forces
// the bitmap-image path (real Flutter text shaping → raster, no column math
// or Latin-1 encoding involved) — nothing had printed an all-Latin ticket
// slip through the native-text path before the single-item print button
// made one possible.
//
// The fix: a ticket slip is a handful of lines printed occasionally, not a
// potentially-long receipt printed often, so the native-text throughput
// optimization isn't worth its reliability cost here — `build()` now routes
// EVERY ticket slip through the bitmap path unconditionally, regardless of
// language or ASCII-safety. A full (non-slip) receipt is unaffected and
// keeps the fast path.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/escpos_receipt_builder.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_profile.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_bitmap_renderer.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_view_model.dart';
import 'package:image/image.dart' as img;

class _FakeBitmapRenderer extends ReceiptBitmapRenderer {
  int renderCalls = 0;

  @override
  Future<img.Image> render(
    BuildContext context,
    ReceiptViewModel receipt,
    PrinterPaperSize paperSize, {
    double scaleOffset = 0,
  }) async {
    renderCalls++;
    return img.Image(width: paperSize.dotWidth, height: 24);
  }
}

ReceiptViewModel _receipt({
  required bool isTicketSlip,
  String name = 'anchor',
}) =>
    ReceiptViewModel(
      language: AppLanguage.en,
      businessName: 'KAKNNEA POS',
      invoiceNumber: '',
      date: '',
      time: '',
      tableNumber: 'B1',
      // Explicit ASCII currency — a null currency resolves to riel `៛`,
      // which would route to the bitmap path on its own merits regardless
      // of this test's `isTicketSlip` value, making the comparison between
      // the two meaningless.
      currencyCode: 'USD',
      lines: [
        ReceiptLineViewModel(
            name: name, qty: 1, unitPrice: 4000, lineTotal: 4000),
      ],
      subtotal: 4000,
      total: 4000,
      footer: 'Thank you',
      isBill: true,
      isDineIn: true,
      isTicketSlip: isTicketSlip,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<BuildContext> pumpContext(WidgetTester tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        ctx = context;
        return const SizedBox();
      }),
    ));
    return ctx;
  }

  testWidgets(
      'an all-English ticket slip always rasterizes, never the native-text path',
      (tester) async {
    final ctx = await pumpContext(tester);
    final fake = _FakeBitmapRenderer();
    final builder = EscPosReceiptBuilder(bitmapRenderer: fake);
    final receipt = _receipt(isTicketSlip: true);
    expect(receipt.containsKhmer, isFalse,
        reason: 'this must be forced to bitmap by isTicketSlip alone, not '
            'by any Khmer content sneaking into the fixture');

    await tester.runAsync(() => builder.build(ctx, receipt, PrinterPaperSize.mm80));

    expect(fake.renderCalls, 1,
        reason: 'ticket slips always rasterize regardless of language — '
            'the native-text path has shown two unrelated reliability bugs '
            'on this document type');
  });

  testWidgets(
      'an all-English FULL receipt (not a ticket slip) still uses the fast '
      'native-text path', (tester) async {
    final ctx = await pumpContext(tester);
    final fake = _FakeBitmapRenderer();
    final builder = EscPosReceiptBuilder(bitmapRenderer: fake);
    final receipt = _receipt(isTicketSlip: false);

    await tester.runAsync(() => builder.build(ctx, receipt, PrinterPaperSize.mm80));

    expect(fake.renderCalls, 0,
        reason: 'the throughput optimization is unaffected for a normal '
            'priced receipt — only the ticket slip forces bitmap');
  });
}
