import 'dart:convert';

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:image/image.dart' as img;

import '../../../../core/services/printing/brand_print_logo.dart';
import '../../../../core/services/printing/print_typography.dart';
import '../../../../core/utils/print_perf.dart';
import 'printer_profile.dart';
import 'receipt_bitmap_renderer.dart';
import 'receipt_view_model.dart';
import 'package:frontend_flutter_mobile_app/core/utils/quantity_format.dart';

/// Blank lines fed before the cutter fires. The auto-cutter blade sits a fixed
/// distance below the print head (~15mm), so the last printed row has to be
/// fed past it first. 2 lines (~7.5mm) was too few: the blade sliced through
/// the last item row and its top reappeared on the next ticket. 4 lines
/// (~15mm) clears it; lower it only if the cut stops clipping text sooner.
const int kThermalCutFeedLines = 4;

/// Dots of paper to pull BACK into the printer (`ESC j n`) before the receipt
/// is printed, to cut the 10-15mm the cutter blade sits below the print head
/// (that stretch of paper is otherwise blank at the top of every receipt).
///
/// At 203 DPI, 8 dots = 1mm. Calibration: 40 ≈ 5mm, 64 ≈ 8mm (current), 80 ≈
/// 10mm. 0 turns the command off completely — set it to 0 to revert instantly
/// if paper jams, slips, or fails to feed.
///
/// Changing this to 96 together with a partial cut ([kThermalCutCommand]
/// `1D 56 01 00`) made the ZKP8008 print a whole receipt as garbage text over
/// Windows raw printing; 64 with the full cut works. Which of the two caused it
/// was not isolated, so change them one at a time and test each.
///
/// Defaults to 0 here: on a phone it is a per-printer setting (Settings →
/// Printers → Advanced), because a ZKP8008 test showed garbled output that
/// may come from this command (unconfirmed).
///
/// Not every printer implements `ESC j` as a reverse feed (some ignore it,
/// some feed FORWARD instead), and most thermal mechanisms can only retract a
/// little. If a receipt gets MORE blank paper at the top, set this to 0.
/// Only the raw ESC/POS transports (Bluetooth/USB/network/Windows raw) send it;
/// the PDF-driver path has no such command.
const int kReverseFeedDots = 0;

/// Raster rows per `GS v 0` command. One command carrying a whole long
/// receipt (thousands of rows, 100 KB+) overflows the row/height limit of many
/// generic printers, which then dump the remaining raster bytes as text.
/// Consecutive bands print seamlessly (no line spacing between `GS v 0`s).
const int kRasterBandRows = 128;

/// `GS v 0` for [image], emitted as [kRasterBandRows]-row bands. The width
/// must already be a multiple of 8 (the renderer guarantees 384/576 dots).
List<int> bandedImageRaster(Generator generator, img.Image image,
    {PosAlign align = PosAlign.center}) {
  final bytes = <int>[];
  for (var y = 0; y < image.height; y += kRasterBandRows) {
    final h = (image.height - y) < kRasterBandRows
        ? image.height - y
        : kRasterBandRows;
    final band = (y == 0 && h == image.height)
        ? image
        : img.copyCrop(image, x: 0, y: y, width: image.width, height: h);
    bytes.addAll(generator.imageRaster(band,
        align: align, imageFn: PosImageFn.bitImageRaster));
  }
  return bytes;
}

/// `ESC j n` — print and reverse feed [dots] dots, or nothing when [dots] is
/// 0 or less. [dots] is clamped to the command's 0-255 range.
List<int> reverseFeedBytes(int dots) =>
    dots <= 0 ? const [] : [0x1B, 0x6A, dots > 255 ? 255 : dots];

/// `GS V 0` — full cut, the command this printer is known to print correctly
/// with. A partial cut with a trailing NUL (`1D 56 01 00`) was tried and the
/// next job printed as garbage text.
const List<int> kThermalCutCommand = [0x1D, 0x56, 0x30];

/// Forward feed of [kThermalCutFeedLines] lines, then the cut — replacing
/// `generator.cut()`, which always feeds a hardcoded 5 lines and can't be
/// configured. The feed is what carries the last printed row past the blade.
List<int> thermalCutBytes(Generator generator) => [
  ...generator.feed(kThermalCutFeedLines),
  ...kThermalCutCommand,
];

