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

/// How the app reaches the physical printer on a phone. [pdfDriver] hands a
/// PDF to the system print dialog (any printer the phone can already print
/// to). [bluetooth] (Android only), [usb] (Android USB-OTG only) and
/// [network] (Wi-Fi, raw TCP port 9100) send raw ESC/POS bytes straight to a
/// thermal printer.
enum PrinterTransportType { pdfDriver, bluetooth, network, usb }

/// A saved printer configuration, persisted in Settings.
class PrinterConfig {
  const PrinterConfig({
    required this.transportType,
    required this.paperSize,
    this.marginLeft = 4.0,
    this.marginRight = 4.0,
    this.bluetoothAddress,
    this.bluetoothName,
    this.networkHost,
    this.networkPort = 9100,
    this.usbVendorId,
    this.usbProductId,
    this.reverseFeedDots = 0,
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

  /// Display name of the chosen Bluetooth printer (the address is the key).
  final String? bluetoothName;
  final String? networkHost;
  final int networkPort;

  /// USB-OTG printer identity; null matches the first USB printer found.
  final int? usbVendorId;
  final int? usbProductId;

  /// Dots of paper pulled back into the printer (`ESC j`) before printing, to
  /// trim the blank gap at the top. 0 turns it off. Off by default on phones:
  /// some printers handle `ESC j` differently and print garbage with it. Turn
  /// it on only if the printer is known to support it.
  final int reverseFeedDots;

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
    bluetoothName: json['bluetoothName'] as String?,
    networkHost: json['networkHost'] as String?,
    networkPort: (json['networkPort'] as num?)?.toInt() ?? 9100,
    usbVendorId: (json['usbVendorId'] as num?)?.toInt(),
    usbProductId: (json['usbProductId'] as num?)?.toInt(),
    reverseFeedDots: (json['reverseFeedDots'] as num?)?.toInt() ?? 0,
  );

  Map<String, dynamic> toJson() => {
    'transportType': transportType.name,
    'paperSize': paperSize.name,
    'marginLeft': marginLeft,
    'marginRight': marginRight,
    if (bluetoothAddress != null) 'bluetoothAddress': bluetoothAddress,
    if (bluetoothName != null) 'bluetoothName': bluetoothName,
    if (networkHost != null) 'networkHost': networkHost,
    'networkPort': networkPort,
    if (usbVendorId != null) 'usbVendorId': usbVendorId,
    if (usbProductId != null) 'usbProductId': usbProductId,
    'reverseFeedDots': reverseFeedDots,
  };

  PrinterConfig copyWith({
    PrinterTransportType? transportType,
    PrinterPaperSize? paperSize,
    double? marginLeft,
    double? marginRight,
    String? bluetoothAddress,
    String? bluetoothName,
    String? networkHost,
    int? networkPort,
    int? usbVendorId,
    int? usbProductId,
    int? reverseFeedDots,
  }) => PrinterConfig(
    transportType: transportType ?? this.transportType,
    paperSize: paperSize ?? this.paperSize,
    marginLeft: marginLeft ?? this.marginLeft,
    marginRight: marginRight ?? this.marginRight,
    bluetoothAddress: bluetoothAddress ?? this.bluetoothAddress,
    bluetoothName: bluetoothName ?? this.bluetoothName,
    networkHost: networkHost ?? this.networkHost,
    networkPort: networkPort ?? this.networkPort,
    usbVendorId: usbVendorId ?? this.usbVendorId,
    usbProductId: usbProductId ?? this.usbProductId,
    reverseFeedDots: reverseFeedDots ?? this.reverseFeedDots,
  );

  static const defaultConfig = PrinterConfig(
    transportType: PrinterTransportType.pdfDriver,
    paperSize: PrinterPaperSize.mm80,
    marginLeft: 4.0,
    marginRight: 4.0,
  );
}
