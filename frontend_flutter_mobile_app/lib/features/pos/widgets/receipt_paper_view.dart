import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/services/printing/brand_print_logo.dart';
import '../../../core/services/printing/print_typography.dart';
import '../../../core/utils/khmer_text.dart';
import '../../../core/utils/print_khmer_boost.dart';
import '../../shell/company_logo_avatar.dart';
import '../services/printing/receipt_labels.dart';
import '../services/printing/receipt_layout_spec.dart';
import '../services/printing/receipt_view_model.dart';
import 'package:frontend_flutter_mobile_app/core/utils/quantity_format.dart';

/// The logical width [ReceiptContent] is designed and measured at in the
/// primary on-screen preview ([ReceiptPreviewScreen], via [ReceiptPaperView]
/// below) — the exact surface [ReceiptBitmapRenderer] mounts [ReceiptContent]
/// at too (see receipt_bitmap_renderer.dart), so the Khmer raster/PDF path
/// lays out from the *same* logical width as what the cashier already saw
/// on screen instead of an independently-chosen one (previously
/// `paperSize.dotWidth`, i.e. 384/576 logical px — nearly double this,
/// which is why the Khmer PDF used to look "much wider" than the preview).
/// `ReceiptsScreen`'s reprint pane deliberately renders the same
/// [ReceiptContent] at its own wider `380` — that's a second, independent
/// on-screen surface with more room, not something the printed output needs
/// to match; only the value used for *rasterization* needs a single source
/// of truth, which is this constant.
const double kReceiptContentWidth = 300;

/// Left margin of the receipt content, in logical pixels, for printing.
///
/// Minimal: the left edge only needs to not be flush. Nothing is clipped there —
/// the head's unreachable border matters on the **right** (see
/// [kReceiptEdgeInset]), where right-aligned amounts would otherwise lose their
/// last character.
///
/// ## Deriving the value
///
/// One logical px is `dotWidth / kReceiptContentWidth` = 576 / 300 = 1.92 dots,
/// at the standard 8 dots per millimetre, so 1px is ~0.26mm of paper. Reduced
/// from 5px (~1.2mm) and then 2px (~0.5mm) on request; 1px is the smallest
/// non-zero margin.
const double kReceiptLeftInset = 1;

/// Right margin of the receipt content, in logical pixels, for printing.
///
/// A thermal head cannot print the outermost few millimetres of its roll — the
/// same mechanical border `PrinterPaperSize.printableWidthMm` models on the
/// direct ESC/POS path (576 dots = 72mm printable of an 80mm roll, i.e. ~4mm
/// unreachable on each side).
///
/// Laying the receipt out flush to the paper edge put every amount's right edge
/// on the last reachable pixel (measured: `right=300.0` on a 300px-wide
/// receipt), so the final character of every value was clipped — `៛16,500`
/// printed as `៛16,5`, `SR-2026-00028` as `SR-2026-001`, `Owner User` as
/// `Owner U`.
///
/// ## Deriving the value
///
/// The receipt is rendered at [kReceiptContentWidth] logical px and rasterized
/// at `paperSize.dotWidth` dots, so one logical px is:
///
///     576 dots / 300 px = 1.92 dots
///
/// at the standard 8 dots per millimetre (the resolution
/// `PrinterPaperSize.printableWidthMm` is defined against). For the head's
/// ~4mm unreachable border that is:
///
///     4mm * 8 dots/mm / 1.92 dots-per-px ≈ 17 px
///
/// An earlier value of 6px was derived from nothing and measured only ~1.4mm on
/// paper — not enough, and the last character still clipped. This is the
/// computed figure.
const double kReceiptEdgeInset = 17;

/// Minimum width, in logical pixels, of the amount column.
///
/// Measured: the widest realistic amount (`៛150,600` at the boosted print size)
/// needs **128px**, independent of the receipt's overall width — the *text* is
/// a fixed size, so the space it needs does not shrink with the paper. A pure
/// fraction was therefore the wrong model: at 240px logical a 0.44 fraction
/// gave only 105px and clipped the number again.
///
/// The column is the larger of this minimum and [_amountColumnFraction] of the
/// content width, so it is never too small on a narrow surface and still gains
/// headroom on a wide one.
const double _amountColumnMinWidth = 130;

/// Fraction of the content width added to [_amountColumnMinWidth] for extra
/// headroom on wider surfaces.
const double _amountColumnFraction = 0.01;

/// Minimum width of the Qty column, in logical pixels.
///
/// MEASURED: the `Qty` header is **33.60px** wide at the print size
/// (`t.tableHeader` = 11.2px, NotoSans w700), and the header uses
/// `ellipsize: false`, so a column narrower than that does not ellipsize
/// neatly — the glyphs overflow the column instead.
///
/// The total column width is this plus [_qtyColumnFraction] of the content
/// width (3px at [kReceiptContentWidth]), so **34 is the smallest safe value**:
/// 34 + 3 = 37px > 33.60px. 30 was tried and rejected — it gives 33px, which is
/// 0.6px *narrower* than the header, and clipped `Qty` on the printed receipt.
///
/// Note the header is the *tighter* case here, not the data: a 3-digit quantity
/// like `999` measures 48px at [ReceiptTypography.itemQty], wider than this
/// column at any of these values. That is pre-existing and is why quantities are
/// normally single-digit; do not shrink this column to "fix" a 3-digit qty,
/// because doing so only makes the header clip while the number still overflows.
const double _qtyColumnMinWidth = 34;

/// Fraction of the content width added to [_qtyColumnMinWidth].
const double _qtyColumnFraction = 0.01;

/// Gap between the Item name column and the Qty column, in logical pixels.
///
/// The item name is an `Expanded`, so this is a guaranteed minimum separation —
/// without it a long name runs straight into the quantity. Small on purpose:
/// this paper is only ~72mm wide, and every pixel spent on a gutter is a pixel
/// the item name cannot use.
///
/// 5px (~1.2mm on paper: `5 * 576/300 / 8`). Requested explicitly as "bring 5
/// for item" — this is the leftmost of the two gutters, so a value here pushes
/// BOTH Qty and the amount to the right; [_qtyAmountGap] is the tighter of the
/// two so the amount stays close to the quantity.
const double _itemQtyGap = 5;

/// Gap between the Qty column and the amount column, in logical pixels.
const double _qtyAmountGap = 6;

/// The Qty column width, in logical pixels, for a content width of
/// [contentWidth].
double _qtyColumnWidthFor(double contentWidth) =>
    _qtyColumnMinWidth + contentWidth * _qtyColumnFraction;

/// The amount column width, in logical pixels, for a content width of
/// [contentWidth].
double _amountColumnWidthFor(double contentWidth) =>
    _amountColumnMinWidth + contentWidth * _amountColumnFraction;

