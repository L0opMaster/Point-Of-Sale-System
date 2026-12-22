// Windows-only receipt printing helper.
//
// ── The problem ─────────────────────────────────────────────────────────────
//
// A receipt's PDF page cannot simply use an open-ended format. The `printing`
// plugin forwards the page `width`/`height` to `PrintJob::printPdf`, which
// turns them into a `DEVMODE` custom paper size (`dmPaperWidth`/`dmPaperLength`,
// in tenths of a millimetre). With an infinite page height,
// `round(Infinity * 254 / 72)` overflows the 16-bit `short` those fields expect
// and lands on a garbage paper length.
//
// On top of that, the drivers themselves are unreliable about geometry. A real
// 80mm thermal driver (ZKP8008) reports a paper form of `80 x 297`, exposes no
// named media sizes at all, and describes its imageable area as ~96mm x ~396mm
// with zero margins. None of those numbers is the printable width of the head.
//
// ── The approach ────────────────────────────────────────────────────────────
//
//  * **Portrait, upright content.** The page's width is the receipt's width and
//    its height is the receipt's length; nothing is rotated. This is what makes
//    the user's own Portrait/Landscape choice in the Windows print dialog
//    agree with the document — and it matches the direct thermal transports
//    (bluetooth/usb/network), which stream raw ESC/POS bytes and print
//    correctly because they never negotiate a page at all.
//
//    Earlier revisions instead laid the receipt out on a *landscape* page and
//    rotated the content a quarter turn, as a workaround for the bogus `80 x
//    297` form. That workaround overrode the user's orientation choice and made
//    the driver reflow every label/value row onto two lines. It shipped twice
//    more with rotation defects (a caller that rotated as well, cancelling the
//    turn out and clipping the right-hand column; and a sized wrapper around
//    `pw.Transform.rotateBox`, which clips because it forwards the incoming
//    constraints to its child before measuring the rotated bounding box). The
//    rotation is gone; do not reintroduce it.
//
//  * **The head decides the width.** `PrinterPaperSize.printableWidthMm`
//    (576 dots / 8 dots-per-mm = 72mm for 80mm stock, 48mm for 58mm) is the
//    authority, not the driver's reported media — which is routinely wider
//    than the head can reach and pushes the qty/price column past the last
//    usable dot. [printableReceiptWidthPoints] only ever honour a driver's
//    *narrower* printable area; it never widens past the head.
//
//  * **The length fits the driver's form.** [windowsReceiptPageFormat] clamps
//    the page length to the driver's own paper so the job is never down-scaled
//    to fit — down-scaling is itself a cause of clipped output.
//
// This file is Windows-only by construction — [printReceiptOnWindows] returns
// `null` everywhere else, and callers fall back to their normal print path.
// macOS keeps its own "open the PDF in Preview" behaviour (see
// `PrintService.showNativePrintDialog`).
import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'windows_dialog_foreground_stub.dart'
    if (dart.library.io) 'windows_dialog_foreground_io.dart';

/// Length the receipt page is given, in PDF points.
///
/// This is the length the page asks for up front, not a cap on the receipt: a
/// receipt is a continuous roll, so [windowsReceiptPageFormat] uses this rather
/// than the driver's advertised paper form, and [buildReceiptPdf] grows the page
/// further if the rendered receipt turns out to need more.
///
/// It must be finite — `round(Infinity * 254 / 72)` overflows the 16-bit
/// `dmPaperLength` a Windows driver expects and yields a garbage paper size.
const double receiptHeightPoints = 3800;

/// Whether this build is running on Windows, where the receipt needs the
/// driver-aware fit path below. Written as a `kIsWeb`-guarded check so a web
/// build never touches `dart:io`'s `Platform`.
bool get isWindowsReceiptPlatform =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows || _ioIsWindows);

