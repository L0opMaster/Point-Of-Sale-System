import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/widgets.dart' as pw;

import '../../../features/pos/services/printing/printer_profile.dart';

/// Shared brand logo loader for receipts, thermal ESC/POS printers, A4 PDFs,
/// Table QR cards, and app chrome.
///
/// Uses two derived circular assets:
/// - [colorAsset]: full-color transparent circular emblem for A4 PDFs, Table QR
///   cards, UI avatars, and on-screen receipt previews.
/// - [thermalAsset]: high-contrast monochrome stamp (pure black strokes on pure
///   white background) tuned for 1-bit ESC/POS thermal heads and receipt PDFs.
class BrandPrintLogo {
  BrandPrintLogo._();

  static const String colorAsset = 'assets/icons/brand_logo.png';
  static const String thermalAsset = 'assets/icons/brand_logo_thermal.png';

  static Uint8List? _colorBytes;
  static Uint8List? _thermalBytes;
  static pw.MemoryImage? _colorPdfImage;
  static pw.MemoryImage? _thermalPdfImage;
  static final Map<int, img.Image> _thermalRasterCache = <int, img.Image>{};

  static Future<Uint8List?> loadColorBytes() async {
    if (_colorBytes != null) return _colorBytes;
    try {
      final data = await rootBundle.load(colorAsset);
      _colorBytes = data.buffer.asUint8List();
      return _colorBytes;
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List?> loadThermalBytes() async {
    if (_thermalBytes != null) return _thermalBytes;
    try {
      final data = await rootBundle.load(thermalAsset);
      _thermalBytes = data.buffer.asUint8List();
      return _thermalBytes;
    } catch (_) {
      return null;
    }
  }

  static Future<pw.MemoryImage?> loadColorPdfImage() async {
    if (_colorPdfImage != null) return _colorPdfImage;
    final bytes = await loadColorBytes();
    if (bytes == null || bytes.isEmpty) return null;
    _colorPdfImage = pw.MemoryImage(bytes);
    return _colorPdfImage;
  }

  static Future<pw.MemoryImage?> loadThermalPdfImage() async {
    if (_thermalPdfImage != null) return _thermalPdfImage;
    final bytes = await loadThermalBytes();
    if (bytes == null || bytes.isEmpty) return null;
    _thermalPdfImage = pw.MemoryImage(bytes);
    return _thermalPdfImage;
  }

  /// Decoded and resized B&W logo for direct ESC/POS raster output. Width is
  /// always a multiple of 8 dots so `esc_pos_utils_plus` never corrupts padding.
  static Future<img.Image?> loadThermalRasterForPaper(
    PrinterPaperSize paperSize,
  ) async {
    final targetWidth = paperSize == PrinterPaperSize.mm58 ? 288 : 352;
    final cached = _thermalRasterCache[targetWidth];
    if (cached != null) return cached;

    final bytes = await loadThermalBytes();
    if (bytes == null || bytes.isEmpty) return null;
    final decoded = img.decodePng(bytes);
    if (decoded == null) return null;

    final resized = decoded.width == targetWidth
        ? decoded
        : img.copyResize(
            decoded,
            width: targetWidth,
            height: targetWidth,
            interpolation: img.Interpolation.average,
          );
    _thermalRasterCache[targetWidth] = resized;
    return resized;
  }
}
