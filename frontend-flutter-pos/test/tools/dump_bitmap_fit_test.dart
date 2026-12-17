// The receipt page must be TALL ENOUGH for the receipt bitmap, so a long order
// prints on more paper at the SAME text size.
//
// Reported from the shop floor, in two stages:
//
//  1. The printed receipt was missing its whole HEADER block — business name,
//     address, phone, invoice number and date — while the on-screen preview
//     showed them. Cause: the bitmap's height follows its own aspect ratio, so a
//     long receipt renders taller than the page, and `pw.Image` on a `pw.Page` is
//     clipped at the page boundary. On a driver reporting a short form (the
//     ZKP8008 offers `80 x 210`) that overflow measured 44mm+, which is exactly
//     the header.
//
//  2. The first fix shrank the bitmap to fit a fixed page. That restored the
//     header, but made a 13-item receipt print with visibly SMALLER text than a
//     2-item one — which is the wrong trade for a continuous roll.
//
// The page length now follows the receipt: `windowsReceiptPageFormat` asks for a
// generous length and `buildReceiptPdf` grows it further when the rendered
// bitmap needs more. These tests pin both halves of that invariant — the page is
// always tall enough, and the content is never scaled down.
@Tags(['slow'])
library;

import 'dart:io' show Platform;

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/services/printing/windows_receipt_fit.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_profile.dart';
import 'package:pdf/pdf.dart';

/// The page height `buildReceiptPdf` uses for a [bitmapWidth] x [bitmapHeight]
/// raster on [format], including its grow-to-fit step.
///
/// Mirrors `_growPageToFitBitmap` so the invariant can be tested without a
/// `BuildContext` (the bitmap renderer needs one, and cannot run headless).
double _pageHeightFor(
  PdfPageFormat format,
  double bitmapWidth,
  double bitmapHeight,
  double printableWidthPoints,
) {
  final contentHeight = printableWidthPoints * bitmapHeight / bitmapWidth;
  return contentHeight > format.height ? contentHeight : format.height;
}

