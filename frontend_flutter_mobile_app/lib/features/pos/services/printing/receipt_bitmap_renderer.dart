import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image/image.dart' as img;

import '../../../../core/utils/print_khmer_boost.dart';
import '../../../../core/utils/print_perf.dart';
import '../../widgets/receipt_paper_view.dart';
import 'printer_profile.dart';
import 'receipt_layout_spec.dart';
import 'receipt_view_model.dart';

/// Thrown when [ReceiptBitmapRenderer] fails to rasterize a receipt.
///
/// Deliberately a distinct type (not a bare [StateError]) so callers can
/// tell "the Khmer bitmap render itself failed" apart from other print
/// failures (printer not connected, network error, ...) and surface a
/// specific message instead of a generic "print failed" — and, just as
/// importantly, so there is no path that catches this generically and
/// silently falls back to sending raw Khmer text to printer firmware.
class ReceiptRenderException implements Exception {
  const ReceiptRenderException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Renders a [ReceiptViewModel] to a raster image, for thermal printers that
/// can't render Khmer glyphs natively (and, via [render], for embedding into
/// a Khmer PDF/driver receipt — see `print_service.dart`).
///
/// The trick: build the receipt as an ordinary Flutter widget tree (using
/// the bundled NotoSansKhmer font), mount it off-screen via a real
/// [OverlayEntry] positioned far outside the viewport, and rasterize it with
/// `RenderRepaintBoundary.toImage`. Because it's a real, attached widget
/// subtree, Flutter's own text shaping engine does the hard part (Khmer
/// glyph selection, reordering, stacking) — this never has to reimplement
/// font rendering.
///
/// Every mount through this renderer is inherently "for print" — nothing
/// else calls it — so [renderWidgetImage] always wraps [child] in
/// `PrintKhmerBoost` (see `core/utils/print_khmer_boost.dart`), letting any
/// Khmer-containing text inside decide on its own to render at the
/// printer-only kPrintKhmerSizeBoostPx size. [ReceiptContent]'s own `forPrint: true` (set by
/// [renderImage] below) separately forces its status colors (amber/green)
/// to pure black for the same "printer output must be black-only" reason —
/// two different signals for two different printer-only concerns, both
/// already false/absent for the on-screen preview, which never mounts
/// through this renderer at all.
class ReceiptBitmapRenderer {
  const ReceiptBitmapRenderer();

  /// Renders [receipt] at the given paper width and returns a decoded,
  /// full-quality (undithered) [img.Image] — the raw rasterization, with no
  /// assumption made yet about what it's for. [render] dithers this for
  /// thermal use; `print_service.dart`'s Khmer PDF embedding uses this
  /// directly, since a PDF viewer/driver renders grayscale/antialiased text
  /// natively and doesn't need (or want — dithering looks noisy on screen)
  /// the 1-bit conversion thermal raster printing requires.
  ///
  /// Requires a [BuildContext] with an [Overlay] ancestor (any screen
  /// context works — the app always has a root `Navigator`/`Overlay`).
  Future<img.Image> renderImage(
    BuildContext context,
    ReceiptViewModel receipt,
    PrinterPaperSize paperSize, {
    double scaleOffset = 0,
  }) {
    return renderWidgetImage(
      context,
      ReceiptContent(
        receipt: receipt,
        forPrint: true,
        typography: paperSize.receiptTypography(
          scaleOffset: scaleOffset,
          forPrint: true,
        ),
      ),
      paperSize,
    );
  }

