import '../../../../core/config/currency_utils.dart';
import '../../../../core/providers/language_provider.dart';
import '../../../../core/utils/bilingual.dart';
import '../../../../core/utils/khmer_text.dart';
import '../../../../core/utils/receipt_date_format.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../models/cart_models.dart';
import '../../models/dining_session_models.dart';
import '../../models/receipt_models.dart';
import '../../utils/credit_status.dart';
import 'receipt_labels.dart';

/// One printable line item, already localized and formatted — the on-screen
/// preview, the PDF builder and the ESC/POS/bitmap builder all read from
/// this instead of each re-deriving it from raw data.
class ReceiptLineViewModel {
  const ReceiptLineViewModel({
    required this.name,
    required this.qty,
    required this.unitPrice,
    required this.lineTotal,
    this.basePrice = 0,
    this.modifierAmount = 0,
    this.modifierSummary,
    this.note,
    this.roundId,
  });

  final String name;
  final double qty;
  final double unitPrice;
  final double lineTotal;
  final double basePrice;
  final double modifierAmount;
  final String? modifierSummary;
  final String? note;

  /// Which QR self-order round this line came from, if any — see
  /// `CartItem.roundId`. Used by [ReceiptViewModel.roundGroups] to group a
  /// bill preview by order round.
  final String? roundId;
}

/// One order-round's worth of lines on a bill preview, with its own
/// subtotal — see [ReceiptViewModel.roundGroups].
class ReceiptRoundGroup {
  const ReceiptRoundGroup(this.roundNumber, this.lines);

  /// 1-based, in order of first appearance among the receipt's lines.
  final int roundNumber;
  final List<ReceiptLineViewModel> lines;

  double get subtotal => lines.fold(0.0, (sum, l) => sum + l.lineTotal);
}

/// One ticket's (order's) worth of lines on a combined "Pay Bill" receipt,
/// with its own Subtotal/Discount/Total — see [ReceiptViewModel.ticketGroups]
/// and [ReceiptTableGroup]. Unlike [ReceiptRoundGroup] (order-ROUNDS within
/// ONE sale's own receipt), this groups lines from SEVERAL underlying Sales
/// settled together under one bill number, each keeping its own totals so
/// the source of every line stays traceable. [discountAmount] can't be
/// derived from [lines] (an invoice-level discount isn't baked into any one
/// line's [ReceiptLineViewModel.lineTotal]) — always comes from the backend.
class ReceiptTicketGroup {
  const ReceiptTicketGroup({
    required this.ticketNumber,
    required this.lines,
    required this.subtotal,
    required this.discountAmount,
    required this.total,
  });

  /// The order's own invoice number (e.g. "TKT-2026-00073") — renderers
  /// fall back to a generic "Ticket N" label when null.
  final String? ticketNumber;
  final List<ReceiptLineViewModel> lines;
  final double subtotal;
  final double discountAmount;
  final double total;
}

/// One table's worth of ticket groups on a combined MULTI-table bill — see
/// [ReceiptViewModel.tableGroups]. Only set when a bill spans more than one
/// table; a single-table bill uses [ReceiptViewModel.ticketGroups] directly
/// with no table heading.
class ReceiptTableGroup {
  const ReceiptTableGroup({
    required this.tableNumber,
    required this.tickets,
  });

  final String? tableNumber;
  final List<ReceiptTicketGroup> tickets;
}

/// Which financial adjustment a [ReceiptAdjustment] row represents. Kept
/// separate from display text — [ReceiptAdjustmentTypeLabel.labelFrom] below
/// is the one place that maps a type to its localized word, shared by every
/// renderer (PDF, ESC/POS, Khmer bitmap) instead of each repeating its own
/// switch statement.
enum ReceiptAdjustmentType { discount, delivery, otherCharge, tax }

extension ReceiptAdjustmentTypeLabel on ReceiptAdjustmentType {
  String labelFrom(ReceiptLabels labels) {
    switch (this) {
      case ReceiptAdjustmentType.discount:
        return labels.discount;
      case ReceiptAdjustmentType.delivery:
        return labels.delivery;
      case ReceiptAdjustmentType.otherCharge:
        return labels.otherCharge;
      case ReceiptAdjustmentType.tax:
        return labels.tax;
    }
  }
}

/// One non-zero row to show between Subtotal and Total. See
/// [ReceiptViewModel.adjustments].
class ReceiptAdjustment {
  const ReceiptAdjustment(this.type, this.amount);

  final ReceiptAdjustmentType type;

  /// Always the positive magnitude — [isSubtraction] says how to sign it
  /// for display (see [ReceiptViewModel.fmtAdjustment]).
  final double amount;

  bool get isSubtraction => type == ReceiptAdjustmentType.discount;
}