/// Unit price shown in the Price column: the line total divided by the
/// quantity, so Price x Qty always equals the Total column even when a
/// modifier adjusts the line.
double _linePrice(ReceiptLineViewModel l) =>
    l.qty > 0 ? l.lineTotal / l.qty : l.unitPrice;

/// Widths of the Price and Total columns for one receipt, in logical pixels.
///
/// Measured from the receipt's own numbers rather than a fixed worst case:
/// the old fixed amount column ([_amountColumnMinWidth], 130px) leaves no room
/// for a second money column on a 72mm roll. Header and every row read the
/// same pair through [of], which is what keeps them aligned.
class _ItemColumnWidths extends InheritedWidget {
  const _ItemColumnWidths({
    required this.price,
    required this.amount,
    required this.showPrice,
    required super.child,
  });

  final double price;
  final double amount;

  /// False when the measured money columns would leave the item name less than
  /// [_minNameColumnWidth]; the receipt then prints without the Price column
  /// rather than shrinking a number or crushing the name.
  final bool showPrice;

  static _ItemColumnWidths? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ItemColumnWidths>();

  @override
  bool updateShouldNotify(_ItemColumnWidths old) =>
      price != old.price || amount != old.amount || showPrice != old.showPrice;

  static (double price, double amount) measure({
    required ReceiptViewModel receipt,
    required ReceiptTypography t,
    required bool boostKhmer,
  }) {
    final labels = receipt.labels;
    final lines = <ReceiptLineViewModel>[
      ...receipt.lines,
      for (final g in receipt.ticketGroups ?? const <ReceiptTicketGroup>[])
        ...g.lines,
      for (final g in receipt.roundGroups ?? const <ReceiptRoundGroup>[])
        ...g.lines,
    ];

    double width(String text, double size, {required bool bold}) {
      final boosted = boostKhmer && containsKhmerText(text)
          ? size + kPrintKhmerSizeBoostPx
          : size;
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: 'NotoSans',
            fontFamilyFallback: const ['NotoSansKhmer'],
            fontSize: boosted,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      return painter.width;
    }

    final rowBold = PrintTextRole.itemName.isBold;
    final headBold = PrintTextRole.tableColumnHeader.isBold;
    var price = width(labels.price, t.tableHeader, bold: headBold);
    var amount = width(labels.total, t.tableHeader, bold: headBold);
    for (final l in lines) {
      final p = width(receipt.fmt(_linePrice(l)), t.itemPrice, bold: rowBold);
      final a = width(receipt.fmt(l.lineTotal), t.itemPrice, bold: rowBold);
      if (p > price) price = p;
      if (a > amount) amount = a;
    }
    // +2px: glyph side bearings the painter's advance width does not include.
    return (price.ceilToDouble() + 2, amount.ceilToDouble() + 2);
  }
}

/// Share of the receipt width the item-name column is limited to when a Price
/// column is shown. Whatever the name would otherwise take beyond this is
/// handed to the money columns ([_totalColumnShareOfSpare] of it to Total, the
/// rest to Price) so the numbers have breathing room instead of sitting tight
/// against each other beside a wide, mostly empty name column.
const double _nameColumnShare = 0.35;

/// Fraction of the freed space that goes to the Total column; Price gets the
/// remainder.
const double _totalColumnShareOfSpare = 0.65;

/// Smallest item-name column, in logical pixels, that still lets a Price column
/// be shown. Money columns are never shrunk (a truncated number is a wrong
/// number), so below this the Price column is dropped for that receipt.
const double _minNameColumnWidth = 80;

/// The single row layout shared by the items header and every item row.
///
/// Header and data **must** be built by the same function. They used to be laid
/// out independently — the header with a bare `Spacer`, each data row with an
/// `Expanded` — so `Qty` and `Total` sat in different places in the heading than
/// in the numbers beneath them, and the columns did not line up on the printed
/// receipt.
///
/// [leading] is the left-hand content: the `Item` heading for the header row, the
/// product name for a data row. It takes all leftover width, so the left column
/// stays flush with the paper's left edge while Qty and the amount sit close
/// beside it.
///
/// [showAmount] is false only for the compact ticket slip
/// ([ReceiptViewModel.isTicketSlip]), which has no prices at all. The qty
/// column keeps its width and alignment either way — dropping the amount must
/// not quietly move the qty, which is the whole reason the two are laid out by
/// one function.
///
/// [price], when non-null, adds a unit-price column between Qty and the amount.
/// Its width and the amount's come from [_ItemColumnWidths].
Widget _itemColumns({
  required Widget leading,
  required String qty,
  required String amount,
  required ReceiptTypography t,
  required bool qtyBold,
  required bool amountBold,
  required bool header,
  bool showAmount = true,
  String? price,
  bool priceBold = false,
}) {
  return LayoutBuilder(
    builder: (context, c) {
      final qtyWidth = _qtyColumnWidthFor(c.maxWidth);
      final measured = _ItemColumnWidths.of(context);
      final withPrice = price != null && (measured?.showPrice ?? false);
      final priceWidth = measured?.price ?? 0;
      final amountWidth = withPrice
          ? measured!.amount
          : _amountColumnWidthFor(c.maxWidth);
      return Row(
        crossAxisAlignment: header
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Expanded(child: leading),
          const SizedBox(width: _itemQtyGap),
          _Text(
            qty,
            header ? t.tableHeader : t.itemQty,
            bold: qtyBold,
            width: qtyWidth,
            align: TextAlign.right,
            ellipsize: false,
            boost: false,
          ),
          if (withPrice) ...[
            const SizedBox(width: _qtyAmountGap),
            _Text(
              price,
              header ? t.tableHeader : t.itemPrice,
              bold: priceBold,
              width: priceWidth,
              align: TextAlign.right,
              ellipsize: false,
              boost: false,
            ),
          ],
          if (showAmount) ...[
            const SizedBox(width: _qtyAmountGap),
            // `ellipsize: false` on the amount: a truncated number on a
            // financial document is a *wrong* number, not a cosmetic clipping.
            _Text(
              amount,
              header ? t.tableHeader : t.itemPrice,
              bold: amountBold,
              width: amountWidth,
              align: TextAlign.right,
              ellipsize: false,
              boost: false,
            ),
          ],
        ],
      );
    },
  );
}

/// The single on-screen rendering of a [ReceiptViewModel] — used by both the
/// post-payment [ReceiptPreviewScreen] and [ReceiptsScreen]'s reprint detail
/// pane, so a receipt looks identical no matter where it's opened from.
/// Screen-specific chrome (app bar, action buttons, refund menu, ...) stays
/// in the caller; this widget only renders the receipt paper itself, reading
/// every label from `receipt.labels` — no BuildContext/l10n needed here.
class ReceiptPaperView extends StatelessWidget {
  final ReceiptViewModel receipt;
  final double width;

