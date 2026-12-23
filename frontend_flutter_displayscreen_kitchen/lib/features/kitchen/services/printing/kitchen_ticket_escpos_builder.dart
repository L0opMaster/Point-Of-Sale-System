import 'dart:convert';

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:image/image.dart' as img;

import '../../../../core/services/printing/brand_print_logo.dart';
import '../../models/kitchen_ticket.dart';
import 'printer_profile.dart';

/// Human-readable label for [KitchenTicket.orderSource] — "Order source if
/// useful": worth calling out on the slip because it changes how kitchen
/// staff should treat the ticket (a QR self-order has no waiter to ask about
/// substitutions; POS is the default counter/dine-in flow and isn't worth
/// the paper).
String? _orderSourceLabel(String? orderSource) {
  switch (orderSource) {
    case 'WAITER':
      return 'WAITER ORDER';
    case 'CUSTOMER':
      return 'QR SELF-ORDER';
    default:
      return null;
  }
}

String _formatQuantity(double quantity) => quantity == quantity.roundToDouble()
    ? quantity.toStringAsFixed(0)
    : quantity.toString();

/// Builds the raw ESC/POS byte stream for one [KitchenTicket], ready to hand
/// to any [PrinterTransport].
///
/// Deliberately simpler than `frontend-flutter-pos`'s `EscPosReceiptBuilder`:
/// a kitchen ticket carries no prices/totals/payment info, and — unlike a
/// customer receipt — is always printed as fast native ESC/POS text, never
/// rasterized. That's a real simplification, not just an oversight: native
/// ESC/POS text is fundamentally a black-on-white 1-bit command stream (no
/// grayscale/anti-aliasing to threshold), which is exactly what "black-only
/// thermal printing" asks for, and it avoids porting the full Flutter-
/// widget-to-bitmap rendering pipeline into this app for a document that
/// doesn't need it. The one consequence: item names print in
/// [KitchenTicketLine.productNameEn] only — `productNameKm` is never used
/// here, since `esc_pos_utils_plus`'s native text encoder is ASCII/Latin-1
/// only and would throw on Khmer glyphs (see [_sanitizeAscii] for how any
/// other stray non-ASCII input, e.g. a note typed in Khmer, is handled
/// instead of crashing the whole ticket).
class KitchenTicketEscPosBuilder {
  const KitchenTicketEscPosBuilder();

  static bool _hasNonAscii(String? text) {
    if (text == null || text.isEmpty) return false;
    return text.runes.any((rune) => rune >= 128);
  }

  /// True when any visible field on [ticket] contains non-ASCII script (e.g.
  /// Khmer product names, modifiers, or notes) so callers can route through
  /// [buildFromBitmap] instead of ASCII-only ESC/POS text.
  static bool ticketHasNonAscii(KitchenTicket ticket) {
    if (_hasNonAscii(ticket.tableNumber) || _hasNonAscii(ticket.saleNumber)) {
      return true;
    }
    for (final line in ticket.lines) {
      if (_hasNonAscii(line.productNameEn) ||
          _hasNonAscii(line.productNameKm) ||
          _hasNonAscii(line.modifierSummary) ||
          _hasNonAscii(line.note)) {
        return true;
      }
    }
    return false;
  }

  /// Builds ESC/POS raster bytes from a pre-rendered monochrome [bitmap],
  /// preserving Khmer vowel/coeng shaping on thermal printers.
  Future<List<int>> buildFromBitmap(
    img.Image bitmap,
    PrinterPaperSize paperSize,
  ) async {
    final profile = await CapabilityProfile.load();
    final generator = Generator(paperSize.escPosPaperSize, profile);
    final int targetWidth = paperSize == PrinterPaperSize.mm58 ? 384 : 576;
    final img.Image resized = bitmap.width == targetWidth
        ? bitmap
        : img.copyResize(bitmap, width: targetWidth);
    var bytes = <int>[];
    bytes += generator.reset();
    bytes += generator.imageRaster(resized);
    bytes += generator.feed(2);
    bytes += generator.cut();
    return bytes;
  }

