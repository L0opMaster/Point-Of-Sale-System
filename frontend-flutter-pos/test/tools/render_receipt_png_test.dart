// Renders the receipt exactly as the print pipeline does — via
// ReceiptBitmapRenderer, the same renderer/width/scale the Khmer raster path
// uses — and writes it to a PNG so the OUTPUT can be inspected directly
// instead of reasoning about the widget tree.
//
// Run: flutter test test/tools/render_receipt_png_test.dart
// Writes: build/receipt_debug.png
//
// This exists because repeated fixes to the receipt layout were made by
// reasoning about widgets and none of them visibly reached the paper. Measuring
// the rendered artifact is the only reliable way to see what the printer gets.
@Tags(['slow'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_profile.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_bitmap_renderer.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_view_model.dart';
import 'package:image/image.dart' as img;

ReceiptViewModel _receipt() {
  final lines = <ReceiptLineViewModel>[
    const ReceiptLineViewModel(
        name: 'ABC ម្ហូបខ្មែរ', qty: 1, unitPrice: 7500, lineTotal: 7500),
    const ReceiptLineViewModel(
        name: 'ABC ម្ហូបចិន', qty: 1, unitPrice: 9000, lineTotal: 9000),
  ];
  final subtotal = lines.fold(0.0, (s, l) => s + l.lineTotal);
  return ReceiptViewModel(
    language: AppLanguage.km,
    businessName: 'KAKNNEA POS System',
    address: 'Phnom Penh, Cambodia',
    phone: '+855 23 123 456',
    invoiceNumber: 'SR-2026-00027',
    date: '30/09/2026',
    time: '14:21',
    cashierName: 'Owner User',
    lines: lines,
    subtotal: subtotal,
    total: subtotal,
    paidAmount: subtotal,
    currencyCode: 'KHR',
    footer: 'Thank you for your purchase!',
  );
}

void _tests() {
  testWidgets('render the receipt to a PNG for inspection', (tester) async {
    // A real BuildContext with an Overlay, which ReceiptBitmapRenderer needs.
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        ctx = context;
        return const Scaffold(body: SizedBox.shrink());
      }),
    ));
    await tester.pumpAndSettle();

    const renderer = ReceiptBitmapRenderer();
    final image = await renderer.renderImage(
      ctx,
      _receipt(),
      PrinterPaperSize.mm80,
    );

    final dir = Directory('build');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final out = File('build/receipt_debug.png');
    out.writeAsBytesSync(img.encodePng(image));

    // ignore: avoid_print
    print('WROTE ${out.absolute.path} '
        '(${image.width}x${image.height}px, '
        '${(image.width * 25.4 / 576).toStringAsFixed(1)}mm wide at 576 dots)');
  });
}

/// A debugging tool, not a unit test: it can run for minutes, so a plain `flutter test` skips it.
/// Run it on purpose with `RUN_SLOW_TESTS=1 flutter test test/tools/render_receipt_png_test.dart`.
void main() {
  if (Platform.environment['RUN_SLOW_TESTS'] != '1') {
    test('slow tool (set RUN_SLOW_TESTS=1 to run)', () {},
        skip: 'slow debugging tool - set RUN_SLOW_TESTS=1');
    return;
  }
  _tests();
}
