// Builds the small, single-page printable "table QR card" PDF handed to
// Print/Save-PDF/Share from `table_qr_screen.dart` — sized like a half-sheet
// card (A6), not the full itemized-receipt roll format `print_service.dart`
// builds, since this document has nothing to do with the store's configured
// receipt printer (thermal vs PDF-driver) and is always a plain PDF.
//
// Khmer text (business name, table name/section, and the bilingual "Scan to
// Order" line) is routed through [KhmerTextRasterizer] instead of drawn as
// `pw.Text` — package:pdf's own font-fallback rendering doesn't shape Khmer
// correctly (see khmer_pdf_font.dart's doc comment). The QR code itself is
// generated as a real image via qr_flutter's [QrPainter] — it has no Khmer
// text of its own, so it never needs rasterizing, and [QrPainter] can
// rasterize straight to PNG bytes with no BuildContext/Overlay needed,
// unlike [ReceiptBitmapRenderer]'s whole-widget approach.
import 'dart:typed_data';

import 'package:flutter/painting.dart' show Color;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../core/services/printing/brand_print_logo.dart';
import '../../../../core/services/printing/khmer_text_rasterizer.dart';
import 'khmer_pdf_font.dart';

class TableQrPdf {
  TableQrPdf._();

  /// A6 portrait, sized for a small table-card print rather than a
  /// thermal-receipt-width roll (see [PrinterPaperSizePdfFormat] for that
  /// other convention — deliberately not reused here, it's tuned to the
  /// store's configured receipt paper, not a QR card).
  static const PdfPageFormat _pageFormat = PdfPageFormat(
    105 * PdfPageFormat.mm,
    148 * PdfPageFormat.mm,
    marginLeft: 10 * PdfPageFormat.mm,
    marginRight: 10 * PdfPageFormat.mm,
    marginTop: 8 * PdfPageFormat.mm,
    marginBottom: 8 * PdfPageFormat.mm,
  );

  /// Builds the card. [qrData] is the full URL already assembled by the
  /// caller (`{menuBaseUrl}/table/{qrToken}` — see `table_qr_screen.dart`).
  /// [scanToOrderLabelEn]/[scanToOrderLabelKm] are shown together
  /// regardless of the app's current language — the printed card is read
  /// by customers, not staff, so it always carries both.
  static Future<Uint8List> build({
    required String qrData,
    String? businessName,
    required String tableDisplayName,
    String? section,
    required String scanToOrderLabelEn,
    required String scanToOrderLabelKm,
  }) async {
    final theme = await KhmerPdfFont.loadTheme();
    final doc = pw.Document(theme: theme);

    // Every piece of text that might be Khmer is rasterized up front —
    // pw.Page's build callback is synchronous, so this can't happen inside
    // it (same reasoning as a4_report_pdf.dart).
    final qrImage = await _renderQrImage(qrData);
    final logoImage = await BrandPrintLogo.loadColorPdfImage();
    final businessNameWidget = (businessName != null && businessName.isNotEmpty)
        ? await KhmerTextRasterizer.textOrImage(
            businessName,
            fontSize: 16,
            bold: true,
          )
        : null;
    final tableNameWidget = await KhmerTextRasterizer.textOrImage(
      tableDisplayName,
      fontSize: 20,
      bold: true,
    );
    // Printer output must be black-only — no grey section label.
    final sectionWidget = (section != null && section.isNotEmpty)
        ? await KhmerTextRasterizer.textOrImage(section, fontSize: 11)
        : null;
    final scanEnWidget = await KhmerTextRasterizer.textOrImage(
      scanToOrderLabelEn,
      fontSize: 13,
      bold: true,
    );
    final scanKmWidget = await KhmerTextRasterizer.textOrImage(
      scanToOrderLabelKm,
      fontSize: 13,
      bold: true,
    );

    doc.addPage(
      pw.Page(
        pageFormat: _pageFormat,
        build: (context) => pw.Center(
          child: pw.Column(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              if (logoImage != null) ...[
                pw.Image(logoImage, width: 104, height: 104),
                pw.SizedBox(height: 6),
              ],
              if (businessNameWidget != null) ...[
                businessNameWidget,
                pw.SizedBox(height: 6),
              ],
              tableNameWidget,
              if (sectionWidget != null) ...[
                pw.SizedBox(height: 3),
                sectionWidget,
              ],
              pw.SizedBox(height: 10),
              pw.Container(
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.black, width: 1),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Image(qrImage, width: 140, height: 140),
              ),
              pw.SizedBox(height: 10),
              scanEnWidget,
              pw.SizedBox(height: 3),
              scanKmWidget,
            ],
          ),
        ),
      ),
    );

    return doc.save();
  }

  /// Renders [data] to a real QR code PNG via qr_flutter's [QrPainter] —
  /// works with no BuildContext/Overlay, since [QrPainter.toImageData]
  /// paints to an off-screen `ui.Image` directly.
  static Future<pw.MemoryImage> _renderQrImage(String data) async {
    final painter = QrPainter(
      data: data,
      version: QrVersions.auto,
      // Level Q (25%) for printed table cards — survives scratches/dirt/
      // partial coverage better than the on-screen default M (15%).
      errorCorrectionLevel: QrErrorCorrectLevel.Q,
      gapless: true,
      eyeStyle: const QrEyeStyle(color: Color(0xFF000000)),
      dataModuleStyle: const QrDataModuleStyle(color: Color(0xFF000000)),
    );
    final byteData = await painter.toImageData(640);
    if (byteData == null) {
      throw StateError('Unable to render the table QR code image.');
    }
    return pw.MemoryImage(byteData.buffer.asUint8List());
  }
}
