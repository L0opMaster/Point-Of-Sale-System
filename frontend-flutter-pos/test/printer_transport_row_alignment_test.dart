// Regression test for garbled Bluetooth thermal receipts: writePaced's
// fixed 4096-byte chunk boundaries used to land in the middle of a GS v 0
// raster image row (neither the 58mm nor 80mm row width divides 4096
// evenly), and the pause inserted at that boundary desyncs some printer
// firmware's raster state machine mid-row — producing exactly the
// smeared/wrapped-to-the-left-edge text seen on real hardware. This proves
// no chunk boundary can land inside a row anymore, for a realistic
// multi-thousand-byte image at both paper widths.
import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/printer_transport.dart';
import 'package:image/image.dart' as img;

class _FakeTransport extends PrinterTransport {
  final List<List<int>> chunksSent = [];
  @override
  bool get isConnected => true;
  @override
  Future<void> connect() async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<void> write(List<int> bytes) => writePaced(bytes, (chunk) async {
        chunksSent.add(chunk);
      });
}

Future<List<int>> _buildImageRasterBytes(int widthPx, int heightPx) async {
  final image = img.Image(width: widthPx, height: heightPx, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(255, 255, 255, 255));
  final profile = await CapabilityProfile.load();
  final generator = Generator(
      widthPx == 384 ? PaperSize.mm58 : PaperSize.mm80, profile);
  return generator.imageRaster(image, align: PosAlign.left);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final widthPx in [384, 576]) {
    final rowWidth = widthPx ~/ 8;

    test('no chunk boundary splits a raster row (widthPx=$widthPx)',
        () async {
      // Tall enough that the image alone spans many 4096-byte chunks.
      const heightPx = 400;
      final bytes = await _buildImageRasterBytes(widthPx, heightPx);
      expect(bytes.length, greaterThan(4096 * 2),
          reason: 'test fixture must actually exercise multiple chunks');

      final marker = [0x1D, 0x76, 0x30];
      var headerStart = -1;
      for (var i = 0; i <= bytes.length - marker.length; i++) {
        if (bytes[i] == marker[0] &&
            bytes[i + 1] == marker[1] &&
            bytes[i + 2] == marker[2]) {
          headerStart = i;
          break;
        }
      }
      final imgStart = headerStart + 8;

      final transport = _FakeTransport();
      await transport.write(bytes);

      // Reconstruct chunk boundaries from what was actually sent.
      var pos = 0;
      for (final chunk in transport.chunksSent) {
        pos += chunk.length;
        if (pos == bytes.length) continue; // final boundary, always fine
        final offsetIntoImage = pos - imgStart;
        if (offsetIntoImage <= 0) continue; // boundary before the image
        expect(offsetIntoImage % rowWidth, 0,
            reason: 'chunk boundary at byte $pos falls ${offsetIntoImage % rowWidth} '
                'bytes into a row instead of exactly on a row boundary');
      }
    });
  }
}
