// Inspects the EXACT page geometry the Windows print path produces, by parsing
// the finished PDF's own layout numbers rather than rasterizing it.
//
// Why this exists: five separate width/rotation defects shipped in the Windows
// receipt path, each found by reasoning about the widget tree rather than by
// looking at the output. This test looks at the *output* — it reads the PDF's
// page box and content stream and checks that the drawing operations stay
// inside the page, so "the receipt is clipped" or "the page is blank" becomes
// a failing assertion with numbers rather than another round of guesswork.
//
// Rasterizing via `Printing.raster` is not usable here: it needs a platform
// channel (and on Windows a real pdfium), neither of which exists inside a
// headless `flutter test`. Reading the page box and content stream is
// dependency-free and pins exactly the properties that broke: the page's
// orientation/size, and whether content overflows it.
import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/services/printing/windows_receipt_fit.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_profile.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// A page size from the PDF, in points.
class _PageBox {
  final double width, height;
  const _PageBox(this.width, this.height);

  double get widthMm => width / PdfPageFormat.mm;
  double get heightMm => height / PdfPageFormat.mm;

  @override
  String toString() =>
      '${widthMm.toStringAsFixed(1)}x${heightMm.toStringAsFixed(1)}mm';
}

/// Extracts the page size from the PDF's `/MediaBox`.
_PageBox _pageBoxOf(Uint8List bytes) {
  final latin = latin1.decode(bytes, allowInvalid: true);
  final matches =
      RegExp(r'/MediaBox\s*\[\s*([\d.]+)\s+([\d.]+)\s+([\d.]+)\s+([\d.]+)\s*\]')
          .allMatches(latin)
          .toList();
  if (matches.isEmpty) {
    throw StateError('No /MediaBox found in the generated PDF');
  }
  final m = matches.last;
  final x0 = double.parse(m.group(1)!);
  final y0 = double.parse(m.group(2)!);
  final x1 = double.parse(m.group(3)!);
  final y1 = double.parse(m.group(4)!);
  return _PageBox(x1 - x0, y1 - y0);
}

/// The content streams, inflated. `pdf` compresses them with FlateDecode, so
/// scanning the raw bytes finds no operators at all — the streams have to be
/// zlib-decoded first.
List<String> _decompressedStreams(Uint8List bytes) {
  final latin = latin1.decode(bytes, allowInvalid: true);
  final out = <String>[];
  var idx = 0;
  while (true) {
    final s = latin.indexOf('stream', idx);
    if (s < 0) break;
    final e = latin.indexOf('endstream', s);
    if (e < 0) break;
    var start = s + 6;
    if (start < latin.length && latin[start] == '\r') start++;
    if (start < latin.length && latin[start] == '\n') start++;
    try {
      out.add(latin1.decode(zlib.decode(bytes.sublist(start, e)),
          allowInvalid: true));
    } catch (_) {
      // Not a Flate stream (font/image data) — not content we care about.
    }
    idx = e + 9;
  }
  return out;
}

/// The largest absolute coordinate appearing in a positioning operator, across
/// all content streams — a coarse upper bound on where content was placed.
/// Catches content that overflows the page (and is therefore clipped) or is
/// missing entirely.
///
/// Both operators matter: `a b c d e f cm` carries the translation that places
/// the rotated frame on the page, and `x y Td` carries the text position
/// inside that frame. The original clipping showed up as a `cm` translation
/// smaller than the `Td` positions it had to contain.
class _ContentExtent {
  final double maxAbsX, maxAbsY;
  final int opCount;
  const _ContentExtent(this.maxAbsX, this.maxAbsY, this.opCount);

  @override
  String toString() => 'x<=${maxAbsX.toStringAsFixed(1)}pt '
      'y<=${maxAbsY.toStringAsFixed(1)}pt ops=$opCount';
}