/// Informational KHR→USD conversion shown after the Paid/Total section on a
/// bill whose own currency is KHR — see [ReceiptViewModel.khrToUsdDisplay].
///
/// Deliberately separate from [ReceiptViewModel.showExchangeRate]/
/// [ReceiptViewModel.khrTotal] (which convert the other direction, USD→KHR,
/// for a USD sale, using the backend-driven/historically-frozen
/// [ReceiptViewModel.exchangeRateKhr]). This one always uses the *live*
/// rate currently saved on-device in Settings
/// (`khrUsdExchangeRateProvider`/[ReceiptViewModel.localKhrUsdRate]), never
/// a historical one, never touches the backend, and never affects
/// [ReceiptViewModel.total]/paidAmount/change/tax/discount — display only.
class KhrUsdExchangeDisplay {
  const KhrUsdExchangeDisplay({
    required this.rateKhrPerUsd,
    required this.usdAmount,
  });

  /// KHR per 1 USD, exactly as entered in Settings.
  final double rateKhrPerUsd;

  /// khrAmount / [rateKhrPerUsd] — informational only, never fed back into
  /// any payment/balance/total calculation.
  final double usdAmount;

  /// "1$ = 4000៛" — no thousands grouping, matching how the rate is typed
  /// into Settings.
  String get rateLine => '1\$ = ${_fmtRate(rateKhrPerUsd)}៛';

  /// "Total $ = 10.00$"
  String get totalLine => 'Total \$ = ${usdAmount.toStringAsFixed(2)}\$';

  /// "10.00$" — just the amount, for the row under Paid where the label is
  /// supplied separately (see `ReceiptLabels.totalUsd`).
  String get usdAmountText => '${usdAmount.toStringAsFixed(2)}\$';

  static String _fmtRate(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  /// Builds the display info, or `null` when nothing should render: no rate
  /// saved yet, a non-positive rate, or [currencyCode] isn't KHR (already a
  /// USD bill — dividing that by a KHR rate would be nonsensical, and
  /// doubles up with [ReceiptViewModel.showExchangeRate]'s own USD→KHR
  /// line).
  static KhrUsdExchangeDisplay? build({
    required String? currencyCode,
    required double khrAmount,
    required double? rateKhrPerUsd,
  }) {
    if (rateKhrPerUsd == null || rateKhrPerUsd <= 0) return null;
    // KHR is the store's default currency (see currency_utils.dart) — an
    // unset/empty code means KHR, same convention [showExchangeRate] uses.
    final code = (currencyCode == null || currencyCode.isEmpty)
        ? 'KHR'
        : currencyCode.toUpperCase();
    if (code != 'KHR') return null;
    return KhrUsdExchangeDisplay(
      rateKhrPerUsd: rateKhrPerUsd,
      usdAmount: khrAmount / rateKhrPerUsd,
    );
  }
}

/// A fully localized, formatted, print-ready receipt.
///
/// This is the single source of truth for receipt content — the on-screen
/// preview ([ReceiptPreviewScreen]), the PDF pipeline ([PrintService]) and
/// the thermal ESC/POS + bitmap pipeline ([EscPosReceiptBuilder]) all render
/// from the *same* [ReceiptViewModel] instead of three independently
/// formatted copies of the same receipt, so they can never drift apart.
/// A header line, or null when it is missing or blank - a store with no tax-id line prints no line.
String? nonBlankLine(String? v) => v == null || v.trim().isEmpty ? null : v.trim();

class ReceiptViewModel {
  const ReceiptViewModel({
    required this.language,
    required this.businessName,
    this.address,
    this.phone,
    this.taxIdLine,
    this.website,
    required this.invoiceNumber,
    required this.date,
    required this.time,
    this.cashierName,
    this.customerName,
    this.tableNumber,
    this.combinedTableNumbers,
    required this.lines,
    this.ticketGroups,
    this.tableGroups,
    required this.subtotal,
    this.discountAmount = 0,
    this.taxAmount = 0,
    this.deliveryCharge = 0,
    this.otherCharge = 0,
    required this.total,
    this.paidAmount = 0,
    this.changeAmount = 0,
    this.currencyCode,
    this.exchangeRateKhr,
    this.localKhrUsdRate,
    this.qrImageData,
    this.logoUrl,
    required this.footer,
    this.paymentMethodLabel,
    this.labels = ReceiptLabels.fallback,
    this.creditDueAt,
    this.creditStatus,
    this.creditStatusDisplay,
    this.remainingBalance,
    this.isBill = false,
    this.showUnpaidNotice = true,
    this.isDineIn = false,
    this.isTicketSlip = false,
    this.orderMode,
    this.redeemedRewardName,
    this.pointsRedeemed = 0,
    this.pointsEarned = 0,
    this.customerLoyaltyPoints,
  });

  final AppLanguage language;
  final String businessName;
  final String? address;
  final String? phone;

  /// The store's tax-id line, printed under the phone; null (never an empty line) when the sale's store has none.
  final String? taxIdLine;

  /// Website/link shown at the bottom of the receipt footer (Settings →
  /// Company Profile) — never rendered at all when null/empty (§ "Empty
  /// value behavior"), not defaulted to a hardcoded placeholder.
  final String? website;
  final String invoiceNumber;
  final String date;
  final String time;
  final String? cashierName;
  final String? customerName;
  final String? tableNumber;

