import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';

/// Physical paper widths this app knows how to print at. Maps to the raster
/// dot-width thermal printers expect (384 dots @ 8 dots/mm for 58mm stock,
/// 576 dots for 80mm) and to `esc_pos_utils_plus`'s [PaperSize].
enum PrinterPaperSize {
  mm58,
  mm80;

  int get dotWidth => this == PrinterPaperSize.mm58 ? 384 : 576;

  /// The width of a receipt's *printable* content, in millimetres.
  ///
  /// A thermal head is narrower than the roll it sits on: 8 dots/mm gives
  /// 384 dots (48mm) of reachable print area on "58mm" stock and 576 dots
  /// (72mm) on 80mm stock, the remainder being the mechanical non-printable
  /// border. Anything laid out wider than this — e.g. the full 80mm roll —
  /// has its right-hand edge (the qty/price column) cut off, because the
  /// layout is left-anchored and the excess hangs past the last reachable
  /// dot. Derive from [dotWidth] so there is exactly one source of truth.
  double get printableWidthMm => dotWidth / 8;

  PaperSize get escPosPaperSize =>
      this == PrinterPaperSize.mm58 ? PaperSize.mm58 : PaperSize.mm80;
}

/// How the app reaches the physical printer. [pdfDriver] hands a PDF to the
/// OS print dialog (works for anything with an installed driver — large
/// format printers, network printers already registered with the OS). The
/// other three send raw ESC/POS bytes directly over the named transport,
/// for thermal printers with no OS driver at all.
enum PrinterTransportType {
  pdfDriver,
  bluetooth,
  usb,
  network,

  /// Raw ESC/POS bytes to a printer installed in Windows, via the print
  /// spooler's RAW datatype — no PDF page, so the driver's paper-form length
  /// can't add blank paper. See `windows_raw_printer_transport.dart`.
  windowsRaw,
}

/// A saved printer configuration, persisted in Settings.
class PrinterConfig {
  const PrinterConfig({
    required this.transportType,
    required this.paperSize,
    this.marginLeft = 4.0,
    this.marginRight = 4.0,
    this.bluetoothAddress,
    this.usbVendorId,
    this.usbProductId,
    this.networkHost,
    this.networkPort = 9100,
    this.windowsPrinterName,
  });

  final PrinterTransportType transportType;
  final PrinterPaperSize paperSize;

  /// Left/right printable margin in millimetres. Applied to the PDF/driver
  /// receipt page (and the equivalent raster content width) so a store can
  /// tune how much of the paper the receipt uses, in-app (Settings →
  /// Printers) instead of in code.
  final double marginLeft;
  final double marginRight;

  final String? bluetoothAddress;
  final int? usbVendorId;
  final int? usbProductId;
  final String? networkHost;
  final int networkPort;

  /// Windows printer name for [PrinterTransportType.windowsRaw].
  final String? windowsPrinterName;

  factory PrinterConfig.fromJson(Map<String, dynamic> json) => PrinterConfig(
        transportType: PrinterTransportType.values.firstWhere(
          (t) => t.name == json['transportType'],
          orElse: () => PrinterTransportType.pdfDriver,
        ),
        paperSize: PrinterPaperSize.values.firstWhere(
          (p) => p.name == json['paperSize'],
          orElse: () => PrinterPaperSize.mm80,
        ),
        marginLeft: (json['marginLeft'] as num?)?.toDouble() ?? 4.0,
        marginRight: (json['marginRight'] as num?)?.toDouble() ?? 4.0,
        bluetoothAddress: json['bluetoothAddress'] as String?,
        usbVendorId: (json['usbVendorId'] as num?)?.toInt(),
        usbProductId: (json['usbProductId'] as num?)?.toInt(),
        networkHost: json['networkHost'] as String?,
        networkPort: (json['networkPort'] as num?)?.toInt() ?? 9100,
        windowsPrinterName: json['windowsPrinterName'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'transportType': transportType.name,
        'paperSize': paperSize.name,
        'marginLeft': marginLeft,
        'marginRight': marginRight,
        if (bluetoothAddress != null) 'bluetoothAddress': bluetoothAddress,
        if (usbVendorId != null) 'usbVendorId': usbVendorId,
        if (usbProductId != null) 'usbProductId': usbProductId,
        if (networkHost != null) 'networkHost': networkHost,
        'networkPort': networkPort,
        if (windowsPrinterName != null) 'windowsPrinterName': windowsPrinterName,
      };

  PrinterConfig copyWith({
    PrinterTransportType? transportType,
    PrinterPaperSize? paperSize,
    double? marginLeft,
    double? marginRight,
    String? bluetoothAddress,
    int? usbVendorId,
    int? usbProductId,
    String? networkHost,
    int? networkPort,
    String? windowsPrinterName,
  }) =>
      PrinterConfig(
        transportType: transportType ?? this.transportType,
        paperSize: paperSize ?? this.paperSize,
        marginLeft: marginLeft ?? this.marginLeft,
        marginRight: marginRight ?? this.marginRight,
        bluetoothAddress: bluetoothAddress ?? this.bluetoothAddress,
        usbVendorId: usbVendorId ?? this.usbVendorId,
        usbProductId: usbProductId ?? this.usbProductId,
        networkHost: networkHost ?? this.networkHost,
        networkPort: networkPort ?? this.networkPort,
        windowsPrinterName: windowsPrinterName ?? this.windowsPrinterName,
      );

  static const defaultConfig = PrinterConfig(
    transportType: PrinterTransportType.pdfDriver,
    paperSize: PrinterPaperSize.mm80,
    marginLeft: 4.0,
    marginRight: 4.0,
  );
}
