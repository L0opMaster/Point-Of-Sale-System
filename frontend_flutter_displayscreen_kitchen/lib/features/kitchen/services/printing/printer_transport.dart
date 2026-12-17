/// A physical connection to a thermal printer capable of accepting raw
/// ESC/POS bytes. Implementations: [BluetoothPrinterTransport],
/// [UsbPrinterTransport], [NetworkPrinterTransport].
///
/// Ported verbatim from `frontend-flutter-pos`'s
/// `lib/features/pos/services/printing/printer_transport.dart` — same
/// pacing/draining rationale applies unchanged to a kitchen ticket print job.
abstract class PrinterTransport {
  Future<void> connect();
  Future<void> write(List<int> bytes);
  Future<void> disconnect();

  /// Whether [connect] has succeeded and [disconnect] hasn't been called.
  bool get isConnected;

  /// Sends [bytes] to the printer in small, paced chunks via [send].
  ///
  /// Thermal printers — especially budget models — have small receive
  /// buffers (often 4-64 KB) with no end-to-end flow control. Writing a
  /// large blob at once can overflow the buffer and desync the printer's
  /// state machine, leaving it printing garbled output (and staying broken
  /// for the NEXT job too). Splitting the stream into printer-buffer-sized
  /// chunks with a small pause between each lets the printer drain and
  /// keeps it in sync. [send] writes exactly one chunk and waits for it to
  /// be flushed/handed off (it must NOT chunk itself).
  Future<void> writePaced(
    List<int> bytes,
    Future<void> Function(List<int> chunk) send,
  ) async {
    const chunkSize = 4096;
    const pause = Duration(milliseconds: 50);
    for (var i = 0; i < bytes.length; i += chunkSize) {
      final end = (i + chunkSize < bytes.length) ? i + chunkSize : bytes.length;
      await send(bytes.sublist(i, end));
      if (end < bytes.length) {
        await Future<void>.delayed(pause);
      }
    }
  }

  /// Lets the printer drain its receive buffer before the transport tears
  /// the connection down. Closing immediately after the final write can
  /// drop the tail of a job, and some printers only accept a new connection
  /// once the previous one has fully drained — a second print started too
  /// soon then garbles.
  Future<void> drain() =>
      Future<void>.delayed(const Duration(milliseconds: 500));
}
