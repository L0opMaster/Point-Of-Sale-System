import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:image/image.dart' as img;

import '../../../../core/models/x_report_model.dart';
import '../../../../core/utils/khmer_text.dart';
import '../../../../core/utils/print_khmer_boost.dart';
import 'escpos_receipt_builder.dart' show thermalCutBytes, bandedImageRaster;
import 'printer_profile.dart';
import 'receipt_bitmap_renderer.dart';
import 'x_report_print_document.dart';

/// Turns a widget into the 1-bit image the printer takes. The real one is [ReceiptBitmapRenderer.renderWidget]; a
/// test supplies its own, because the real one needs an on-screen Overlay.
typedef XReportRasterizer = Future<img.Image> Function(
    BuildContext context, Widget content, PrinterPaperSize paperSize);

/// The 80mm thermal X Report: ESC/POS bytes for one [XReport] snapshot.
///
/// Same two paths every other KAKNNEA slip uses: plain ASCII text is sent as native ESC/POS text; anything the
/// printer's code page cannot encode (Khmer, the riel sign) goes through the existing Flutter-widget -> bitmap ->
/// `GS v 0` raster pipeline (see [ReceiptBitmapRenderer]). It prints exactly what the [XReport] says - it never
/// fetches, adds or recomputes a number.
class XReportThermalRenderer {
  XReportThermalRenderer({
    this.bitmapRenderer = const ReceiptBitmapRenderer(),
    this.rasterize,
  });

  final ReceiptBitmapRenderer bitmapRenderer;

  /// Test hook: replaces the real widget rasterizer.
  final XReportRasterizer? rasterize;

  /// Characters per line of native text: font A is 48 columns on 80mm stock, 32 on 58mm.
  static int charsPerLine(PrinterPaperSize paperSize) => paperSize == PrinterPaperSize.mm58 ? 32 : 48;

  /// True when the printer's native code page cannot print [doc] (Khmer, the riel sign, any non-ASCII character).
  static bool needsBitmap(XReportPrintDocument doc) =>
      doc.allText.any((t) => containsKhmerText(t) || t.runes.any((r) => r > 126));

  Future<List<int>> build(
    BuildContext context,
    XReport report,
    XReportPrintLabels labels,
    PrinterPaperSize paperSize, {
    required String currency,
    String? businessName,
  }) =>
      buildFromDocument(
        context,
        XReportPrintDocument.fromReport(report, labels, currency: currency, businessName: businessName),
        paperSize,
      );

  Future<List<int>> buildFromDocument(BuildContext context, XReportPrintDocument doc, PrinterPaperSize paperSize) async {
    final generator = Generator(paperSize.escPosPaperSize, await CapabilityProfile.load());
    var bytes = <int>[];
    bytes += generator.reset();
    if (needsBitmap(doc)) {
      if (!context.mounted) throw StateError('The screen closed before the X Report could be printed');
      final image = await (rasterize ?? bitmapRenderer.renderWidget)(context, XReportThermalContent(doc), paperSize);
      bytes += bandedImageRaster(generator, image, align: PosAlign.left);
    } else {
      for (final line in textLines(doc, charsPerLine(paperSize))) {
        bytes += generator.text(
          line.text,
          styles: PosStyles(align: line.align, bold: line.bold),
        );
      }
    }
    bytes += thermalCutBytes(generator);
    return bytes;
  }

