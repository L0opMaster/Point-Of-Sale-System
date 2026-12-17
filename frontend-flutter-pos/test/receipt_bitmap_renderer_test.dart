// Regression coverage for the Khmer-safe receipt bitmap renderer's
// non-rendering pieces (see receipt_bitmap_renderer.dart).
//
// What's NOT tested here, and why: actually invoking
// ReceiptBitmapRenderer.render/renderImage requires mounting a real
// OverlayEntry and awaiting `WidgetsBinding.instance.endOfFrame` twice.
// Under this project's `flutter test` environment, that combination
// reliably renders a correct image (confirmed independently — a manual
// render was inspected visually during development and showed correct
// Khmer shaping) but then the test process hangs at shutdown afterward
// (`Bad state: Cannot close sink while adding stream`), regardless of
// context source (MaterialApp+Builder or a bare Overlay) or whether
// `pumpAndSettle` is used to flush pending work first. This reproduces
// identically across multiple independent attempts, so it's a real
// environment limitation of this sandbox's `flutter test`/rasterizer setup,
// not a bug in the renderer or something fixable from test code — landing
// a test that hangs here would be a permanent false CI failure, which is
// worse than no automated coverage. See the PDF/gen-Khmer-bitmap final
// report for how this was verified instead.
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/receipt_bitmap_renderer.dart';
import 'package:image/image.dart' as img;

void main() {
  group('ReceiptRenderException (Phase 14 — clear, specific print errors)', () {
    test('carries a clear, specific message', () {
      const e = ReceiptRenderException('Unable to render Khmer receipt: x');
      expect(e.toString(), 'Unable to render Khmer receipt: x');
      expect(e, isA<Exception>());
    });
  });

  group('ReceiptBitmapRenderer.quantizeForPrint — solid black/white only', () {
    // Regression coverage for a real bug this replaced: the previous
    // implementation (`img.adjustColor(image, contrast: 1.3, gamma: 2.2)`)
    // computed a negative intermediate value for any near-black source
    // pixel (raw 0-29), then raised that negative value to the fractional
    // gamma exponent — producing NaN, which this `image` package version
    // writes back as pure WHITE. That inverted the darkest, most solid ink
    // pixels of ordinary glyph strokes into invisible background, which is
    // exactly what made thin/small print text (addresses, labels, footers)
    // look faded/gray next to a bold title with more surviving structure.
    // These tests pin down the two failure modes directly, without needing
    // a real widget render (see this file's header comment for why that's
    // not exercised here).

    img.Image solidImage(int r, int g, int b) {
      final image = img.Image(width: 4, height: 4);
      for (var y = 0; y < image.height; y++) {
        for (var x = 0; x < image.width; x++) {
          image.setPixelRgba(x, y, r, g, b, 255);
        }
      }
      return image;
    }

    test('pure black input (0,0,0) stays black — not inverted to white', () {
      final result =
          ReceiptBitmapRenderer.quantizeForPrint(solidImage(0, 0, 0));
      final p = result.getPixel(0, 0);
      expect(p.r, 0);
      expect(p.g, 0);
      expect(p.b, 0);
    });

    test('near-black input (raw 10) resolves to solid black, not white', () {
      // Exactly the range the old contrast+gamma combo corrupted to NaN.
      final result =
          ReceiptBitmapRenderer.quantizeForPrint(solidImage(10, 10, 10));
      final p = result.getPixel(0, 0);
      expect(p.r, 0);
      expect(p.g, 0);
      expect(p.b, 0);
    });

    test(
        'no intermediate gray survives for any input — output is always '
        'pure black or pure white', () {
      for (final v in [0, 10, 40, 80, 120, 160, 180, 200, 220, 240, 255]) {
        final result =
            ReceiptBitmapRenderer.quantizeForPrint(solidImage(v, v, v));
        final p = result.getPixel(0, 0);
        expect(p.r, anyOf(0, 255), reason: 'source value $v produced gray');
        expect(p.r, p.g);
        expect(p.g, p.b);
        expect(p.a, 255, reason: 'output must be fully opaque');
      }
    });

    test('pure white background stays white', () {
      final result =
          ReceiptBitmapRenderer.quantizeForPrint(solidImage(255, 255, 255));
      final p = result.getPixel(0, 0);
      expect(p.r, 255);
      expect(p.g, 255);
      expect(p.b, 255);
    });
  });
}
