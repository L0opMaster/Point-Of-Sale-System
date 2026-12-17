import 'dart:typed_data';

/// Web has no Windows print spooler; [WindowsRawPrinterTransport] is never
/// reachable there, so this only exists to keep `dart:ffi` out of the web build.
Future<void> spoolRawToWindowsPrinter(
    String printerName, Uint8List data, String docName) async {
  throw UnsupportedError('Raw Windows printing is not available on web');
}
