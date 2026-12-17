import 'package:flutter/widgets.dart';

import 'khmer_text.dart';

/// Ambient signal, present only inside a widget tree being rasterized for
/// PRINT (thermal ESC/POS bitmap or a PDF's Khmer-image embed — see
/// `receipt_bitmap_renderer.dart`), never inside an on-screen preview.
///
/// Lets any text widget below it (`_Text` in `receipt_paper_view.dart`,
/// the text builders in `ticket_line_widgets.dart` and
/// `table_qr_card_content.dart`) decide, per instance, whether ITS OWN
/// specific string needs the printer-only Khmer legibility boost
/// ([kPrintKhmerSizeBoostPx]) — without threading a `forPrint` flag through
/// every one of those files' individual text call sites. A pure-English/
/// numeric text element next to a Khmer one in the same print render is
/// never boosted — see [khmerBoostedFontSize].
class PrintKhmerBoost extends InheritedWidget {
  const PrintKhmerBoost({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PrintKhmerBoost>() != null;

  @override
  bool updateShouldNotify(PrintKhmerBoost oldWidget) => false;
}

/// The printer-only Khmer legibility boost, added to a text element's own
/// existing base font size — not a ratio/multiplier, a flat px addition, so
/// every text element keeps its own relative size hierarchy (business name
/// vs. item name vs. footnote) instead of being normalized to one size.
const double kPrintKhmerSizeBoostPx = 4;

/// [baseSize], boosted by [kPrintKhmerSizeBoostPx] only when both (a) this
/// subtree is wrapped in [PrintKhmerBoost] (i.e. being rasterized for print,
/// not shown on screen) and (b) [text] itself actually contains Khmer —
/// English/numeric text is never boosted, even inside an otherwise-Khmer
/// print render, and Khmer text is never boosted on screen.
double khmerBoostedFontSize(
  BuildContext context,
  String text,
  double baseSize,
) {
  if (containsKhmerText(text) && PrintKhmerBoost.of(context)) {
    return baseSize + kPrintKhmerSizeBoostPx;
  }
  return baseSize;
}