/// Builds the raw ESC/POS byte stream for a [ReceiptViewModel], ready to
/// hand to any [PrinterTransport].
///
/// Reliability strategy (req. 12): thermal printer firmware support for
/// Khmer is inconsistent, so mixing native ESC/POS text commands with
/// per-line font switches is fragile. Instead: pure-Latin receipts print as
/// fast native ESC/POS text; any receipt containing Khmer prints as a single
/// rasterized bitmap of the whole receipt (rendered by
/// [ReceiptBitmapRenderer], which reuses Flutter's own text shaping) — one
/// simple, reliable rule instead of a hybrid per-glyph fallback.
class EscPosReceiptBuilder {
  const EscPosReceiptBuilder({
    this.bitmapRenderer = const ReceiptBitmapRenderer(),
    this.reverseFeedDots = kReverseFeedDots,
  });

  final ReceiptBitmapRenderer bitmapRenderer;

  /// See [kReverseFeedDots]; 0 disables the reverse feed.
  final int reverseFeedDots;

  /// Builds the full print job. [context] is only used when the receipt
  /// needs bitmap rendering (see [ReceiptBitmapRenderer.render]).
  /// [scaleOffset] is the current value of `printFontScaleOffsetProvider`
  /// (see print_typography.dart) — applied precisely on the bitmap path (it
  /// reuses the same scaled [ReceiptTypography] the on-screen widget does)
  /// and approximated on the native-text path via [scaledPosTextSize],
  /// since ESC/POS firmware only offers 8 discrete size steps.
  Future<List<int>> build(
    BuildContext context,
    ReceiptViewModel receipt,
    PrinterPaperSize paperSize, {
    double scaleOffset = 0,
  }) async {
    return timePrintStage('escposBuildTotal', () async {
      final profile = await timePrintStage(
        'escposCapabilityLoad',
        () => CapabilityProfile.load(),
      );
      final generator = Generator(paperSize.escPosPaperSize, profile);
      var bytes = <int>[];
      bytes += generator.reset();
      // After the reset (which would not undo it) and before any print data.
      bytes += reverseFeedBytes(reverseFeedDots);

      // Ticket slips always rasterize, even a pure-Latin one — see this
      // class's own doc comment for why the fast native-text path exists at
      // all (it's a throughput optimization for a full itemized receipt,
      // potentially many lines, printed often). A ticket slip is the
      // opposite: a handful of lines, printed occasionally, where the only
      // thing that matters is that it comes out right. Real hardware has
      // shown the native path unreliable for it in two unrelated ways — a
      // `generator.row()`/`PosColumn` width bug that dropped the Qty column
      // on an all-English slip, and (separately) a Latin-1 encoding mismatch
      // that printed an item name as garbled placeholder glyphs instead of
      // throwing or falling back. Both are specific to the raw-text path;
      // the bitmap path (real Flutter text shaping → raster) has had neither
      // problem anywhere else in this app, so the slip always takes it.
      if (receipt.isTicketSlip ||
          receipt.containsKhmer ||
          !_nativeTextIsAsciiSafe(receipt)) {
        final image = await timePrintStage(
          'escposBitmapRender',
          () => bitmapRenderer.render(
            context,
            receipt,
            paperSize,
            scaleOffset: scaleOffset,
          ),
        );
        bytes += timePrintStageSync(
          'escposImageRasterEncode',
          () => bandedImageRaster(generator, image),
        );
      } else {
        final thermalLogo = receipt.isTicketSlip
            ? null
            : await BrandPrintLogo.loadThermalRasterForPaper(paperSize);
        bytes += timePrintStageSync(
          'escposLatinText',
          () => _buildLatinText(
            generator,
            receipt,
            paperSize,
            scaleOffset,
            logoImage: thermalLogo,
          ),
        );
      }

      // The auto-cutter blade sits a fixed mechanical distance below the
      // print head — paper fed less than that gap after the last printed row
      // hasn't cleared the cutter yet, so the cut lands on/through the
      // still-unexposed tail of the receipt instead of below it.
      // `generator.cut()` (`esc_pos_utils_plus`) hardcodes a 5-line feed, so
      // it is bypassed: [thermalCutBytes] feeds [kThermalCutFeedLines] and
      // sends the same `GS V 0`. A cut that clips the last line has been
      // misdiagnosed here before as needing far more feed — the real cause
      // was [PrinterTransport.drain] closing the connection before the
      // printer finished, dropping the feed/cut bytes at the end of the
      // stream. See drain's doc comment.
      bytes += thermalCutBytes(generator);
      return bytes;
    });
  }