  /// Every table a combined MULTI-table bill settles together, e.g.
  /// `["B1", "B2", "O1"]` — set only by [fromSessionBill]'s `tableSections`
  /// on a priced (non-[isTicketSlip]) document, where [lines] is already the
  /// cross-table MERGED list (see that factory). Null everywhere else,
  /// including a single-table bill, which uses the plain [tableNumber] row
  /// instead — read [tableDisplayValue] rather than this field directly.
  final List<String>? combinedTableNumbers;
  final List<ReceiptLineViewModel> lines;

  /// What the "Table" metadata row shows: every table on a combined
  /// multi-table bill ([combinedTableNumbers], joined), or the single
  /// [tableNumber] otherwise. One place for this so the three renderers
  /// (on-screen, PDF, ESC/POS) can never disagree about which field wins.
  String? get tableDisplayValue =>
      combinedTableNumbers != null && combinedTableNumbers!.isNotEmpty
          ? combinedTableNumbers!.join(', ')
          : tableNumber;

  /// Set only on a combined "Pay Bill" receipt for a SINGLE table — [lines]
  /// grouped by underlying order, each with its own Subtotal/Discount/Total
  /// (see [ReceiptTicketGroup]). Null renders [lines] flat (or via
  /// [roundGroups]), same as before this existed.
  final List<ReceiptTicketGroup>? ticketGroups;

  /// Set only on a multi-table **ticket slip** (the no-prices kitchen
  /// picking slip for several tables closing together) — each table's own
  /// [ReceiptTicketGroup]s under a table heading, so the kitchen can still
  /// tell which items came from which table and order. A priced multi-table
  /// bill never sets this — see [combinedTableNumbers]/[lines] instead,
  /// which merge identical items across tables rather than keeping every
  /// table/order distinguishable, since nothing here needs to be traced back
  /// once the document only shows a combined total.
  final List<ReceiptTableGroup>? tableGroups;

  final double subtotal;
  final double discountAmount;
  final double taxAmount;
  final double deliveryCharge;
  final double otherCharge;
  final double total;
  final double paidAmount;
  final double changeAmount;
  final String? currencyCode;
  final double? exchangeRateKhr;

  /// The live KHR-per-USD rate currently saved on-device in Settings (see
  /// `khrUsdExchangeRateProvider`) — feeds [khrToUsdDisplay] only. Never
  /// backend-sourced, never frozen/historical, never persisted on a Sale.
  final double? localKhrUsdRate;
  final String? qrImageData;
  final String? logoUrl;
  final String footer;
  final String? paymentMethodLabel;

  /// Field labels for this receipt's UI language — see `receipt_labels.dart`
  /// for why every renderer reads from here instead of hardcoding English.
  final ReceiptLabels labels;

  /// Already-formatted (see [date]/[time]) due date for a credit sale —
  /// null for a sale that was never a credit sale.
  final String? creditDueAt;

  /// OPEN|PARTIALLY_PAID|PAID|OVERDUE|EXPIRED|CANCELLED, computed
  /// server-side — null for a sale that was never a credit sale. Printers
  /// render a "Credit" section only when this is non-null (see
  /// `print_service.dart`/`escpos_receipt_builder.dart`).
  final String? creditStatus;

  /// [creditStatus], already localized for display — see
  /// `utils/credit_status.dart`'s `creditStatusLabel`, resolved once here
  /// (this class's factories are the only place with an `AppLocalizations`)
  /// same reasoning as [labels] above.
  final String? creditStatusDisplay;

  /// total - paidAmount for this sale — only meaningful (and only rendered)
  /// alongside [creditStatus].
  final double? remainingBalance;

  /// True for a pre-payment "bill/check" printed from a held ticket before
  /// any payment exists (see `held_tickets_dialog.dart`'s
  /// `_buildBillReceipt`)
  /// — false (the default) for every other receipt, including the actual
  /// paid receipt for the same sale once it's charged. Every renderer
  /// (on-screen preview, PDF, ESC/POS, Khmer bitmap) reads this to replace
  /// the Paid/Cash Received/Change section with an explicit "UNPAID"
  /// notice instead of printing e.g. "Paid: ៛0", which reads as if ៛0 was
  /// already settled rather than nothing having been paid at all.
  final bool isBill;

  /// Whether a bill prints the "Payment Status / UNPAID / not a payment
  /// receipt" block. The checkout screen's bill turns it off and keeps just
  /// the Paid row.
  final bool showUnpaidNotice;

  /// True when this order has a table (dine-in) — used on a pre-payment
  /// bill ([isBill]) to show a prominent "TABLE T05 / DINE IN" block so the
  /// cashier can identify the order at a glance. Not rendered on a normal
  /// paid receipt, whose existing (smaller) table row is unchanged.
  final bool isDineIn;

