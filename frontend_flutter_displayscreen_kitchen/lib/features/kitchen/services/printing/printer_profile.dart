import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';

/// Physical paper widths this app knows how to print at. Same mapping as
/// `frontend-flutter-pos`'s `printer_profile.dart` (384 dots @ 8 dots/mm for
/// 58mm stock, 576 dots for 80mm) and to `esc_pos_utils_plus`'s [PaperSize].
enum PrinterPaperSize {
  mm58,
  mm80;

  PaperSize get escPosPaperSize =>
      this == PrinterPaperSize.mm58 ? PaperSize.mm58 : PaperSize.mm80;

  /// Nominal roll width in mm (57 for "58mm" stock, matching
  /// `frontend-flutter-pos`'s `PrinterPaperSizePdfFormat.pageWidthMm` — that
  /// app's own doc comment notes "58mm" stock is commonly a genuine ~57mm
  /// roll; 80 for "80mm" stock, a genuine 80mm roll). Used as the PDF page
  /// width in [KitchenTicketPdfService.buildPdf] so a PDF/driver print job
  /// actually matches the paper size selected in Settings, instead of a
  /// single hardcoded width regardless of what's configured.
  double get pageWidthMm => this == PrinterPaperSize.mm58 ? 57 : 80;
}

/// How this app reaches the physical kitchen printer — same four options as
/// `frontend-flutter-pos`'s `PrinterTransportType`. [pdfDriver] hands a PDF
/// of the ticket to the OS print dialog (see `KitchenTicketPdfService`,
/// already used for the board's manual "Print Ticket" button) instead of
/// sending raw ESC/POS bytes over bluetooth/usb/network. All kitchen
/// printing here is staff-attended (see `kitchen_tickets_provider.dart`'s
/// class doc comment — no ticket ever prints automatically just by
/// arriving), so there's no "nobody's there to click the dialog" concern
/// that would rule pdfDriver out.
enum PrinterTransportType {
  pdfDriver,
  bluetooth,
  usb,
  network,
}

/// A saved kitchen printer configuration, persisted on-device (Settings →
/// Kitchen Printer). Same field shape as `frontend-flutter-pos`'s
/// `PrinterConfig`, minus the PDF-only margin fields (irrelevant here — the
/// kitchen ticket builder always uses native ESC/POS text, never a PDF page;
/// see `kitchen_ticket_escpos_builder.dart`).
class PrinterConfig {
  const PrinterConfig({
    required this.transportType,
    required this.paperSize,
    this.bluetoothAddress,
    this.usbVendorId,
    this.usbProductId,
    this.networkHost,
    this.networkPort = 9100,
  });

  final PrinterTransportType transportType;
  final PrinterPaperSize paperSize;

  final String? bluetoothAddress;
  final int? usbVendorId;
  final int? usbProductId;
  final String? networkHost;
  final int networkPort;

  factory PrinterConfig.fromJson(Map<String, dynamic> json) => PrinterConfig(
        transportType: PrinterTransportType.values.firstWhere(
          (t) => t.name == json['transportType'],
          orElse: () => PrinterTransportType.network,
        ),
        paperSize: PrinterPaperSize.values.firstWhere(
          (p) => p.name == json['paperSize'],
          orElse: () => PrinterPaperSize.mm80,
        ),
        bluetoothAddress: json['bluetoothAddress'] as String?,
        usbVendorId: (json['usbVendorId'] as num?)?.toInt(),
        usbProductId: (json['usbProductId'] as num?)?.toInt(),
        networkHost: json['networkHost'] as String?,
        networkPort: (json['networkPort'] as num?)?.toInt() ?? 9100,
      );

  Map<String, dynamic> toJson() => {
        'transportType': transportType.name,
        'paperSize': paperSize.name,
        if (bluetoothAddress != null) 'bluetoothAddress': bluetoothAddress,
        if (usbVendorId != null) 'usbVendorId': usbVendorId,
        if (usbProductId != null) 'usbProductId': usbProductId,
        if (networkHost != null) 'networkHost': networkHost,
        'networkPort': networkPort,
      };

  PrinterConfig copyWith({
    PrinterTransportType? transportType,
    PrinterPaperSize? paperSize,
    String? bluetoothAddress,
    int? usbVendorId,
    int? usbProductId,
    String? networkHost,
    int? networkPort,
  }) =>
      PrinterConfig(
        transportType: transportType ?? this.transportType,
        paperSize: paperSize ?? this.paperSize,
        bluetoothAddress: bluetoothAddress ?? this.bluetoothAddress,
        usbVendorId: usbVendorId ?? this.usbVendorId,
        usbProductId: usbProductId ?? this.usbProductId,
        networkHost: networkHost ?? this.networkHost,
        networkPort: networkPort ?? this.networkPort,
      );

  /// Network is the default rather than Bluetooth/USB — a kitchen printer
  /// is typically a fixed station printer already on the LAN, unlike a
  /// cashier's handheld Bluetooth receipt printer.
  static const defaultConfig = PrinterConfig(
    transportType: PrinterTransportType.network,
    paperSize: PrinterPaperSize.mm80,
  );
}