  /// Forwarded to [ReceiptContent] — see its doc comment. On-screen preview
  /// callers that want the live font-scale control to affect this preview
  /// pass `ReceiptTypography.from(ReceiptFontSizes.mmXX.scaled(scaleOffset))`
  /// (never [ReceiptTypography.forPrint] — that's the print pipeline's own,
  /// intentionally different sizing).
  final ReceiptTypography? typography;

  const ReceiptPaperView({
    super.key,
    required this.receipt,
    this.width = kReceiptContentWidth,
    this.typography,
  });

  @override
  Widget build(BuildContext context) {
    if (kDebugMode) {
      // This on-screen preview is deliberately paper-size-agnostic (always
      // renders at `width`, regardless of the store's configured 58mm/80mm
      // printer) — logged here as a reference point for the raster/PDF
      // path's matching `[ReceiptLayout] mode=raster ...` log in
      // receipt_bitmap_renderer.dart, so the two can be compared directly.
      debugPrint('[ReceiptLayout] mode=preview logicalWidth=$width');
    }
    return _ReceiptPaper(
      width: width,
      child: ReceiptContent(receipt: receipt, typography: typography),
    );
  }
}

/// The receipt body itself — header, metadata, items, totals, payment,
/// exchange rate, footer — with no surrounding "paper card" chrome (shadow,
/// rounded corners, page background). This is the actual visual source of
/// truth for what a receipt looks like: [ReceiptPaperView] wraps it in a
/// card for on-screen preview, and [ReceiptBitmapRenderer] wraps it in a
/// plain opaque background for rasterization (a thermal/PDF receipt has no
/// "card" — it's the whole printed page). Both renderers mount this exact
/// widget so the printed Khmer receipt can't structurally drift from what
/// the cashier previewed on screen — see receipt_bitmap_renderer.dart's
/// doc comment for the history of why that drift happened before.
class ReceiptContent extends StatelessWidget {
  final ReceiptViewModel receipt;

  /// True only when this widget is being mounted for rasterization into a
  /// printed bitmap ([ReceiptBitmapRenderer]), not for the on-screen
  /// preview. The dashed/solid dividers and the bill table banner border
  /// use a light grey ([Colors.grey]\[300\]) on screen for a subtle visual
  /// hierarchy, but that grey is light enough to fall below
  /// `esc_pos_utils_plus`'s fixed 1-bit threshold (127) after this widget's
  /// own thermal gamma-darkening pass — the divider simply doesn't print at
  /// all, not just faded. [forPrint] swaps those to solid black so every
  /// printed line actually survives the trip to paper, without touching how
  /// the screen preview looks.
  final bool forPrint;

  /// Base font sizes for this receipt. Defaults to 80mm sizing (this
  /// widget is otherwise deliberately paper-size-agnostic — see
  /// [kReceiptContentWidth]'s doc comment); callers that know the target
  /// paper size / current [printFontScaleOffsetProvider] value pass
  /// `paperSize.receiptTypography(scaleOffset: scaleOffset, forPrint: ...)`
  /// explicitly — `forPrint: true` only from the print pipeline (see
  /// [forPrint] on this class), never from an on-screen preview.
  final ReceiptTypography typography;

  ReceiptContent({
    super.key,
    required this.receipt,
    this.forPrint = false,
    ReceiptTypography? typography,
  }) : typography = typography ?? ReceiptTypography.mm80;

  /// [_amber]/[_green] on screen (the "UNPAID" bill status and the amber
  /// bill-banner title, the "Change" amount) but pure black when [forPrint]
  /// — printer output must never carry any non-black color (thermal/PDF
  /// alike; this same widget tree is what [ReceiptBitmapRenderer] rasterizes
  /// for both), while the on-screen preview keeps the KAKNNEA POS status
  /// colors unchanged. Same reasoning/pattern as [_dashed]/[_solid]/
  /// [_billTableBanner]'s existing `forPrint` handling above.
  Color get _amberForContext => forPrint ? Colors.black : _amber;
  Color get _greenForContext => forPrint ? Colors.black : _green;

