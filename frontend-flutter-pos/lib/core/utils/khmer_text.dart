/// Whether [text] contains any Khmer-script character.
///
/// Single source of truth for "does this string need Khmer-safe rendering"
/// — used by [ReceiptViewModel.containsKhmer] (decides thermal
/// text-vs-bitmap and PDF text-vs-bitmap for receipts) and
/// [KhmerTextRasterizer] (decides per-cell text-vs-bitmap for A4 reports),
/// so both never drift into checking Khmer presence two different ways.
// Excludes U+17DB (Khmer Sign Riel, ៛) from an otherwise-contiguous Khmer
// block match: a bare currency amount like "៛10,000" is digits/punctuation,
// not Khmer script needing shaped-glyph rendering or the printer's Khmer
// legibility boost — without this carve-out, every price on a Riel-currency
// receipt was misdetected as "Khmer text", inflating every item/subtotal/
// total value by kPrintKhmerSizeBoostPx for no legibility reason.
final RegExp _khmerPattern = RegExp(r'[ក-៚ៜ-៿]');

bool containsKhmerText(String text) => _khmerPattern.hasMatch(text);
