// Shared, paper-format-agnostic printing primitives: the base font-size
// scale (6 roles: header/sub-header/table column/body/totals/footer) for
// every printable document (thermal receipts AND A4 reports/inventory
// PDFs), the bold-vs-normal role table those same documents use, the
// global dynamic scale offset users can nudge everything by, and a coarse
// helper for ESC/POS's fixed 8-step text-size hardware.
//
// Lives in core (not features/pos/) because a4_report_pdf.dart — used by
// Reports and Inventory, unrelated to POS receipts — needs these same
// primitives. Receipt-specific derivation (the 15-field ReceiptTypography
// class) stays in features/pos/services/printing/receipt_layout_spec.dart
// and builds on top of [ReceiptFontSizes] rather than duplicating it.
import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The 6 base font-size roles every printable document is specified in.
/// Immutable per paper format; [scaled] is the single helper used to apply
/// the user-controlled global offset to all six at once.
class ReceiptFontSizes {
  const ReceiptFontSizes({
    required this.header,
    required this.subHeader,
    required this.tableColumn,
    required this.body,
    required this.totals,
    required this.footer,
  });

  /// Brand/business name (receipts) or report title (A4 reports).
  final double header;

  /// Address/phone (receipts) or business letterhead info (A4 reports).
  final double subHeader;

  /// "Item / Qty / Total"-style column headers.
  final double tableColumn;

  /// Dates, cashier, item names, row data — the bulk of the document.
  final double body;

  /// Subtotal / Grand Total (receipts) or summary totals (A4 reports).
  final double totals;

  /// Footer / "Powered by" / generated-at / page-number text.
  final double footer;

  /// 80mm thermal.
  static const mm80 = ReceiptFontSizes(
    header: 26,
    subHeader: 18,
    tableColumn: 16,
    body: 16,
    totals: 20,
    footer: 14,
  );

  /// 50mm/58mm thermal.
  static const mm58 = ReceiptFontSizes(
    header: 22,
    subHeader: 14,
    tableColumn: 14,
    body: 14,
    totals: 16,
    footer: 12,
  );

  /// A4 (laser/PDF) — Reports and Inventory documents only; never used for
  /// receipts/invoices/bills, which stay thermal-only (58mm/80mm).
  static const a4 = ReceiptFontSizes(
    header: 28,
    subHeader: 18,
    tableColumn: 16,
    body: 16,
    totals: 18,
    footer: 14,
  );

  /// Applies the global dynamic scale offset to every base size at once —
  /// e.g. `scaled(3)` turns a 26px header into 29px and a 14px footer into
  /// 17px, matching every other role by the same fixed amount.
  ReceiptFontSizes scaled(double offset) => ReceiptFontSizes(
        header: header + offset,
        subHeader: subHeader + offset,
        tableColumn: tableColumn + offset,
        body: body + offset,
        totals: totals + offset,
        footer: footer + offset,
      );
}

/// Standalone form of [ReceiptFontSizes.scaled], for call sites that only
/// have a single base size in hand (e.g. one `pw.TextStyle` fontSize)
/// rather than a whole [ReceiptFontSizes] instance.
double scaledFontSize(double base, double scaleOffset) => base + scaleOffset;

/// Every distinct semantic role text can play on a printed document. Maps
/// 1:1 to the spec's Bold/Normal split via [PrintTextRoleWeight.isBold] —
/// the single source of truth for weight, shared by the on-screen widget,
/// the PDF builder (receipts and A4 reports alike), and ESC/POS.
enum PrintTextRole {
  /// Business/brand name. Bold.
  brand,

  /// Item/Qty/Total-style table column headers. Bold.
  tableColumnHeader,

  /// The Invoice/Ticket No. row (label + value). Bold.
  invoiceNumber,

  /// Subtotal and Grand Total rows (label + value). Bold.
  summaryLabelValue,

  /// Address/phone lines. Normal.
  address,

  /// Date/Time metadata rows. Normal.
  date,

  /// Cashier/Customer/Table metadata rows. Normal.
  cashier,

  /// Line-item name, qty, price, modifier/note. Normal.
  itemName,

  /// Footer / website / "Powered by" lines. Normal.
  footer,

  /// Everything else not explicitly called out by the spec (adjustment
  /// rows, Paid/Change, bill UNPAID status, credit/exchange-rate blocks) —
  /// defaults to Normal per the spec's "only what's named is Bold" rule.
  body,
}