  @override
  Widget build(BuildContext context) {
    final labels = receipt.labels;
    final t = typography;

    // ── COMPACT PRE-PAYMENT TICKET SLIP ──
    // Only the five things that identify the order and what is on it: the
    // table, the ticket number, the order status, and the item/qty lines.
    // Nothing else — no business details, no prices, no totals, no payment
    // status, no banner, no disclaimer. See
    // [ReceiptViewModel.isTicketSlip] for why this exists.
    if (receipt.isTicketSlip) return _ticketSlip(labels, t);

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ═══════════════════════════════════════════
        //  BILL BANNER (pre-payment bill only)
        // ═══════════════════════════════════════════
        if (receipt.isBill) ...[
          const _Spacer(16),
          Center(
            child: _Text(
              labels.billHeaderTitle,
              t.businessInfo,
              bold: PrintTextRole.body.isBold,
              color: _amberForContext,
              letterSpacing: 2.0,
              boost: false,
            ),
          ),
          const _Spacer(10),
        ],

        // ═══════════════════════════════════════════
        //  HEADER
        // ═══════════════════════════════════════════
        if (!receipt.isBill) const _Spacer(8),
        if (!forPrint &&
            receipt.logoUrl != null &&
            receipt.logoUrl!.trim().isNotEmpty) ...[
          Center(
            child: CompanyLogoAvatar(logoUrl: receipt.logoUrl, radius: 28),
          ),
          const _Spacer(6),
        ] else ...[
          Center(
            child: Image.asset(
              forPrint ? BrandPrintLogo.thermalAsset : BrandPrintLogo.colorAsset,
              width: forPrint ? 144 : 56,
              height: forPrint ? 144 : 56,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
          const _Spacer(6),
        ],
        Center(
          child: _Text(
            receipt.businessName,
            t.businessTitle,
            bold: PrintTextRole.brand.isBold,
            letterSpacing: 1.5,
          ),
        ),
        const _Spacer(6),
        if (receipt.address != null && receipt.address!.isNotEmpty)
          Center(
            child: _Text(
              receipt.address!,
              t.businessInfo,
              bold: PrintTextRole.address.isBold,
              boost: false,
            ),
          ),
        if (receipt.phone != null && receipt.phone!.isNotEmpty)
          Center(
            child: _Text(
              labels.telFormat(receipt.phone!),
              t.businessInfo,
              bold: PrintTextRole.address.isBold,
              boost: false,
            ),
          ),
        if (receipt.taxIdLine != null)
          Center(
            child: _Text(
              receipt.taxIdLine!,
              t.businessInfo,
              bold: PrintTextRole.address.isBold,
              boost: false,
            ),
          ),
        const _Spacer(3),
        _dashed,
        const _Spacer(5),

        // ═══════════════════════════════════════════
        //  TABLE / ORDER TYPE (pre-payment bill only) — prominent, so the
        //  cashier can identify the order at a glance, separate from the
        //  smaller plain metadata row every receipt already has.
        // ═══════════════════════════════════════════
        if (receipt.isBill && receipt.tableDisplayValue != null) ...[
          _billTableBanner(receipt, labels, t),
          const _Spacer(10),
        ],

        // ═══════════════════════════════════════════
        //  INFO
        // ═══════════════════════════════════════════
        _info(
          receipt.isBill ? labels.ticket : labels.invoiceNumber,
          receipt.invoiceNumber,
          t,
          role: PrintTextRole.invoiceNumber,
        ),
        _info(labels.date, receipt.date, t, role: PrintTextRole.date),
        _info(labels.time, receipt.time, t, role: PrintTextRole.date),
        if (receipt.cashierName != null)
          _info(
            labels.cashier,
            receipt.cashierName!,
            t,
            role: PrintTextRole.cashier,
          ),
        if (receipt.customerName != null)
          _info(
            labels.customer,
            receipt.customerName!,
            t,
            role: PrintTextRole.cashier,
          ),
        if (receipt.tableDisplayValue != null)
          _info(
            labels.table,
            receipt.tableDisplayValue!,
            t,
            role: PrintTextRole.cashier,
          ),
        // Order type on every document — the pre-payment bill, the paid
        // receipt, and a reprint from the receipts history — so the same
        // sale reads the same way wherever it's looked at. Omitted entirely
        // when the sale carries no order type (see
        // [ReceiptViewModel.orderMode]).
        if (receipt.orderModeLabel != null)
          _info(
            labels.orderType,
            receipt.orderModeLabel!,
            t,
            role: PrintTextRole.cashier,
          ),
        const _Spacer(5),
        _dashed,
        const _Spacer(5),

        // ═══════════════════════════════════════════
        //  ITEMS HEADER
        // ═══════════════════════════════════════════
        // Built by the same [_itemColumns] the data rows use, so the `Qty`
        // and `Total` headings sit exactly over their columns. They used to be
        // laid out independently (a bare `Spacer` here, an `Expanded` in the
        // rows) and the headings did not line up with the numbers below them.
        _itemColumns(
          leading: _Text(
            labels.item,
            t.tableHeader,
            bold: PrintTextRole.tableColumnHeader.isBold,
            boost: false,
          ),
          qty: labels.qty,
          price: labels.price,
          priceBold: PrintTextRole.tableColumnHeader.isBold,
          amount: labels.total,
          t: t,
          qtyBold: PrintTextRole.tableColumnHeader.isBold,
          amountBold: PrintTextRole.tableColumnHeader.isBold,
          header: true,
        ),
        const _Spacer(4),
        _solid,
        const _Spacer(6),

        // ═══════════════════════════════════════════
        //  ITEMS
        // ═══════════════════════════════════════════
        if (receipt.lines.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: _Text(
                labels.emptyCart,
                t.itemName,
                bold: PrintTextRole.itemName.isBold,
                boost: false,
              ),
            ),
          )
        else if (receipt.ticketGroups != null)
          ..._buildTicketGroups(receipt.ticketGroups!, receipt, t)
        else if (receipt.roundGroups != null)
          ...List.generate(receipt.roundGroups!.length, (i) {
            final group = receipt.roundGroups![i];
            final isLast = i == receipt.roundGroups!.length - 1;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Text(
                  labels.orderRoundFormat(group.roundNumber),
                  t.itemName,
                  bold: PrintTextRole.body.isBold,
                  boost: false,
                ),
                const _Spacer(6),
                ...List.generate(group.lines.length, (j) {
                  final isLastLine = j == group.lines.length - 1;
                  return Column(
                    children: [
                      _buildRow(group.lines[j], receipt, t),
                      if (!isLastLine) const _Spacer(6),
                    ],
                  );
                }),
                const _Spacer(6),
                _total(
                  labels.subtotal,
                  receipt.fmt(group.subtotal),
                  t,
                  role: PrintTextRole.summaryLabelValue,
                ),
                if (!isLast) ...[const _Spacer(5), _dashed, const _Spacer(5)],
              ],
            );
          })
        else
          ...List.generate(receipt.lines.length, (i) {
            final isLast = i == receipt.lines.length - 1;
            return Column(
              children: [
                _buildRow(receipt.lines[i], receipt, t),
                if (!isLast) const _Spacer(6),
              ],
            );
          }),

        const _Spacer(5),
        _dashed,
        const _Spacer(5),

        // ═══════════════════════════════════════════
        //  TOTALS
        // ═══════════════════════════════════════════
        // No Subtotal row: the Total below is the only amount on the
        // document, so there is nothing for a Subtotal to be an intermediate
        // step towards. Adjustments (discount/tax/charges) are still listed,
        // because without them the Total would not be reconcilable.
        for (final adj in receipt.adjustments) ...[
          _total(
            adj.type.labelFrom(labels),
            receipt.fmtAdjustment(adj),
            t,
            role: PrintTextRole.body,
          ),
          const _Spacer(3),
        ],
        // A solid rule above the grand Total separates it from the items
        // (a hallmark of polished POS receipts) so the Total clearly stands
        // out as the final amount due.
        const _Spacer(6),
        _solid,
        const _Spacer(6),
        _total(
          labels.total,
          receipt.fmt(receipt.total),
          t,
          role: PrintTextRole.summaryLabelValue,
          large: true,
        ),
        // USD equivalent of a KHR sale, right-aligned under the Total value.
        if (receipt.khrToUsdDisplay != null)
          _total(
            '',
            receipt.khrToUsdDisplay!.usdAmountText,
            t,
            role: PrintTextRole.summaryLabelValue,
          ),
        const _Spacer(4),
        _solid,
        const _Spacer(3),
        _dashed,
        const _Spacer(5),

        // ═══════════════════════════════════════════
        //  PAYMENT  (or UNPAID status, for a pre-payment bill)
        // ═══════════════════════════════════════════
        if (receipt.isBill) ...[
          if (!receipt.isTicketSlip) ...[
            _total(
              labels.paid,
              receipt.fmt(receipt.paidAmount),
              t,
              role: PrintTextRole.body,
            ),
            const _Spacer(4),
          ],
          if (receipt.showUnpaidNotice) ...[
            Center(
              child: _Text(
                labels.paymentStatus,
                t.summaryLabel,
                bold: PrintTextRole.body.isBold,
                boost: false,
              ),
            ),
            const _Spacer(4),
            Center(
              child: _Text(
                labels.unpaid,
                t.totalValue,
                bold: PrintTextRole.body.isBold,
                color: _amberForContext,
              ),
            ),
            const _Spacer(8),
            Center(
              child: _Text(
                labels.billDisclaimer,
                t.itemNote,
                bold: PrintTextRole.body.isBold,
              ),
            ),
            const _Spacer(4),
            Center(
              child: _Text(
                labels.billCashierNotice,
                t.summaryLabel,
                bold: PrintTextRole.body.isBold,
                color: _amberForContext,
                boost: false,
              ),
            ),
          ],
          const _Spacer(5),
          _dashed,
          const _Spacer(5),
        ] else ...[
          _total(
            labels.paid,
            receipt.fmt(receipt.paidAmount),
            t,
            role: PrintTextRole.body,
          ),

          // Cash Received/Change only make sense together — showing Change
          // alone next to a Paid amount that already equals the Total
          // (paidAmount is the amount APPLIED to the sale, never more) reads
          // as if change appeared from nowhere. Cash Received (= paidAmount
          // + changeAmount, i.e. what the customer actually handed over)
          // makes the arithmetic legible: Cash Received - Change = Paid.
          if (receipt.changeAmount > 0) ...[
            const _Spacer(3),
            _total(
              labels.cashReceived,
              receipt.fmt(receipt.paidAmount + receipt.changeAmount),
              t,
              role: PrintTextRole.body,
            ),
            const _Spacer(3),
            _total(
              labels.change,
              receipt.fmt(receipt.changeAmount),
              t,
              role: PrintTextRole.body,
              color: _greenForContext,
            ),
            const _Spacer(5),
            _dashed,
            const _Spacer(5),
          ],
        ],