  /// [renderImage], generalized to an arbitrary [child] widget instead of a
  /// [ReceiptViewModel] — same off-screen-mount-and-rasterize machinery,
  /// just not hard-coded to [ReceiptContent]. Added for the lightweight,
  /// non-receipt tickets (queue-number ticket, credit payment stub — see
  /// `print_service.dart`) that need a single Khmer field rendered as a
  /// bitmap but have no [ReceiptViewModel] behind them to build one from.
  ///
  /// Requires a [BuildContext] with an [Overlay] ancestor (any screen
  /// context works — the app always has a root `Navigator`/`Overlay`).
  Future<img.Image> renderWidgetImage(
    BuildContext context,
    Widget child,
    PrinterPaperSize paperSize,
  ) async {
    final boundaryKey = GlobalKey();
    final overlay = Overlay.of(context, rootOverlay: true);

    // Mount at the exact same logical width the on-screen preview renders
    // [ReceiptContent] at (see receipt_paper_view.dart) — an *explicit*
    // width, not anything inherited from the Overlay/screen, so this can
    // never accidentally pick up desktop/full-screen/A4 width. Previously
    // this mounted a completely different, hand-duplicated widget
    // (`_ReceiptDocument`) at `paperSize.dotWidth` logical px (384/576 —
    // roughly double the preview's 300), which is why the Khmer PDF used to
    // look structurally different and much wider than the preview. The
    // printer's dot width is a *pixel* target, not a layout width — it's
    // reached below via `pixelRatio`, not by stretching the widget itself.
    const logicalWidth = kReceiptContentWidth;
    final pixelRatio = paperSize.dotWidth / logicalWidth;
    double? measuredMaxWidth;

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => Positioned(
        left: -100000,
        top: 0,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Material(
            color: Colors.white,
            child: RepaintBoundary(
              key: boundaryKey,
              child: Container(
                width: logicalWidth,
                color: Colors.white,
                // Asymmetric horizontal margins, so no glyph sits on the paper's
                // outermost pixel:
                //
                //  * RIGHT ([kReceiptEdgeInset]) carries the head's unreachable
                //    border. The content used to be laid out flush to both edges,
                //    which put every amount's right edge at exactly the last
                //    printable pixel (measured: `amount 1 right=300.0` on a
                //    300px-wide receipt), where an 80mm thermal head cannot
                //    reach — its outer ~4mm is mechanically non-printable, the
                //    same border `PrinterPaperSize.printableWidthMm` already
                //    accounts for on the ESC/POS path (72mm of an 80mm roll).
                //    The last character of each value was therefore clipped:
                //    `ₛ16,500` printed as `ₛ16,5`.
                //
                //  * LEFT ([kReceiptLeftInset]) is only breathing room. Applying
                //    the full inset on both sides left a visible ~4mm gap before
                //    the item names, which this 72mm-wide paper cannot spare.
                //
                // The vertical margin already existed for the same class of
                // reason.
                padding: const EdgeInsets.only(
                  left: kReceiptLeftInset,
                  right: kReceiptEdgeInset,
                  top: 4,
                  bottom: 4,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // Confirms the child actually received the explicit
                    // width above, not a loose/full-screen constraint from
                    // the Overlay — see [ReceiptBitmapRenderer] doc comment.
                    measuredMaxWidth = constraints.maxWidth;
                    return PrintKhmerBoost(child: child);
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );

    overlay.insert(entry);
    try {
      // Two frames: first mounts+lays out the subtree, second ensures it
      // has fully repainted before we capture.
      await timePrintStage('receiptWidgetMount', () async {
        await WidgetsBinding.instance.endOfFrame;
        await WidgetsBinding.instance.endOfFrame;
      });

      final renderObject = boundaryKey.currentContext?.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) {
        throw const ReceiptRenderException(
          'Unable to render Khmer receipt: bitmap boundary failed to mount.',
        );
      }
      if (kDebugMode) {
        debugPrint(
          '[ReceiptLayout] mode=raster paper=${paperSize.name} '
          'logicalWidth=$logicalWidth maxWidth=$measuredMaxWidth '
          'pixelRatio=${pixelRatio.toStringAsFixed(3)}',
        );
      }
      final uiImage = await timePrintStage(
        'receiptToImage',
        () => renderObject.toImage(pixelRatio: pixelRatio),
      );
      // Raw RGBA, not PNG: this used to encode to PNG here and immediately
      // img.decodePng it below — a full zlib compress+decompress round trip
      // for bytes that were about to be thrown away anyway. Raw RGBA is an
      // uncompressed memory copy on both sides, and img.Image.fromBytes
      // accepts it directly — same pixels, no compression work.
      final byteData = await timePrintStage(
        'receiptToRawBytes',
        () => uiImage.toByteData(format: ui.ImageByteFormat.rawRgba),
      );
      final width = uiImage.width;
      final height = uiImage.height;
      uiImage.dispose();
      if (byteData == null) {
        throw const ReceiptRenderException(
          'Unable to render Khmer receipt: failed to encode the rendered image.',
        );
      }
      final decoded = timePrintStageSync(
        'receiptBytesToImage',
        () => img.Image.fromBytes(
          width: width,
          height: height,
          bytes: byteData.buffer,
          numChannels: 4,
          order: img.ChannelOrder.rgba,
        ),
      );
      final trimmed = trimVerticalWhitespace(decoded);
      if (kDebugMode) {
        debugPrint(
          '[ReceiptLayout] mode=raster paper=${paperSize.name} outputPixels=${width}x$height'
          '${trimmed.height == height ? '' : ' trimmedTo=${trimmed.width}x${trimmed.height}'}',
        );
      }
      return trimmed;
    } finally {
      entry.remove();
    }
  }

  /// [renderImage], prepared for `Generator.imageRaster()` — direct thermal
  /// (ESC/POS) printing is strictly black/white.
  ///
  /// This used to run Floyd-Steinberg dithering here. That turned out to be
  /// actively harmful for a text-only document like a receipt: `imageRaster`
  /// (in `esc_pos_utils_plus`'s `Generator._toRasterFormat`/
  /// `_packBitsIntoBytes`) re-grayscales *and re-thresholds every pixel at a
  /// fixed value of 127* no matter what we hand it — so the dithered
  /// grayscale ramp was never actually preserved, only its per-pixel
  /// noise. For a solid-colored stroke that's fine, but for anything near
  /// the threshold (a thin numeral stroke, a Khmer diacritic) error
  /// diffusion scatters that pixel run into an alternating on/off pattern —
  /// a stroke that should print as one continuous line instead prints as a
  /// broken row of dots (this is what dithering is *for* on a photo, where
  /// it trades resolution for tonal range — the exact wrong trade for
  /// text). [quantizeForPrint] hard-thresholds the render to pure black/
  /// white before that fixed cut instead, so a normal-weight stroke prints
  /// as one solid shape rather than a scatter, and a faint/thin anti-
  /// aliased edge (still keeping Khmer legible, per the original concern
  /// here) resolves to solid ink instead of dithering away to nothing.
  Future<img.Image> render(
    BuildContext context,
    ReceiptViewModel receipt,
    PrinterPaperSize paperSize, {
    double scaleOffset = 0,
  }) async {
    final decoded = await renderImage(
      context,
      receipt,
      paperSize,
      scaleOffset: scaleOffset,
    );
    return timePrintStageSync(
      'receiptThermalPrep',
      () => padWidthToMultipleOf8(quantizeForPrint(decoded)),
    );
  }

  /// [renderWidgetImage], prepared for `Generator.imageRaster()` — same
  /// reasoning as [render], generalized to an arbitrary [child] widget.
  Future<img.Image> renderWidget(
    BuildContext context,
    Widget child,
    PrinterPaperSize paperSize,
  ) async {
    final decoded = await renderWidgetImage(context, child, paperSize);
    return timePrintStageSync(
      'receiptThermalPrep',
      () => padWidthToMultipleOf8(quantizeForPrint(decoded)),
    );
  }

  /// Quantizes every pixel to pure black ink or pure white paper — no
  /// partial-alpha/gray pixel survives. Used both to prepare a receipt for
  /// `imageRaster`'s fixed 127 grayscale threshold (thermal/ESC-POS) and,
  /// via [render] being reused for [print_service.dart]'s PDF Khmer
  /// embedding, to guarantee the print-preview/PDF shows the exact same
  /// solid-black text as thermal output — see [render]'s doc comment for
  /// why dithering was already ruled out here.
  ///
  /// This replaced `img.adjustColor(image, contrast: 1.3, gamma: 2.2)`,
  /// which measured as actively destructive rather than protective: that
  /// call's contrast step computes `avgLum*(1-contrast) + r*contrast` per
  /// channel *before* gamma, and for contrast=1.3 that is negative for any
  /// r at or below ~0.115 normalized (raw 8-bit 0-29) — i.e. exactly the
  /// solid, fully-opaque interior of an ordinary glyph stroke. Raising that
  /// negative value to the fractional gamma exponent (2.2) produces `NaN`,
  /// which this `image` package version writes back as pure white (255).
  /// Verified directly: `adjustColor(contrast: 1.3, gamma: 2.2)` maps every
  /// raw channel value 0-29 to 255, turning the darkest, most legible ink
  /// pixels invisible while only lighter anti-aliased edge pixels (which
  /// happen to land above that threshold) survived, darkened — the exact
  /// inverse of "protect thin/faint strokes". Small/thin text (address,
  /// phone, footer) has proportionally more of its ink concentrated near
  /// pure black relative to its size, so it lost the most and read as
  /// faded/gray; a large bold title had enough surviving edge structure to
  /// still look mostly solid. A hard threshold has no such failure mode —
  /// it is monotonic, can never invert dark to light, and by construction
  /// leaves nothing but pure black (0,0,0 @ 100% alpha) or pure white.
  static img.Image quantizeForPrint(img.Image image) {
    const threshold = 200; // luminance 0-255; below = ink, else = paper
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        final p = image.getPixel(x, y);
        final lum = (p.r + p.g + p.b) / 3;
        final v = lum < threshold ? 0 : 255;
        image.setPixelRgba(x, y, v, v, v, 255);
      }
    }
    return image;
  }

  /// Crops blank (all-white) rows off the top and bottom of [image], keeping
  /// [marginPx] of white above the first inked row and below the last one.
  ///
  /// The widget tree carries its own top/bottom spacers and the renderer adds
  /// an inset on top of that — all of it ends up as blank paper before the
  /// header and after the footer. Trimming to the real ink bounds makes the
  /// printed margin a single known value instead of the sum of every spacer.
  /// Width is never touched. Applied inside [renderWidgetImage], so the PDF
  /// page-sizing measurement and the image actually drawn always agree.
  ///
  /// Returns [image] unchanged when it has no ink at all.
  static img.Image trimVerticalWhitespace(
    img.Image image, {
    int marginPx = 8,
    int whiteAbove = 250,
  }) {
    bool rowHasInk(int y) {
      for (var x = 0; x < image.width; x++) {
        final p = image.getPixel(x, y);
        if ((p.r + p.g + p.b) / 3 < whiteAbove) return true;
      }
      return false;
    }

    var first = -1;
    for (var y = 0; y < image.height; y++) {
      if (rowHasInk(y)) {
        first = y;
        break;
      }
    }
    if (first < 0) return image;
    var last = first;
    for (var y = image.height - 1; y > first; y--) {
      if (rowHasInk(y)) {
        last = y;
        break;
      }
    }

    final top = (first - marginPx).clamp(0, image.height - 1);
    final bottom = (last + marginPx).clamp(0, image.height - 1);
    final newHeight = bottom - top + 1;
    if (top == 0 && newHeight == image.height) return image;
    return img.copyCrop(
      image,
      x: 0,
      y: top,
      width: image.width,
      height: newHeight,
    );
  }

  /// Pads [image] on the right with solid white pixels until its width is a
  /// multiple of 8, if it isn't already.
  ///
  /// `esc_pos_utils_plus`'s `Generator._toRasterFormat` (the code
  /// `imageRaster()` — called on every bitmap-printed receipt, i.e. every
  /// receipt with Khmer text or a `៛` amount — hands this image to) has a
  /// corrupting bug in its own "make width divisible by 8" branch: instead
  /// of padding in place, it discards the real pixel bytes (overwrites
  /// `oneChannelBytes` with a fresh all-zero buffer) and only inserts more
  /// zeros, so every row after the first ends up reading the wrong bytes —
  /// producing exactly the smeared/overlapping, cut-off-mid-row text a
  /// garbled thermal receipt shows. In this app's own pipeline the image
  /// width should already always land on a multiple of 8 (300 logical px ×
  /// `paperSize.dotWidth / 300` resolves to exactly 384 or 576), but that
  /// guarantee lives in floating-point pixel-ratio math several layers away
  /// from the print call site — this is a cheap, local guarantee that the
  /// buggy branch can never fire for this app's output, regardless of any
  /// future change to `kReceiptContentWidth`, `PrinterPaperSize.dotWidth`, or
  /// how Flutter's `RenderRepaintBoundary.toImage` rounds physical pixels on
  /// a given platform/Flutter version.
  static img.Image padWidthToMultipleOf8(img.Image image) {
    final remainder = image.width % 8;
    if (remainder == 0) return image;
    final paddedWidth = image.width + (8 - remainder);
    final padded = img.Image(
      width: paddedWidth,
      height: image.height,
      numChannels: 4,
    );
    img.fill(padded, color: img.ColorRgba8(255, 255, 255, 255));
    img.compositeImage(padded, image, blend: img.BlendMode.direct);
    return padded;
  }
}
