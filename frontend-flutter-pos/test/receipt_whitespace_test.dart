// Regression coverage for excess blank paper above the header and below the
// footer of printed receipts and kitchen slips:
//  - `generator.cut()` hardcodes a 5-line feed before the cut;
//    `thermalCutBytes` replaces it with a short, configurable feed.
//  - the rendered bitmap carried the widget spacers plus the renderer's own
//    inset as blank rows; `trimVerticalWhitespace` crops it to the ink bounds.
import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/escpos_receipt_builder.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_profile.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_bitmap_renderer.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_view_model.dart';
import 'package:image/image.dart' as img;

class _FakeBitmapRenderer extends ReceiptBitmapRenderer {
  @override
  Future<img.Image> render(
    BuildContext context,
    ReceiptViewModel receipt,
    PrinterPaperSize paperSize, {
    double scaleOffset = 0,
  }) async =>
      img.Image(width: paperSize.dotWidth, height: 24);
}


bool _endsWith(List<int> bytes, List<int> tail) {
  if (bytes.length < tail.length) return false;
  final start = bytes.length - tail.length;
  for (var i = 0; i < tail.length; i++) {
    if (bytes[start + i] != tail[i]) return false;
  }
  return true;
}

img.Image _page({required int inkFrom, required int inkTo, int height = 100}) {
  final image = img.Image(width: 16, height: height, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(255, 255, 255, 255));
  for (var y = inkFrom; y <= inkTo; y++) {
    image.setPixelRgba(3, y, 0, 0, 0, 255);
  }
  return image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('thermalCutBytes', () {
    test('feeds only kThermalCutFeedLines before the full-cut command',
        () async {
      final generator = Generator(
          PaperSize.mm80, await CapabilityProfile.load());

      final bytes = thermalCutBytes(generator);

      expect(bytes,
          [...generator.feed(kThermalCutFeedLines), ...kThermalCutCommand]);
      expect(kThermalCutCommand, [0x1D, 0x56, 0x30]);
      // ~15mm: enough for the last row to clear the blade (2 lines sliced it).
      expect(kThermalCutFeedLines, greaterThanOrEqualTo(4));
    });

    test('is shorter than the library cut(), which feeds 5 lines', () async {
      final generator = Generator(
          PaperSize.mm80, await CapabilityProfile.load());

      expect(thermalCutBytes(generator).length,
          lessThan(generator.cut().length));
    });

    testWidgets('a built receipt ends with the short feed + cut, not cut()',
        (tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (context) {
          ctx = context;
          return const SizedBox();
        }),
      ));
      final receipt = ReceiptViewModel(
        language: AppLanguage.en,
        businessName: 'KAKNNEA POS',
        invoiceNumber: 'TKT-1',
        date: '',
        time: '',
        tableNumber: 'B1',
        currencyCode: 'USD',
        lines: const [
          ReceiptLineViewModel(
              name: 'anchor', qty: 1, unitPrice: 4000, lineTotal: 4000),
        ],
        subtotal: 4000,
        total: 4000,
        footer: 'Thank you',
        isBill: true,
        isDineIn: true,
        isTicketSlip: true,
      );

      final bytes = (await tester.runAsync(() =>
          EscPosReceiptBuilder(bitmapRenderer: _FakeBitmapRenderer())
              .build(ctx, receipt, PrinterPaperSize.mm80)))!;
      final profile = (await tester.runAsync(CapabilityProfile.load))!;
      final generator = Generator(PaperSize.mm80, profile);

      expect(_endsWith(bytes, thermalCutBytes(generator)), isTrue);
      expect(_endsWith(bytes, generator.cut()), isFalse);
    });
  });

  group('ReceiptBitmapRenderer.trimVerticalWhitespace', () {
    test('crops blank rows above and below, keeping only the margin', () {
      final trimmed = ReceiptBitmapRenderer.trimVerticalWhitespace(
          _page(inkFrom: 40, inkTo: 60),
          marginPx: 4);

      expect(trimmed.height, 21 + 4 + 4);
      expect(trimmed.width, 16);
    });

    test('keeps the ink itself intact', () {
      final trimmed = ReceiptBitmapRenderer.trimVerticalWhitespace(
          _page(inkFrom: 40, inkTo: 60),
          marginPx: 4);

      // First inked row is now `marginPx` rows from the top.
      expect(trimmed.getPixel(3, 4).r, 0);
      expect(trimmed.getPixel(3, 3).r, 255);
      expect(trimmed.getPixel(3, trimmed.height - 5).r, 0);
      expect(trimmed.getPixel(3, trimmed.height - 4).r, 255);
    });

    test('never crops into the image when ink is near an edge', () {
      final image = _page(inkFrom: 1, inkTo: 98);

      final trimmed =
          ReceiptBitmapRenderer.trimVerticalWhitespace(image, marginPx: 8);

      expect(trimmed.height, 100);
    });

    test('a fully blank image is returned unchanged', () {
      final blank = _page(inkFrom: 0, inkTo: -1, height: 30);

      expect(ReceiptBitmapRenderer.trimVerticalWhitespace(blank),
          same(blank));
    });

    test('a thin single-row receipt keeps that row', () {
      final trimmed = ReceiptBitmapRenderer.trimVerticalWhitespace(
          _page(inkFrom: 50, inkTo: 50),
          marginPx: 2);

      expect(trimmed.height, 5);
      expect(trimmed.getPixel(3, 2).r, 0);
    });
  });

  group('reverse feed (ESC j)', () {
    Future<List<int>> build(WidgetTester tester, EscPosReceiptBuilder builder) async {
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (context) {
          ctx = context;
          return const SizedBox();
        }),
      ));
      final receipt = ReceiptViewModel(
        language: AppLanguage.en,
        businessName: 'KAKNNEA POS',
        invoiceNumber: 'TKT-1',
        date: '',
        time: '',
        currencyCode: 'USD',
        lines: const [
          ReceiptLineViewModel(
              name: 'anchor', qty: 1, unitPrice: 4000, lineTotal: 4000),
        ],
        subtotal: 4000,
        total: 4000,
        footer: 'Thank you',
        isTicketSlip: true,
      );
      return (await tester.runAsync(
          () => builder.build(ctx, receipt, PrinterPaperSize.mm80)))!;
    }

    int indexOfSequence(List<int> bytes, List<int> seq) {
      for (var i = 0; i <= bytes.length - seq.length; i++) {
        var match = true;
        for (var j = 0; j < seq.length; j++) {
          if (bytes[i + j] != seq[j]) {
            match = false;
            break;
          }
        }
        if (match) return i;
      }
      return -1;
    }

    test('reverseFeedBytes is ESC j n', () {
      expect(reverseFeedBytes(64), [0x1B, 0x6A, 64]);
    });

    test('0 or less sends nothing, and the value is clamped to one byte', () {
      expect(reverseFeedBytes(0), isEmpty);
      expect(reverseFeedBytes(-5), isEmpty);
      expect(reverseFeedBytes(999), [0x1B, 0x6A, 255]);
    });

    test('is off by default — generic USB printers garble the job with it', () {
      expect(kReverseFeedDots, 0);
    });

    testWidgets('when enabled, is sent after the reset and before the raster',
        (tester) async {
      final bytes = await build(
          tester,
          EscPosReceiptBuilder(
              bitmapRenderer: _FakeBitmapRenderer(), reverseFeedDots: 64));

      final reset = indexOfSequence(bytes, [0x1B, 0x40]);
      final reverse = indexOfSequence(bytes, [0x1B, 0x6A, 64]);
      final raster = indexOfSequence(bytes, [0x1D, 0x76, 0x30]);
      expect(reverse, greaterThan(reset));
      expect(reverse, lessThan(raster));
    });

    testWidgets('the default builder sends no ESC j at all', (tester) async {
      final bytes = await build(
          tester, EscPosReceiptBuilder(bitmapRenderer: _FakeBitmapRenderer()));

      expect(indexOfSequence(bytes, [0x1B, 0x6A]), -1);
    });
  });
}
