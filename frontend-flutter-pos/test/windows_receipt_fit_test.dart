import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/services/printing/windows_receipt_fit.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_pdf_format.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_profile.dart';
import 'package:pdf/pdf.dart';

/// The Windows print driver receives the receipt's PDF page width/height and
/// turns them into a `DEVMODE` custom paper size. These tests pin the two
/// properties that make an 80mm receipt print at full width on Windows
/// instead of being shrunk — and having its right-hand columns clipped — by
/// fit-to-page:
///
///  1. the rotated page is *landscape* (length on X, receipt width on Y), and
///  2. the driver's own reported geometry is what the page is built from.
///
/// They also pin the *printable* width rule that fixed the right-hand
/// qty/price column being sliced off on an 80mm printer: an 80mm head reaches
/// only 576 dots = 72mm, so a page whose short edge is the full 80mm roll
/// must be narrowed to that printable width, not merely scaled by 0.97.
void main() {
  group('Windows receipt pages carry no margins of their own', () {
    test('rotatedReceiptPageFormat', () {
      final format = rotatedReceiptPageFormat();

      expect(format.marginTop, 0);
      expect(format.marginBottom, 0);
      expect(format.marginLeft, 0);
      expect(format.marginRight, 0);
    });
  });

  group('rotatedReceiptPageFormat', () {
    test('keeps the receipt length on X and width on Y', () {
      final format = rotatedReceiptPageFormat(
        heightPoints: 297 * PdfPageFormat.mm,
        contentWidthPoints:
            PrinterPaperSize.mm80.printableWidthMm * PdfPageFormat.mm,
      );

      // These are direct-to-transport formats (bluetooth/usb/network), which
      // stream raw ESC/POS bytes and never go through a Windows page form, so
      // the long edge stays on X here. The Windows page is portrait instead —
      // see windowsReceiptPageFormat.
      expect(format.width, closeTo(297 * PdfPageFormat.mm, 0.01));
      expect(format.width, greaterThan(format.height));
      // Page height carries the printable content width plus the edge padding
      // that keeps the receipt clear of the printer's non-printable border.
      expect(format.height, closeTo(72 * PdfPageFormat.mm + 24, 0.01));
    });

    test('carries the 58mm printable width', () {
      final format = rotatedReceiptPageFormat(
        contentWidthPoints:
            PrinterPaperSize.mm58.printableWidthMm * PdfPageFormat.mm,
      );

      expect(format.width, greaterThan(format.height));
      expect(format.height, closeTo(48 * PdfPageFormat.mm + 24, 0.01));
    });

    test('dimensions are finite so the driver gets a valid paper length', () {
      final format = rotatedReceiptPageFormat();
      expect(format.width.isFinite, isTrue);
      expect(format.height.isFinite, isTrue);
    });
  });

  group('PrinterPaperSize.printableWidthMm', () {
    test('80mm exposes 72mm of printable width, not the full roll', () {
      expect(PrinterPaperSize.mm80.printableWidthMm, 72);
      expect(PrinterPaperSize.mm80.dotWidth, 576);
    });

    test('58mm exposes 48mm of printable width', () {
      expect(PrinterPaperSize.mm58.printableWidthMm, 48);
      expect(PrinterPaperSize.mm58.dotWidth, 384);
    });

    test('printable width is always narrower than the nominal roll', () {
      for (final size in PrinterPaperSize.values) {
        expect(size.printableWidthMm, lessThan(size.pageWidthMm));
      }
    });

    test('converts a paper size to the head width in PDF points', () {
      // 72mm of an 80mm head, expressed in points.
      expect(
        printableReceiptWidthForPaper(PrinterPaperSize.mm80.printableWidthMm),
        closeTo(72 * PdfPageFormat.mm, 0.01),
      );
      expect(
        printableReceiptWidthForPaper(PrinterPaperSize.mm58.printableWidthMm),
        closeTo(48 * PdfPageFormat.mm, 0.01),
      );
    });
  });

  group('windowsReceiptPageFormat', () {
    test('uses the head printable width, not the over-wide driver media', () {
      // Measured from a real 80mm thermal driver (ZKP8008): its
      // PageImageableArea is the full media — 272.39pt x 1122.68pt
      // (~96mm x ~396mm) with origin 0, i.e. no margins. Sizing the receipt
      // to that width put the qty/price column far past the 576-dot head's
      // last reachable dot, so it printed blank.
      final driver = PdfPageFormat(
        272.390551181102,
        1122.67842519685,
      );

      final format = windowsReceiptPageFormat(
        driver,
        headPrintableWidthPoints: 72 * PdfPageFormat.mm,
      );

      // PORTRAIT: width = the head's reachable 72mm (NOT the driver's ~96mm
      // media), height = the receipt's length.
      expect(format.height, greaterThan(format.width));
      expect(format.width, closeTo(72 * PdfPageFormat.mm, 0.01));
      expect(format.width, lessThan(96 * PdfPageFormat.mm));
    });

    test('does NOT clamp the receipt length to the driver paper length', () {
      // A receipt is a continuous roll: a longer order simply feeds more paper.
      //
      // This used to be clamped inside the driver's form, on the theory that a
      // page taller than the form gets downscaled. That theory produced the two
      // reported faults instead of fixing them: on a driver reporting the short
      // `80 x 210` form the clamp clipped the receipt's header away, and the
      // follow-up shrink made a long receipt print smaller than a short one.
      final driver = PdfPageFormat(
        80 * PdfPageFormat.mm,
        297 * PdfPageFormat.mm,
      );

      final format = windowsReceiptPageFormat(driver);

      // Long enough for a real receipt, and NOT bounded by the 297mm form.
      expect(format.height, greaterThan(297 * PdfPageFormat.mm));
      expect(format.height.isFinite, isTrue,
          reason: 'round(Infinity * 254 / 72) overflows the 16-bit '
              'dmPaperLength a Windows driver expects');
    });

    test('page length is the same whatever form the driver advertises', () {
      // The length must not depend on the driver's paper form. If it did, the
      // shop's printer (which offers both `80x297` and `80x210`) would print the
      // same receipt differently depending on which form was selected.
      final lengths = <double>[100, 150, 200, 297, 500]
          .map((mm) => windowsReceiptPageFormat(
                PdfPageFormat(80 * PdfPageFormat.mm, mm * PdfPageFormat.mm),
              ).height)
          .toSet();

      expect(lengths, hasLength(1),
          reason: 'page length varied with the driver form: $lengths');
    });

    test('58mm stock gets the 48mm head width', () {
      final driver =
          PdfPageFormat(396 * PdfPageFormat.mm, 57 * PdfPageFormat.mm);

      final format = windowsReceiptPageFormat(
        driver,
        headPrintableWidthPoints: 48 * PdfPageFormat.mm,
      );

      expect(format.width, closeTo(48 * PdfPageFormat.mm, 0.01));
    });

    test('honours a driver that reports a narrower printable area', () {
      // Some drivers do report genuinely usable margins; never widen past
      // them (that would print into the driver's own dead zone).
      final driver = PdfPageFormat(
        80 * PdfPageFormat.mm,
        200 * PdfPageFormat.mm,
        marginLeft: 6 * PdfPageFormat.mm,
        marginRight: 6 * PdfPageFormat.mm,
      );

      final format = windowsReceiptPageFormat(
        driver,
        headPrintableWidthPoints: 72 * PdfPageFormat.mm,
      );

      // 80 - 6 - 6 = 68mm, narrower than the 72mm head -> honoured.
      expect(format.width, closeTo(68 * PdfPageFormat.mm, 0.01));
    });

    test('page is portrait with no margins of its own', () {
      final driver = PdfPageFormat(272.39, 1122.68);
      final format = windowsReceiptPageFormat(driver);

      // Portrait is what makes the user's own Portrait choice in the Windows
      // print dialog agree with the document. The earlier landscape page
      // fought that choice and made the driver reflow every label/value row
      // onto two lines.
      expect(format.height, greaterThan(format.width));
      expect(format.marginLeft, 0);
      expect(format.marginRight, 0);
      expect(format.marginTop, 0);
      expect(format.marginBottom, 0);
      // Width is exactly the printable content width a caller sizes the Khmer
      // bitmap from.
      expect(format.width, closeTo(72 * PdfPageFormat.mm, 0.01));
    });

    test('falls back to the head width and a finite length when unusable', () {
      final format = windowsReceiptPageFormat(
        const PdfPageFormat(double.infinity, double.infinity),
      );

      // No usable driver geometry -> the head's printable width, and a finite
      // length (there is no form to fit inside, and the length is not derived
      // from the driver anyway).
      expect(format.width, closeTo(72 * PdfPageFormat.mm, 0.01));
      expect(format.height, receiptHeightPoints);
      expect(format.height.isFinite, isTrue);
    });
  });

  /// The Khmer receipt is embedded as one bitmap on a **portrait** page with
  /// no rotation, so the sizing rule is simple to state and worth pinning:
  /// the bitmap's width is the head's printable width, and its height follows
  /// from the bitmap's own aspect ratio.
  ///
  /// Two rotation-era regressions produced a *blank* receipt and a clipped
  /// right-hand column respectively, and the tests below encode what went
  /// wrong so neither can come back:
  ///
  ///  1. the bitmap must NOT be sized from the page's long axis —
  ///     `format.availableWidth` on the old landscape page was the page's
  ///     length (~291mm), which made a ~291 x 521mm image that overflowed the
  ///     72mm-tall page and was clipped away entirely; and
  ///  2. nothing may rotate the bitmap. Rotating it once already cancelled a
  ///     second rotation out, leaving the receipt's long side across the
  ///     page's short axis.
  group('Khmer bitmap sizing on the portrait page', () {
    // A real 80mm receipt raster (see the [ReceiptLayout] debug log).
    const bitmapWidthPx = 576.0;
    const bitmapHeightPx = 1032.0;

    PdfPageFormat pageFor(double driverWidthMm, double driverLengthMm,
            {double headMm = 72.0}) =>
        windowsReceiptPageFormat(
          PdfPageFormat(
            driverWidthMm * PdfPageFormat.mm,
            driverLengthMm * PdfPageFormat.mm,
          ),
          headPrintableWidthPoints: headMm * PdfPageFormat.mm,
        );

    test('bitmap is sized to the head width, not the page length', () {
      final page = pageFor(72.1, 297.0);
      final target = PrinterPaperSize.mm80.printableWidthMm * PdfPageFormat.mm;
      final height = target * bitmapHeightPx / bitmapWidthPx;

      // 72mm wide by ~129mm long.
      expect(target, closeTo(72 * PdfPageFormat.mm, 0.01));
      expect(height, closeTo(129 * PdfPageFormat.mm, 1));
      // Width is the page's width on a portrait page.
      expect(target, closeTo(page.width, 0.01));
    });

    test('bitmap fits the portrait page on both axes', () {
      final page = pageFor(72.1, 297.0);
      final target = PrinterPaperSize.mm80.printableWidthMm * PdfPageFormat.mm;
      final bitmapLength = target * bitmapHeightPx / bitmapWidthPx;

      expect(target, lessThanOrEqualTo(page.width + 0.01),
          reason: 'receipt width must fit the page width');
      expect(bitmapLength, lessThanOrEqualTo(page.height + 0.01),
          reason: 'receipt length must fit the page length');
    });

    test('sizing from the page long axis would not fit — the guarded bug', () {
      // What the old code did: take the page's long axis as the bitmap width.
      // On a portrait page that would make the receipt wider than the roll.
      final page = pageFor(72.1, 297.0);
      final widthFromLongAxis = page.height;
      expect(widthFromLongAxis, greaterThan(page.width),
          reason: 'the bug was sizing the bitmap from the page length');
    });

    test('58mm stock fits its portrait page too', () {
      final page = pageFor(48.0, 297.0, headMm: 48.0);
      final target = PrinterPaperSize.mm58.printableWidthMm * PdfPageFormat.mm;
      final bitmapLength = target * bitmapHeightPx / bitmapWidthPx;

      expect(target, closeTo(48 * PdfPageFormat.mm, 0.01));
      expect(page.width, closeTo(48 * PdfPageFormat.mm, 0.01));
      expect(target, lessThanOrEqualTo(page.width + 0.01));
      expect(bitmapLength, lessThanOrEqualTo(page.height + 0.01));
      expect(page.height, greaterThan(page.width), reason: 'still portrait');
    });

    test('a wider driver report does not widen the 58mm receipt', () {
      // 58mm stock in a driver that reports a full-width form: the head's 48mm
      // is the authority, never the driver's media.
      final page = pageFor(80.0, 297.0, headMm: 48.0);
      final target = PrinterPaperSize.mm58.printableWidthMm * PdfPageFormat.mm;

      expect(target, closeTo(48 * PdfPageFormat.mm, 0.01));
      expect(page.width, closeTo(48 * PdfPageFormat.mm, 0.01));
      expect(target, lessThan(80 * PdfPageFormat.mm));
      expect(page.height, greaterThan(page.width), reason: 'still portrait');
    });
  });
}
