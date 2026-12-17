/// A physical connection to a thermal printer capable of accepting raw
/// ESC/POS bytes. Implementations: [BluetoothPrinterTransport],
/// [UsbPrinterTransport], [NetworkPrinterTransport].
abstract class PrinterTransport {
  Future<void> connect();
  Future<void> write(List<int> bytes);
  Future<void> disconnect();

  /// Whether [connect] has succeeded and [disconnect] hasn't been called.
  bool get isConnected;

  /// Sends [bytes] to the printer in small, paced chunks via [send].
  ///
  /// Thermal printers — especially budget models — have small receive
  /// buffers (often 4-64 KB) with no end-to-end flow control. A Khmer
  /// receipt is rasterized to a single ~100 KB+ `GS v 0` bitmap; writing
  /// that whole blob at once overflows the buffer, the printer's raster
  /// state machine desyncs mid-image (the tail of the receipt — the footer
  /// — prints as garbled "error text"), and the printer is left in a broken
  /// state so the NEXT job prints garbage too. Splitting the stream into
  /// printer-buffer-sized chunks with a small pause between each lets the
  /// printer drain and keeps it in sync. [send] writes exactly one chunk and
  /// waits for it to be flushed/handed off (it must NOT chunk itself).
  ///
  /// The plain [chunkSize]-sized split (4096 bytes) below is safe for
  /// ordinary ESC/POS text/command bytes, but NOT for the pixel data of a
  /// `GS v 0` raster image (used for every Khmer/riel receipt — see
  /// `EscPosReceiptBuilder`): 4096 isn't a multiple of a print row's byte
  /// width (48 bytes @ 58mm, 72 @ 80mm — neither divides 4096 evenly), so a
  /// chunk boundary — and the pause after it — regularly lands in the
  /// middle of a row. Some printer firmware treats that pause as "this row
  /// is done" mid-row, so the second half of that row's bytes gets
  /// interpreted as the START of the next row (and everything shifts from
  /// there) — producing exactly the smeared/overlapping, wrapped-to-the-
  /// left-edge text a garbled Khmer receipt shows, independent of paper
  /// size (58mm and 80mm both hit this, just with different row widths).
  /// [_rowAlignedChunkBoundaries] finds any `GS v 0` image(s) in [bytes] and
  /// snaps chunk boundaries that would fall inside one to the nearest whole
  /// row, so a pause can never split a row again.
  Future<void> writePaced(
    List<int> bytes,
    Future<void> Function(List<int> chunk) send,
  ) async {
    const chunkSize = 4096;
    const pause = Duration(milliseconds: 50);
    final boundaries = _rowAlignedChunkBoundaries(bytes, chunkSize);
    var start = 0;
    for (final end in boundaries) {
      await send(bytes.sublist(start, end));
      if (end < bytes.length) {
        await Future<void>.delayed(pause);
      }
      start = end;
    }
  }

  /// The GS v 0 raster command's fixed 8-byte header: 3 command bytes
  /// (`0x1D 0x76 0x30`), 1 density byte, then width-in-bytes and height-in-
  /// pixels as 2-byte little-endian each — see `Generator.imageRaster` in
  /// `esc_pos_utils_plus`, which this mirrors exactly to parse rather than
  /// build.
  static const _rasterHeaderMarker = [0x1D, 0x76, 0x30];
  static const _rasterHeaderLength = 8;

  /// Returns the end offset of each chunk [writePaced] should send, in
  /// order, covering all of [bytes]. Plain [chunkSize]-sized boundaries,
  /// except any boundary that would fall inside a `GS v 0` image's pixel
  /// data is pulled back to the end of the last whole row before it, so a
  /// paced pause never splits one row's bytes across two writes. Never
  /// merges rows into a chunk larger than [chunkSize] — a row is always a
  /// few dozen bytes, far smaller than [chunkSize].
  List<int> _rowAlignedChunkBoundaries(List<int> bytes, int chunkSize) {
    // Every raster image's pixel-data byte range, so a boundary landing
    // inside one can be snapped to that image's own row width.
    final imageRanges = <(int start, int end, int rowWidth)>[];
    for (var i = 0; i <= bytes.length - _rasterHeaderLength; i++) {
      if (bytes[i] != _rasterHeaderMarker[0] ||
          bytes[i + 1] != _rasterHeaderMarker[1] ||
          bytes[i + 2] != _rasterHeaderMarker[2]) {
        continue;
      }
      final widthBytes = bytes[i + 4] + (bytes[i + 5] << 8);
      final heightPx = bytes[i + 6] + (bytes[i + 7] << 8);
      if (widthBytes <= 0 || heightPx <= 0) continue;
      final dataStart = i + _rasterHeaderLength;
      final dataEnd = dataStart + widthBytes * heightPx;
      if (dataEnd > bytes.length) continue; // malformed/truncated — ignore
      imageRanges.add((dataStart, dataEnd, widthBytes));
    }

    final boundaries = <int>[];
    var pos = chunkSize;
    while (pos < bytes.length) {
      for (final (imgStart, imgEnd, rowWidth) in imageRanges) {
        if (pos <= imgStart || pos >= imgEnd) continue;
        final rowsIn = (pos - imgStart) ~/ rowWidth;
        final snapped = imgStart + rowsIn * rowWidth;
        // Guard against an earlier boundary already landing at/after this
        // point on a pathological/short image — always advance, never emit
        // a duplicate or backwards boundary.
        if (snapped > (boundaries.isEmpty ? 0 : boundaries.last)) {
          pos = snapped;
        }
        break;
      }
      boundaries.add(pos);
      pos += chunkSize;
    }
    boundaries.add(bytes.length);
    return boundaries;
  }

  /// Lets the printer drain its receive buffer before the transport tears
  /// the connection down. Closing immediately after the final write can
  /// drop the tail of a large job, and some printers only accept a new
  /// connection once the previous one has fully drained — a second print
  /// started too soon then garbles.
  ///
  /// 500ms used to be the wait here — nowhere near enough. A transport
  /// write "succeeding" only means the bytes were handed to the OS
  /// socket/buffer, not that the printer's print head has mechanically
  /// finished stamping them onto paper, which for a full-receipt raster
  /// image (a bitmap ~100+ dot-rows tall for any Khmer/riel receipt) is far
  /// slower than the transfer itself. On real hardware this was verified to
  /// truncate the job right after 500ms's worth of physical printing — the
  /// receipt content printed correctly, but the `feed`/`cut` bytes at the
  /// very end of the stream (see `EscPosReceiptBuilder.build`) never
  /// executed because the connection dropped while the printer was still
  /// mid-image, stalling it there until a manual FEED button press resumed
  /// consuming its own already-received buffer. 3s gives real thermal print
  /// engines enough time to actually finish before the socket closes.
  Future<void> drain() =>
      Future<void>.delayed(const Duration(milliseconds: 3000));
}
