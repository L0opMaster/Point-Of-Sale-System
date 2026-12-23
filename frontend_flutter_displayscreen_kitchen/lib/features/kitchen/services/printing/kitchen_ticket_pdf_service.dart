import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../../core/providers/language_provider.dart';
import '../../../../core/utils/bilingual.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../models/kitchen_ticket.dart';
import 'printer_profile.dart';

/// Renders a [KitchenTicket] to a printable PDF — the only Khmer-safe path
/// used for kitchen ticket printing in this app. `package:pdf`'s own
/// `pw.Text` + font-fallback drawing does not shape Khmer correctly
/// (fallback is resolved per-glyph, not by a real text shaper — see
/// frontend-flutter-pos's `khmer_pdf_font.dart` doc comment for the full
/// reasoning, which applies identically here), so instead this mounts a
/// real Flutter widget (Flutter's own text engine does correct Khmer vowel
/// reordering/coeng stacking), captures it as a bitmap via
/// `RenderRepaintBoundary`, and embeds that bitmap in the PDF page.
///
/// One rendering path for English, Khmer, and mixed content — this never
/// branches by script, so there is no separate "Khmer-only" code path to
/// keep in sync; an all-English ticket goes through the exact same
/// widget-to-bitmap pipeline as a Khmer or mixed one.
///
/// Required pipeline: Flutter Widget -> RenderRepaintBoundary -> captured
/// image -> quantized to pure black/white -> PNG bytes -> pw.MemoryImage
/// -> pw.Image -> PDF. The quantization step (mirroring
/// frontend-flutter-pos's `ReceiptBitmapRenderer.quantizeForPrint`) is what
/// guarantees the printed output is strictly black-and-white: every pixel
/// becomes pure black ink or pure white paper, so no anti-aliased font
/// edge, opacity, or color survives into the PDF — solid black text and
/// solid black bold, with bold/size/italic (never color) carrying the
/// visual hierarchy.
///
/// Entirely separate from the existing ESC/POS thermal auto-print path
/// (`kitchen_ticket_escpos_builder.dart`) — that one still fires
/// automatically per accepted ticket, ASCII-only, unchanged. This one is a
/// manual "Print Ticket" action (see `kitchen_status_column.dart`) that
/// produces a real PDF via the OS print dialog / any registered printer,
/// with correct Khmer rendering.
class KitchenTicketPdfService {
  const KitchenTicketPdfService();

  /// Logical width the ticket widget is laid out at before capture — a
  /// narrow, receipt-like column rather than a full page, matching how a
  /// kitchen ticket actually reads. Printed at [_pixelRatio] for sharp
  /// text at typical print resolutions.
  static const double _logicalWidth = 380;
  static const double _pixelRatio = 3.0;

  /// Pure black ink or pure white paper only — see this class's doc
  /// comment. Below this luminance a pixel becomes ink; at or above, paper.
  static const int _blackWhiteThreshold = 200;

  /// Renders [ticket] to a quantized black-and-white bitmap suitable for
  /// both PDF embedding and ESC/POS thermal raster printing (preserving
  /// full Khmer shaping).
  Future<img.Image> renderBitmapImage(
    BuildContext context,
    KitchenTicket ticket, {
    required AppLanguage language,
    required AppLocalizations l10n,
  }) =>
      _renderQuantizedImage(context, ticket, language, l10n);