bool get _ioIsWindows {
  try {
    return Platform.isWindows;
  } catch (_) {
    // No dart:io Platform (web/unsupported embedder) — not Windows.
    return false;
  }
}

/// Prepares receipt [content] for the Windows print page.
///
/// The page is **portrait** and the content is **upright** (see
/// [windowsReceiptPageFormat]), so this applies no rotation at all. It exists
/// only to keep the receipt clear of the printer's non-printable border, which
/// the 80mm head cannot reach and which would otherwise clip the right-hand
/// qty/price column.
///
/// ## History — why there is no rotation here any more
///
/// Earlier revisions rotated the content a quarter turn onto a landscape page
/// as a workaround for drivers reporting a nonsensical paper form. That
/// overrode the user's Portrait/Portrait-Landscape choice in the Windows print
/// dialog and made the driver reflow the content, splitting every label/value
/// row across two lines. Both were reported from the shop floor.
///
/// It also went wrong twice more in ways worth recording, because they are
/// easy to reintroduce:
///
///  * A caller that *also* rotated its own content cancelled this rotation
///    out, leaving the receipt's long side across the page's short axis — the
///    right-hand column was clipped. Content must be handed over upright.
///  * Wrapping the rotation in a sized container (`pw.SizedBox`/`pw.Center`)
///    clipped it as well: `pw.Transform.rotateBox` forwards the incoming
///    constraints to its child before measuring the rotated bounding box.
///
/// None of that applies now that the page and the content are both upright —
/// which is also how the direct thermal transports work, and those print
/// correctly.
pw.Widget fitReceiptContentForPrint(
  pw.Widget content, {
  double edgePaddingPoints = 12,
}) {
  // Horizontal only: the side padding keeps the qty/price column off the
  // head's dead border. Vertical padding just adds blank paper above the
  // header and below the footer.
  return pw.Padding(
    padding: pw.EdgeInsets.symmetric(horizontal: edgePaddingPoints),
    child: content,
  );
}

/// The rotated page's format: receipt length on the X axis, receipt width on
/// the Y axis.
///
/// [contentWidthPoints] is the receipt's printable content width — NOT the
/// nominal roll width. Pass the printable width (e.g. 72mm for an 80mm
/// head), and [edgePaddingPoints] of padding is added on each side so the
/// page totals the roll width. Content laid out inside [contentWidthPoints]
/// is therefore guaranteed to sit within the head's reachable dots.
///
/// [heightPoints] is the page's length (the receipt's height). Prefer
/// [windowsReceiptPageFormat], which derives both dimensions from the driver's
/// own paper; pass an explicit length here only for the direct-to-transport
/// paths (bluetooth/usb/network), which stream raw ESC/POS bytes and never go
/// through a Windows driver's page form.
PdfPageFormat rotatedReceiptPageFormat({
  double heightPoints = receiptHeightPoints,
  double contentWidthPoints = 203,
  double edgePaddingPoints = 12,
}) {
  return PdfPageFormat(
    heightPoints,
    contentWidthPoints + edgePaddingPoints * 2,
    // Explicit, not just the default: any page margin is extra blank paper
    // above/below the receipt.
    marginAll: 0,
  );
}

/// The driver's own printable **horizontal** width for [onLayoutFormat], or
/// `null` when it reports no usable horizontal margins.
///
/// Deliberately not [PdfPageFormat.availableWidth]: that getter subtracts
/// [PdfPageFormat.marginTop]/[marginBottom] from the *height*, i.e. it is the
/// vertical printable extent. The receipt's width is the horizontal extent of
/// the driver's page here (the page is only rotated onto its side later), so
/// using `availableWidth` would read the wrong axis — subtracting top/bottom
/// margins from a width.
double? _driverPrintableWidthPoints(PdfPageFormat format) {
  final left = format.marginLeft;
  final right = format.marginRight;
  if (!left.isFinite || !right.isFinite || left <= 0 && right <= 0) {
    return null;
  }
  final subtractable =
      (left.isFinite ? left : 0) + (right.isFinite ? right : 0);
  final usable = math.min(format.width, format.height) - subtractable;
  return usable > 0 ? usable : null;
}