_ContentExtent _contentExtentOf(Uint8List bytes) {
  var maxX = 0.0, maxY = 0.0, count = 0;
  final cmRe = RegExp(r'(-?[\d.]+)\s+(-?[\d.]+)\s+(-?[\d.]+)\s+(-?[\d.]+)'
      r'\s+(-?[\d.]+)\s+(-?[\d.]+)\s+cm\b');
  final tdRe = RegExp(r'(-?[\d.]+)\s+(-?[\d.]+)\s+Td\b');
  for (final stream in _decompressedStreams(bytes)) {
    for (final m in cmRe.allMatches(stream)) {
      final tx = double.parse(m.group(5)!).abs();
      final ty = double.parse(m.group(6)!).abs();
      if (tx > maxX) maxX = tx;
      if (ty > maxY) maxY = ty;
      count++;
    }
    for (final m in tdRe.allMatches(stream)) {
      final x = double.parse(m.group(1)!).abs();
      final y = double.parse(m.group(2)!).abs();
      if (x > maxX) maxX = x;
      if (y > maxY) maxY = y;
      count++;
    }
  }
  return _ContentExtent(maxX, maxY, count);
}

void main() {
  /// Builds the Windows-driver PDF for a receipt using the real page format
  /// and the real content wrapper, and returns its bytes.
  Future<Uint8List> buildWindowsPdf({
    required double driverWidthMm,
    required double driverLengthMm,
  }) async {
    final pageFormat = windowsReceiptPageFormat(PdfPageFormat(
      driverWidthMm * PdfPageFormat.mm,
      driverLengthMm * PdfPageFormat.mm,
    ));
    final doc = pw.Document();
    doc.addPage(pw.Page(
      pageFormat: pageFormat,
      build: (_) => fitReceiptContentForPrint(
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text('KAKNNEA POS System', style: pw.TextStyle(fontSize: 12)),
            pw.Text('ABC  x2'),
            pw.Text('Anchor x1'),
            pw.SizedBox(height: 6),
            pw.Text('TOTAL  15000'),
          ],
        ),
      ),
    ));
    return doc.save();
  }

  group('Windows receipt PDF — page geometry', () {
    test('page is PORTRAIT: receipt width on X, length on Y', () {
      final page = windowsReceiptPageFormat(PdfPageFormat(
        72.1 * PdfPageFormat.mm,
        297 * PdfPageFormat.mm,
      ));
      // Portrait is what makes the user's Portrait choice in the Windows print
      // dialog agree with the document. The old landscape page fought that
      // choice, and the driver reflowed every label/value row onto two lines.
      expect(page.height, greaterThan(page.width));
      expect(page.width, closeTo(72 * PdfPageFormat.mm, 0.01));
    });

    test('MediaBox matches the format the fit code chose', () async {
      final bytes = await buildWindowsPdf(
        driverWidthMm: 72.1,
        driverLengthMm: 297.0,
      );
      final box = _pageBoxOf(bytes);

      // ~72mm wide, portrait. The LENGTH comes from the receipt, not the
      // driver's A4 form: a receipt is a continuous roll, so the page is asked
      // for at the generous `receiptHeightPoints` and grown from there if the
      // rendered content needs more (see `buildReceiptPdf`).
      expect(box.widthMm, closeTo(72.0, 0.5));
      expect(box.heightMm, closeTo(receiptHeightPoints / PdfPageFormat.mm, 1.5),
          reason:
              'the page length must follow the receipt, not the driver form');
      expect(box.height, greaterThan(box.width));
    });

    test('page length does not vary with the driver form', () async {
      final lengths = <double>[];
      for (final lengthMm in <double>[150, 200, 297]) {
        final bytes = await buildWindowsPdf(
          driverWidthMm: 72.1,
          driverLengthMm: lengthMm,
        );
        lengths.add(_pageBoxOf(bytes).heightMm);
      }

      for (final length in lengths) {
        expect(length, closeTo(lengths.first, 0.5),
            reason: 'page length varied with the driver form: $lengths');
      }
    });
  });

  group('Windows receipt PDF — content placement', () {
    test('content exists (page is not blank)', () async {
      final bytes = await buildWindowsPdf(
        driverWidthMm: 72.1,
        driverLengthMm: 297.0,
      );
      final extent = _contentExtentOf(bytes);

      expect(extent.opCount, greaterThan(0),
          reason: 'no drawing operations found — the page is blank');
    });

    /// The page and the content are both upright now, which is what lets the
    /// user's own Portrait/Landscape choice in the Windows print dialog apply.
    ///
    /// History this guards against: the receipt used to be rotated a quarter
    /// turn onto a landscape page as a workaround for drivers that report a
    /// nonsensical paper form. That overrode the user's orientation choice and
    /// made the driver reflow every label/value row onto two lines. It also
    /// went wrong twice — once when a caller rotated its own content as well,
    /// cancelling the rotation out and clipping the right-hand column, and
    /// once when the rotation was wrapped in a sized container, which clipped
    /// it too.
    ///
    /// A quarter turn in a PDF content stream is the `0 -1 1 0` matrix.
    test('the page carries NO quarter-turn transform', () async {
      final bytes = await buildWindowsPdf(
        driverWidthMm: 72.1,
        driverLengthMm: 297.0,
      );
      final content = _decompressedStreams(bytes)
          .firstWhere((s) => s.contains('Td'), orElse: () => '');

      final quarterTurns = RegExp(r'0\s+-1\s+1\s+0\s+-?[\d.]+\s+-?[\d.]+\s+cm')
          .allMatches(content)
          .length;
      expect(quarterTurns, 0,
          reason: 'found $quarterTurns quarter-turn transform(s) — the '
              'receipt is rotated, so the orientation chosen in the Windows '
              'print dialog will not apply and the driver may reflow it');
    });

    test('content is placed on the page, not off it', () async {
      final bytes = await buildWindowsPdf(
        driverWidthMm: 72.1,
        driverLengthMm: 297.0,
      );
      final box = _pageBoxOf(bytes);
      final content = _decompressedStreams(bytes)
          .firstWhere((s) => s.contains('Td'), orElse: () => '');
      expect(content.isNotEmpty, isTrue,
          reason: 'no content stream with text found');

      // The outermost translation must be on the page, not beyond it.
      final translations =
          RegExp(r'(-?[\d.]+)\s+(-?[\d.]+)\s+(-?[\d.]+)\s+(-?[\d.]+)\s+'
                  r'(-?[\d.]+)\s+(-?[\d.]+)\s+cm')
              .allMatches(content)
              .map((m) => (
                    double.parse(m.group(5)!),
                    double.parse(m.group(6)!),
                  ))
              .toList();
      expect(translations, isNotEmpty,
          reason: 'no translation found in the content stream');

      for (final t in translations) {
        expect(t.$1.abs(), lessThanOrEqualTo(box.width + 1),
            reason: 'content translated past the page width: $t on $box');
        expect(t.$2.abs(), lessThanOrEqualTo(box.height + 1),
            reason: 'content translated past the page length: $t on $box');
      }
    });

    test('content stays within the page box', () async {
      final bytes = await buildWindowsPdf(
        driverWidthMm: 72.1,
        driverLengthMm: 297.0,
      );
      final box = _pageBoxOf(bytes);
      final extent = _contentExtentOf(bytes);

      // The frame translation plus a receipt's height must fit the page.
      expect(extent.maxAbsY, lessThanOrEqualTo(box.height + 1),
          reason: 'content translated past the page edge: $extent on $box');
      expect(extent.maxAbsX, lessThanOrEqualTo(box.width + 1),
          reason: 'content translated past the page edge: $extent on $box');
    });
  });

  group('PrinterPaperSize printable width is the sizing authority', () {
    test('80mm head exposes 72mm; 58mm exposes 48mm', () {
      expect(PrinterPaperSize.mm80.printableWidthMm, 72);
      expect(PrinterPaperSize.mm58.printableWidthMm, 48);
    });
  });
}