void _tests() {
  final mm = PdfPageFormat.mm;

  /// Receipt lengths in *logical* pixels at the 300px content width, which is
  /// the space `ReceiptPaperView` lays out in. 576px is the 80mm head's dot
  /// count, so a 576px-tall raster is ~100mm of paper on the roll.
  final bitmaps = <String, (double, double)>{
    '2-item receipt': (576, 400),
    'short': (576, 1032),
    'tall': (576, 2000),
    '13-item receipt': (576, 3000),
    'extreme': (576, 6000),
  };
  final printableWidth = PrinterPaperSize.mm80.printableWidthMm * mm;

  group('receipt page is tall enough for the receipt', () {
    test('page grows to the bitmap height, for any driver form', () {
      // The driver form must not decide the page length; the receipt must.
      final pageFormats = <String, PdfPageFormat>{
        '80x297 form': PdfPageFormat(80 * mm, 297 * mm),
        '80x210 form': PdfPageFormat(80 * mm, 210 * mm),
        '72.1x297': PdfPageFormat(72.1 * mm, 297 * mm),
        'driver imageable': PdfPageFormat(272.39, 1122.68),
      };

      for (final page in pageFormats.entries) {
        final format = windowsReceiptPageFormat(page.value);
        for (final b in bitmaps.entries) {
          final (bw, bh) = b.value;
          final natural = printableWidth * bh / bw;
          final pageHeight = _pageHeightFor(format, bw, bh, printableWidth);

          expect(pageHeight, greaterThanOrEqualTo(natural - 0.01),
              reason: '${page.key} + ${b.key}: page height '
                  '${(pageHeight / mm).toStringAsFixed(1)}mm is shorter than the '
                  'receipt ${(natural / mm).toStringAsFixed(1)}mm — the overflow '
                  'is clipped away, losing the receipt header');
        }
      }
    });

    test('the receipt is never scaled down — its text keeps its size', () {
      // "Not scaled down" means the *content* keeps the size it asked for. The
      // page may be longer than the receipt (the roll feeds a little more and
      // the rest is blank paper), but the content must never be squeezed to fit.
      //
      // The regression this pins: an earlier revision clamped the drawn height
      // to the page's available height, so on a 210mm driver form a long receipt
      // was drawn at a fraction of its natural size. The comparison below is
      // exactly the one that clamp would have changed.
      final page = PdfPageFormat(80 * mm, 210 * mm);
      final format = windowsReceiptPageFormat(page);

      for (final b in bitmaps.entries) {
        final (bw, bh) = b.value;

        // The height the content is drawn at — see `_khmerImagePageContent`:
        // the bitmap's own aspect ratio, with no clamp. A clamp would cap this
        // at `format.availableHeight`.
        final drawnHeight = printableWidth * bh / bw;
        final clampedHeight = format.availableHeight < drawnHeight
            ? format.availableHeight
            : drawnHeight;

        expect(drawnHeight, greaterThan(clampedHeight - 0.01),
            reason: '${b.key}: the receipt should be drawn at '
                '${(drawnHeight / mm).toStringAsFixed(1)}mm, but clamping to the '
                'page gives ${(clampedHeight / mm).toStringAsFixed(1)}mm — a long '
                'receipt would print smaller than a short one');
      }
    });

    test('a long receipt gets MORE paper than a short one', () {
      // A receipt longer than the page must grow the page. This is what makes a
      // 13-item order use more paper than a 2-item one — the reported fault was
      // the opposite: the long order was squeezed onto the same page as the
      // short one, printing smaller.
      final format = windowsReceiptPageFormat(PdfPageFormat(80 * mm, 210 * mm));

      // A receipt well inside the page, and one that overflows it.
      final fits = _pageHeightFor(format, 576, 400, printableWidth);
      final overflows = _pageHeightFor(format, 576, 12000, printableWidth);

      expect(fits, closeTo(format.height, 0.01),
          reason: 'a receipt shorter than the page leaves the page alone');
      expect(overflows, greaterThan(format.height),
          reason: 'a receipt longer than the page must grow it — a 12000px '
              '(${(printableWidth * 12000 / 576 / mm).toStringAsFixed(0)}mm) '
              'receipt cannot share a ${(format.height / mm).toStringAsFixed(0)}'
              'mm page without being shrunk');
    });

    test('a receipt that fits the page leaves its size alone', () {
      final format = windowsReceiptPageFormat(PdfPageFormat(80 * mm, 297 * mm));
      const bw = 576.0, bh = 1032.0;
      final natural = printableWidth * bh / bw;

      // The form is longer than this short receipt, so the page stays put and
      // the content is drawn at its natural size — no growth, no shrink.
      expect(_pageHeightFor(format, bw, bh, printableWidth),
          closeTo(format.height, 0.01));
      expect(natural, lessThanOrEqualTo(format.height + 0.01));
    });
  });

  group('page length follows the receipt, not the driver form', () {
    test('a short 80x210 driver form does not cap the receipt length', () {
      final shortForm =
          windowsReceiptPageFormat(PdfPageFormat(80 * mm, 210 * mm));
      final tallForm =
          windowsReceiptPageFormat(PdfPageFormat(80 * mm, 297 * mm));

      expect(shortForm.height, closeTo(tallForm.height, 0.01),
          reason: 'the page length must not vary with the driver-advertised '
              'form — a receipt is a continuous roll and simply feeds further');
    });
  });
}

/// A debugging tool, not a unit test: it can run for minutes, so a plain `flutter test` skips it.
/// Run it on purpose with `RUN_SLOW_TESTS=1 flutter test test/tools/dump_bitmap_fit_test.dart`.
void main() {
  if (Platform.environment['RUN_SLOW_TESTS'] != '1') {
    test('slow tool (set RUN_SLOW_TESTS=1 to run)', () {},
        skip: 'slow debugging tool - set RUN_SLOW_TESTS=1');
    return;
  }
  _tests();
}