/// The printable content width, in points, that a receipt should be laid out
/// inside, for a driver reporting [onLayoutFormat] with a head that can reach
/// [headPrintableWidthPoints].
///
/// The driver's reported media is *not* trusted for this: a real 80mm thermal
/// driver (e.g. ZKP8008) reports a page of ~96mm × ~396mm with zero margins —
/// its `PageImageableArea` is the full media, not the head's reachable dots.
/// Sizing the receipt to that width puts the qty/price column ~24mm past the
/// last dot the 576-dot head can reach, so it prints blank. The head's own
/// geometry is the authority (72mm of an 80mm roll, 48mm of 58mm — see
/// `PrinterPaperSize.printableWidthMm`).
///
/// The driver geometry is still honoured when it reports margins that leave a
/// *narrower* printable width than the head — some drivers do, and respecting
/// that avoids printing into their own dead zone. It is never allowed to
/// widen the receipt past the head.
double printableReceiptWidthPoints(
  PdfPageFormat onLayoutFormat,
  double headPrintableWidthPoints,
) {
  var printable = headPrintableWidthPoints;
  final reported = _driverPrintableWidthPoints(onLayoutFormat);
  if (reported != null && reported < printable) printable = reported;
  return math.max(1.0, printable);
}

/// Builds the receipt page format for a Windows job — **portrait**, with the
/// receipt's width as the page width and its length as the page height.
///
/// ## The page length follows the receipt, not the driver's form
///
/// A receipt is a continuous roll: a 13-item order needs more paper than a
/// 2-item one. This page therefore starts from a **long** length (up to
/// [receiptHeightPoints]) rather than being capped to whatever paper form the
/// driver happens to advertise, and [buildReceiptPdf] grows it further if the
/// rendered receipt needs it. The paper simply feeds further, exactly as the
/// working direct-thermal (bluetooth/usb/network) paths do — those stream raw
/// ESC/POS bytes and have no notion of a page at all.
///
/// Capping the length to the driver's form instead caused two reported faults:
///
///  1. A driver advertising the short `80 x 210` form clipped a long receipt,
///     printing it with the **header missing**.
///  2. Shrinking the content to fit that short form made a long receipt print
///     with **smaller text** than a short one.
///
/// Both are symptoms of the same wrong assumption — that a receipt must fit a
/// fixed paper form. It must not; the roll is as long as the order needs.
///
/// The width still comes from [headPrintableWidthPoints] (the thermal head's
/// reachable dots) rather than the driver's reported media, because that media
/// is routinely wider than the head can print — sizing to it pushed the
/// qty/price column past the last reachable dot, where it printed blank.
///
/// ## Why portrait, not the landscape page this used to build
///
/// Earlier revisions rotated the whole receipt a quarter turn onto a landscape
/// page, as a workaround for drivers reporting a nonsensical paper form. That
/// overrode the user's Portrait/Landscape choice in the print dialog, and made
/// the driver reflow every label/value row across two lines. Upright content on
/// an upright page is what the working transports do.
PdfPageFormat windowsReceiptPageFormat(
  PdfPageFormat onLayoutFormat, {
  double headPrintableWidthPoints = 72 * PdfPageFormat.mm,
}) {
  final w = onLayoutFormat.width;
  final h = onLayoutFormat.height;
  final driverUsable = w.isFinite && h.isFinite && w > 0 && h > 0;

  final printable = driverUsable
      ? printableReceiptWidthPoints(onLayoutFormat, headPrintableWidthPoints)
      : math.max(1.0, headPrintableWidthPoints);

  // Length: the generous ceiling, so a normal receipt is never clipped and its
  // text is never shrunk. NOT clamped to the driver's form — see this
  // function's doc comment for the two faults that caused.
  //
  // The ceiling is finite because `round(Infinity * 254 / 72)` overflows the
  // 16-bit `dmPaperLength` a Windows driver expects. A receipt longer than it
  // is grown further by `buildReceiptPdf`'s `_growPageToFitBitmap`, which has
  // the rendered bitmap's height to work from.
  final usableLength = receiptHeightPoints;

  if (kDebugMode) {
    debugPrint('[Print] windowsReceiptPageFormat driver='
        '${w.isFinite ? (w / PdfPageFormat.mm).toStringAsFixed(1) : w}x'
        '${h.isFinite ? (h / PdfPageFormat.mm).toStringAsFixed(1) : h}mm '
        '-> page(portrait)='
        '${(printable / PdfPageFormat.mm).toStringAsFixed(1)}x'
        '${(usableLength / PdfPageFormat.mm).toStringAsFixed(1)}mm '
        '(length follows the receipt, not the driver form)');
  }

  // Portrait: width = receipt width, height = receipt length.
  return PdfPageFormat(
    printable,
    math.max(1.0, usableLength),
    marginAll: 0,
  );
}

