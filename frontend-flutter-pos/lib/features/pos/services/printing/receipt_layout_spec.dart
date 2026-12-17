// Shared receipt design values — the single source of truth for what a
// receipt is supposed to LOOK like, independent of which renderer draws it.
//
// receipt_preview_screen.dart (on-screen Flutter widgets) and
// print_service.dart (pw widgets, PDF/driver transport) cannot literally
// share UI widgets — Flutter's widget system and package:pdf's are
// unrelated tree types — so instead they share this: the same named
// typography scale and the same spacing constants, so the printed PDF
// can't silently drift back into a different-looking document again.
//
// The actual base numbers live in [ReceiptFontSizes] (core/services/
// printing/print_typography.dart), shared with A4 report/inventory PDFs —
// this class only maps those 6 generic roles onto the 15 specific named
// slots every receipt renderer's call sites already depend on, so this
// file's shape doesn't need to change every time the base numbers do.
import '../../../../core/services/printing/print_typography.dart';
import 'printer_profile.dart';

class ReceiptTypography {
  const ReceiptTypography({
    required this.businessTitle,
    required this.businessInfo,
    required this.metadataLabel,
    required this.metadataValue,
    required this.tableHeader,
    required this.itemName,
    required this.itemQty,
    required this.itemPrice,
    required this.itemNote,
    required this.summaryLabel,
    required this.summaryValue,
    required this.totalLabel,
    required this.totalValue,
    required this.footer,
    required this.footerSmall,
  });

  /// Business name — the largest, boldest text on the receipt.
  final double businessTitle;

  /// Address / phone lines under the business name.
  final double businessInfo;

  /// Left-column labels in the invoice-metadata block (Invoice No., Date,
  /// Time, Cashier).
  final double metadataLabel;

  /// Right-column values in the invoice-metadata block.
  final double metadataValue;

  /// The "Item / Qty / Total" column-header row above the line items.
  final double tableHeader;

  /// Line item product name.
  final double itemName;

  /// Line item quantity column.
  final double itemQty;

  /// Line item price/line-total column.
  final double itemPrice;

  /// Modifier summary / note line under an item (smallest item-level text).
  final double itemNote;

  /// Plain summary rows (Subtotal, Paid, Change) — label side.
  final double summaryLabel;

  /// Plain summary rows — value side (one step larger than [summaryLabel],
  /// matching the on-screen design's emphasis even on non-bold rows).
  final double summaryValue;

  /// The grand-Total row's label (bold).
  final double totalLabel;

  /// The grand-Total row's value — the single largest number on the
  /// receipt after the business title.
  final double totalValue;

  /// The "Thank you" footer line (bold).
  final double footer;

  /// Website / "Powered by" footer lines (smallest text on the receipt).
  final double footerSmall;

  /// Maps the 6 generic [ReceiptFontSizes] roles onto this class's 15
  /// specific named slots. Subtotal/summary rows and the grand Total row
  /// intentionally resolve to the same [ReceiptFontSizes.totals] size —
  /// see the Totals role in the printing spec: only 6 sizes are specified,
  /// not a distinct one per row.
  ///
  /// Used for the on-screen preview only ([ReceiptPaperView]/[ReceiptContent]
  /// with `forPrint: false`) — see [forPrint] for the printed document's
  /// (deliberately different) sizing.
  factory ReceiptTypography.from(ReceiptFontSizes f) => ReceiptTypography(
        businessTitle: f.header,
        businessInfo: f.subHeader,
        metadataLabel: f.body,
        metadataValue: f.body,
        tableHeader: f.tableColumn,
        itemName: f.body,
        itemQty: f.body,
        itemPrice: f.body,
        itemNote: f.body,
        summaryLabel: f.totals,
        summaryValue: f.totals,
        totalLabel: f.totals,
        totalValue: f.totals,
        footer: f.footer,
        footerSmall: f.footer,
      );

  /// Print-only variant of [from] — the actual printed document (the PDF
  /// handed to the OS print dialog, and the Khmer bitmap embedded into it or
  /// sent straight to a direct thermal printer) legibility-tunes a handful
  /// of roles smaller than what [from] gives the on-screen preview, per the
  /// printing spec:
  ///  - Sub-header (address/phone/bill-banner text), table column headers,
  ///    the summary/total LABEL side (Subtotal/Total/Paid/Change/...), the
  ///    metadata row (Invoice No./Date/Time/Cashier — both label AND value),
  ///    and the "Powered by" footer sub-line print at
  ///    [ReceiptPrintScale.subHeader]/[tableColumn]/[summaryLabel]/
  ///    [metadataLabel] (30% smaller).
  ///  - The Subtotal ("សរុបរង") and grand Total ("សរុប") row VALUES — but
  ///    not their labels' other summary rows (Paid/Change/Cash Received/
  ///    adjustments/credit), which stay on [summaryValue], unscaled — print
  ///    at [ReceiptPrintScale.totalValue] (20% smaller).
  ///  - The item name column prints at [ReceiptPrintScale.itemName] and the
  ///    Qty/Price/Total values at [ReceiptPrintScale.itemValues] (both 20%
  ///    smaller).
  ///  - Everything else — business title, non-Subtotal/Total summary
  ///    VALUES, the main "Thank you" footer line — is unchanged from
  ///    [from].
  /// Never used for the on-screen preview itself; only opted into by the
  /// print pipeline via [PrinterPaperSizeReceiptTypography.receiptTypography]
  /// `forPrint: true`.
  factory ReceiptTypography.forPrint(ReceiptFontSizes f) => ReceiptTypography(
        businessTitle: f.header,
        businessInfo: f.subHeader * ReceiptPrintScale.subHeader,
        metadataLabel: f.body * ReceiptPrintScale.metadataLabel,
        metadataValue: f.body * ReceiptPrintScale.metadataLabel,
        tableHeader: f.tableColumn * ReceiptPrintScale.tableColumn,
        itemName: f.body * ReceiptPrintScale.itemName,
        itemQty: f.body * ReceiptPrintScale.itemValues,
        itemPrice: f.body * ReceiptPrintScale.itemValues,
        itemNote: f.body,
        summaryLabel: f.totals * ReceiptPrintScale.summaryLabel,
        summaryValue: f.totals,
        totalLabel: f.totals * ReceiptPrintScale.summaryLabel,
        totalValue: f.totals * ReceiptPrintScale.totalValue,
        footer: f.footer,
        footerSmall: f.footer * ReceiptPrintScale.footerSmall,
      );

