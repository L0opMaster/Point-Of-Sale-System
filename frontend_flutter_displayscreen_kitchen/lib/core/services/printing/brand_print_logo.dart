import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

/// Shared brand logo loader for Kitchen Display thermal printing.
class BrandPrintLogo {
  BrandPrintLogo._();

  static const String colorAsset = 'assets/icons/brand_logo.png';
  static const String thermalAsset = 'assets/icons/brand_logo_thermal.png';

  static Uint8List? _thermalBytes;
  static img.Image? _thermalRaster;

  static Future<img.Image?> loadThermalRaster() async {
    if (_thermalRaster != null) return _thermalRaster;
    try {
      _thermalBytes ??=
          (await rootBundle.load(thermalAsset)).buffer.asUint8List();
      final decoded = img.decodePng(_thermalBytes!);
      if (decoded == null) return null;
      // Compact 128x128 badge (multiple of 8) so kitchen slips stay concise.
      _thermalRaster = decoded.width == 128
          ? decoded
          : img.copyResize(
              decoded,
              width: 128,
              height: 128,
              interpolation: img.Interpolation.average,
            );
      return _thermalRaster;
    } catch (_) {
      return null;
    }
  }
}