extension PrintTextRoleWeight on PrintTextRole {
  bool get isBold => switch (this) {
        PrintTextRole.brand ||
        PrintTextRole.tableColumnHeader ||
        PrintTextRole.invoiceNumber ||
        PrintTextRole.summaryLabelValue =>
          true,
        _ => false,
      };
}

/// Global dynamic font-scale offset — added to every base font size across
/// every printed document (receipts, bills, A4 reports) via
/// [ReceiptFontSizes.scaled]/[scaledFontSize]. Clamped to a sane range so a
/// user mashing "+" can't produce an unreadable/overflowing layout.
const double kPrintFontScaleMin = -4;
const double kPrintFontScaleMax = 12;

const _printFontScaleOffsetPreferenceKey = 'print_font_scale_offset';

final printFontScaleOffsetProvider =
    StateNotifierProvider<PrintFontScaleNotifier, double>(
  (ref) => PrintFontScaleNotifier(),
);

// ══ OFFLINE (this notifier) ═══════════════════════════════════════════
// Same device-local SharedPreferences pattern as main_color_provider.dart's
// MainColorNotifier — the A−/A+ stepper's offset is a UI preference, not
// backend data, so it survives an app restart (a cashier who's bumped the
// text size up for their eyesight shouldn't have to redo it every session)
// without needing a server round-trip.
class PrintFontScaleNotifier extends StateNotifier<double> {
  PrintFontScaleNotifier() : super(0) {
    _loadPreference();
  }

  /// Reads the saved offset on app startup. Leaves the default (0) if
  /// nothing was saved yet. Guards on [mounted] after the `await` — this
  /// notifier's container can in principle be disposed while the
  /// `SharedPreferences.getInstance()` round trip is still in flight (a
  /// print-preview screen closed the instant it opened), and setting
  /// [state] on a disposed [StateNotifier] throws.
  Future<void> _loadPreference() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final saved = prefs.getDouble(_printFontScaleOffsetPreferenceKey);
    if (saved != null) {
      state = saved.clamp(kPrintFontScaleMin, kPrintFontScaleMax);
    }
  }

  Future<void> _persist(double value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_printFontScaleOffsetPreferenceKey, value);
  }

  /// Applies [delta], clamped to [kPrintFontScaleMin]/[kPrintFontScaleMax],
  /// and persists the result — used by both the ±1-per-tap stepper and
  /// one-off adjustments (e.g. "increase size by 3"). See
  /// [adjustPrintFontScale] for the free-function form call sites use.
  void adjust(double delta) {
    state = (state + delta).clamp(kPrintFontScaleMin, kPrintFontScaleMax);
    _persist(state);
  }

  /// Resets to 0 (the stepper's tap-to-reset "A" control) and persists it.
  void reset() {
    state = 0;
    _persist(state);
  }
}

/// Applies a delta to [printFontScaleOffsetProvider], clamped to
/// [kPrintFontScaleMin]/[kPrintFontScaleMax]. Use for both the ±1-per-tap
/// stepper and one-off adjustments (e.g. "increase size by 3").
void adjustPrintFontScale(WidgetRef ref, double delta) {
  ref.read(printFontScaleOffsetProvider.notifier).adjust(delta);
}

/// Coarse mapping from a scaled logical font size to the nearest of ESC/POS
/// firmware's 8 discrete size multipliers (`PosTextSize.size1`..`size8`) —
/// used only by the native-ASCII fast text path in
/// `escpos_receipt_builder.dart`. Khmer/Riel receipts route through the
/// bitmap-render path instead, which inherits the exact px-accurate
/// [ReceiptFontSizes] once the shared on-screen widget consumes it, so this
/// approximation only ever affects plain-Latin thermal receipts.
///
/// [bodySize] is the receipt's own body-text size (so a role at body size
/// lands on `size1`, i.e. the printer's normal font, regardless of paper
/// width); [roleSize] is the specific role's (unscaled) base size.
PosTextSize scaledPosTextSize(double roleSize, double scaleOffset,
    {double bodySize = 16}) {
  const steps = [
    PosTextSize.size1,
    PosTextSize.size2,
    PosTextSize.size3,
    PosTextSize.size4,
    PosTextSize.size5,
    PosTextSize.size6,
    PosTextSize.size7,
    PosTextSize.size8,
  ];
  final step = ((roleSize + scaleOffset) / bodySize).round().clamp(1, 8);
  return steps[step - 1];
}

extension WidgetRefPrintFontScale on WidgetRef {
  double get printFontScaleOffset => watch(printFontScaleOffsetProvider);
}