  static final mm80 = ReceiptTypography.from(ReceiptFontSizes.mm80);
  static final mm58 = ReceiptTypography.from(ReceiptFontSizes.mm58);
}

/// Print-only legibility multipliers applied on top of the already
/// offset-scaled [ReceiptFontSizes] — see [ReceiptTypography.forPrint].
/// Values match the printing spec's "Red-circled" (30% reduction) and
/// "Green-circled" (10% reduction) element groups exactly.
class ReceiptPrintScale {
  ReceiptPrintScale._();

  /// Sub-header: address/phone lines, bill-banner text. 70% of base (a 30%
  /// reduction).
  static const double subHeader = 0.7;

  /// "Item / Qty / Total" table column headers. 70% of base.
  static const double tableColumn = 0.7;

  /// Summary/total row LABEL side (Subtotal/Total/Paid/Change/...). 70% of
  /// base. Note this is *not* the same as [totalValue] — a non-Subtotal/
  /// Total summary row's VALUE ([ReceiptTypography.summaryValue], e.g.
  /// Paid/Change) stays deliberately unscaled.
  static const double summaryLabel = 0.7;

  /// Line-item name column. 80% of base (a 20% reduction).
  static const double itemName = 0.8;

  /// Line-item Qty, Price and line-Total values
  /// ([ReceiptTypography.itemQty]/[ReceiptTypography.itemPrice]). 80% of base,
  /// matching [itemName] so a row reads as one size.
  static const double itemValues = 0.8;

  /// Metadata row — both LABEL and VALUE sides (Invoice No./Date/Time/
  /// Cashier). 70% of base.
  static const double metadataLabel = 0.7;

  /// The "Powered by ..." footer sub-line ([ReceiptTypography.footerSmall])
  /// — the main "Thank you" footer line ([ReceiptTypography.footer]) is
  /// deliberately unscaled. 70% of base.
  static const double footerSmall = 0.7;

  /// Subtotal ("សរុបរង") and grand Total ("សរុប") row VALUE only
  /// ([ReceiptTypography.totalValue]) — every other summary row's value
  /// ([ReceiptTypography.summaryValue]: Paid/Change/Cash Received/
  /// adjustments/credit) is deliberately unscaled. 80% of base (a 20%
  /// reduction).
  static const double totalValue = 0.8;
}

/// Vertical spacing constants, shared by every receipt section regardless
/// of paper width (spacing reads consistently across widths; only text
/// itself needs the 58/80mm split above).
class ReceiptSpacing {
  ReceiptSpacing._();

  /// Around a major section divider (header→metadata, metadata→items,
  /// items→totals, totals→payment). Reduced ~30% from 10, then another
  /// ~30% from 7 — 80mm receipts were still printing longer than needed.
  static const double sectionGap = 5;

  /// Small internal gaps within a section (title→address, subtotal→total).
  static const double smallGap = 4;

  /// Around the solid divider directly above/below the line-item table.
  /// Reduced ~30% from 8 alongside [sectionGap].
  static const double dividerGap = 6;

  /// Between individual line-item rows.
  static const double rowGap = 6;

  /// Before the footer block.
  static const double footerGap = 12;
}

extension PrinterPaperSizeReceiptTypography on PrinterPaperSize {
  /// [scaleOffset] is the current value of `printFontScaleOffsetProvider`
  /// (see print_typography.dart) — added to every base font size via
  /// [ReceiptFontSizes.scaled] before deriving the 15 named sizes.
  ///
  /// [forPrint] selects [ReceiptTypography.forPrint] instead of
  /// [ReceiptTypography.from] — pass `true` only from the actual print
  /// pipeline (`print_service.dart`'s PDF builder and
  /// `receipt_bitmap_renderer.dart`'s Khmer bitmap, the latter also feeding
  /// direct ESC/POS thermal output). Never `true` from an on-screen preview
  /// widget, which builds its own [ReceiptTypography.from] directly instead
  /// of going through this extension at all.
  ReceiptTypography receiptTypography(
      {double scaleOffset = 0, bool forPrint = false}) {
    final base =
        this == PrinterPaperSize.mm58 ? ReceiptFontSizes.mm58 : ReceiptFontSizes.mm80;
    final scaled = base.scaled(scaleOffset);
    return forPrint
        ? ReceiptTypography.forPrint(scaled)
        : ReceiptTypography.from(scaled);
  }
}