  /// Whether the fast native ESC/POS text path can safely encode this
  /// receipt as native text commands.
  ///
  /// `esc_pos_utils_plus` encodes native text with an ASCII/Latin-1 codec
  /// (`Generator._encode` → `dart:convert`'s ascii), so any non-ASCII
  /// character in the byte stream throws an `ArgumentError` at encode time.
  /// The Cambodian Riel symbol `៛` (U+17DB) — the store's default currency,
  /// emitted whenever `currencyCode` is null/unknown via `formatAmount()`'s
  /// KHR fallback — is NOT ASCII, so a "pure-Latin" receipt priced in riel
  /// would crash the native path. The exchange-rate block (Total in riel)
  /// adds a hardcoded `៛` too. Route all of these to the bitmap path
  /// (Flutter text shaping → raster) instead, which handles any glyph — the
  /// same single-rule policy as Khmer content.
  bool _nativeTextIsAsciiSafe(ReceiptViewModel receipt) {
    if (receipt.containsKhmer) return false;
    // The Total-in-riel line always uses a literal `៛`, regardless of the
    // receipt's own currency code.
    if (receipt.showExchangeRate) return false;
    // The KHR→USD display block's rate line also has a literal `៛`.
    if (receipt.khrToUsdDisplay != null) return false;
    try {
      ascii.encode(receipt.fmt(receipt.total));
      return true;
    } on ArgumentError {
      return false;
    }
  }