  /// True for the COMPACT pre-payment bill: only the table, the ticket
  /// number, the order status (Dine In / Takeaway / Delivery) and the
  /// item/qty lines — no prices, no totals, no payment status, no banner or
  /// disclaimer.
  ///
  /// This is a *picking slip*, not a demand for money: it exists so the
  /// kitchen or a runner can see which table and which ticket an order
  /// belongs to and what is on it, without a price being shown or implied.
  /// Because it carries no amount due it must never be handed to a customer
  /// as a bill — that is why it drops [labels.billDisclaimer] and the
  /// "UNPAID" notice rather than printing them next to a missing total.
  ///
  /// Only meaningful together with [isBill]; ignored on a paid receipt, whose
  /// totals are the whole point of the document.
  final bool isTicketSlip;

  /// How this order is served — Dine In, Takeaway or Delivery. Printed as
  /// an explicit "Order Type" row on the pre-payment bill, the paid receipt
  /// AND a reprint from the receipts history, so the same sale is always
  /// identifiable the same way no matter which document is in hand. Null
  /// only for an old sale (or a session bill) that carries no order type at
  /// all, in which case every renderer omits the row rather than guessing
  /// "Dine In".
  final OrderMode? orderMode;

  /// [orderMode] already localized for display — resolved here rather than
  /// in each renderer, same reasoning as [creditStatusDisplay]. Null when
  /// [orderMode] is null, which is what the renderers key off.
  String? get orderModeLabel =>
      orderMode == null ? null : labels.orderModeLabel(orderMode!);

  /// The reward redeemed on this sale, if any — printed under the totals
  /// alongside [pointsRedeemed]/[pointsEarned]/[customerLoyaltyPoints].
  /// Null/zero for a sale with no customer or no loyalty activity, in which
  /// case every renderer (PDF, ESC/POS, Khmer bitmap) omits the section
  /// entirely rather than printing zeroed-out loyalty lines.
  final String? redeemedRewardName;
  final int pointsRedeemed;

  /// Points earned by this specific sale — only meaningful on the actual
  /// paid receipt, never on a pre-payment [isBill] preview.
  final int pointsEarned;

  /// The customer's points balance right after this sale settled — null if
  /// no customer is attached.
  final int? customerLoyaltyPoints;

  /// True once there's anything loyalty-related worth printing — a single
  /// switch every renderer uses instead of each re-deriving the same
  /// "any of these four fields non-empty" check.
  bool get hasLoyaltyActivity =>
      customerLoyaltyPoints != null && (pointsEarned > 0 || pointsRedeemed > 0);

  /// Whether this receipt has any Khmer text in it (Khmer UI language, or a
  /// Khmer-only line/customer/business name) — the printing pipeline uses
  /// this to decide whether to fall back to bitmap rendering (see
  /// [EscPosReceiptBuilder]).
  bool get containsKhmer => language.isKhmer || containsKhmerText(_allText);

  /// Every free-text field that can end up visible on a printed receipt,
  /// across every renderer this class feeds ([ReceiptContent] on-screen
  /// widget, [PrintService]'s native-`pw.Text` PDF path, and
  /// [EscPosReceiptBuilder]'s native-text thermal path) — the single
  /// collection [containsKhmer] scans, traced directly against those three
  /// renderers rather than guessed: every `String`/`String?` field this
  /// class carries that shows up as visible text in at least one of them
  /// belongs here, regardless of whether it "should" be English or Khmer.
  ///
  /// Deliberately excludes: [invoiceNumber]/[date]/[time] (system-
  /// generated/computed — `date`/`time` are built from `int.padLeft` with
  /// fixed ASCII separators, see `receipt_date_format.dart`; `invoiceNumber`
  /// is a backend-generated sequential code — none of these are free text
  /// a user can type Khmer into), every numeric amount, [qrImageData] (a
  /// data URI encoding a QR raster image, never rendered as visible text),
  /// [logoUrl] (a URL, not printed text), [currencyCode] (a fixed code like
  /// `"USD"`, not free text), and [creditStatus] (the raw enum code —
  /// [creditStatusDisplay], its localized form, is what actually prints and
  /// IS included below). [labels]' own strings are excluded too — they're
  /// derived purely from [language], already covered by the `language
  /// .isKhmer` half of [containsKhmer].
  String get _allText => [
        businessName,
        address,
        phone,
        website,
        cashierName,
        customerName,
        tableNumber,
        footer,
        paymentMethodLabel,
        creditStatusDisplay,
        for (final l in lines) ...[l.name, l.modifierSummary, l.note],
        // Session/combined slips render from these groups, not [lines].
        for (final g in [
          ...?ticketGroups,
          for (final tg in tableGroups ?? const <ReceiptTableGroup>[])
            ...tg.tickets,
        ]) ...[
          g.ticketNumber,
          for (final l in g.lines) ...[l.name, l.modifierSummary, l.note],
        ],
        for (final tg in tableGroups ?? const <ReceiptTableGroup>[])
          tg.tableNumber,
      ].whereType<String>().join();