        // ═══════════════════════════════════════════
        //  EXCHANGE RATE — REMOVED
        // ═══════════════════════════════════════════
        // Both exchange-rate blocks used to print here: the KHR→USD pair
        // ("Exchange rate / 1$ = 4050៛ / Total $ = 13.95$") and the USD→KHR
        // pair ("Exchange rate / 1 USD = 4050 KHR / Total (Riel): ... ៛").
        //
        // A bare rate on its own answers nothing — the cashier does not need
        // to see the arithmetic, only the figure it produces. So the USD
        // equivalent is now a single "Total $" row directly under Paid (see
        // the PAYMENT section above), and the USD→KHR conversion is dropped
        // entirely: a customer paying in dollars does not need the riel total
        // printed back at them, and it was the longest block on the receipt.
        //
        // `ReceiptViewModel.khrToUsdDisplay` / `showExchangeRate` are still
        // populated — only their rendering here was removed, so the values
        // remain available should they ever be wanted again.

        // ═══════════════════════════════════════════
        //  FOOTER
        // ═══════════════════════════════════════════
        const _Spacer(12),
        Center(
          child: _Text(
            receipt.footer,
            t.footer,
            bold: PrintTextRole.footer.isBold,
          ),
        ),
        // Settings → Company Profile's "Website" field — never a hardcoded
        // placeholder, and never rendered at all when unset (see
        // ReceiptViewModel.website's doc comment).
        if (receipt.website != null && receipt.website!.isNotEmpty) ...[
          const _Spacer(4),
          Center(
            child: _Text(
              receipt.website!,
              t.footerSmall,
              bold: PrintTextRole.footer.isBold,
              boost: false,
            ),
          ),
        ],
        const _Spacer(2),
        Center(
          child: _Text(
            labels.poweredBy,
            t.footerSmall,
            bold: PrintTextRole.footer.isBold,
            boost: false,
          ),
        ),
        const _Spacer(8),
      ],
    );
    // Printer-only Khmer legibility boost (+kPrintKhmerSizeBoostPx per Khmer text element,
    // never applied to English/numeric text or the on-screen preview) —
    // see core/utils/print_khmer_boost.dart. Only wrapped when [forPrint],
    // matching the divider/border/status-color `forPrint` handling above.
    final (priceWidth, amountWidth) = _ItemColumnWidths.measure(
      receipt: receipt,
      t: t,
      boostKhmer: forPrint || PrintKhmerBoost.of(context),
    );
    final body = LayoutBuilder(
      builder: (context, c) {
        final fixed =
            _qtyColumnWidthFor(c.maxWidth) + _itemQtyGap + _qtyAmountGap * 2;
        final nameRoom = c.maxWidth - fixed - priceWidth - amountWidth;
        final showPrice = nameRoom >= _minNameColumnWidth;
        var price = priceWidth;
        var amount = amountWidth;
        if (showPrice) {
          final spare =
              nameRoom -
              (c.maxWidth * _nameColumnShare).clamp(
                _minNameColumnWidth,
                c.maxWidth,
              );
          if (spare > 0) {
            amount += spare * _totalColumnShareOfSpare;
            price += spare * (1 - _totalColumnShareOfSpare);
          }
        }
        return _ItemColumnWidths(
          price: price,
          amount: amount,
          showPrice: showPrice,
          child: column,
        );
      },
    );
    return forPrint ? PrintKhmerBoost(child: body) : body;
  }

  // ── Build helpers ────────────────────────────────

  /// The compact pre-payment ticket slip — **only** the table, the ticket
  /// number, the order status, and the item/qty lines.
  ///
  /// Deliberately minimal, and deliberately without prices. A picking slip
  /// tells the kitchen or a runner *which* order this is and *what* is on it;
  /// an amount due is not part of that question, and printing one would turn
  /// this into a bill the customer owes against. Every other section the full
  /// bill renders (business name/address/phone, date, time, cashier, customer,
  /// unit prices, line totals, subtotal/discount/tax/total, the "UNPAID"
  /// notice, the bill banner, the disclaimer, the exchange rate and the
  /// footer) is intentionally absent.
  ///
  /// Reuses [_itemColumns] and [_info] so this slip stays structurally
  /// consistent with every other document — the Item/Qty column alignment is
  /// the same fix that made the full bill line up, not a second layout to
  /// keep in step.
  ///
  /// The `Item`/`Qty` header row is rendered because a bare list of
  /// numbers beside names is ambiguous, and the item is `Expanded` so a long
  /// name takes the space instead of pushing the qty off the paper.
  Widget _ticketSlip(ReceiptLabels labels, ReceiptTypography t) {
    final table = receipt.tableNumber;

    // ── Item/Qty heading, shared by every block below. Rendered once per
    // ticket group (a session slip can hold several) so each block is
    // self-describing. ──
    Widget itemHeader() => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _itemColumns(
          leading: _Text(
            labels.item,
            t.tableHeader,
            bold: PrintTextRole.tableColumnHeader.isBold,
            boost: false,
          ),
          qty: labels.qty,
          amount: '',
          t: t,
          qtyBold: PrintTextRole.tableColumnHeader.isBold,
          amountBold: false,
          header: true,
          showAmount: false,
        ),
        const _Spacer(4),
        _solid,
        const _Spacer(6),
      ],
    );

    /// One line, with its modifiers/notes. Those are part of WHAT was ordered,
    /// so unlike prices they belong on a picking slip — the kitchen needs to
    /// know "no sugar" even though it is not being billed here.
    Widget itemRow(ReceiptLineViewModel line, {required bool isLast}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _itemColumns(
          leading: _Text(
            line.name,
            t.itemName,
            bold: PrintTextRole.itemName.isBold,
            boost: false,
            maxLines: 1,
          ),
          qty: formatQuantity(line.qty),
          // No amount — see this method's doc comment.
          amount: '',
          t: t,
          qtyBold: PrintTextRole.itemName.isBold,
          amountBold: false,
          header: false,
          showAmount: false,
        ),
        if (line.modifierSummary != null && line.modifierSummary!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: _Text(
              line.modifierSummary!,
              t.itemNote,
              bold: PrintTextRole.body.isBold,
            ),
          ),
        if (line.note != null && line.note!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: _Text(
              line.note!,
              t.itemNote,
              bold: PrintTextRole.body.isBold,
            ),
          ),
        if (!isLast) const _Spacer(6),
      ],
    );

    /// The item list for one ticket — its own lines only.
    ///
    /// A session slip (`tableGroups`/`ticketGroups` present) is really several
    /// tickets on one sheet, so each group gets its own `Item/Qty` heading and
    /// a bold ticket-number line, with no prices anywhere. A single ticket
    /// (`lines` only) prints one heading and no redundant number label, because
    /// the ticket number is already at the top of the slip.
    List<Widget> ticketBlocks() {
      final tableGroups = receipt.tableGroups;
      final ticketGroups = receipt.ticketGroups;

      if (tableGroups != null && tableGroups.isNotEmpty) {
        return [
          for (var ti = 0; ti < tableGroups.length; ti++) ...[
            if (ti > 0) ...[const _Spacer(6), _solid, const _Spacer(6)],
            if (tableGroups[ti].tableNumber != null &&
                tableGroups[ti].tableNumber!.isNotEmpty) ...[
              _Text(
                '${labels.table.toUpperCase()}  ${tableGroups[ti].tableNumber}',
                t.itemName,
                bold: true,
                boost: false,
              ),
              const _Spacer(6),
            ],
            for (var gi = 0; gi < tableGroups[ti].tickets.length; gi++) ...[
              if (gi > 0) const _Spacer(8),
              ..._oneGroup(
                tableGroups[ti].tickets[gi],
                labels,
                t,
                numberStyle: t.itemName,
              ),
            ],
          ],
        ];
      }

      if (ticketGroups != null && ticketGroups.isNotEmpty) {
        return [
          for (var gi = 0; gi < ticketGroups.length; gi++) ...[
            if (gi > 0) ...[const _Spacer(6), _solid, const _Spacer(6)],
            ..._oneGroup(ticketGroups[gi], labels, t, numberStyle: t.itemName),
          ],
        ];
      }

      if (receipt.lines.isEmpty) {
        return [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: _Text(
                labels.emptyCart,
                t.itemName,
                bold: PrintTextRole.itemName.isBold,
                boost: false,
              ),
            ),
          ),
        ];
      }

      return [
        itemHeader(),
        ...List.generate(
          receipt.lines.length,
          (i) =>
              itemRow(receipt.lines[i], isLast: i == receipt.lines.length - 1),
        ),
      ];
    }

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Spacer(8),

        // ── Table — the most important thing on the slip, so it leads and
        // carries the most weight. ──
        if (table != null && table.isNotEmpty) ...[
          Center(
            child: _Text(
              table.toUpperCase(),
              t.businessTitle,
              bold: true,
              align: TextAlign.center,
              letterSpacing: 1.5,
            ),
          ),
          const _Spacer(8),
        ],

        // ── Ticket number — omitted when there isn't a real one yet (e.g. a
        // single-item docket fired straight from the still-open cart, before
        // the order has been held/submitted and assigned a number). ──
        if (receipt.invoiceNumber.isNotEmpty) ...[
          Center(
            child: _Text(
              receipt.invoiceNumber,
              t.businessInfo,
              bold: PrintTextRole.body.isBold,
              align: TextAlign.center,
              letterSpacing: 0.5,
              boost: false,
            ),
          ),
        ],

        // ── Order status (Dine In / Takeaway / Delivery), when the order
        // carries one. Omitted rather than guessed when it does not. ──
        if (receipt.orderModeLabel != null) ...[
          const _Spacer(3),
          Center(
            child: _Text(
              receipt.orderModeLabel!,
              t.businessInfo,
              bold: PrintTextRole.body.isBold,
              align: TextAlign.center,
              boost: false,
            ),
          ),
        ],

        const _Spacer(8),
        _dashed,
        const _Spacer(8),

        ...ticketBlocks(),

        const _Spacer(8),
      ],
    );
    return forPrint ? PrintKhmerBoost(child: column) : column;
  }

  /// One ticket group's slice of a session slip — its bold ticket-number line
  /// (only when the group actually carries a number) followed by its items.
  /// No prices, matching the rest of the slip.
  List<Widget> _oneGroup(
    ReceiptTicketGroup group,
    ReceiptLabels labels,
    ReceiptTypography t, {
    required double numberStyle,
  }) {
    final lines = group.lines;
    return [
      if (group.ticketNumber != null && group.ticketNumber!.isNotEmpty) ...[
        _Text(group.ticketNumber!, numberStyle, bold: true, boost: false),
        const _Spacer(6),
      ],
      if (lines.isEmpty)
        _Text(
          labels.emptyCart,
          t.itemName,
          bold: PrintTextRole.itemName.isBold,
          boost: false,
        )
      else ...[
        // A compact Item/Qty heading per group, so a slip holding several
        // tickets keeps its columns readable rather than becoming one
        // ambiguous run of numbers.
        _itemColumns(
          leading: _Text(
            labels.item,
            t.tableHeader,
            bold: PrintTextRole.tableColumnHeader.isBold,
            boost: false,
          ),
          qty: labels.qty,
          amount: '',
          t: t,
          qtyBold: PrintTextRole.tableColumnHeader.isBold,
          amountBold: false,
          header: true,
          showAmount: false,
        ),
        const _Spacer(4),
        _solid,
        const _Spacer(6),
        ...List.generate(lines.length, (i) {
          final line = lines[i];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _itemColumns(
                leading: _Text(
                  line.name,
                  t.itemName,
                  bold: PrintTextRole.itemName.isBold,
                  boost: false,
                  maxLines: 1,
                ),
                qty: formatQuantity(line.qty),
                amount: '',
                t: t,
                qtyBold: PrintTextRole.itemName.isBold,
                amountBold: false,
                header: false,
                showAmount: false,
              ),
              if (line.modifierSummary != null &&
                  line.modifierSummary!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: _Text(
                    line.modifierSummary!,
                    t.itemNote,
                    bold: PrintTextRole.body.isBold,
                  ),
                ),
              if (line.note != null && line.note!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: _Text(
                    line.note!,
                    t.itemNote,
                    bold: PrintTextRole.body.isBold,
                  ),
                ),
              if (i != lines.length - 1) const _Spacer(6),
            ],
          );
        }),
      ],
    ];
  }

  Widget _buildRow(
    ReceiptLineViewModel line,
    ReceiptViewModel receipt,
    ReceiptTypography t,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _itemColumns(
          // Three lines, not two: the Price column narrows the name, and the
          // size suffix (e.g. "ចានធំ"/"ចានតូច") sits at the end, so a 2-line
          // cut-off would drop exactly the part that tells items apart.
          leading: _Text(
            line.name,
            t.itemName,
            bold: PrintTextRole.itemName.isBold,
            boost: false,
            maxLines: 3,
          ),
          qty: formatQuantity(line.qty),
          price: receipt.fmt(_linePrice(line)),
          priceBold: PrintTextRole.itemName.isBold,
          amount: receipt.fmt(line.lineTotal),
          t: t,
          qtyBold: PrintTextRole.itemName.isBold,
          amountBold: PrintTextRole.itemName.isBold,
          header: false,
        ),
        if (line.modifierAmount != 0)
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: _Text(
              'Base: ${receipt.fmt(line.basePrice)} + Modifiers: ${receipt.fmt(line.modifierAmount)}',
              t.itemNote,
              bold: PrintTextRole.body.isBold,
            ),
          ),
        if (line.modifierSummary != null && line.modifierSummary!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: _Text(
              line.modifierSummary!,
              t.itemNote,
              bold: PrintTextRole.body.isBold,
            ),
          ),
        if (line.note != null && line.note!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: _Text(
              line.note!,
              t.itemNote,
              bold: PrintTextRole.body.isBold,
            ),
          ),
      ],
    );
  }

  /// One block per [ReceiptTicketGroup] — a bold ticket-number tag then its
  /// own lines.
  ///
  /// Each ticket deliberately prints **no Subtotal/Total of its own**: the
  /// only money on the document is the order's grand total below, so a guest
  /// reading their own ticket's block is not shown a second, per-ticket amount
  /// that could be mistaken for what they owe. The ticket number is still the
  /// block's heading, so an item can always still be traced to its order.
  List<Widget> _buildTicketGroups(
    List<ReceiptTicketGroup> groups,
    ReceiptViewModel receipt,
    ReceiptTypography t,
  ) {
    return List.generate(groups.length, (i) {
      final group = groups[i];
      final isLast = i == groups.length - 1;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...List.generate(group.lines.length, (j) {
            final isLastLine = j == group.lines.length - 1;
            return Column(
              children: [
                _buildRow(group.lines[j], receipt, t),
                if (!isLastLine) const _Spacer(6),
              ],
            );
          }),
          if (!isLast) ...[const _Spacer(5), _dashed, const _Spacer(5)],
        ],
      );
    });
  }

  /// Bordered "TABLE T05 / DINE IN" block for a pre-payment bill — bigger
  /// and more prominent than the plain [_info] row every receipt already
  /// has for the table, so the cashier can spot which table an order
  /// belongs to at a glance (see [ReceiptViewModel.isBill] doc comment).
  Widget _billTableBanner(
    ReceiptViewModel receipt,
    ReceiptLabels labels,
    ReceiptTypography t,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(color: forPrint ? Colors.black : Colors.grey[300]!),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        children: [
          _Text(
            receipt.tableDisplayValue!.toUpperCase(),
            t.businessInfo,
            bold: PrintTextRole.body.isBold,
            align: TextAlign.center,
            letterSpacing: 1.0,
            boost: false,
          ),
          if (receipt.isDineIn) ...[
            const _Spacer(2),
            _Text(
              (receipt.orderModeLabel ?? labels.dineIn).toUpperCase(),
              t.metadataLabel,
              bold: PrintTextRole.body.isBold,
              align: TextAlign.center,
              letterSpacing: 1.0,
              boost: false,
            ),
          ],
        ],
      ),
    );
  }

  Widget _info(
    String label,
    String value,
    ReceiptTypography t, {
    PrintTextRole role = PrintTextRole.body,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Expanded label so a long localized label shrinks/ellipsizes instead
          // of pushing the value off the right edge (matches the PDF path's
          // `_safeRow`). Mirrors the on-screen preview so the Khmer raster
          // receipt can't clip the value on a narrow 80mm/72mm print.
          Expanded(
            child: _Text(
              label,
              t.metadataLabel,
              bold: role.isBold,
              boost: false,
            ),
          ),
          const SizedBox(width: 6),
          // The value never ellipsizes — truncating `Owner User` to `Owner U`
          // or a date to `30/09/202` prints *wrong data*. The label above is the
          // `Expanded` sibling, so a long localized label yields space first.
          _Text(
            value,
            t.metadataValue,
            bold: role.isBold,
            boost: false,
            ellipsize: false,
          ),
        ],
      ),
    );
  }

  Widget _total(
    String label,
    String value,
    ReceiptTypography t, {
    PrintTextRole role = PrintTextRole.body,
    bool large = false,
    Color? color,
  }) {
    // [role] decides weight per the spec's Bold/Normal table; [large] bumps
    // only the grand-Total row a couple of px above the rest of this block.
    // Label and value read distinct [ReceiptTypography] fields — on the
    // on-screen preview ([ReceiptTypography.from]) those collapse onto the
    // same "Totals" base size (so this is a no-op there), but on the printed
    // document ([ReceiptTypography.forPrint]) the label side is smaller than
    // the value side, and — only for the Subtotal/Total rows specifically
    // (every call site passing `role: summaryLabelValue` is one of those two
    // rows; every other summary row — Paid/Change/Cash Received/
    // adjustments/credit — passes `role: body`) — the value side is smaller
    // too, per the printing spec.
    final isSubtotalOrTotal = role == PrintTextRole.summaryLabelValue;
    final labelSize = isSubtotalOrTotal ? t.totalLabel : t.summaryLabel;
    final valueSize = isSubtotalOrTotal
        ? (large ? t.totalValue + 2 : t.totalValue)
        : t.summaryValue;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: _Text(label, labelSize, bold: role.isBold, boost: false),
          ),
          const SizedBox(width: 6),
          // Never ellipsized — a truncated total is a wrong total. The label is
          // the `Expanded` sibling and yields space first.
          _Text(
            value,
            valueSize,
            bold: role.isBold,
            color: color,
            ellipsize: false,
          ),
        ],
      ),
    );
  }

  // ── Divider helpers ─────────────────────────────

  /// A full-width dashed rule.
  ///
  /// Each dash is a 4px mark followed by a 4px gap, so the run has to be
  /// generated at an 8px pitch — one [SizedBox] per *mark*, but only every
  /// other 4px slot carries ink. The previous version generated
  /// `maxWidth / 8` marks of 4px, i.e. ink over just half the width, and
  /// left them in a [Wrap] that could shrink to its children instead of
  /// filling the row; on the printed bitmap that read as a short, ragged
  /// rule rather than a divider under the items table.
  ///
  /// Sizing each mark to the full remaining slot instead — and stretching the
  /// container to the row's full width — makes the rule span the receipt
  /// exactly like [_solid] does, so the two dividers agree.
  Widget get _dashed => LayoutBuilder(
    builder: (_, c) {
      // A mark every 8px: 4px of ink plus a 4px gap. The final mark is
      // clipped to whatever width is left so the rule ends flush with the
      // content width instead of overflowing it.
      const pitch = 8.0;
      const markWidth = 4.0;
      final slots = (c.maxWidth / pitch).floor();
      final remainder = c.maxWidth - slots * pitch;
      final children = <Widget>[
        for (var i = 0; i < slots; i++)
          SizedBox(
            width: pitch,
            height: 1,
            child: Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: markWidth,
                height: 1,
                child: ColoredBox(
                  color: forPrint ? Colors.black : Colors.grey[300]!,
                ),
              ),
            ),
          ),
        if (remainder > 0)
          SizedBox(
            width: remainder,
            height: 1,
            child: Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: remainder < markWidth ? remainder : markWidth,
                height: 1,
                child: ColoredBox(
                  color: forPrint ? Colors.black : Colors.grey[300]!,
                ),
              ),
            ),
          ),
      ];
      return SizedBox(
        width: c.maxWidth,
        height: 1,
        child: Row(children: children),
      );
    },
  );

  Widget get _solid =>
      Container(height: 1, color: forPrint ? Colors.black : Colors.grey[300]);
}