  Future<List<int>> build(
    KitchenTicket ticket,
    PrinterPaperSize paperSize,
  ) async {
    final profile = await CapabilityProfile.load();
    final generator = Generator(paperSize.escPosPaperSize, profile);
    var bytes = <int>[];
    bytes += generator.reset();
    final logoImage = await BrandPrintLogo.loadThermalRaster();
    if (logoImage != null) {
      bytes += generator.imageRaster(
        logoImage,
        align: PosAlign.center,
        imageFn: PosImageFn.bitImageRaster,
      );
    }

    bytes += generator.text(
      'KITCHEN TICKET',
      styles: const PosStyles(
        align: PosAlign.center,
        bold: true,
        height: PosTextSize.size2,
        width: PosTextSize.size2,
      ),
    );

    final sourceLabel = _orderSourceLabel(ticket.orderSource);
    if (sourceLabel != null) {
      bytes += generator.text(
        _sanitizeAscii(sourceLabel),
        styles: const PosStyles(align: PosAlign.center, bold: true),
      );
    }
    bytes += generator.hr();

    // Table / takeaway — same vocabulary as the on-screen ticket card (see
    // kitchen_status_column.dart) so a kitchen printout and the display
    // board never disagree on how an order is described.
    bytes += generator.text(
      _sanitizeAscii(
        ticket.tableNumber != null
            ? 'TABLE ${ticket.tableNumber}'
            : (ticket.waitingNumber != null && ticket.waitingNumber!.isNotEmpty
                ? 'QUEUE #${ticket.waitingNumber}'
                : 'TAKEAWAY'),
      ),
      styles: const PosStyles(
        align: PosAlign.center,
        bold: true,
        height: PosTextSize.size2,
        width: PosTextSize.size2,
      ),
    );
    // Kitchen order number.
    bytes += generator.text(
      _sanitizeAscii('Order #${ticket.saleNumber}'),
      styles: const PosStyles(align: PosAlign.center, bold: true),
    );
    bytes += generator.hr();

    for (final line in ticket.lines) {
      bytes += generator.row([
        PosColumn(
          text: '${_formatQuantity(line.quantity)}x',
          width: 3,
          styles: const PosStyles(bold: true, align: PosAlign.left),
        ),
        PosColumn(
          text: _sanitizeAscii(line.productNameEn),
          width: 9,
          styles: const PosStyles(bold: true, align: PosAlign.left),
        ),
      ]);
      final modifierSummary = line.modifierSummary;
      if (modifierSummary != null && modifierSummary.isNotEmpty) {
        bytes += generator.text('   ${_sanitizeAscii(modifierSummary)}');
      }
      final note = line.note;
      if (note != null && note.isNotEmpty) {
        bytes += generator.text('   Note: ${_sanitizeAscii(note)}');
      }
    }
    bytes += generator.hr();

    bytes += generator.feed(2);
    bytes += generator.cut();
    return bytes;
  }

  /// `esc_pos_utils_plus` encodes native ESC/POS text with an ASCII/Latin-1
  /// codec — any character outside that range throws an `ArgumentError` at
  /// encode time (same constraint documented on
  /// `frontend-flutter-pos`'s `EscPosReceiptBuilder._nativeTextIsAsciiSafe`).
  /// This builder never routes to a bitmap fallback (see the class doc
  /// comment), so instead it replaces any non-ASCII character with `?` —
  /// one bad character degrades gracefully instead of losing (or crashing)
  /// the whole kitchen ticket.
  String _sanitizeAscii(String text) {
    try {
      ascii.encode(text);
      return text;
    } on ArgumentError {
      return String.fromCharCodes(
        text.runes.map((rune) => rune < 128 ? rune : 0x3F), // '?'
      );
    }
  }
}