  /// Groups [lines] by [ReceiptLineViewModel.roundId] (preserving order of
  /// first appearance; a line with no roundId — e.g. added directly by a
  /// cashier — becomes its own trailing group), numbered from 1.
  ///
  /// Returns `null` (meaning: render [lines] as a single flat list, today's
  /// behavior) unless this is a pre-payment bill ([isBill]) with lines from
  /// 2+ distinct rounds — so every other receipt (paid receipts, takeaway,
  /// a normal single-round dine-in ticket) is unaffected.
  List<ReceiptRoundGroup>? get roundGroups {
    if (!isBill || lines.isEmpty) return null;

    final Map<String, List<ReceiptLineViewModel>> byRound = {};
    final List<String> order = [];
    for (final line in lines) {
      final key = line.roundId ?? '';
      if (!byRound.containsKey(key)) {
        byRound[key] = [];
        order.add(key);
      }
      byRound[key]!.add(line);
    }

    if (order.length < 2) return null;

    return [
      for (var i = 0; i < order.length; i++)
        ReceiptRoundGroup(i + 1, byRound[order[i]]!),
    ];
  }

  bool get showExchangeRate =>
      (exchangeRateKhr ?? 0) > 0 && currencyCode?.toUpperCase() != 'KHR';

  double get khrTotal => total * (exchangeRateKhr ?? 0);

  /// Informational KHR→USD conversion for this bill's [total] — see
  /// [KhrUsdExchangeDisplay]. `null` when nothing should render (no local
  /// rate saved, or this bill isn't priced in KHR).
  KhrUsdExchangeDisplay? get khrToUsdDisplay => KhrUsdExchangeDisplay.build(
        currencyCode: currencyCode,
        khrAmount: total,
        rateKhrPerUsd: localKhrUsdRate,
      );

  String fmt(double amount) => formatAmount(amount, currencyCode);

  /// Non-zero financial adjustment rows to show between Subtotal and Total,
  /// in display order (discount, delivery, other/service charge, tax) —
  /// the single source of truth for "which rows, in what order, hidden when
  /// zero" so the on-screen preview and the printed PDF can't drift apart
  /// on this again. Amounts are the plain (always positive) values already
  /// authoritative on this model — nothing here recomputes them; [Total]
  /// itself still comes straight from [total], never derived from this list.
  /// Use [fmtAdjustment] to format a row's amount with the correct sign.
  List<ReceiptAdjustment> get adjustments => [
        if (discountAmount > 0)
          ReceiptAdjustment(ReceiptAdjustmentType.discount, discountAmount),
        if (deliveryCharge > 0)
          ReceiptAdjustment(ReceiptAdjustmentType.delivery, deliveryCharge),
        if (otherCharge > 0)
          ReceiptAdjustment(ReceiptAdjustmentType.otherCharge, otherCharge),
        if (taxAmount > 0)
          ReceiptAdjustment(ReceiptAdjustmentType.tax, taxAmount),
      ];

  /// Formats [adjustment]'s amount with the correct sign placement — a
  /// discount renders as e.g. "-$1.00" (minus before the currency symbol);
  /// [fmt] alone would render a negated amount as "$-1.00" since it just
  /// appends `toStringAsFixed` (which puts the sign first) after the symbol.
  String fmtAdjustment(ReceiptAdjustment adjustment) => adjustment.isSubtraction
      ? '-${fmt(adjustment.amount)}'
      : fmt(adjustment.amount);