// ── Reusable styled text widget ───────────────────

// Grey label/value hierarchy was removed entirely (used to be lighter greys,
// 0xFF999999/0xFF666666): this same widget tree is what ReceiptBitmapRenderer
// rasterizes for thermal/PDF printing, and grey text surviving that
// pipeline's 1-bit conversion prints faint-to-invisible on real thermal
// paper. `_Text`'s `color` now defaults straight to `Colors.black`, so every
// role that doesn't set an explicit accent color (amber/green) is black by
// construction.
const _green = Color(0xFF4CAF50);

/// Warning/pending color for a pre-payment bill's "UNPAID" status — never
/// used on a paid receipt, whose payment section stays exactly as before.
const _amber = Color(0xFFE08900);

class _Text extends StatelessWidget {
  final String data;
  final double size;
  final bool bold;
  final Color? color;
  final double? width;
  final TextAlign align;
  final double letterSpacing;

  /// Whether this text is eligible for [khmerBoostedFontSize]'s printer-only
  /// +[kPrintKhmerSizeBoostPx] legibility bump. Defaults to `true` (the
  /// original behavior) — pass `false` for the roles the printing spec
  /// explicitly shrinks for print ([ReceiptPrintScale.subHeader]/
  /// [tableColumn]/[summaryLabel]/[itemName]), otherwise the flat +4px add-on
  /// (applied after that 30%/10% reduction) silently claws most or all of it
  /// back — e.g. an 80mm item name (16 * 0.9 = 14.4) boosted back up to 18.4
  /// would print *larger* than before the reduction, not smaller.
  final bool boost;