  /// Builds the full PDF for [ticket]. Requires a [context] with an
  /// `Overlay` ancestor (any screen context works — the app always has a
  /// root `Navigator`/`Overlay`), since the capture works by briefly
  /// mounting a real widget off-screen.
  Future<Uint8List> buildPdf(
    BuildContext context,
    KitchenTicket ticket, {
    required AppLanguage language,
    required AppLocalizations l10n,
    required PrinterPaperSize paperSize,
  }) async {
    final decoded = await _renderQuantizedImage(context, ticket, language, l10n);
    final pngBytes = Uint8List.fromList(img.encodePng(decoded));
    final image = pw.MemoryImage(pngBytes);

    // Physical page width follows the paper size configured in Settings →
    // Kitchen Printer (57mm/80mm — see PrinterPaperSize.pageWidthMm), not a
    // single hardcoded width, so a PDF/driver print job actually matches
    // whatever small thermal printer (58mm, 80mm, or similar) is loaded.
    final pageWidth = paperSize.pageWidthMm * PdfPageFormat.mm;
    final pageHeight = pageWidth * decoded.height / decoded.width;
    final format = PdfPageFormat(pageWidth, pageHeight, marginAll: 0);

    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: format,
        build: (_) => pw.Image(image, fit: pw.BoxFit.fill),
      ),
    );
    return doc.save();
  }

  /// Hands [bytes] to the OS print dialog / any registered printer — no
  /// direct ESC/POS transport involved here (that remains the separate,
  /// automatic thermal path).
  Future<void> printPdf(Uint8List bytes) =>
      Printing.layoutPdf(onLayout: (_) async => bytes);

  Future<img.Image> _renderQuantizedImage(
    BuildContext context,
    KitchenTicket ticket,
    AppLanguage language,
    AppLocalizations l10n,
  ) async {
    final boundaryKey = GlobalKey();
    final overlay = Overlay.of(context, rootOverlay: true);

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => Positioned(
        left: -100000,
        top: 0,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Material(
            color: Colors.white,
            child: RepaintBoundary(
              key: boundaryKey,
              child: Container(
                width: _logicalWidth,
                color: Colors.white,
                padding: const EdgeInsets.all(16),
                child: KitchenTicketPrintDocument(
                  ticket: ticket,
                  language: language,
                  l10n: l10n,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    overlay.insert(entry);
    try {
      // Two frames: first mounts+lays out the subtree, second ensures it
      // has fully repainted before capture — same discipline as
      // frontend-flutter-pos's ReceiptBitmapRenderer.
      await WidgetsBinding.instance.endOfFrame;
      await WidgetsBinding.instance.endOfFrame;

      final renderObject = boundaryKey.currentContext?.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) {
        throw StateError(
            'Unable to render kitchen ticket: bitmap boundary failed to mount.');
      }
      final uiImage = await renderObject.toImage(pixelRatio: _pixelRatio);
      final byteData =
          await uiImage.toByteData(format: ui.ImageByteFormat.rawRgba);
      final width = uiImage.width;
      final height = uiImage.height;
      uiImage.dispose();
      if (byteData == null) {
        throw StateError(
            'Unable to render kitchen ticket: failed to capture the rendered image.');
      }
      final decoded = img.Image.fromBytes(
        width: width,
        height: height,
        bytes: byteData.buffer,
        numChannels: 4,
        order: img.ChannelOrder.rgba,
      );
      return quantizeToPureBlackAndWhite(decoded);
    } finally {
      entry.remove();
    }
  }

  /// Hard-thresholds every pixel to pure black ink (0,0,0) or pure white
  /// paper (255,255,255) — no partial-alpha/grey pixel survives, including
  /// ordinary font anti-aliasing edges. A hard cut rather than dithering:
  /// error-diffusion dithering scatters a thin stroke or Khmer diacritic
  /// into a broken row of dots instead of one continuous line (see
  /// frontend-flutter-pos's `ReceiptBitmapRenderer.quantizeForPrint` doc
  /// comment for the measured reasoning this mirrors).
  ///
  /// Public (not private) specifically so a test can verify the "strictly
  /// black-and-white, no grey" guarantee directly against known pixel
  /// values, without needing a full widget capture round-trip.
  @visibleForTesting
  static img.Image quantizeToPureBlackAndWhite(img.Image image) {
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        final p = image.getPixel(x, y);
        final lum = (p.r + p.g + p.b) / 3;
        final v = lum < _blackWhiteThreshold ? 0 : 255;
        image.setPixelRgba(x, y, v, v, v, 255);
      }
    }
    return image;
  }
}

/// The kitchen ticket's printed layout — order number, table, order time,
/// then each line's quantity/name/modifiers/note. Every color here is
/// solid black; hierarchy comes only from font weight/size/style (bold for
/// the order number/quantities, italic for notes), never from a lighter
/// shade — `KitchenTicketPdfService`'s quantization step would collapse
/// any grey to black or white anyway, but this widget is written to
/// already look correct pre-quantization, not rely on that step to fix it.
///
/// Uses `NotoSans`/`NotoSansKhmer` explicitly (rather than the platform
/// default) so this renders identically regardless of the device's own
/// font support — the same reasoning `khmer_text_rasterizer.dart` documents
/// for its own explicit font choice on the POS side.
class KitchenTicketPrintDocument extends StatelessWidget {
  const KitchenTicketPrintDocument({
    super.key,
    required this.ticket,
    required this.language,
    required this.l10n,
  });

  final KitchenTicket ticket;
  final AppLanguage language;
  final AppLocalizations l10n;

  @override
  Widget build(final BuildContext context) {
    final time = _formatDateTime(ticket.createdAt);
    return DefaultTextStyle(
      style: const TextStyle(
        fontFamily: 'NotoSans',
        fontFamilyFallback: ['NotoSansKhmer'],
        color: Colors.black,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '#${ticket.saleNumber}',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            ticket.tableNumber != null
                ? l10n.ticketTable(ticket.tableNumber!)
                : (ticket.waitingNumber != null &&
                        ticket.waitingNumber!.isNotEmpty
                    ? l10n.kitchenQueueNumber(ticket.waitingNumber!)
                    : l10n.ticketTakeaway),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          if (time != null) ...[
            const SizedBox(height: 4),
            Text(time, style: const TextStyle(fontSize: 13)),
          ],
          const SizedBox(height: 8),
          Container(height: 1.5, color: Colors.black),
          const SizedBox(height: 12),
          for (final line in ticket.lines) _PrintLineRow(line: line, language: language, l10n: l10n),
        ],
      ),
    );
  }

  static String? _formatDateTime(final String? iso) {
    if (iso == null) return null;
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return null;
    final local = parsed.toLocal();
    String two(final int v) => v.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }
}

class _PrintLineRow extends StatelessWidget {
  const _PrintLineRow({required this.line, required this.language, required this.l10n});

  final KitchenTicketLine line;
  final AppLanguage language;
  final AppLocalizations l10n;

  @override
  Widget build(final BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 40,
                child: Text(
                  l10n.ticketQuantityShort(_formatQuantity(line.quantity)),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
              Expanded(
                child: Text(
                  line.localizedName(language),
                  style: const TextStyle(fontSize: 16),
                ),
              ),
            ],
          ),
          if (line.modifierSummary != null && line.modifierSummary!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 40, top: 2),
              child: Text(line.modifierSummary!, style: const TextStyle(fontSize: 13)),
            ),
          if (line.note != null && line.note!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 40, top: 2),
              child: Text(
                '${l10n.ticketNote}: ${line.note}',
                style: const TextStyle(fontSize: 13, fontStyle: FontStyle.italic),
              ),
            ),
        ],
      ),
    );
  }

  static String _formatQuantity(final double quantity) {
    return quantity == quantity.roundToDouble()
        ? quantity.toStringAsFixed(0)
        : quantity.toString();
  }
}

final Provider<KitchenTicketPdfService> kitchenTicketPdfServiceProvider =
    Provider<KitchenTicketPdfService>((final Ref ref) => const KitchenTicketPdfService());
