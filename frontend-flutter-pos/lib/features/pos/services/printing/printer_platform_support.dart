import '../../../../core/services/printing/windows_receipt_fit.dart';
import 'printer_profile.dart';

/// A printer connection type was chosen that this platform cannot use. Carries a message the person can act on, so a
/// screen can show it as it is instead of a raw plugin error such as `MissingPluginException`.
class PrinterUnsupportedException implements Exception {
  const PrinterUnsupportedException(this.transport, this.message);

  final PrinterTransportType transport;
  final String message;

  @override
  String toString() => message;
}

/// Whether [type] can work on the platform this build runs on.
///
/// - Bluetooth: `print_bluetooth_thermal` registers on Windows but only implements `getPlatformVersion` and
///   `bluetoothenabled` there; connecting, writing and listing paired printers all end in a `MissingPluginException`.
/// - Everything else has a working path wherever it is offered: PDF driver, USB (the app's own USB-Host layer on Android,
///   `flutter_pos_printer_platform_image_3` on Windows), network (a plain `dart:io` socket) and the Windows printer
///   (which refuses to run off Windows by itself, see `spoolRawToWindowsPrinter`).
bool isPrinterTransportSupported(PrinterTransportType type) {
  switch (type) {
    case PrinterTransportType.bluetooth:
      return !isWindowsReceiptPlatform;
    case PrinterTransportType.windowsRaw:
    case PrinterTransportType.pdfDriver:
    case PrinterTransportType.usb:
    case PrinterTransportType.network:
      return true;
  }
}

/// Throws [PrinterUnsupportedException] when [type] cannot work here. Call it before touching any plugin.
void ensurePrinterTransportSupported(PrinterTransportType type) {
  if (isPrinterTransportSupported(type)) return;
  throw PrinterUnsupportedException(
    type,
    'Bluetooth printing is not supported on Windows. Please use Windows printer, Network or USB.',
  );
}