  /// Whether this text may be truncated with an ellipsis when it does not fit.
  ///
  /// Defaults to `true` (names, notes — anything where showing less is
  /// acceptable). Pass `false` for **amounts**: a truncated number on a
  /// financial document is a wrong number, not a cosmetic clipping, and
  /// `maxLines: 2` can still ellipsize a single short line. A non-ellipsizing
  /// text instead takes the width it needs, which callers accommodate by not
  /// giving it a fixed width (see `_buildRow`'s `Flexible(flex: 0)`).
  final bool ellipsize;

  /// How many lines [ellipsize] gets before truncating. Defaults to `2`
  /// (the original behavior). Pass `1` for a name that sits in a single
  /// fixed-height row next to another column (e.g. the ticket slip's
  /// Item/Qty row) — a name with no spaces to wrap at (a long SKU-like
  /// string, or a single long word) has nowhere safe to break across two
  /// lines, and this app has seen that produce unreliable layout in the
  /// off-screen rasterizer specifically (the on-screen preview is fine;
  /// whatever's fragile is in the raster pass). One line sidesteps the
  /// wrapping decision entirely — long names simply ellipsize instead.
  final int maxLines;

  const _Text(
    this.data,
    this.size, {
    this.bold = false,
    this.color,
    this.width,
    this.align = TextAlign.left,
    this.letterSpacing = 0.0,
    this.boost = true,
    this.ellipsize = true,
    this.maxLines = 2,
  });

