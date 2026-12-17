import 'dart:typed_data';

import 'printer_transport.dart';
import 'windows_raw_spooler_stub.dart'
    if (dart.library.io) 'windows_raw_spooler_io.dart';

/// Writes [data] to the Windows printer [printerName] as a RAW print job.
typedef RawSpoolFn = Future<void> Function(
    String printerName, Uint8List data, String docName);

/// Sends raw ESC/POS bytes to a printer installed in Windows, through the
/// print spooler's `RAW` datatype.
///
/// Why this exists: printing a receipt as a PDF hands the printer driver a
/// *page*, and the driver feeds paper to its own form length (a thermal
/// driver's "80 x 297mm") however short the receipt is. A RAW job has no page
/// at all — the driver passes the bytes straight to the printer, so the paper
/// stops, and the cutter fires, right after the last row — exactly how the
/// Bluetooth/USB/network transports already behave.
///
/// The printer is chosen by its Windows name (see `Printing.listPrinters()`),
/// so no USB driver swap or IP address is needed.
class WindowsRawPrinterTransport extends PrinterTransport {
  WindowsRawPrinterTransport(this.printerName, {RawSpoolFn? spool})
      : _spool = spool ?? spoolRawToWindowsPrinter;

  final String printerName;
  final RawSpoolFn _spool;
  bool _connected = false;

  @override
  bool get isConnected => _connected;

  /// Nothing to open up front: the spooler is opened once per job in [write].
  @override
  Future<void> connect() async {
    if (printerName.trim().isEmpty) {
      throw StateError('No Windows printer selected');
    }
    _connected = true;
  }

  /// One call is one print job, so a receipt is never split across jobs.
  @override
  Future<void> write(List<int> bytes) async {
    if (!_connected) {
      throw StateError('Windows printer is not connected');
    }
    await _spool(printerName, Uint8List.fromList(bytes), 'KAKNNEA receipt');
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
  }

  /// The spooler owns the job once [write] returns; there is no connection to
  /// hold open, so no delay is needed.
  @override
  Future<void> drain() async {}
}