  /// The native-text layout of [doc] at [chars] columns. A row whose label and value fit share one line (value at
  /// the right edge); a long label wraps and the value goes on its own right-aligned line, so a long payment
  /// method or store name is never cut off or pushed out of the paper.
  static List<ThermalLine> textLines(XReportPrintDocument doc, int chars) {
    final out = <ThermalLine>[];
    final heavy = '=' * chars;
    final light = '-' * chars;
    void center(String t, {bool bold = false}) {
      for (final l in _wrap(_ascii(t), chars)) {
        out.add(ThermalLine(l, PosAlign.center, bold));
      }
    }

    void plain(String t, {bool bold = false}) {
      for (final l in _wrap(_ascii(t), chars)) {
        out.add(ThermalLine(l, PosAlign.left, bold));
      }
    }

    void row(XReportPrintRow r) {
      final label = _ascii(r.label);
      final value = _ascii(r.value);
      if (r.note) {
        plain(label);
      } else if (value.isEmpty) {
        plain(label, bold: r.bold);
      } else if (label.length + 1 + value.length <= chars) {
        out.add(ThermalLine('$label${' ' * (chars - label.length - value.length)}$value', PosAlign.left, r.bold));
      } else {
        final wrapped = _wrap(label, chars);
        for (final l in wrapped) {
          out.add(ThermalLine(l, PosAlign.left, r.bold));
        }
        for (final v in _wrap(value, chars)) {
          out.add(ThermalLine(v, PosAlign.right, r.bold));
        }
      }
    }

    out.add(ThermalLine(heavy, PosAlign.left, false));
    center(doc.businessName, bold: true);
    center(doc.title.toUpperCase(), bold: true);
    center(doc.readOnly, bold: true);
    out.add(ThermalLine(heavy, PosAlign.left, false));
    for (final r in doc.header) {
      row(r);
    }
    for (final s in doc.sections) {
      out.add(ThermalLine(light, PosAlign.left, false));
      plain(s.title.toUpperCase(), bold: true);
      if (s.note != null) plain(s.note!);
      out.add(ThermalLine(light, PosAlign.left, false));
      for (final r in s.rows) {
        row(r);
      }
    }
    out.add(ThermalLine(heavy, PosAlign.left, false));
    center(doc.footer, bold: true);
    out.add(ThermalLine(heavy, PosAlign.left, false));
    return out;
  }

  static String _ascii(String t) => String.fromCharCodes(t.runes.map((r) => r > 126 ? 0x3F : r));

  static List<String> _wrap(String text, int width) {
    if (text.length <= width) return [text];
    final lines = <String>[];
    var rest = text;
    while (rest.length > width) {
      var cut = rest.lastIndexOf(' ', width);
      if (cut <= 0) cut = width;
      lines.add(rest.substring(0, cut).trimRight());
      rest = rest.substring(cut).trimLeft();
    }
    if (rest.isNotEmpty) lines.add(rest);
    return lines;
  }
}

class ThermalLine {
  const ThermalLine(this.text, this.align, this.bold);

  final String text;
  final PosAlign align;
  final bool bold;
}

/// The widget that is rasterized for the bitmap path: the same [XReportPrintDocument], laid out for the paper.
/// Black on white only - no colour, no opacity - and it wraps long labels instead of clipping them.
class XReportThermalContent extends StatelessWidget {
  const XReportThermalContent(this.document, {super.key});

  final XReportPrintDocument document;

  static const _ink = Color(0xFF000000);

  Text _text(BuildContext context, String t, double size, {FontWeight weight = FontWeight.w600, TextAlign? align}) =>
      Text(
        t,
        textAlign: align,
        style: TextStyle(fontSize: khmerBoostedFontSize(context, t, size), fontWeight: weight, color: _ink),
      );

  Widget _rule(double thickness) => Container(height: thickness, color: _ink, margin: const EdgeInsets.symmetric(vertical: 4));

  Widget _row(BuildContext context, XReportPrintRow r) {
    final weight = r.bold ? FontWeight.w800 : FontWeight.w600;
    if (r.note) return Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: _text(context, r.label, 10.5));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _text(context, r.label, r.bold ? 13 : 12, weight: weight)),
          if (r.value.isNotEmpty) ...[
            const SizedBox(width: 8),
            Flexible(child: _text(context, r.value, r.bold ? 13 : 12, weight: weight, align: TextAlign.right)),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = document;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _rule(2),
        _text(context, d.businessName, 15, weight: FontWeight.w800, align: TextAlign.center),
        _text(context, d.title.toUpperCase(), 19, weight: FontWeight.w800, align: TextAlign.center),
        _text(context, d.readOnly, 14, weight: FontWeight.w800, align: TextAlign.center),
        _rule(2),
        for (final r in d.header) _row(context, r),
        for (final s in d.sections) ...[
          const SizedBox(height: 4),
          _rule(1),
          _text(context, s.title, 13, weight: FontWeight.w800),
          if (s.note != null) _text(context, s.note!, 10.5),
          _rule(1),
          for (final r in s.rows) _row(context, r),
        ],
        const SizedBox(height: 4),
        _rule(2),
        _text(context, d.footer, 13, weight: FontWeight.w800, align: TextAlign.center),
        _rule(2),
      ],
    );
  }
}