  /// Groups a riel amount with thousands separators and no decimals
  /// (e.g. 82000 -> "82,000"), since riel is never quoted in cents.
  static String khrGroup(num v) {
    final s = v.round().toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  /// Builds a [ReceiptViewModel] from the backend's persisted receipt
  /// (`GET /api/pos/sales/{id}/receipt`), used for reprints from
  /// [ReceiptsScreen] and [PrintService].
  ///
  /// [exchangeRateKhrFallback] is used only when `r.exchangeRateKhr` is
  /// null — a sale made before that field existed, or one created through a
  /// path that (at the time) never froze it. Prefer the frozen historical
  /// rate whenever it's present, since that's the rate actually in effect
  /// when the sale happened; only fall back to today's live Settings rate
  /// so an old receipt doesn't permanently show no conversion at all. See
  /// `print_service.dart#printReceipt`, the only caller that supplies this.
  factory ReceiptViewModel.fromReceiptResponse(
    ReceiptResponse r,
    AppLanguage language,
    AppLocalizations l10n, {
    double? exchangeRateKhrFallback,
    double? localKhrUsdRate,
  }) {
    // r.createdAt is Sale.createdAt (java.time.Instant) serialized via
    // Instant.toString() — always UTC with a trailing 'Z'. Slicing that raw
    // string's characters (the old code here) displays UTC calendar/clock
    // values mislabeled as local Phnom Penh time; parseBackendTimestamp
    // converts to local time exactly once, then reuses the same
    // dd/MM/yyyy formatter the cart-based preview path already uses, so
    // reprints/PDF/Khmer/ESC-POS all show the identical, correctly
    // converted, consistently formatted date/time.
    final createdAtLocal = parseBackendTimestamp(r.createdAt);
    return ReceiptViewModel(
      language: language,
      businessName: r.businessName ?? r.storeName ?? l10n.appName,
      address: r.address,
      phone: r.phone,
      taxIdLine: nonBlankLine(r.taxIdLine),
      website: r.website,
      invoiceNumber: r.saleNumber ?? '#${r.saleId}',
      date: createdAtLocal != null
          ? formatReceiptDate(createdAtLocal)
          : (r.createdAt ?? ''),
      time: createdAtLocal != null ? formatReceiptTime(createdAtLocal) : '',
      cashierName: r.cashierName,
      customerName: r.customerName,
      tableNumber: r.tableNumber,
      // Order type straight off the sale, so a reprint/PDF/thermal copy of
      // the same sale always shows the same Dine In / Takeaway / Delivery.
      orderMode: orderModeFromBackend(r.orderMode),
      lines: r.lines
          .map((line) => ReceiptLineViewModel(
                name: line.localizedName(language),
                qty: line.qty,
                unitPrice: line.unitPrice,
                lineTotal: line.lineTotal,
                basePrice: line.basePrice,
                modifierAmount: line.modifierAmount,
                modifierSummary: line.modifierSummary,
              ))
          .toList(),
      subtotal: r.subtotal,
      discountAmount: r.discountAmount,
      taxAmount: r.taxAmount,
      deliveryCharge: r.deliveryCharge,
      otherCharge: r.otherCharge,
      total: r.total,
      paidAmount: r.paidAmount,
      changeAmount: r.changeAmount,
      currencyCode: r.currency,
      exchangeRateKhr: r.exchangeRateKhr ?? exchangeRateKhrFallback,
      localKhrUsdRate: localKhrUsdRate,
      qrImageData: r.qrImageData,
      logoUrl: r.logoUrl,
      footer: (r.footer != null && r.footer!.isNotEmpty)
          ? r.footer!
          : l10n.receiptThankYou,
      paymentMethodLabel:
          r.payments.isNotEmpty ? r.payments.first.method : null,
      labels: ReceiptLabels.fromL10n(l10n),
      creditDueAt: () {
        final dt = parseBackendTimestamp(r.creditDueAt);
        return dt != null ? formatReceiptDate(dt) : null;
      }(),
      creditStatus: r.creditStatus,
      creditStatusDisplay: r.creditStatus != null
          ? creditStatusLabel(l10n, r.creditStatus)
          : null,
      remainingBalance: r.remainingBalance,
      redeemedRewardName: r.redeemedRewardName,
      pointsRedeemed: r.pointsRedeemed,
      pointsEarned: r.pointsEarned,
      customerLoyaltyPoints: r.customerLoyaltyPoints,
    );
  }

  /// Builds a [ReceiptViewModel] straight from the in-progress cart, used by
  /// [ReceiptPreviewScreen] for the immediate post-sale preview/print,
  /// before the backend receipt has necessarily been fetched.
  factory ReceiptViewModel.fromCart({
    required AppLanguage language,
    required AppLocalizations l10n,
    required double total,
    double subtotal = 0,
    double discountAmount = 0,
    double taxAmount = 0,
    double deliveryCharge = 0,
    double otherCharge = 0,
    required List<CartItem> items,
    required double paidAmount,
    double changeAmount = 0,
    String? invoiceNumber,
    String cashierName = '',
    String? businessName,
    String? businessAddress,
    String? businessPhone,
    String? businessTaxIdLine,
    String? website,
    String? currency,
    String? footer,
    String? saleDate,
    String? saleTime,
    String? tableNumber,
    String? qrImageData,
    double? exchangeRateKhr,
    double? localKhrUsdRate,
    String? paymentMethodLabel,
    bool isBill = false,
    bool showUnpaidNotice = true,
    bool isDineIn = false,
    bool isTicketSlip = false,
    OrderMode? orderMode,
    String? redeemedRewardName,
    int pointsRedeemed = 0,
    int pointsEarned = 0,
    int? customerLoyaltyPoints,
  }) {
    final computedSubtotal =
        subtotal > 0 ? subtotal : items.fold(0.0, (s, i) => s + i.lineTotal);
    return ReceiptViewModel(
      language: language,
      businessName: businessName ?? l10n.appName,
      address: businessAddress,
      phone: businessPhone,
      taxIdLine: nonBlankLine(businessTaxIdLine),
      website: website,
      invoiceNumber: invoiceNumber ?? 'N/A',
      isBill: isBill,
      showUnpaidNotice: showUnpaidNotice,
      isDineIn: isDineIn,
      isTicketSlip: isTicketSlip,
      orderMode: orderMode,
      redeemedRewardName: redeemedRewardName,
      pointsRedeemed: pointsRedeemed,
      pointsEarned: pointsEarned,
      customerLoyaltyPoints: customerLoyaltyPoints,
      date: saleDate ?? '',
      time: saleTime ?? '',
      cashierName: cashierName.isNotEmpty ? cashierName : null,
      tableNumber: tableNumber,
      lines: items
          .map((item) => ReceiptLineViewModel(
                name: item.product.localizedName(language),
                qty: item.qty.toDouble(),
                unitPrice: item.product.price,
                lineTotal: item.lineTotal,
                basePrice: item.product.price,
                modifierAmount: item.modifierPriceDelta,
                modifierSummary: item.modifierSummaryText.isEmpty
                    ? null
                    : item.modifierSummaryText,
                note: item.note,
                roundId: item.roundId,
              ))
          .toList(),
      subtotal: computedSubtotal,
      discountAmount: discountAmount,
      taxAmount: taxAmount,
      deliveryCharge: deliveryCharge,
      otherCharge: otherCharge,
      total: total,
      paidAmount: paidAmount,
      changeAmount: changeAmount,
      currencyCode: currency,
      exchangeRateKhr: exchangeRateKhr,
      localKhrUsdRate: localKhrUsdRate,
      qrImageData: qrImageData,
      footer:
          (footer != null && footer.isNotEmpty) ? footer : l10n.receiptThankYou,
      paymentMethodLabel: paymentMethodLabel,
      labels: ReceiptLabels.fromL10n(l10n),
    );
  }

  /// Builds a [ReceiptViewModel] from a table dining session's combined
  /// open bill — every billable item from every order (Sale) in the
  /// session, already aggregated server-side (see
  /// `DiningSessionDtos.OpenBill`/`BillReceiptResponse`/
  /// `CreditReceiptResponse`, all of which carry this same [items] shape).
  ///
  /// Used for both: a pre-payment "Bill Before Payment" preview of a table
  /// session (pass the session's own `openBill.items`, `isBill: true`,
  /// `paidAmount: 0`), and the final receipt after a session-level payment
  /// or credit conversion (pass the settlement response's own `items`,
  /// which is the authoritative combined document — never re-derived from
  /// only the first Sale, and never requiring a follow-up
  /// `GET /sales/{id}/receipt` fetch, since there is no longer one single
  /// Sale this payment was "for").
  ///
  /// Reuses [ReceiptLineViewModel] exactly like [fromCart]/
  /// [fromReceiptResponse] do — every renderer (on-screen preview, PDF,
  /// ESC/POS, Khmer bitmap, black-only ink) is unaffected by which factory
  /// built the view model.
  factory ReceiptViewModel.fromSessionBill({
    required AppLanguage language,
    required AppLocalizations l10n,
    required List<DiningSessionBillItem> items,

    /// This bill's items grouped by underlying order — see
    /// [ReceiptTicketGroup]. Ignored when [tableSections] is given (a
    /// multi-table bill nests ticket groups under each table instead).
    List<BillTicketSummary>? tickets,

    /// Set only for a combined MULTI-table bill — each table's own tickets,
    /// kept distinct under its own heading. Takes precedence over [tickets]
    /// when non-null.
    List<TableBillSection>? tableSections,
    required double subtotal,
    double taxAmount = 0,
    required double total,
    double paidAmount = 0,
    double changeAmount = 0,
    String? invoiceNumber,
    String cashierName = '',
    String? businessName,
    String? businessAddress,
    String? businessPhone,
    String? businessTaxIdLine,
    String? website,
    String? currency,
    String? saleDate,
    String? saleTime,
    String? tableNumber,
    double? exchangeRateKhr,
    double? localKhrUsdRate,
    String? paymentMethodLabel,
    bool isBill = false,
    bool isDineIn = false,
    OrderMode? orderMode,
    // ── Customer loyalty (see SaleService#applyRewardAcrossBill,
    // DiningSessionDtos.BillReceiptResponse/CombinedBillReceiptResponse) —
    // all default to "nothing redeemed/earned" so a bill with no customer
    // attached (still the common case) renders exactly as before this
    // existed. ──
    double discountAmount = 0,
    String? redeemedRewardName,
    int pointsRedeemed = 0,
    int pointsEarned = 0,
    int? customerLoyaltyPoints,
    String? customerName,

    /// Renders the compact pre-payment ticket slip instead of the full bill —
    /// see [isTicketSlip]. Used for one ticket's picking slip out of a table
    /// session, where only the table, ticket number, order status and
    /// item/qtys belong.
    bool isTicketSlip = false,
  }) {
    // A priced multi-table bill (every case except the kitchen ticket slip)
    // merges identical items across tables and drops the per-table/per-ticket
    // breakdown entirely — see [combinedTableNumbers] and [_mergeTableItems].
    // The ticket slip keeps the full table/ticket breakdown: it has no prices
    // to merge away and the kitchen still needs to know which table ordered
    // what.
    final isPricedMultiTable =
        tableSections != null && tableSections.isNotEmpty && !isTicketSlip;

    return ReceiptViewModel(
      language: language,
      businessName: businessName ?? l10n.appName,
      address: businessAddress,
      phone: businessPhone,
      taxIdLine: nonBlankLine(businessTaxIdLine),
      website: website,
      invoiceNumber: invoiceNumber ?? 'N/A',
      discountAmount: discountAmount,
      redeemedRewardName: redeemedRewardName,
      pointsRedeemed: pointsRedeemed,
      pointsEarned: pointsEarned,
      customerLoyaltyPoints: customerLoyaltyPoints,
      customerName: customerName,
      isBill: isBill,
      isDineIn: isDineIn,
      isTicketSlip: isTicketSlip,
      orderMode: orderMode,
      date: saleDate ?? '',
      time: saleTime ?? '',
      cashierName: cashierName.isNotEmpty ? cashierName : null,
      tableNumber: tableNumber,
      combinedTableNumbers: isPricedMultiTable
          ? {
              for (final section in tableSections)
                if (section.tableNumber != null &&
                    section.tableNumber!.isNotEmpty)
                  section.tableNumber!,
            }.toList()
          : null,
      lines: isPricedMultiTable
          ? _mergeTableItems(tableSections.expand((s) => s.items))
          : items.map(_sessionBillLine).toList(),
      ticketGroups:
          tableSections == null && tickets != null && tickets.isNotEmpty
              ? tickets.map(_sessionBillTicketGroup).toList()
              : null,
      tableGroups: tableSections != null &&
              tableSections.isNotEmpty &&
              isTicketSlip
          ? tableSections
              .map((section) => ReceiptTableGroup(
                    tableNumber: section.tableNumber,
                    tickets:
                        section.tickets.map(_sessionBillTicketGroup).toList(),
                  ))
              .toList()
          : null,
      subtotal: subtotal,
      taxAmount: taxAmount,
      total: total,
      paidAmount: paidAmount,
      changeAmount: changeAmount,
      currencyCode: currency,
      exchangeRateKhr: exchangeRateKhr,
      localKhrUsdRate: localKhrUsdRate,
      footer: l10n.receiptThankYou,
      paymentMethodLabel: paymentMethodLabel,
      labels: ReceiptLabels.fromL10n(l10n),
    );
  }
}

/// Shared by [ReceiptViewModel.fromSessionBill] for both the flat [lines]
/// list and every [ReceiptTicketGroup]'s own lines, so a line built once
/// for the flat fallback and once for its ticket group can never drift.
ReceiptLineViewModel _sessionBillLine(DiningSessionBillItem item) =>
    ReceiptLineViewModel(
      // Only the English name is available here — the backend's
      // combined-bill DTO (`DiningSessionDtos.BillItem`) carries
      // `productNameEn` only, unlike a single Sale's receipt line, which
      // resolves the active UI language. Not something this read model
      // can fix without a backend change.
      name: item.productNameEn ?? '',
      qty: item.quantity,
      unitPrice: item.unitPrice,
      lineTotal: item.lineTotal,
      modifierSummary: item.modifierSummary,
      note: item.note,
    );

/// Merges a priced multi-table bill's [items] (every table's own items,
/// already concatenated) into one flat, order-preserving list — two items
/// combine into a single line with their quantities and totals summed when
/// they are otherwise indistinguishable on paper: same product, same unit
/// price, same modifiers, same note. An item with no [DiningSessionBillItem
/// .productId] (the backend omits it in some older rows) never merges with
/// anything else, not even another productId-less item — name alone isn't a
/// reliable match key, since two differently-priced items can share a
/// display name.
///
/// This is what lets "Table B1: Fried Rice x1" and "Table B2: Fried Rice x1"
/// print as one "Fried Rice x2" line instead of two separate ones once the
/// per-table breakdown is gone — see [ReceiptViewModel.combinedTableNumbers].
List<ReceiptLineViewModel> _mergeTableItems(
    Iterable<DiningSessionBillItem> items) {
  final merged = <Object, ReceiptLineViewModel>{};
  var unkeyedIndex = 0;
  for (final item in items) {
    final line = _sessionBillLine(item);
    final key = item.productId == null
        ? unkeyedIndex++
        : (item.productId, line.unitPrice, line.modifierSummary, line.note);
    final existing = merged[key];
    merged[key] = existing == null
        ? line
        : ReceiptLineViewModel(
            name: existing.name,
            qty: existing.qty + line.qty,
            unitPrice: existing.unitPrice,
            lineTotal: existing.lineTotal + line.lineTotal,
            basePrice: existing.basePrice,
            modifierAmount: existing.modifierAmount,
            modifierSummary: existing.modifierSummary,
            note: existing.note,
            roundId: existing.roundId,
          );
  }
  return merged.values.toList();
}

/// Strips the "TKT-" prefix `BillTicketSummary.saleNumber` always carries
/// (it's the backend's raw order-numbering scheme) before it goes on the
/// per-ticket banner — the banner already sits directly above that ticket's
/// own lines, so the number alone (e.g. "2026-00022") identifies it without
/// repeating a prefix that reads as a stray word on the printed/previewed
/// bill. Left untouched when it doesn't start with "TKT" (future-proof
/// against the backend ever using a different scheme here).
String? _ticketBannerNumber(String? saleNumber) =>
    saleNumber?.replaceFirst(RegExp(r'^TKT-?', caseSensitive: false), '');

ReceiptTicketGroup _sessionBillTicketGroup(BillTicketSummary ticket) =>
    ReceiptTicketGroup(
      ticketNumber: _ticketBannerNumber(ticket.saleNumber),
      lines: ticket.items.map(_sessionBillLine).toList(),
      subtotal: ticket.subtotal,
      discountAmount: ticket.discountAmount,
      total: ticket.grandTotal,
    );
