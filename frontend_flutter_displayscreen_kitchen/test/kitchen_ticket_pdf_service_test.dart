// Regression coverage for the Khmer-safe kitchen-ticket PDF pipeline's
// non-rendering piece (see kitchen_ticket_pdf_service.dart).
//
// What's NOT tested here, and why: actually invoking
// KitchenTicketPdfService.buildPdf requires mounting a real OverlayEntry
// and awaiting `WidgetsBinding.instance.endOfFrame` twice — the same
// off-screen-capture technique frontend-flutter-pos's ReceiptBitmapRenderer
// uses. In this sandbox that combination hangs under both `flutter test`
// AND `flutter test integration_test/... -d linux` (a real display and a
// real engine are both present — verified, not assumed), reproducing
// frontend-flutter-pos's own documented finding for the identical
// technique (see that app's test/receipt_bitmap_renderer_test.dart header
// comment): a real environment limitation of this sandbox's capture setup,
// not a bug in the renderer. Landing a test that hangs here would be a
// permanent false CI failure, which is worse than no automated coverage —
// same call frontend-flutter-pos's own team already made.
//
// The full pipeline was instead verified by running a standalone Flutter
// entry point on the real engine (`flutter run -d linux`, not the test
// harness) that called `KitchenTicketPdfService.buildPdf` directly for an
// English-only, a Khmer-only, and a mixed Khmer+English ticket, each at
// the matching MaterialApp locale, and wrote the resulting PDFs to disk.
// All three completed without hanging and produced valid, correctly-sized
// PDFs; visual inspection of the output confirmed correct Khmer glyph
// shaping (vowel reordering, coeng/subscript stacking), correct mixed-
// script rendering within a single line, solid black text throughout, and
// the intended bold/italic hierarchy — exactly the guarantees this task
// requires. That verification script was temporary and has been removed;
// this is a record of what was checked, not a claim of what is currently
// re-checked by any test in this repo.
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:frontend_flutter_displayscreen_kitchen/features/kitchen/services/printing/kitchen_ticket_pdf_service.dart';

/// `quantizeToPureBlackAndWhite` — the step that makes the printed output
/// strictly black-and-white — actually collapses grey/faded/anti-aliased
/// pixels to pure black or pure white, never leaving a grey pixel behind.
void main() {
  group('quantizeToPureBlackAndWhite', () {
    test('collapses grey and anti-aliased pixels to pure black or pure white', () {
      final image = img.Image(width: 5, height: 1);
      // Pure black, pure white, mid-grey (below threshold -> ink), a
      // near-white anti-aliased edge pixel (above threshold -> paper), and
      // a colored pixel (e.g. a stray blue) — none of these may survive.
      image.setPixelRgba(0, 0, 0, 0, 0, 255); // black
      image.setPixelRgba(1, 0, 255, 255, 255, 255); // white
      image.setPixelRgba(2, 0, 128, 128, 128, 255); // mid-grey
      image.setPixelRgba(3, 0, 230, 230, 230, 255); // faint anti-aliased edge
      image.setPixelRgba(4, 0, 30, 30, 200, 255); // stray color

      final quantized = KitchenTicketPdfService.quantizeToPureBlackAndWhite(image);

      for (var x = 0; x < 5; x++) {
        final p = quantized.getPixel(x, 0);
        final isPureBlack = p.r == 0 && p.g == 0 && p.b == 0 && p.a == 255;
        final isPureWhite = p.r == 255 && p.g == 255 && p.b == 255 && p.a == 255;
        expect(isPureBlack || isPureWhite, isTrue,
            reason: 'pixel $x must be pure black or pure white, got '
                '(${p.r},${p.g},${p.b},${p.a})');
      }
      // Specific expectations, not just "one of the two":
      expect(quantized.getPixel(0, 0).r, 0); // black stays black
      expect(quantized.getPixel(1, 0).r, 255); // white stays white
      expect(quantized.getPixel(2, 0).r, 0); // mid-grey -> ink
      expect(quantized.getPixel(3, 0).r, 255); // faint edge -> paper
      expect(quantized.getPixel(4, 0).r, 0); // stray color -> ink (dark enough)
    });
  });
}