  @override
  Widget build(BuildContext context) {
    final widget = Text(
      data,
      textAlign: align,
      maxLines: ellipsize ? maxLines : null,
      overflow: ellipsize ? TextOverflow.ellipsis : TextOverflow.visible,
      softWrap: ellipsize,
      style: TextStyle(
        // NotoSans, not the generic 'monospace' family this used to name:
        // 'monospace' resolves to whatever font the OS/browser happens to
        // ship (Courier New on many platforms), which often has no true
        // bold face — Flutter then fakes bold by skewing/thickening the
        // regular glyph, which reads as thin/grey instead of solid black at
        // these small (8-10px) receipt font sizes, and draws ASCII
        // punctuation (e.g. '$') with whatever flourish that particular
        // system font uses. NotoSans is bundled with a real 700-weight bold
        // file (see pubspec.yaml), so bold here is an actual bold glyph, not
        // a synthesized one, and rendering is identical across every
        // platform instead of depending on the local system font.
        fontFamily: 'NotoSans',
        fontFamilyFallback: const ['NotoSansKhmer'],
        fontSize: boost ? khmerBoostedFontSize(context, data, size) : size,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        color: color ?? Colors.black,
        letterSpacing: letterSpacing,
        // Khmer's stacked diacritics need more vertical room than Latin
        // glyphs at the same size — a uniformly tight line-height clips
        // them, so only non-Khmer rows tighten to shrink the receipt's
        // overall printed length.
        height: containsKhmerText(data) ? 1.3 : 1.25,
      ),
    );
    if (width == null) return widget;
    return SizedBox(width: width, child: widget);
  }
}

class _Spacer extends StatelessWidget {
  final double height;
  const _Spacer(this.height);
  @override
  Widget build(BuildContext context) => SizedBox(height: height);
}

/// Wraps the receipt content in a white card with subtle shadow, simulating
/// thermal receipt paper — on-screen preview chrome only. Deliberately NOT
/// reused by [ReceiptBitmapRenderer]: a rasterized/printed receipt has no
/// "card" sitting on a page background to cast a shadow, so baking this
/// shadow into the raster would show up as a faint, unwanted gradient at the
/// image edges in the final PDF/thermal output.
class _ReceiptPaper extends StatelessWidget {
  final double width;
  final Widget child;
  const _ReceiptPaper({required this.width, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      // Inner margin so the on-screen preview card reads like paper with a
      // print margin instead of text running edge-to-edge — cosmetic only,
      // this wrapper is never reused by the raster/PDF path (see the class
      // doc comment above), so it can't drift the actual printed margins
      // (those are [PrinterConfig.marginLeft]/[marginRight], see
      // printer_pdf_format.dart).
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }
}