/// The reachable print width, in PDF points, of [paperSize]'s thermal head —
/// the value to pass as `printReceiptOnWindows`'s `headPrintableWidthPoints`.
///
/// Kept here rather than at each call site so a caller only needs this
/// module's import, not `package:pdf` + `PrinterPaperSize` + the dots-per-mm
/// arithmetic, and so the 8 dots/mm conversion has exactly one definition
/// (it must stay in step with `PrinterPaperSize.dotWidth`).
///
/// The paper size is taken as a plain millimetre width rather than a
/// `PrinterPaperSize` to keep this module free of a dependency on
/// `features/pos/` — callers pass `paperSize.printableWidthMm`.
double printableReceiptWidthForPaper(double printableWidthMm) =>
    printableWidthMm * PdfPageFormat.mm;

/// Prints a receipt on Windows sized to the real printer paper, then closes
/// the job — or returns `null` when this isn't Windows or the driver couldn't
/// be reached, so callers fall back to their normal print path.
///
/// [buildBytes] receives the page format the driver reported and must return
/// the finished PDF for it; it is called again whenever the user changes a
/// print setting, which is why the receipt is (re)built inside the callback
/// instead of being rendered once up front.
///
/// [headPrintableWidthPoints] is the reachable print width of the configured
/// printer head — pass `paperSize.printableWidthMm * PdfPageFormat.mm` so the
/// receipt is laid out for the right roll size (72mm for 80mm stock, 48mm for
/// 58mm). See [windowsReceiptPageFormat] for why the driver's own reported
/// media is not used for this.
///
/// Returns `true` if the job was submitted, `false` if the user cancelled it.
Future<bool?> printReceiptOnWindows({
  required Future<Uint8List> Function(PdfPageFormat onLayoutFormat) buildBytes,
  required String name,
  double headPrintableWidthPoints = 72 * PdfPageFormat.mm,
  Duration timeout = const Duration(seconds: 60),
}) async {
  if (!isWindowsReceiptPlatform) return null;
  try {
    // The driver's Print Setup dialog can open behind the full-screen app.
    unawaited(raiseOwnPrintDialog());
    await Printing.layoutPdf(
      onLayout: (format) => buildBytes(windowsReceiptPageFormat(
        format,
        headPrintableWidthPoints: headPrintableWidthPoints,
      )),
      name: name,
      dynamicLayout: true,
      usePrinterSettings: true,
    ).timeout(timeout);
    return true;
  } on TimeoutException {
    debugPrint('[Print] Windows print dialog timed out (sheet hidden or not '
        'completed): $name');
    return false;
  } catch (e) {
    debugPrint('[Print] Windows fit-to-paper print failed: $e');
    return null;
  }
}