  /// [paperSize]/[scaleOffset] pick the base [ReceiptFontSizes] this
  /// receipt's role sizes/weights are resolved from — see [build]'s doc
  /// comment on why this is only an approximation of the exact scaled size.
  List<int> _buildLatinText(
    Generator generator,
    ReceiptViewModel receipt,
    PrinterPaperSize paperSize,
    double scaleOffset, {
    img.Image? logoImage,
  }) {
    var bytes = <int>[];
    final base = paperSize == PrinterPaperSize.mm58
        ? ReceiptFontSizes.mm58
        : ReceiptFontSizes.mm80;
    PosTextSize sizeFor(double roleSize) =>
        scaledPosTextSize(roleSize, scaleOffset, bodySize: base.body);

    void line(
      String text, {
      PosAlign align = PosAlign.left,
      PrintTextRole role = PrintTextRole.body,
      double? roleSize,
      bool reverse = false,
    }) {
      final size = sizeFor(roleSize ?? base.body);
      bytes += generator.text(
        text,
        styles: PosStyles(
          align: align,
          bold: role.isBold,
          height: size,
          width: size,
          reverse: reverse,
        ),
      );
    }

    void row(
      String left,
      String right, {
      PrintTextRole role = PrintTextRole.body,
      double? roleSize,
    }) {
      final size = sizeFor(roleSize ?? base.body);
      bytes += generator.row([
        PosColumn(
          text: left,
          width: 8,
          styles: PosStyles(
            bold: role.isBold,
            align: PosAlign.left,
            height: size,
            width: size,
          ),
        ),
        PosColumn(
          text: right,
          width: 4,
          styles: PosStyles(
            bold: role.isBold,
            align: PosAlign.right,
            height: size,
            width: size,
          ),
        ),
      ]);
    }

    final labels = receipt.labels;

    // ── COMPACT PRE-PAYMENT TICKET SLIP ──
    // Only the table, ticket number, order status and the item/qty lines —
    // see [ReceiptViewModel.isTicketSlip]. Every section further down
    // (business details, date/time/cashier, prices, totals, payment status,
    // disclaimer, exchange rate, footer) is deliberately skipped, so this
    // returns before any of it is emitted.
    //
    // Inlined rather than extracted into a helper because the `line`/`row`
    // closures above capture `bytes`/`generator`/`sizeFor` from this scope.
    if (receipt.isTicketSlip) {
      if (receipt.tableNumber != null && receipt.tableNumber!.isNotEmpty) {
        line(
          receipt.tableNumber!.toUpperCase(),
          align: PosAlign.center,
          roleSize: base.header,
          role: PrintTextRole.brand,
        );
      }
      line(receipt.invoiceNumber, align: PosAlign.center, roleSize: base.body);
      if (receipt.orderModeLabel != null) {
        line(receipt.orderModeLabel!, align: PosAlign.center);
      }
      bytes += generator.hr();
      // Item / Qty only — no price column. `qty` is right-aligned by manual
      // padding into a single `line()`, deliberately NOT `generator.row()`/
      // `PosColumn`: a `PosColumn`'s boundaries are fixed to a share of the
      // *physical* paper width, but its character budget shrinks with the
      // font-size multiplier (`esc_pos_utils_plus`'s `Generator
      // ._getCharWidth`) — at a large enough print-scale setting, the narrow
      // Qty column's budget collapses toward zero and the library silently
      // defers/drops its content instead of rendering it. This only ever
      // showed up on an all-Latin ticket slip (Khmer always renders through
      // the bitmap path instead, which has no column math to break — see
      // this class's own doc comment), which nothing printed until the
      // single-item "fire to kitchen" button made an all-English slip
      // possible. A manually padded string has no *column* to overflow —
      // only the whole line, which the printer firmware hard-wraps rather
      // than silently loses.
      const qtyColChars = 6;
      final nameColChars =
          (paperSize == PrinterPaperSize.mm58 ? 32 : 48) - qtyColChars;
      String twoCol(String left, String right) =>
          left.padRight(nameColChars) + right.padLeft(qtyColChars);

      // A session slip spans several tickets, so each group is labelled with
      // its own number and gets its own Item/Qty heading; a single ticket
      // prints one heading with no redundant number label.
      void heading() {
        line(twoCol(labels.item, labels.qty));
        bytes += generator.hr(ch: '-');
      }

      void item(String name, String qty, List<String> extras) {
        line(twoCol(name, qty));
        for (final extra in extras) {
          line(extra);
        }
      }

      final tableGroups = receipt.tableGroups;
      final ticketGroups = receipt.ticketGroups;

      if (tableGroups != null && tableGroups.isNotEmpty) {
        for (var ti = 0; ti < tableGroups.length; ti++) {
          if (ti > 0) bytes += generator.hr();
          final tableNumber = tableGroups[ti].tableNumber;
          if (tableNumber != null && tableNumber.isNotEmpty) {
            line(
              '${labels.table.toUpperCase()}  $tableNumber',
              roleSize: base.body,
            );
          }
          for (var gi = 0; gi < tableGroups[ti].tickets.length; gi++) {
            final group = tableGroups[ti].tickets[gi];
            if (group.ticketNumber != null && group.ticketNumber!.isNotEmpty) {
              line(group.ticketNumber!, roleSize: base.body);
            }
            heading();
            for (final l in group.lines) {
              item(l.name, formatQuantity(l.qty), [
                if (l.modifierSummary != null && l.modifierSummary!.isNotEmpty)
                  l.modifierSummary!,
                if (l.note != null && l.note!.isNotEmpty) l.note!,
              ]);
            }
          }
        }
      } else if (ticketGroups != null && ticketGroups.isNotEmpty) {
        for (var gi = 0; gi < ticketGroups.length; gi++) {
          final group = ticketGroups[gi];
          if (gi > 0) bytes += generator.hr();
          if (group.ticketNumber != null && group.ticketNumber!.isNotEmpty) {
            line(group.ticketNumber!, roleSize: base.body);
          }
          heading();
          for (final l in group.lines) {
            item(l.name, formatQuantity(l.qty), [
              if (l.modifierSummary != null && l.modifierSummary!.isNotEmpty)
                l.modifierSummary!,
              if (l.note != null && l.note!.isNotEmpty) l.note!,
            ]);
          }
        }
      } else {
        heading();
        for (final l in receipt.lines) {
          item(l.name, formatQuantity(l.qty), [
            if (l.modifierSummary != null && l.modifierSummary!.isNotEmpty)
              l.modifierSummary!,
            if (l.note != null && l.note!.isNotEmpty) l.note!,
          ]);
        }
      }
      return bytes;
    }

    if (receipt.isBill) {
      line(
        labels.billHeaderTitle,
        align: PosAlign.center,
        roleSize: base.subHeader,
      );
    }
    if (logoImage != null) {
      bytes += bandedImageRaster(generator, logoImage, align: PosAlign.center);
    }
    line(
      receipt.businessName,
      align: PosAlign.center,
      role: PrintTextRole.brand,
      roleSize: base.header,
    );
    if (receipt.address != null && receipt.address!.isNotEmpty) {
      line(
        receipt.address!,
        align: PosAlign.center,
        role: PrintTextRole.address,
        roleSize: base.subHeader,
      );
    }
    if (receipt.phone != null && receipt.phone!.isNotEmpty) {
      line(
        labels.telFormat(receipt.phone!),
        align: PosAlign.center,
        role: PrintTextRole.address,
        roleSize: base.subHeader,
      );
    }
    if (receipt.taxIdLine != null) {
      line(
        receipt.taxIdLine!,
        align: PosAlign.center,
        role: PrintTextRole.address,
        roleSize: base.subHeader,
      );
    }
    bytes += generator.hr();
    if (receipt.isBill && receipt.tableDisplayValue != null) {
      line(
        receipt.tableDisplayValue!.toUpperCase(),
        align: PosAlign.center,
        roleSize: base.subHeader,
      );
      if (receipt.isDineIn) {
        line(
          (receipt.orderModeLabel ?? labels.dineIn).toUpperCase(),
          align: PosAlign.center,
        );
      }
      bytes += generator.hr(ch: '-');
    }
    row(receipt.invoiceNumber, receipt.date, role: PrintTextRole.invoiceNumber);
    if (receipt.time.isNotEmpty) line(receipt.time, role: PrintTextRole.date);
    if (receipt.cashierName != null) {
      line(receipt.cashierName!, role: PrintTextRole.cashier);
    }
    if (receipt.customerName != null) {
      line(receipt.customerName!, role: PrintTextRole.cashier);
    }
    if (receipt.tableDisplayValue != null) {
      line(receipt.tableDisplayValue!, role: PrintTextRole.cashier);
    }
    // Order type on every document — pre-payment bill, paid receipt and
    // reprint alike — so the same sale reads the same way wherever it's
    // looked at. Omitted entirely when the sale carries no order type (see
    // [ReceiptViewModel.orderMode]).
    if (receipt.orderModeLabel != null) {
      row(
        labels.orderType,
        receipt.orderModeLabel!,
        role: PrintTextRole.cashier,
      );
    }
    bytes += generator.hr();

    // One ESC/POS `line`/`row` per item, shared by the flat list below and
    // every [ReceiptTicketGroup]'s own lines.
    void printLine(ReceiptLineViewModel l) {
      line(l.name, role: PrintTextRole.itemName);
      row(
        '  ${formatQuantity(l.qty)} x ${receipt.fmt(l.unitPrice)}',
        receipt.fmt(l.lineTotal),
        role: PrintTextRole.itemName,
      );
      if (l.modifierSummary != null) {
        line('  ${l.modifierSummary}', role: PrintTextRole.body);
      }
      if (l.note != null) line('  ${l.note}', role: PrintTextRole.body);
    }

    // One block per [ReceiptTicketGroup] — its lines, with a dashed divider
    // between groups (no ticket-number banner — see
    // `ReceiptContent._buildTicketGroups`, the matching on-screen/PDF
    // layout this mirrors). No per-ticket Subtotal/Total either — the only
    // money on the document is the order's grand total below.
    void printTicketGroups(List<ReceiptTicketGroup> groups) {
      for (var i = 0; i < groups.length; i++) {
        final group = groups[i];
        for (final l in group.lines) {
          printLine(l);
        }
        if (i < groups.length - 1) bytes += generator.hr(ch: '-');
      }
    }

    if (receipt.ticketGroups != null) {
      printTicketGroups(receipt.ticketGroups!);
    } else {
      for (final l in receipt.lines) {
        printLine(l);
      }
    }
    bytes += generator.hr(ch: '-');

    // No Subtotal row — the Total below is the only amount on the document.
    // Adjustments (discount/tax/charges) are still listed, because without
    // them the Total would not be reconcilable.
    for (final adj in receipt.adjustments) {
      row(
        adj.type.labelFrom(labels),
        receipt.fmtAdjustment(adj),
        roleSize: base.totals,
      );
    }
    bytes += generator.hr();
    row(
      labels.total.toUpperCase(),
      receipt.fmt(receipt.total),
      role: PrintTextRole.summaryLabelValue,
      roleSize: base.totals,
    );
    // The USD equivalent of a KHR sale, right-aligned directly under the
    // Total value (empty label) — see KhrUsdExchangeDisplay.
    if (receipt.khrToUsdDisplay != null) {
      row('', receipt.khrToUsdDisplay!.usdAmountText, roleSize: base.totals);
    }

    if (receipt.isBill) {
      if (!receipt.isTicketSlip) {
        row(
          labels.paid,
          receipt.fmt(receipt.paidAmount),
          roleSize: base.totals,
        );
      }
      bytes += generator.hr(ch: '-');
      if (receipt.showUnpaidNotice) {
        line(
          labels.paymentStatus,
          align: PosAlign.center,
          roleSize: base.totals,
        );
        line(labels.unpaid, align: PosAlign.center, roleSize: base.totals);
        line(labels.billDisclaimer, align: PosAlign.center);
        line(
          labels.billCashierNotice,
          align: PosAlign.center,
          roleSize: base.totals,
        );
      }
    } else {
      if (receipt.paidAmount > 0) {
        row(
          labels.paid,
          receipt.fmt(receipt.paidAmount),
          roleSize: base.totals,
        );
      }
      if (receipt.changeAmount > 0) {
        // Cash Received (= paidAmount + changeAmount) makes Change legible —
        // Paid alone is the amount APPLIED to the sale (never more than the
        // total), so Change would otherwise look like it appeared from
        // nowhere.
        row(
          labels.cashReceived,
          receipt.fmt(receipt.paidAmount + receipt.changeAmount),
          roleSize: base.totals,
        );
        row(
          labels.change,
          receipt.fmt(receipt.changeAmount),
          roleSize: base.totals,
        );
      }
      if (receipt.paymentMethodLabel != null) {
        row(
          labels.paymentMethod,
          receipt.paymentMethodLabel!,
          roleSize: base.totals,
        );
      }
    }
    if (receipt.creditStatus != null) {
      bytes += generator.hr(ch: '-');
      row(
        labels.creditStatus,
        receipt.creditStatusDisplay ?? receipt.creditStatus!,
      );
      if (receipt.creditDueAt != null) {
        row(labels.dueDate, receipt.creditDueAt!);
      }
      if (receipt.remainingBalance != null && receipt.remainingBalance! > 0) {
        row(labels.remaining, receipt.fmt(receipt.remainingBalance!));
      }
    }
    // Exchange rate: REMOVED. Both the USD→KHR pair and the KHR→USD pair
    // used to print here. A bare rate answers nothing — only the figure it
    // produces does, and that is now the single "Total $" row under Paid
    // (see the payment block above). `showExchangeRate`/`khrToUsdDisplay`
    // are still populated; only their rendering was removed.
    // Customer loyalty — printed only once there's something to show (see
    // ReceiptViewModel.hasLoyaltyActivity), so a walk-in/no-customer sale's
    // receipt is completely unaffected by this feature.
    if (receipt.hasLoyaltyActivity) {
      bytes += generator.hr(ch: '-');
      if (receipt.redeemedRewardName != null && receipt.pointsRedeemed > 0) {
        row(
          labels.rewardRedeemed,
          '${receipt.redeemedRewardName} (-${receipt.pointsRedeemed})',
          roleSize: base.totals,
        );
      }
      if (receipt.pointsEarned > 0) {
        row(
          labels.pointsEarned,
          '+${receipt.pointsEarned}',
          roleSize: base.totals,
        );
      }
      row(
        labels.updatedBalance,
        '${receipt.customerLoyaltyPoints}',
        roleSize: base.totals,
      );
    }
    bytes += generator.hr();
    line(
      receipt.footer,
      align: PosAlign.center,
      role: PrintTextRole.footer,
      roleSize: base.footer,
    );
    // Settings → Company Profile's "Website" field — same source as the
    // PDF/preview footer (ReceiptViewModel.website); never printed at all
    // when unset, never a hardcoded placeholder.
    if (receipt.website != null && receipt.website!.isNotEmpty) {
      line(
        receipt.website!,
        align: PosAlign.center,
        role: PrintTextRole.footer,
        roleSize: base.footer,
      );
    }
    return bytes;
  }
}
