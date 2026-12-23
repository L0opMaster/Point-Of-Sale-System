import '../../../core/providers/terminal_store_guard_provider.dart';
import '../../../core/widgets/terminal_store_banner.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pos_core_commons/pos_core_commons.dart';
import '../services/sale_approvals.dart';
import '../../../core/utils/api_error_text.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/services/approval_coordinator.dart';
import '../../../core/config/currency_utils.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/company_provider.dart';
import '../../../core/providers/connectivity_provider.dart';
import '../../../core/providers/currency_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/storage/offline_database.dart';
import '../../../core/sync/outbox_sync_worker.dart';
import '../../../core/services/store_scoped_reads.dart';
import '../../../core/services/terminal_id_service.dart';
import '../providers/product_provider.dart';
import '../providers/receipt_provider.dart';
import '../providers/shift_provider.dart';
import '../services/offline_checkout_service.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/providers/khr_usd_exchange_rate_provider.dart';
import '../../../core/services/printing/print_typography.dart';
import '../../../core/utils/bilingual.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/pos_access.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../../core/widgets/hover_builder.dart';
import '../../../core/widgets/hover_button_styles.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../services/sale_service.dart';
import '../services/settings_service.dart';
import '../services/print_service.dart';
import '../services/printing/cash_drawer_service.dart';
import '../providers/cart_provider.dart';
import '../providers/dining_session_provider.dart';
import '../services/dining_session_service.dart';
import '../providers/held_ticket_provider.dart';
import '../providers/table_selection_provider.dart';
import '../providers/waiting_ticket_provider.dart' as waiting;
import '../models/cart_models.dart';
import '../models/dining_session_models.dart';
import '../models/loyalty_models.dart';
import '../models/receipt_models.dart';
import '../services/printing/receipt_view_model.dart';
import '../utils/auto_print_runner.dart';
import '../utils/credit_status.dart';
import '../widgets/receipt_preview_screen.dart';
import '../widgets/customer_picker_dialog.dart';
import '../widgets/reward_picker_dialog.dart';
import '../providers/customer_display_provider.dart';
import '../providers/customer_provider.dart';
import 'package:frontend_flutter_pos/core/utils/quantity_format.dart';
import '../../../core/navigation/register_navigation.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/widgets/dialog_header.dart';

// ═══════════════════════════════════════════════════════════════════
// Enums
// ═══════════════════════════════════════════════════════════════════
enum PaymentState { idle, splitting, completed, failed }

/// Where the post-payment auto-print attempt is. Anything but [idle] blocks
/// leaving the completed screen (its Print Receipt needs this screen mounted);
/// only [printing] shows "Printing…", so a sale with auto-print off doesn't
/// flash it.
enum _AutoPrintPhase { idle, checking, printing }

enum PaymentMethod {
  cash,
  card,
  aba,
  khqr,
  bankTransfer,
  wing,
  acleda,
  trueMoney,
  check,
  other
}

extension PaymentMethodX on PaymentMethod {
  String label(AppLocalizations l10n) {
    switch (this) {
      case PaymentMethod.cash:
        return l10n.cartCash;
      case PaymentMethod.card:
        return l10n.cartCard;
      case PaymentMethod.aba:
        return l10n.paymentScreenMethodAba;
      case PaymentMethod.khqr:
        return l10n.cartKhqr;
      case PaymentMethod.bankTransfer:
        return l10n.paymentScreenMethodBankTransfer;
      case PaymentMethod.wing:
        return l10n.paymentScreenMethodWing;
      case PaymentMethod.acleda:
        return l10n.paymentScreenMethodAcleda;
      case PaymentMethod.trueMoney:
        return 'TrueMoney';
      case PaymentMethod.check:
        return l10n.paymentScreenMethodCheck;
      case PaymentMethod.other:
        return l10n.paymentScreenMethodOther;
    }
  }

  String get code {
    switch (this) {
      case PaymentMethod.cash:
        return 'CASH';
      case PaymentMethod.card:
        return 'CARD';
      case PaymentMethod.aba:
        return 'ABA';
      case PaymentMethod.khqr:
        return 'KHQR';
      case PaymentMethod.bankTransfer:
        return 'BANK_TRANSFER';
      case PaymentMethod.wing:
        return 'WING';
      case PaymentMethod.acleda:
        return 'ACLEDA';
      case PaymentMethod.trueMoney:
        return 'TRUE_MONEY';
      case PaymentMethod.check:
        return 'CHECK';
      case PaymentMethod.other:
        return 'OTHER';
    }
  }

  IconData get icon {
    switch (this) {
      case PaymentMethod.cash:
        return Icons.money;
      case PaymentMethod.card:
        return Icons.credit_card;
      case PaymentMethod.aba:
        return Icons.phone_android;
      case PaymentMethod.khqr:
        return Icons.qr_code;
      case PaymentMethod.bankTransfer:
        return Icons.account_balance;
      case PaymentMethod.wing:
        return Icons.phone_iphone;
      case PaymentMethod.acleda:
        return Icons.account_balance;
      case PaymentMethod.trueMoney:
        return Icons.account_balance_wallet;
      case PaymentMethod.check:
        return Icons.receipt;
      case PaymentMethod.other:
        return Icons.payment;
    }
  }

  Color get color {
    switch (this) {
      case PaymentMethod.cash:
        return const Color(0xFF4CAF50);
      case PaymentMethod.card:
        return const Color(0xFF2196F3);
      case PaymentMethod.aba:
        return const Color(0xFFE91E63);
      case PaymentMethod.khqr:
        return const Color(0xFF9C27B0);
      case PaymentMethod.bankTransfer:
        return const Color(0xFF607D8B);
      case PaymentMethod.wing:
        return const Color(0xFFFF5722);
      case PaymentMethod.acleda:
        return const Color(0xFF795548);
      case PaymentMethod.trueMoney:
        return const Color(0xFFE65100);
      case PaymentMethod.check:
        return const Color(0xFFFF9800);
      case PaymentMethod.other:
        return const Color(0xFF9E9E9E);
    }
  }

  static PaymentMethod fromCode(String code) {
    switch (code.toUpperCase()) {
      case 'CASH':
        return PaymentMethod.cash;
      case 'CARD':
        return PaymentMethod.card;
      case 'ABA':
        return PaymentMethod.aba;
      case 'KHQR':
        return PaymentMethod.khqr;
      case 'BANK_TRANSFER':
        return PaymentMethod.bankTransfer;
      case 'WING':
        return PaymentMethod.wing;
      case 'ACLEDA':
        return PaymentMethod.acleda;
      case 'TRUE_MONEY':
      case 'TRUEMONEY':
        return PaymentMethod.trueMoney;
      case 'CHECK':
        return PaymentMethod.check;
      default:
        return PaymentMethod.other;
    }
  }
}

enum SplitStatus { pending, authorizing, authorized, failed }

/// A single split row in the payment workflow.
class SplitRow {
  int id;
  PaymentMethod method;
  double amount;
  SplitStatus status;

  SplitRow({
    required this.id,
    this.method = PaymentMethod.cash,
    this.amount = 0,
    this.status = SplitStatus.pending,
  });
}

/// Amount to actually send to the backend for one authorized payment split.
///
/// [split.amount] is the amount APPLIED to the sale — for cash it's
/// capped at the total (see `_chargeCash`) so it never overshoots on
/// screen. For a cash split, [cashReceived] is what the customer actually
/// tendered; when that's more than what was applied, this sends the
/// tendered amount instead, so the backend's own
/// `appliedAmount = min(requestTotal, remaining)` /
/// `changeAmount = requestTotal - appliedAmount` (see `SaleService.pay`)
/// computes the customer's real change — sending the pre-capped amount
/// made the backend see exactly the total every time, so change was
/// always recorded as zero regardless of what was handed over.
Map<String, dynamic> paymentRequestEntry(SplitRow split, double? cashReceived) {
  final tendered = split.method == PaymentMethod.cash ? cashReceived : null;
  final amount =
      (tendered != null && tendered > split.amount) ? tendered : split.amount;
  return {'method': split.method.code, 'amount': amount};
}

// ═══════════════════════════════════════════════════════════════════
// Screen
// ═══════════════════════════════════════════════════════════════════
class PaymentScreen extends ConsumerStatefulWidget {
  final double total;
  final List<Map<String, dynamic>>? saleLines;
  final int? customerId;
  final int? tableId;
  final int waitingNumber;

  /// Backend id of the held ticket this cart was resumed from, if any —
  /// once payment succeeds, that ticket is released (see
  /// `_submitSaleToBackend`) so it doesn't linger as a phantom
  /// in-progress entry that can never be resumed again. Always null
  /// alongside [sessionId] — a session settlement never goes through the
  /// per-Sale held-ticket release path (see [sessionId]'s doc comment).
  final int? heldTicketId;

  /// When set, this screen settles a table's whole open dining-session bill
  /// instead of a single Sale: [_submitSaleToBackend]/[_submitCreditSale]
  /// route to [DiningSessionsNotifier.payOpenBill]/`.creditOpenBill`
  /// (`POST /api/pos/dining-sessions/{id}/pay|credit`) rather than the
  /// normal create-Sale -> pay/credit -> release-held-ticket flow — see
  /// `dining_session_ticket_card.dart`, the only place that sets this.
  /// [total]/[customerId] still mean the same thing (the session's combined
  /// `openBill.grandTotal`, and the customer to credit the whole bill to),
  /// so every existing cash/split/credit UI on this screen is reused
  /// unchanged; only the backend submission and completed-screen receipt
  /// differ. [waitingNumber]/[heldTicketId] are not meaningful for a
  /// session (there is no single local cart/ticket this settles) and are
  /// ignored — see the `sessionId != null` guards around their usage below.
  final int? sessionId;

  /// When set (instead of [sessionId]), this screen settles SEVERAL tables'
  /// open dining-session bills together as one combined payment —
  /// [_submitSaleToBackend] routes to
  /// [DiningSessionsNotifier.payCombined] (`POST
  /// /api/pos/dining-sessions/pay-combined`) rather than the single-session
  /// [DiningSessionsNotifier.payOpenBill]. Always at least two ids; never
  /// set alongside [sessionId] (single vs. combined are mutually
  /// exclusive — see `open_ticket_page.dart`'s combine-mode picker, the
  /// only place that sets this). There is no combined-credit backend
  /// endpoint, so the "Pay Later" action is hidden whenever this is set —
  /// every other session-mode UI path ([_isSessionMode]) is otherwise
  /// shared unchanged with the single-session case.
  final List<int>? sessionIds;

  /// The combined bill's actual line items, for the on-screen Cart panel —
  /// session/combined-session mode has no live local cart (a table's whole
  /// session, potentially several separate Sales, is what's being settled,
  /// not whatever happens to be in `cartProvider`), so without this the
  /// panel fell back to `ref.watch(cartProvider)` and showed "Cart is
  /// empty" even though [total] was correctly the bill's real total. Always
  /// set alongside [sessionId]/[sessionIds] — see
  /// `dining_session_ticket_card.dart`, the only place that sets any of
  /// these three together. Purely a display concern: what's actually
  /// charged still comes from [total] and the backend's own session-bill
  /// lookup, never from this list.
  final List<DiningSessionBillItem>? sessionItems;

  /// The combined bill's pre-tax subtotal — same "no live local cart"
  /// problem [sessionItems] fixed for the item list, but for the
  /// subtotal/loyalty totals row instead: without this, that row fell back
  /// to `ref.watch(cartProvider).total`, which for a session settlement is
  /// whatever's left in the unrelated walk-in cart (often 0, or a stale
  /// value from an earlier unrelated sale) — so a PERCENT reward's redeem
  /// preview came out wrong (0% of 0) even though [total] itself was
  /// already correct. Always set alongside [sessionId]/[sessionIds].
  final double? sessionSubtotal;

  /// True when [customerId] was chosen deliberately BEFORE this screen opened
  /// and must not be changed here — a table's "Credit" button picks who owes
  /// the bill first (`DiningSessionTicketCard._openSessionCredit`), so the
  /// customer button that a plain "Pay Bill" offers is hidden. Defaults to
  /// false, which is Pay Bill: the customer is only the first ticket's, and
  /// the cashier may replace it.
  final bool customerLocked;

  const PaymentScreen({
    super.key,
    required this.total,
    this.saleLines,
    this.customerId,
    this.tableId,
    this.waitingNumber = 0,
    this.heldTicketId,
    this.sessionId,
    this.sessionIds,
    this.sessionItems,
    this.sessionSubtotal,
    this.customerLocked = false,
  });

  @override
  ConsumerState<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends ConsumerState<PaymentScreen> {
  PaymentState _paymentState = PaymentState.idle;
  PaymentMethod _selectedMethod = PaymentMethod.cash;

  /// The actual amount due right now — starts as [PaymentScreen.total] (the
  /// cart's total at the moment this screen was opened) but redeeming or
  /// clearing a reward via [_buildLoyaltySection] happens ON this screen,
  /// after that snapshot was taken, so it's adjusted in place rather than
  /// re-read from `widget.total` everywhere (which would otherwise stay
  /// frozen at its pre-redemption value for the rest of checkout — split
  /// amounts, quick-cash buttons, and the Total Due figure itself would all
  /// silently ignore a reward applied here).
  late double _displayTotal;

  List<SplitRow> _splits = [];
  int _splitCount = 1;
  int _processingIndex = -1;

  final _emailCtl = TextEditingController();
  bool _sendingEmail = false;
  String? _failureMessage;
  // Owned here (not local to _showCreditSaleDialog) so it's disposed at the
  // normal State lifecycle point — see credit_repayment_dialog.dart's
  // _CreditRepaymentDialogState doc comment for why a dialog-local
  // controller disposed via `showDialog(...).whenComplete(...)` races the
  // dialog's own closing animation and throws "used after being disposed".
  final _creditNotesCtl = TextEditingController();

  // Holds the completed sale response from backend
  SaleResponse? _completedSale;
  SaleResponse? _pendingServerSale;
  ReceiptResponse? _completedReceipt;
  bool _requireShiftForSales = false;

  /// Set only for a session-level payment/credit (`widget.sessionId !=
  /// null`) — the combined bill's line items/subtotal/tax from the
  /// settlement response, used to build the printed receipt (see the Print
  /// button and [_autoPrintSessionIfEnabled] below) without ever fetching
  /// `GET /sales/{id}/receipt` for a single Sale, since a session
  /// settlement has no single Sale to fetch that for.
  List<DiningSessionBillItem>? _completedSessionItems;
  double _completedSessionSubtotal = 0;
  double _completedSessionTaxAmount = 0;

  /// The single table this session settlement was for — set from
  /// `SessionBillReceipt`/`SessionCreditReceipt.tableNumber`. Null for a
  /// combined multi-table settlement, which shows each table's own heading
  /// via [_completedTableSections] (`ReceiptViewModel.tableGroups`) instead
  /// of a single top-of-receipt "Table" row.
  String? _completedSessionTableNumber;

  /// Customer loyalty on a session-level bill payment — see
  /// SessionBillReceipt/CombinedBillReceipt (backend LoyaltyService,
  /// applied bill-wide by SaleService#applyRewardAcrossBill). Zero/null
  /// for the common case (no customer attached to this table's bill).
  double _completedSessionDiscountAmount = 0;
  String? _completedSessionRedeemedRewardName;
  int _completedSessionPointsRedeemed = 0;
  int _completedSessionPointsEarned = 0;
  int? _completedSessionCustomerLoyaltyPoints;
  String? _completedSessionCustomerName;

  /// [_completedSessionItems] grouped by underlying ticket — set for a
  /// single-table settlement (session pay/credit). Null for a combined
  /// multi-table settlement, which sets [_completedTableSections] instead.
  /// See `ReceiptViewModel.ticketGroups`/`.tableGroups`.
  List<BillTicketSummary>? _completedTickets;

  /// Set only for a combined multi-table settlement — each table's own
  /// tickets, kept distinct. Takes precedence over [_completedTickets] when
  /// building the receipt.
  List<TableBillSection>? _completedTableSections;

  /// True only while the Print button is waiting on [_ensureCompletedReceipt]
  /// — normally near-instant since the background fetch usually already
  /// finished by the time the cashier taps Print.
  bool _preparingPrint = false;
  _AutoPrintPhase _autoPrintPhase = _AutoPrintPhase.idle;
  bool get _autoPrintBusy => _autoPrintPhase != _AutoPrintPhase.idle;
  List<CartItem> _savedSaleItems = [];
  bool _isSubmitting = false;
  String _currency = 'KHR';

  /// How the just-completed sale was served, captured at submit time so the
  /// post-payment receipt can print its "Order Type" row even if the
  /// `GET /sales/{id}/receipt` fetch that normally carries `orderMode`
  /// hasn't succeeded yet — by then the cart has already been cleared, so
  /// reading it back from `cartProvider` would report the default.
  OrderMode? _completedOrderMode;
  bool _completedUsedCash = false;

  bool get _hasCashPayment => _splits.any(
        (s) =>
            s.status == SplitStatus.authorized &&
            s.method == PaymentMethod.cash,
      );

  /// The reward redeemed against a session/combined bill, tracked locally
  /// rather than on `cartProvider` — session mode has no live local cart
  /// (see [PaymentScreen.sessionItems]'s doc comment), so piggybacking on
  /// the shared cart's `redeemedRewardId` would both show a stale
  /// redemption left over from an unrelated walk-in sale and never get
  /// cleared between session payments. Null outside session mode.
  Reward? _sessionRedeemedReward;
  double _sessionLoyaltyAmount = 0;

  /// A session/combined bill's tax and its discount (the tickets' own
  /// discounts, not the reward) — session mode has no cart to price them from,
  /// so they come from the backend's bill preview ([_refreshSessionBill]).
  double _sessionTaxAmount = 0;
  double _sessionDiscountAmount = 0;

  /// The customer picked with the customer button on a single table's Pay
  /// Bill (see [_canPickCustomer]). It replaces [PaymentScreen.customerId] —
  /// the first customer found on the table's tickets — for everything on this
  /// screen (loyalty, Pay Later, the payment itself), and once the payment
  /// succeeds the backend re-attaches it to EVERY ticket of the bill, so it
  /// overrides whichever customers those tickets had. Null until the cashier
  /// picks one; leaving it null keeps the tickets' customers exactly as they
  /// were before this button existed.
  int? _pickedCustomerId;

  /// The customer this payment is for: the one picked on this screen, else
  /// whoever the caller passed in ([PaymentScreen.customerId]).
  int? get _effectiveCustomerId => _pickedCustomerId ?? widget.customerId;

  /// Only a single table's Pay Bill offers the customer button. A combined
  /// multi-table payment settles who is paying before it opens this screen
  /// (`combined_bill_customer_screen.dart`), a walk-in sale picks its
  /// customer on the cart (`cart_panel.dart`), and a table's Credit already
  /// chose who owes the bill before opening this screen
  /// ([PaymentScreen.customerLocked]).
  bool get _canPickCustomer =>
      (ref.read(currentUserProvider)?.hasModule(ModuleKeys.customersLoyalty) ?? true) &&
      widget.sessionId != null &&
      widget.sessionIds == null &&
      !widget.customerLocked;

  // Cash tendered by the customer for a full-amount cash payment, converted
  // into the store's currency (`_currency`). `_displayTotal` already
  // reflects discounts and modifier price deltas (see CartState.finalTotal
  // / CartItem.unitPrice), so change is simply tendered - total.
  double? _cashReceived;

  // The currency the customer is actually handing over (e.g. they're
  // paying in Riel even though prices are quoted in USD) and the raw
  // number they/the cashier entered in that currency, before conversion.
  String _tenderCurrency = 'KHR';
  double? _cashReceivedRaw;
  final _cashReceivedCtl = TextEditingController();

  // Exchange rates for the currencies a customer can pay cash in, each
  // expressed as "units of that currency per 1 USD". Seeded with the
  // standard USD/KHR pairing so the screen works before the backend
  // value loads; refreshed from Settings in initState.
  Map<String, TenderCurrency> _rates = const {
    'USD': TenderCurrency(code: 'USD', symbol: r'$', ratePerUsd: 1),
    'KHR': TenderCurrency(code: 'KHR', symbol: '៛', ratePerUsd: 4100),
  };

  double _convert(double amount, String fromCode, String toCode) {
    final fromRate = _rates[fromCode]?.ratePerUsd ?? 1;
    final toRate = _rates[toCode]?.ratePerUsd ?? 1;
    return amount / fromRate * toRate;
  }

  /// Renders [amountInStoreCurrency] (already in `_currency`) as both a
  /// dollar and a riel figure stacked, since change is handed back in
  /// whichever bills the drawer has regardless of what the customer paid
  /// with. Whichever of the two isn't the store's own currency is a
  /// converted ("≈") figure; falls back to a single line if USD/KHR
  /// aren't both configured as active currencies.
  Widget _dualCurrencyAmount(
    double amountInStoreCurrency, {
    required Color color,
    double primaryFontSize = 18,
    double secondaryFontSize = 13,
  }) {
    if (!(_rates.containsKey('USD') && _rates.containsKey('KHR'))) {
      return Text(
        formatAmount(amountInStoreCurrency, _currency),
        style: TextStyle(
            fontSize: primaryFontSize,
            fontWeight: FontWeight.w800,
            color: color),
      );
    }
    final usd = _currency == 'USD'
        ? amountInStoreCurrency
        : _convert(amountInStoreCurrency, _currency, 'USD');
    final khr = _currency == 'KHR'
        ? amountInStoreCurrency
        : _convert(amountInStoreCurrency, _currency, 'KHR');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${_currency == 'USD' ? '' : '≈ '}${formatAmount(usd, 'USD')}',
          style: TextStyle(
              fontSize: primaryFontSize,
              fontWeight: FontWeight.w800,
              color: color),
        ),
        Text(
          '${_currency == 'KHR' ? '' : '≈ '}${formatAmount(khr, 'KHR')}',
          style: TextStyle(
              fontSize: secondaryFontSize,
              fontWeight: FontWeight.w700,
              color: color),
        ),
      ],
    );
  }

  // Stable idempotency key for this checkout. Generated once so that a retry
  // after a timeout/network error reuses the same key; the backend dedupes on
  // `clientRef` (SaleService.findByClientRef) and returns the existing sale
  // instead of creating a duplicate.
  final String _clientRef = const Uuid().v4();

  /// Get the order mode string from the current cart state.
  String _getOrderModeFromCart() {
    try {
      final mode = ref.read(cartProvider).orderMode;
      switch (mode) {
        case OrderMode.dineIn:
          return 'DINE_IN';
        case OrderMode.takeaway:
          return 'TAKEAWAY';
        case OrderMode.delivery:
          return 'DELIVERY';
      }
    } catch (_) {}
    return 'DINE_IN';
  }

  /// Quick-cash presets, sized to the currently selected tender currency
  /// (small dollar bills vs. the riel note denominations in circulation).
  List<double> _quickCashAmounts() {
    if (_tenderCurrency == 'KHR') {
      return [1000, 5000, 10000, 20000, 50000, 100000];
    }
    return [1, 5, 10, 20, 50, 100];
  }

  /// Switch which currency the customer is handing over cash in. Clears
  /// any amount already entered rather than reinterpreting those digits
  /// in the new currency, since that would silently change the value.
  void _setTenderCurrency(String code) {
    if (code == _tenderCurrency) return;
    setState(() {
      _tenderCurrency = code;
      _cashReceivedRaw = null;
      _cashReceived = null;
      _cashReceivedCtl.clear();
    });
  }

  /// Parse the raw amount typed in the tender currency and convert it into
  /// the store's currency, which is what the change math is done in.
  void _onCashReceivedChanged(String text) {
    final raw = double.tryParse(text);
    setState(() {
      _cashReceivedRaw = raw;
      _cashReceived =
          raw == null ? null : _convert(raw, _tenderCurrency, _currency);
    });
  }

  /// True for either a single-session or a combined-session settlement —
  /// every UI branch that only cares "is this a session settlement, not a
  /// walk-in Sale" (receipt/print source, waiting-number badge, credit
  /// eligibility) should check this rather than [PaymentScreen.sessionId]
  /// alone, so combined payments reuse that UI unchanged. Submission itself
  /// still branches on which specific field is set — see
  /// [_submitSessionPayment].
  bool get _isSessionMode =>
      widget.sessionId != null || widget.sessionIds != null;

  double get _totalPaid => _splits
      .where((s) => s.status == SplitStatus.authorized)
      .fold(0.0, (sum, s) => sum + s.amount);

  double get _nonCashSplitTotal => _splits
      .where((s) =>
          s.status == SplitStatus.authorized && s.method != PaymentMethod.cash)
      .fold(0.0, (sum, s) => sum + s.amount);

  bool get _hasNonCashOverpayment =>
      _displayTotal > 0.005 && _nonCashSplitTotal > _displayTotal + 0.005;

  bool get _allPaid =>
      _splits.isNotEmpty &&
      _splits.every((s) => s.status == SplitStatus.authorized) &&
      !_hasNonCashOverpayment &&
      (_displayTotal <= 0.005 || _totalPaid >= _displayTotal - 0.005);

  /// Active payment methods configured in Settings (falling back to all enum
  /// values while loading or if empty).
  List<PaymentMethod> _activePaymentMethods({PaymentMethod? ensureIncluded}) {
    final dtos = ref.watch(paymentMethodsProvider).valueOrNull;
    final List<PaymentMethod> result = <PaymentMethod>[];
    if (dtos != null && dtos.isNotEmpty) {
      for (final dto in dtos) {
        if (!dto.active) continue;
        final mapped = PaymentMethodX.fromCode(dto.code);
        if (!result.contains(mapped)) {
          result.add(mapped);
        }
      }
    }
    if (result.isEmpty) {
      result.addAll(PaymentMethod.values);
    }
    if (ensureIncluded != null && !result.contains(ensureIncluded)) {
      result.add(ensureIncluded);
    }
    return result;
  }

  /// Change owed back to the customer: cash handed over minus the total
  /// (which already has discounts and modifier prices baked in). Zero
  /// while nothing has been tendered yet, or if the tender is short.
  double get _changeDue {
    final received = _cashReceived;
    if (received == null) return 0;
    final diff = received - _displayTotal;
    return diff > 0 ? diff : 0;
  }

  /// How much more cash is still owed after the tendered amount, or zero
  /// once enough (or more) has been handed over.
  double get _amountShort {
    final received = _cashReceived;
    if (received == null) return _displayTotal;
    final diff = _displayTotal - received;
    return diff > 0 ? diff : 0;
  }

  @override
  void initState() {
    super.initState();
    _displayTotal = widget.total;
    _resetSplits();
    // Read currency from settings
    try {
      final cur = readCurrency(ref);
      if (cur.isNotEmpty) _currency = cur;
    } catch (_) {}
    _tenderCurrency = _currency;

    // Refresh exchange rates from Settings (falls back to the seeded
    // USD/KHR default above if this fails or the app is offline).
    ref.read(tenderCurrenciesProvider.future).then((rates) {
      if (mounted && rates.isNotEmpty) setState(() => _rates = rates);
    }).catchError((_) {});

    _broadcastAmountDue();
    if (_isSessionMode) _refreshSessionBill();
    unawaited(_loadOfflinePolicy());
  }

  Future<void> _loadOfflinePolicy() async {
    try {
      final db = ref.read(offlineDatabaseProvider);
      final storeId =
          StoreScopedReads.currentStoreId ??
          ref.read(activeStoreIdProvider) ??
          int.tryParse(await db.getMetadata('last_bootstrap_store_id') ?? '');
      if (storeId == null || storeId <= 0) return;
      final cachedSettings = await db.getCachedSettings(storeId);
      final requireShift =
          cachedSettings?['requireShiftForSales'] as bool? ?? false;
      if (mounted && requireShift != _requireShiftForSales) {
        setState(() => _requireShiftForSales = requireShift);
      }
    } catch (_) {}
  }

  /// Session/combined mode has no local cart to price from, so the bill's
  /// discount and tax — and, with [reward], what redeeming it really saves —
  /// come from the backend. A reward comes off the price before tax, so it
  /// lowers the tax as well: taking the reward's raw value off the tax-inclusive
  /// total would ask the customer for more than the backend records.
  ///
  /// Silent when there is no preview (an offline/older backend): the screen
  /// keeps what it already shows and the payment itself is still validated by
  /// the backend.
  Future<void> _refreshSessionBill({Reward? reward}) async {
    final ids = widget.sessionIds ?? <int>[widget.sessionId!];
    BillPreview? preview;
    try {
      preview = await ref
          .read(diningSessionServiceProvider)
          .previewBill(ids, redeemedRewardId: reward?.id);
    } catch (_) {
      return;
    }
    if (!mounted || preview == null) return;
    // The reward was changed or cleared while this was in flight.
    if (_sessionRedeemedReward?.id != reward?.id) return;

    final BillPreview p = preview;
    final changed = (p.balanceDue - _displayTotal).abs() > 0.004;
    setState(() {
      _displayTotal = p.balanceDue;
      _sessionTaxAmount = p.taxAmount;
      _sessionDiscountAmount =
          (p.discountAmount - p.rewardAmount).clamp(0.0, double.infinity);
      if (reward != null) _sessionLoyaltyAmount = p.rewardAmount;
    });
    if (changed) {
      _resetSplits();
      _broadcastAmountDue();
    }
  }

  /// Tells the paired customer display the current amount due, including
  /// whatever reward is redeemed right now (if any) — called once from
  /// [initState] (covering a reward already applied before this screen
  /// opened) and again from [_buildLoyaltySection]'s apply/clear handlers,
  /// since `_displayTotal` changing there previously only ever updated
  /// this screen's own total, leaving the customer display frozen on
  /// whatever amount it was first shown, reward or no reward.
  void _broadcastAmountDue() {
    final String? rewardNameEn;
    final String? rewardNameKm;
    final double loyaltyAmount;
    if (_isSessionMode) {
      rewardNameEn = _sessionRedeemedReward?.nameEn;
      rewardNameKm = _sessionRedeemedReward?.nameKm;
      loyaltyAmount = _sessionLoyaltyAmount;
    } else {
      final cart = ref.read(cartProvider);
      rewardNameEn = cart.redeemedRewardNameEn;
      rewardNameKm = cart.redeemedRewardNameKm;
      loyaltyAmount = cart.loyalty;
    }
    ref.read(customerDisplayProvider.notifier).broadcastPaymentPending(
          _displayTotal,
          currencySymbol: currencySymbol(_currency),
          loyaltyAmount: loyaltyAmount,
          redeemedRewardNameEn: rewardNameEn,
          redeemedRewardNameKm: rewardNameKm,
        );
  }

  /// Mirrors the current split rows to the paired customer display.
  void _broadcastSplitUpdate() {
    ref.read(customerDisplayProvider.notifier).broadcastPaymentSplitUpdate(
          splits: _splits
              .where((s) => s.status == SplitStatus.authorized)
              .map((s) => <String, dynamic>{
                    'method': s.method.code,
                    'amount': s.amount,
                  })
              .toList(),
          remaining: _displayTotal - _totalPaid,
          currencySymbol: currencySymbol(_currency),
        );
  }

  @override
  void dispose() {
    _emailCtl.dispose();
    _cashReceivedCtl.dispose();
    _creditNotesCtl.dispose();
    super.dispose();
  }

  // ── Split arithmetic ──

  void _resetSplits() {
    _splitCount = 1;
    _selectedMethod = PaymentMethod.cash;
    _splits = [SplitRow(id: 0)];
    _rebalance();
    _paymentState = PaymentState.idle;
    _processingIndex = -1;
    setState(() {});
  }

  static const Set<String> _zeroDecimalSplitCurrencies = {'KHR', 'VND', 'JPY', 'KRW'};

  /// Distribute [_displayTotal] across all rows equally.
  /// Last row absorbs the smallest-unit remainder.
  void _rebalance() {
    if (_splits.isEmpty) return;
    final total = _displayTotal;
    final count = _splits.length;
    if (_zeroDecimalSplitCurrencies.contains(_currency.toUpperCase())) {
      final floorUnits = (total / count).floor();
      final remainder = total.round() - floorUnits * count;
      for (int i = 0; i < count; i++) {
        _splits[i].amount = ((i < count - 1) ? floorUnits : floorUnits + remainder).toDouble();
      }
    } else {
      final floorCents = (total * 100 / count).floor();
      final remainder = (total * 100).round() - floorCents * count;
      for (int i = 0; i < count; i++) {
        final cents = (i < count - 1) ? floorCents : floorCents + remainder;
        _splits[i].amount = cents / 100.0;
      }
    }
    _broadcastSplitUpdate();
  }

  void _increaseSplits() {
    if (_splitCount >= 6) return;
    _splitCount++;
    _splits.add(SplitRow(id: _splits.length));
    _rebalance();
    setState(() {});
  }

  void _decreaseSplits() {
    if (_splitCount <= 1) return;
    _splitCount--;
    _splits.removeLast();
    _rebalance();
    setState(() {});
  }

  void _updateSplitMethod(int index, PaymentMethod method) {
    setState(() => _splits[index].method = method);
  }

  void _updateSplitAmount(int index, double amount) {
    setState(() {
      _splits[index].amount = amount.clamp(0, _displayTotal);
    });
  }

  // ── State machine transitions ──

  void _enterSplitMode() {
    _paymentState = PaymentState.splitting;
    _processingIndex = -1;
    if (_splits.length == 1 && _splits[0].status != SplitStatus.authorized) {
      _splits[0].method = _selectedMethod;
    }
    // Clear any cash tendered on the single-payment screen so it cannot overwrite a Cash split row's amount.
    _cashReceived = null;
    _cashReceivedRaw = null;
    _cashReceivedCtl.clear();
    _rebalance();
    setState(() {});
  }

  /// Process a single split row (individual Charge button).
  Future<void> _chargeSplit(int index) async {
    if (_processingIndex >= 0) return;
    setState(() {
      _processingIndex = index;
      _splits[index].status = SplitStatus.authorized;
      _processingIndex = -1;
    });
    _broadcastSplitUpdate();
  }

  void _payFullAmount() {
    _cashReceived = null;
    _cashReceivedRaw = null;
    _splits = [SplitRow(id: 0, method: _selectedMethod)];
    _splits[0].amount = _displayTotal;
    _splits[0].status = SplitStatus.authorized;
    _submitSaleToBackend();
  }

  /// Entry point for the "Pay Later / Credit" button. A credit sale always
  /// needs a customer to owe the balance to (enforced authoritatively by the
  /// backend's `credit()` endpoint too — this is just an earlier, friendlier
  /// prompt) — see `cart_panel.dart`'s `_CustomerPickerDialog`, which is
  /// where `widget.customerId` actually gets set before this screen opens.
  Future<void> _startCreditSale() async {
    if (!ref.read(connectivityStatusProvider).online) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Pay Later (Credit) requires an internet connection.'),
          backgroundColor: PosTheme.warningAmber,
        ),
      );
      return;
    }
    if (_effectiveCustomerId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(context.l10n.paymentScreenCreditRequiresCustomer)),
      );
      return;
    }
    final result = await _showCreditSaleDialog();
    if (result == null || !mounted) return;
    await _submitCreditSale(
      dueDate: result.dueDate,
      expiresAt: result.expiresAt,
      notes: result.notes,
    );
  }

  Future<_CreditSaleDialogResult?> _showCreditSaleDialog() {
    DateTime dueDate = DateTime.now().add(const Duration(days: 30));
    DateTime? expiresAt;
    _creditNotesCtl.clear();

    return showDialog<_CreditSaleDialogResult>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            Future<void> pickDueDate() async {
              final picked = await showDatePicker(
                context: dialogCtx,
                initialDate: dueDate,
                firstDate: DateTime.now(),
                lastDate: DateTime.now().add(const Duration(days: 3650)),
              );
              if (picked != null) {
                setDialogState(() {
                  dueDate = picked;
                  // An already-set expiration earlier than the new due date
                  // would silently violate the due<=expires rule — clear it
                  // rather than submit something the backend will reject.
                  if (expiresAt != null && expiresAt!.isBefore(dueDate)) {
                    expiresAt = null;
                  }
                });
              }
            }

            Future<void> pickExpiresAt() async {
              final picked = await showDatePicker(
                context: dialogCtx,
                initialDate: expiresAt ?? dueDate,
                firstDate: dueDate,
                lastDate: DateTime.now().add(const Duration(days: 3650)),
              );
              if (picked != null) setDialogState(() => expiresAt = picked);
            }

            return HeaderedAlertDialog(
              title: Text(dialogCtx.l10n.paymentScreenCreditDialogTitle),
              content: SizedBox(
                width: 340,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(dialogCtx.l10n.paymentScreenCreditDueDateLabel,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: PosTheme.textSecondaryOf(dialogCtx))),
                    const SizedBox(height: 6),
                    OutlinedButton.icon(
                      onPressed: pickDueDate,
                      icon: const Icon(Icons.event, size: 18),
                      label: Text(formatReceiptDate(dueDate)),
                    ),
                    const SizedBox(height: 16),
                    Text(dialogCtx.l10n.paymentScreenCreditExpiresLabel,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: PosTheme.textSecondaryOf(dialogCtx))),
                    const SizedBox(height: 6),
                    OutlinedButton.icon(
                      onPressed: pickExpiresAt,
                      icon: const Icon(Icons.event_busy, size: 18),
                      label: Text(expiresAt != null
                          ? formatReceiptDate(expiresAt!)
                          : dialogCtx.l10n.commonNone),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _creditNotesCtl,
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText: dialogCtx.l10n.paymentScreenCreditNotesLabel,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: Text(dialogCtx.l10n.commonCancel),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(
                    _CreditSaleDialogResult(
                      dueDate: dueDate,
                      expiresAt: expiresAt,
                      notes: _creditNotesCtl.text.trim(),
                    ),
                  ),
                  child: Text(dialogCtx.l10n.paymentScreenCreditConfirm),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// Set the cash amount the customer handed over from a quick-cash preset
  /// (in whichever currency is currently selected as the tender currency),
  /// so the change/short indicator updates. Does not submit the sale —
  /// the cashier confirms with the "Charge Cash" button once the tendered
  /// amount is right, which is what actually records the payment.
  void _selectCashReceived(double rawAmount) {
    setState(() {
      _cashReceivedRaw = rawAmount;
      _cashReceivedCtl.text = _tenderCurrency == 'KHR'
          ? rawAmount.toStringAsFixed(0)
          : rawAmount.toStringAsFixed(2);
      _cashReceived = _convert(rawAmount, _tenderCurrency, _currency);
    });
  }

  /// Confirm the cash payment: charge the amount owed (never more, even if
  /// more was tendered) and keep `_cashReceived` around so the completed
  /// screen can show the actual change due back to the customer.
  void _chargeCash() {
    if (_cashReceived != null && _amountShort > 0.005) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${context.l10n.paymentScreenShort}: ${formatAmount(_amountShort, _currency)}',
          ),
          backgroundColor: PosTheme.warningAmber,
        ),
      );
      return;
    }
    final received = _cashReceived ?? _displayTotal;
    final amount = received > _displayTotal ? _displayTotal : received;
    _splits = [SplitRow(id: 0)];
    _splits[0].amount = amount;
    _splits[0].method = PaymentMethod.cash;
    _splits[0].status = SplitStatus.authorized;
    _submitSaleToBackend();
  }

  void _throwIfNotOfflineEligible(
    CartState cart,
    bool isLocalHeldTicket, {
    bool? requireShiftOverride,
  }) {
    if (kIsWeb) {
      throw ApiException(
        'Offline checkout is not supported on Flutter Web. Reconnect to finish payment.',
      );
    }
    if (widget.sessionId != null ||
        widget.sessionIds != null ||
        widget.tableId != null ||
        cart.tableId != null) {
      throw ApiException('Online connection required to settle table order.');
    }
    if (cart.redeemedRewardId != null) {
      throw ApiException(
        'Loyalty reward redemption requires internet. Tap "Clear" on the reward or reconnect to finish checkout.',
      );
    }
    if (widget.heldTicketId != null && !isLocalHeldTicket) {
      throw ApiException(
        'Server held ticket #${widget.heldTicketId} requires an internet connection to settle.',
      );
    }
    final user = ref.read(currentUserProvider);
    if (user != null) {
      final t = SaleApprovals.totals(<String, dynamic>{
        'lines': widget.saleLines ?? const <Map<String, dynamic>>[],
        'invoiceDiscount': cart.discountAmount,
      });
      if (ApprovalRules.discountNeedsApproval(
        user,
        ref.read(storePolicyProvider),
        t.discount,
        t.gross,
      )) {
        throw ApiException(
          'Discount exceeds your offline limit. Connect to the internet for manager approval or lower the discount.',
        );
      }
    }
    final requireShift = requireShiftOverride ?? _requireShiftForSales;
    if (requireShift && ref.read(shiftProvider).currentShift == null) {
      throw ApiException(
        'An open shift is required before selling offline. Connect to open a shift.',
      );
    }
  }

  /// Submit the sale and all payments to the backend API.
  Future<void> _submitSaleToBackend() async {
    if (_isSubmitting) return;
    // This can be re-invoked by the failure snackbar's "Retry" action after
    // the screen has already been disposed (e.g. the cashier navigated away
    // but the snackbar lingered) — guard the first setState or Flutter throws
    // "setState() called after dispose()".
    if (!mounted) return;
    // A table-session settlement never creates a new Sale / pays a single
    // Sale / releases a held ticket — see [_submitSessionPayment] and
    // [PaymentScreen.sessionId]'s doc comment.
    if (_isSessionMode) {
      return _submitSessionPayment();
    }
    setState(() => _isSubmitting = true);

    try {
      // Keep a snapshot because the cart is cleared after payment succeeds.
      final CartState cartSnapshot = ref.read(cartProvider);
      final List<CartItem> saleItems = List<CartItem>.from(cartSnapshot.items);
      final OrderMode saleOrderMode = cartSnapshot.orderMode;
      _completedOrderMode = saleOrderMode;

      final saleService = ref.read(saleServiceProvider);

      // Build sale request from splits — see paymentRequestEntry for why a
      // cash split sends the tendered amount, not the amount applied.
      final payments = _splits
          .where((s) => s.status == SplitStatus.authorized)
          .map((s) => paymentRequestEntry(s, _splits.length == 1 ? _cashReceived : null))
          .toList();

      final request = <String, dynamic>{
        'lines': widget.saleLines ?? [],
        'clientRef': _clientRef,
        if (_effectiveCustomerId != null) 'customerId': _effectiveCustomerId,
        if (widget.tableId != null) 'tableId': widget.tableId,
        'orderMode': _getOrderModeFromCart(),
        if (payments.isNotEmpty) 'payments': payments,
        // Tax is per-product now — the backend derives it entirely from
        // each line's own product (see the backend's TaxCalculator), so
        // there's no cart-wide rate to send. The invoice discount still
        // needs to be told explicitly, same as before.
        if (cartSnapshot.discountAmount > 0)
          'invoiceDiscount': cartSnapshot.discountAmount,
        if (cartSnapshot.discountAmount > 0 &&
            cartSnapshot.discountReason != null)
          'discountReason': cartSnapshot.discountReason,
        // The backend recomputes this reward's actual discount value itself
        // (LoyaltyService#applyReward) rather than trusting a client-sent
        // amount — only the id needs to travel here. cart.loyalty (already
        // reflected in _displayTotal) is purely a local preview.
        if (cartSnapshot.redeemedRewardId != null)
          'redeemedRewardId': cartSnapshot.redeemedRewardId,
      };

      // A cart resumed from a held ticket is paid directly on its own
      // existing Sale row (PUT then pay) rather than creating a second Sale
      // and voiding the original — otherwise the paid receipt loses its
      // TKT- ticket number and shows as a brand-new SR- sale instead. See
      // SaleService.updateSale's doc comment (frontend) and
      // SaleService.update (backend) — both leave table/dining-session
      // untouched, so this never disturbs the ticket's session.
      final bool isLocalHeldTicket = (widget.heldTicketId ?? 0) < 0;
      final SaleResponse saleResponse;
      try {
        if (!ref.read(connectivityStatusProvider).online &&
            _pendingServerSale == null) {
          _throwIfNotOfflineEligible(cartSnapshot, isLocalHeldTicket);
          await _completeOfflineCheckout(
            cartSnapshot: cartSnapshot,
            saleItems: saleItems,
            saleOrderMode: saleOrderMode,
            payments: payments,
            localHeldTicketId: isLocalHeldTicket ? widget.heldTicketId.toString() : null,
          );
          return;
        }
        saleResponse = _pendingServerSale ??
            ((widget.heldTicketId != null && !isLocalHeldTicket)
                ? await updateSaleApproved(ref, widget.heldTicketId!, request)
                : await createSaleApproved(ref, request));
        _pendingServerSale = saleResponse;
      } on NetworkUnavailableException {
        if (_pendingServerSale != null) {
          final refLabel = _pendingServerSale!.invoiceNumber ??
              '#${_pendingServerSale!.id}';
          throw ApiException(
            'Sale $refLabel was already created on the server before the connection dropped. Reconnect and tap Retry to finish payment.',
          );
        }
        _throwIfNotOfflineEligible(cartSnapshot, isLocalHeldTicket);
        await _completeOfflineCheckout(
          cartSnapshot: cartSnapshot,
          saleItems: saleItems,
          saleOrderMode: saleOrderMode,
          payments: payments,
          localHeldTicketId: isLocalHeldTicket ? widget.heldTicketId.toString() : null,
        );
        return;
      }
      final saleId = saleResponse.id;

      // The backend has now priced the sale. If its total differs from the
      // amount this screen has been asking the customer for — a catalog cached
      // before a tax setting changed elsewhere, say — take the backend's number
      // and stop: never collect an amount that differs from the sale that was
      // recorded. Charging again re-uses the same clientRef, so it lands on
      // this same sale.
      if ((saleResponse.grandTotal - _displayTotal).abs() > 0.005) {
        if (mounted) {
          setState(() {
            _displayTotal = saleResponse.grandTotal;
            _isSubmitting = false;
          });
          _resetSplits();
          _broadcastAmountDue();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(context.l10n.paymentScreenTotalChanged(
                  formatAmount(saleResponse.grandTotal, _currency))),
              backgroundColor: PosTheme.warningAmber,
            ),
          );
        }
        return;
      }

      // Save cart items before clearing (for receipt preview).
      _savedSaleItems = saleItems;

      SaleResponse? payResponse;

      // Process payments (or zero-total settlement if grandTotal == 0 and sale is not PAID yet).
      if (payments.isNotEmpty || saleResponse.status.toUpperCase() != 'PAID') {
        final effectivePayments = payments.isNotEmpty
            ? payments
            : const <Map<String, dynamic>>[
                {'method': 'CASH', 'amount': 0.0},
              ];
        try {
          payResponse = await saleService.paySale(saleId, effectivePayments);
        } on NetworkUnavailableException {
          final refLabel = saleResponse.invoiceNumber ?? '#$saleId';
          throw ApiException(
            'Sale $refLabel was already created on the server before the connection dropped. Reconnect and tap Retry to finish payment.',
          );
        }
      } else {
        payResponse = saleResponse;
      }
      if (payResponse.status.toUpperCase() != 'PAID') {
        throw ApiException('Sale settlement did not complete (status: ${payResponse.status}).');
      }
      _pendingServerSale = null;

      if (!mounted) return;

      // The ticket's own Sale row is now PAID in place (see above), so it
      // already drops out of the Held Tickets list on the backend side —
      // this just clears local bill-print tracking and refreshes the list
      // so it disappears from the UI immediately.
      if (widget.heldTicketId != null) {
        await ref
            .read(heldTicketProvider.notifier)
            .markTicketPaid(widget.heldTicketId!);
      }

      // Add the paid order to the local waiting-number list on Café stores.
      // The backend currently does not store waiting numbers.
      if (ref.read(activeStoreFeaturesProvider).waitingNumber &&
          widget.waitingNumber > 0) {
        try {
          await ref
              .read(waiting.waitingNumberServiceProvider)
              .saveWaitingTicket(
                waitingNumber: widget.waitingNumber,
                items: saleItems,
                orderMode: saleOrderMode,
                status: WaitingTicketStatus.paid,
                total: _displayTotal,
                orderId: saleId,
              );

          // Refresh the dialog opened by clicking "Ticket".
          ref.invalidate(waitingTicketsProvider);
        } catch (e) {
          // Payment already succeeded, so a local queue-storage failure must not
          // change the sale to a failed payment.
          debugPrint('Waiting ticket save failed (non-fatal): $e');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                    context.l10n.paymentScreenWaitingTicketSaveFailed('$e')),
                backgroundColor: PosTheme.warningAmber,
              ),
            );
          }
        }
      }

      // Clear the sold cart but keep its waiting number reserved.
      // It is released only when the customer presses "Collected".
      await ref.read(cartProvider.notifier).clear(
            releaseWaitingNumber: false,
          );

      // This sale may have just earned/redeemed loyalty points — every
      // screen showing this customer's balance (reward picker, cart panel,
      // this screen's own loyalty section) reads it via customerByIdProvider,
      // which caches its result until invalidated. Without this, the old
      // balance keeps showing everywhere until the app restarts.
      if (_effectiveCustomerId != null) {
        ref.invalidate(customerByIdProvider(_effectiveCustomerId!));
      }

      // Update UI to completed state
      final usedCash = _hasCashPayment;
      if (mounted) {
        setState(() {
          _completedSale = payResponse;
          _completedUsedCash = usedCash;
          _paymentState = PaymentState.completed;
          _isSubmitting = false;
        });
      }

      if (usedCash) {
        unawaited(ref.read(cashDrawerServiceProvider).triggerIfConfigured(
              stage: CashDrawerTriggerStage.payment,
              usedCash: usedCash,
            ));
      }

      ref.read(customerDisplayProvider.notifier).broadcastPaymentCompleted(
            receiptNumber: payResponse.invoiceNumber ?? 'Sale #$saleId',
            total: payResponse.grandTotal,
            amountPaid: payResponse.paidAmount,
            change: _changeDue,
            currencySymbol: currencySymbol(_currency),
          );

      // Fetch receipt data (non-blocking — UI already shows success). This
      // is the authoritative source for the printed receipt's financial
      // breakdown (subtotal/tax/discount/paid/change) — see
      // _ensureCompletedReceipt, used by the Print button below.
      unawaited(_fetchCompletedReceipt(saleId));

      // Auto-print only when Settings → POS → "Auto-print after payment"
      // is actually turned on (off by default) — this used to fire
      // unconditionally on every sale regardless of the setting.
      if (mounted) {
        unawaited(_autoPrintIfEnabled(context, saleId));
      }
    } on ApprovalCancelled {
      if (mounted) {
        setState(() {
          _paymentState = _splits.length > 1 ? PaymentState.splitting : PaymentState.idle;
          _isSubmitting = false;
        });
      }
    } catch (e) {
      debugPrint('Sale submission failed: $e');
      if (mounted) {
        final String errMsg = apiErrorText(context, e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.paymentScreenSaleFailed(errMsg)),
            backgroundColor: PosTheme.errorRed,
            action: SnackBarAction(
              label: context.l10n.commonRetry,
              textColor: Colors.white,
              onPressed: _submitSaleToBackend,
            ),
          ),
        );
        setState(() {
          _failureMessage = errMsg;
          _paymentState = PaymentState.failed;
          _isSubmitting = false;
        });
      }
    }
  }

  Future<void> _completeOfflineCheckout({
    required final CartState cartSnapshot,
    required final List<CartItem> saleItems,
    required final OrderMode saleOrderMode,
    required final List<Map<String, dynamic>> payments,
    final String? localHeldTicketId,
  }) async {
    _throwIfNotOfflineEligible(cartSnapshot, (widget.heldTicketId ?? 0) < 0);
    final db = ref.read(offlineDatabaseProvider);
    final storeId = StoreScopedReads.currentStoreId ??
        ref.read(activeStoreIdProvider) ??
        int.tryParse(await db.getMetadata('last_bootstrap_store_id') ?? '');
    if (storeId == null || storeId <= 0) {
      throw ApiException(
        'No active store selected for offline checkout. Reconnect and select a store.',
      );
    }
    final cachedSettings = await db.getCachedSettings(storeId);
    final requireShift =
        cachedSettings?['requireShiftForSales'] as bool? ?? false;
    _throwIfNotOfflineEligible(
      cartSnapshot,
      (widget.heldTicketId ?? 0) < 0,
      requireShiftOverride: requireShift,
    );
    final shiftId = ref.read(shiftProvider).currentShift?.id;
    _completedOrderMode = cartSnapshot.orderMode;
    final terminalId = await TerminalIdService.getOrCreate();
    final currentUser = ref.read(currentUserProvider);
    final cashierName = currentUser?.fullName ?? 'Staff';
    final offlineCashierEmail = currentUser?.email;
    final effectiveCustomerId = _effectiveCustomerId;
    String? customerName = effectiveCustomerId != null
        ? ref.read(customerByIdProvider(effectiveCustomerId)).valueOrNull?.displayName
        : null;
    if (effectiveCustomerId != null && (customerName == null || customerName.isEmpty)) {
      final loadedCustomer = ref
          .read(customerProvider)
          .customers
          .where((c) => c.id == effectiveCustomerId)
          .firstOrNull;
      customerName = loadedCustomer?.displayName;
      if (customerName == null || customerName.isEmpty) {
        try {
          final cachedCustomers = await ref.read(offlineDatabaseProvider).queryCachedCustomers();
          for (final row in cachedCustomers) {
            if ((row['id'] as num?)?.toInt() == effectiveCustomerId) {
              customerName = row['displayName']?.toString() ?? row['nameEn']?.toString();
              break;
            }
          }
        } catch (_) {}
      }
    }

    final service = OfflineCheckoutService(
      database: ref.read(offlineDatabaseProvider),
    );
    final result = await service.completeOfflineCheckout(
      clientRef: _clientRef,
      terminalId: terminalId,
      storeId: storeId,
      shiftId: shiftId,
      cashierName: cashierName,
      offlineCashierEmail: offlineCashierEmail,
      cart: cartSnapshot,
      saleLinesPayload: widget.saleLines ?? const <Map<String, dynamic>>[],
      paymentsPayload: payments,
      customerId: effectiveCustomerId,
      customerName: customerName,
      localHeldTicketId: localHeldTicketId,
    );

    if (!mounted) return;
    final soldByProduct = <int, double>{};
    for (final item in cartSnapshot.items) {
      soldByProduct[item.product.id] =
          (soldByProduct[item.product.id] ?? 0) + item.qty.toDouble();
    }
    ref.read(productsProvider.notifier).decrementLocalStock(soldByProduct);
    _savedSaleItems = saleItems;
    if (localHeldTicketId != null) {
      unawaited(ref.read(heldTicketProvider.notifier).loadHeldTickets());
    }

    if (ref.read(activeStoreFeaturesProvider).waitingNumber &&
        widget.waitingNumber > 0) {
      try {
        await ref.read(waiting.waitingNumberServiceProvider).saveWaitingTicket(
              waitingNumber: widget.waitingNumber,
              items: saleItems,
              orderMode: saleOrderMode,
              status: WaitingTicketStatus.paid,
              total: result.saleResponse.grandTotal,
              orderId: 0,
            );
        ref.invalidate(waitingTicketsProvider);
      } catch (_) {}
    }

    await ref.read(cartProvider.notifier).clear(releaseWaitingNumber: false);
    await ref.read(outboxSyncWorkerProvider).refreshQueueCounts();

    final usedCash = _hasCashPayment;
    if (!mounted) return;
    setState(() {
      _completedSale = result.saleResponse;
      _completedReceipt = result.receiptResponse;
      _completedUsedCash = usedCash;
      _paymentState = PaymentState.completed;
      _isSubmitting = false;
    });
    if (usedCash) {
      unawaited(ref.read(cashDrawerServiceProvider).triggerIfConfigured(
            stage: CashDrawerTriggerStage.payment,
            usedCash: usedCash,
          ));
    }
    unawaited(
      ref.read(receiptProvider.notifier).loadActiveShiftSales(paged: true),
    );

    ref.read(customerDisplayProvider.notifier).broadcastPaymentCompleted(
          receiptNumber: result.record.offlineReceiptRef,
          total: result.saleResponse.grandTotal,
          amountPaid: result.saleResponse.paidAmount,
          change: _changeDue,
          currencySymbol: currencySymbol(_currency),
        );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Saved offline (${result.record.offlineReceiptRef}). Will sync automatically when back online.',
          ),
          backgroundColor: PosTheme.warningAmber,
        ),
      );
      unawaited(_autoPrintOfflineReceipt(context, result.receiptResponse));
    }
  }

  /// Settles a whole table session's open bill in one shot — `POST
  /// /api/pos/dining-sessions/{id}/pay` — instead of the normal create-
  /// Sale -> pay -> release-held-ticket dance [_submitSaleToBackend] runs
  /// for a single Sale. No held ticket to release (the underlying Sales
  /// are updated/closed in place by the backend), no local waiting-number
  /// ticket to save (a table session isn't tied to this app's local
  /// walk-in queue), and no separate receipt fetch needed afterward — the
  /// session-level response already carries the combined items/totals
  /// (see [_completedSessionItems]).
  Future<void> _submitSessionPayment() async {
    if (!ref.read(connectivityStatusProvider).online) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Table session settlement requires an internet connection.'),
          backgroundColor: PosTheme.warningAmber,
        ),
      );
      return;
    }
    setState(() => _isSubmitting = true);
    try {
      final payments = _splits
          .where((s) => s.status == SplitStatus.authorized)
          .map((s) => paymentRequestEntry(s, _splits.length == 1 ? _cashReceived : null))
          .toList();
      // The backend recomputes the reward's actual discount itself
      // (LoyaltyService#applyReward) same as the single-sale path — only
      // the id needs to travel here. customerId is the customer this bill is
      // for — the backend attaches it to every billable Sale on the bill,
      // replacing whichever customers those tickets had (see
      // PayRequest#customerId's doc comment).
      final redeemedRewardId = _sessionRedeemedReward?.id;

      final sessionIds = widget.sessionIds;
      if (sessionIds != null) {
        await _submitCombinedPayment(sessionIds, payments,
            customerId: _effectiveCustomerId,
            redeemedRewardId: redeemedRewardId);
        return;
      }

      final sessionId = widget.sessionId!;
      final receipt =
          await ref.read(diningSessionsProvider.notifier).payOpenBill(
                sessionId,
                payments,
                customerId: _effectiveCustomerId,
                redeemedRewardId: redeemedRewardId,
              );

      if (!mounted) return;

      if (_effectiveCustomerId != null) {
        ref.invalidate(customerByIdProvider(_effectiveCustomerId!));
      }

      final usedCash = _hasCashPayment;
      setState(() {
        _completedSale = SaleResponse(
          id: sessionId,
          invoiceNumber: receipt.billNumber,
          status: 'PAID',
          grandTotal: receipt.grandTotal,
          paidAmount: receipt.amountPaid,
          currency: receipt.currency,
          createdAt: receipt.paidAt,
          pointsEarned: receipt.pointsEarned,
          customerLoyaltyPoints: receipt.customerLoyaltyPoints,
        );
        _completedSessionItems = receipt.items;
        _completedTickets = receipt.tickets;
        _completedTableSections = null;
        _completedSessionTableNumber = receipt.tableNumber;
        _completedSessionSubtotal = receipt.subtotal;
        _completedSessionTaxAmount = receipt.taxAmount;
        _completedSessionDiscountAmount = receipt.discountAmount;
        _completedSessionRedeemedRewardName = receipt.redeemedRewardName;
        _completedSessionPointsRedeemed = receipt.pointsRedeemed;
        _completedSessionPointsEarned = receipt.pointsEarned;
        _completedSessionCustomerLoyaltyPoints = receipt.customerLoyaltyPoints;
        _completedSessionCustomerName = receipt.customerName;
        _completedUsedCash = usedCash;
        _paymentState = PaymentState.completed;
        _isSubmitting = false;
      });
      if (usedCash) {
        unawaited(ref.read(cashDrawerServiceProvider).triggerIfConfigured(
              stage: CashDrawerTriggerStage.payment,
              usedCash: usedCash,
            ));
      }

      ref.read(customerDisplayProvider.notifier).broadcastPaymentCompleted(
            receiptNumber: receipt.billNumber ?? 'Session #$sessionId',
            total: receipt.grandTotal,
            amountPaid: receipt.amountPaid,
            change: receipt.changeAmount,
            currencySymbol: currencySymbol(_currency),
          );

      if (mounted) {
        unawaited(_autoPrintSessionIfEnabled(context));
      }
    } catch (e) {
      debugPrint('Session payment failed: $e');
      _handleSessionPaymentFailure(e);
    }
  }

  /// The combined-table counterpart of the single-session block above —
  /// `POST /api/pos/dining-sessions/pay-combined` via
  /// [DiningSessionsNotifier.payCombined]. Exceptions are left to propagate
  /// to [_submitSessionPayment]'s own catch block (this is only ever called
  /// from inside that method's try), so failure handling — snackbar, retry,
  /// resetting [_isSubmitting] — stays in exactly one place for both the
  /// single- and combined-session paths.
  ///
  /// [CombinedBillReceipt.allItems] still feeds [_completedSessionItems]
  /// (used for Khmer-text detection and as the flat fallback if grouped
  /// rendering isn't applicable) — but [_completedTableSections] carries
  /// [CombinedBillReceipt.tables] itself, so the printed receipt shows each
  /// table's own tickets under its own heading (see
  /// `ReceiptViewModel.tableGroups`) instead of one anonymous flat list.
  Future<void> _submitCombinedPayment(
    List<int> sessionIds,
    List<Map<String, dynamic>> payments, {
    int? customerId,
    int? redeemedRewardId,
  }) async {
    final receipt = await ref.read(diningSessionsProvider.notifier).payCombined(
          sessionIds,
          payments,
          customerId: customerId,
          redeemedRewardId: redeemedRewardId,
        );

    if (!mounted) return;

    if (_effectiveCustomerId != null) {
      ref.invalidate(customerByIdProvider(_effectiveCustomerId!));
    }

    final usedCash = _hasCashPayment;
    setState(() {
      _completedSale = SaleResponse(
        id: sessionIds.first,
        invoiceNumber: receipt.combinedBillNumber,
        status: 'PAID',
        grandTotal: receipt.grandTotal,
        paidAmount: receipt.amountPaid,
        currency: receipt.currency,
        createdAt: receipt.paidAt,
        pointsEarned: receipt.pointsEarned,
        customerLoyaltyPoints: receipt.customerLoyaltyPoints,
      );
      _completedSessionItems = receipt.allItems;
      _completedTickets = null;
      _completedTableSections = receipt.tables;
      // Multi-table: each table gets its own heading via
      // _completedTableSections instead of one top-of-receipt Table row.
      _completedSessionTableNumber = null;
      _completedSessionSubtotal = receipt.subtotal;
      _completedSessionTaxAmount = receipt.taxAmount;
      _completedSessionDiscountAmount = receipt.discountAmount;
      _completedSessionRedeemedRewardName = receipt.redeemedRewardName;
      _completedSessionPointsRedeemed = receipt.pointsRedeemed;
      _completedSessionPointsEarned = receipt.pointsEarned;
      _completedSessionCustomerLoyaltyPoints = receipt.customerLoyaltyPoints;
      _completedSessionCustomerName = receipt.customerName;
      _completedUsedCash = usedCash;
      _paymentState = PaymentState.completed;
      _isSubmitting = false;
    });
    if (usedCash) {
      unawaited(ref.read(cashDrawerServiceProvider).triggerIfConfigured(
            stage: CashDrawerTriggerStage.payment,
            usedCash: usedCash,
          ));
    }

    ref.read(customerDisplayProvider.notifier).broadcastPaymentCompleted(
          receiptNumber:
              receipt.combinedBillNumber ?? 'Combined #${sessionIds.join('+')}',
          total: receipt.grandTotal,
          amountPaid: receipt.amountPaid,
          change: receipt.changeAmount,
          currencySymbol: currencySymbol(_currency),
        );

    if (mounted) {
      unawaited(_autoPrintSessionIfEnabled(context));
    }
  }

  /// Shared failure handling for both [_submitSessionPayment]'s single- and
  /// combined-session branches — same snackbar/retry/state-reset shape
  /// [_submitSessionPayment] always had, just extracted so
  /// [_submitCombinedPayment] doesn't need its own copy.
  void _handleSessionPaymentFailure(Object e) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.paymentScreenSaleFailed('$e')),
          backgroundColor: PosTheme.errorRed,
          action: SnackBarAction(
            label: context.l10n.commonRetry,
            textColor: Colors.white,
            onPressed: _submitSessionPayment,
          ),
        ),
      );
      setState(() {
        _paymentState = PaymentState.failed;
        _isSubmitting = false;
      });
    }
  }

  /// Creates the sale (unpaid, same request shape [_submitSaleToBackend]
  /// uses) and immediately converts it to a credit/"pay later" sale via
  /// [SaleService.creditSale] instead of charging it. Kept as its own method
  /// rather than folded into [_submitSaleToBackend] — the two diverge on
  /// what gets called after `createSale` (`paySale` vs `creditSale`) and on
  /// what the completed screen shows afterward (see `_buildCompleted`'s
  /// `status == 'CREDIT'` branch), so sharing one method would mean a
  /// bigger conditional inside the already-large submit flow for a change
  /// this well-isolated.
  Future<void> _submitCreditSale({
    required DateTime dueDate,
    DateTime? expiresAt,
    String? notes,
  }) async {
    if (_isSubmitting) return;
    // A table-session credit conversion never creates a new Sale / credits a
    // single Sale / releases a held ticket — see [_submitSessionCredit]/
    // [_submitCombinedCredit] and [PaymentScreen.sessionId]'s doc comment.
    // [_startCreditSale]'s customerId-required check above already applies
    // unchanged here.
    if (widget.sessionIds != null) {
      return _submitCombinedCredit(
        dueDate: dueDate,
        expiresAt: expiresAt,
        notes: notes,
      );
    }
    if (widget.sessionId != null) {
      return _submitSessionCredit(
        dueDate: dueDate,
        expiresAt: expiresAt,
        notes: notes,
      );
    }
    setState(() => _isSubmitting = true);

    try {
      final CartState cartSnapshot = ref.read(cartProvider);
      final List<CartItem> saleItems = List<CartItem>.from(cartSnapshot.items);
      final OrderMode saleOrderMode = cartSnapshot.orderMode;
      _completedOrderMode = saleOrderMode;
      _completedOrderMode = saleOrderMode;

      final saleService = ref.read(saleServiceProvider);

      final request = <String, dynamic>{
        'lines': widget.saleLines ?? [],
        'clientRef': _clientRef,
        'customerId': _effectiveCustomerId,
        if (widget.tableId != null) 'tableId': widget.tableId,
        'orderMode': _getOrderModeFromCart(),
        // Tax is per-product now — nothing to send (see the other
        // createSale call site's comment above).
        if (cartSnapshot.discountAmount > 0)
          'invoiceDiscount': cartSnapshot.discountAmount,
        if (cartSnapshot.discountAmount > 0 &&
            cartSnapshot.discountReason != null)
          'discountReason': cartSnapshot.discountReason,
        if (cartSnapshot.redeemedRewardId != null)
          'redeemedRewardId': cartSnapshot.redeemedRewardId,
      };

      // See the matching block in `_submitSaleToBackend` above for why a
      // resumed held ticket is updated-then-credited on its own existing
      // Sale row instead of creating a second Sale and voiding the first.
      final bool isLocalHeldTicket = (widget.heldTicketId ?? 0) < 0;
      final SaleResponse saleResponse;
      saleResponse = (widget.heldTicketId != null && !isLocalHeldTicket)
          ? await updateSaleApproved(ref, widget.heldTicketId!, request)
          : await createSaleApproved(ref, request);
      final saleId = saleResponse.id;
      _savedSaleItems = saleItems;

      final creditResponse = await saleService.creditSale(
        saleId,
        dueDate: dueDate,
        expiresAt: expiresAt,
        notes: (notes != null && notes.isNotEmpty) ? notes : null,
      );

      if (!mounted) return;

      // The ticket's own Sale row is now CREDIT in place (see above), so it
      // already drops out of the Held Tickets list on the backend side —
      // this just clears local bill-print tracking and refreshes the list.
      if (widget.heldTicketId != null) {
        await ref
            .read(heldTicketProvider.notifier)
            .markTicketPaid(widget.heldTicketId!);
      }

      if (ref.read(activeStoreFeaturesProvider).waitingNumber &&
          widget.waitingNumber > 0) {
        try {
          await ref
              .read(waiting.waitingNumberServiceProvider)
              .saveWaitingTicket(
                waitingNumber: widget.waitingNumber,
                items: saleItems,
                orderMode: saleOrderMode,
                status: WaitingTicketStatus.paid,
                total: _displayTotal,
                orderId: saleId,
              );
          ref.invalidate(waitingTicketsProvider);
        } catch (e) {
          debugPrint('Waiting ticket save failed (non-fatal): $e');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                    context.l10n.paymentScreenWaitingTicketSaveFailed('$e')),
                backgroundColor: PosTheme.warningAmber,
              ),
            );
          }
        }
      }

      await ref.read(cartProvider.notifier).clear(releaseWaitingNumber: false);

      if (mounted) {
        setState(() {
          _completedSale = creditResponse;
          _paymentState = PaymentState.completed;
          _isSubmitting = false;
        });
      }

      ref.read(customerDisplayProvider.notifier).broadcastIdle();

      unawaited(_fetchCompletedReceipt(saleId));
      if (mounted) {
        unawaited(_autoPrintIfEnabled(context, saleId));
      }
    } on ApprovalCancelled {
      if (mounted) {
        setState(() {
          _paymentState = _splits.length > 1 ? PaymentState.splitting : PaymentState.idle;
          _isSubmitting = false;
        });
      }
    } catch (e) {
      debugPrint('Credit sale submission failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.paymentScreenCreditSaleFailed(apiErrorText(context, e))),
            backgroundColor: PosTheme.errorRed,
          ),
        );
        setState(() {
          _paymentState = PaymentState.failed;
          _isSubmitting = false;
        });
      }
    }
  }

  /// Converts a whole table session's open bill to customer debt in one
  /// shot — `POST /api/pos/dining-sessions/{id}/credit` — instead of the
  /// normal create-Sale -> credit -> release-held-ticket dance
  /// [_submitCreditSale] runs for a single Sale. Mirrors
  /// [_submitSessionPayment]'s shape exactly; see that method's doc comment
  /// for why no held-ticket release or waiting-number save happens here.
  Future<void> _submitSessionCredit({
    required DateTime dueDate,
    DateTime? expiresAt,
    String? notes,
  }) async {
    setState(() => _isSubmitting = true);
    try {
      final sessionId = widget.sessionId!;
      final receipt =
          await ref.read(diningSessionsProvider.notifier).creditOpenBill(
                sessionId,
                customerId: _effectiveCustomerId!,
                dueDate: _isoDate(dueDate),
                expiresAt: expiresAt != null ? _isoDate(expiresAt) : null,
                notes: (notes != null && notes.isNotEmpty) ? notes : null,
              );

      if (!mounted) return;

      setState(() {
        _completedSale = SaleResponse(
          id: sessionId,
          invoiceNumber: receipt.billNumber,
          status: 'CREDIT',
          grandTotal: receipt.grandTotal,
          paidAmount: 0,
          customerId: receipt.customerId,
          customerName: receipt.customerName,
          currency: receipt.currency,
          createdAt: receipt.creditedAt,
          creditDueAt: receipt.dueAt,
          // A session credit conversion always starts fresh (nothing paid
          // yet, only just issued) — the backend's `CreditReceiptResponse`
          // has no computed `creditStatus` of its own (unlike a single
          // Sale's receipt/detail), so this is the one status a brand-new
          // credit bill can honestly be.
          creditStatus: 'OPEN',
        );
        _completedSessionItems = receipt.items;
        _completedTickets = receipt.tickets;
        _completedTableSections = null;
        _completedSessionTableNumber = receipt.tableNumber;
        _completedSessionSubtotal = receipt.subtotal;
        _completedSessionTaxAmount = receipt.taxAmount;
        _completedSessionCustomerName = receipt.customerName;
        _paymentState = PaymentState.completed;
        _isSubmitting = false;
      });

      ref.read(customerDisplayProvider.notifier).broadcastIdle();

      if (mounted) {
        unawaited(_autoPrintSessionIfEnabled(context));
      }
    } catch (e) {
      debugPrint('Session credit submission failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.paymentScreenCreditSaleFailed('$e')),
            backgroundColor: PosTheme.errorRed,
          ),
        );
        setState(() {
          _paymentState = PaymentState.failed;
          _isSubmitting = false;
        });
      }
    }
  }

  /// Combined-table counterpart of [_submitSessionCredit] — converts every
  /// selected table's open bill to ONE customer's combined debt via
  /// `POST /api/pos/dining-sessions/credit-combined`
  /// ([DiningSessionsNotifier.creditCombined]). [widget.customerId] is
  /// always set before this screen is even reachable in credit mode — see
  /// `held_tickets_dialog.dart`/`open_ticket_page.dart`'s
  /// `_startCombinedCredit`, which prompts for a customer unconditionally
  /// (credit always needs one, regardless of
  /// `loyaltyCombinedRedeemEnabled` — that setting only governs whether
  /// repaying this debt later earns points).
  Future<void> _submitCombinedCredit({
    required DateTime dueDate,
    DateTime? expiresAt,
    String? notes,
  }) async {
    setState(() => _isSubmitting = true);
    try {
      final sessionIds = widget.sessionIds!;
      final receipt =
          await ref.read(diningSessionsProvider.notifier).creditCombined(
                sessionIds,
                customerId: _effectiveCustomerId!,
                dueDate: _isoDate(dueDate),
                expiresAt: expiresAt != null ? _isoDate(expiresAt) : null,
                notes: (notes != null && notes.isNotEmpty) ? notes : null,
              );

      if (!mounted) return;

      setState(() {
        _completedSale = SaleResponse(
          id: sessionIds.first,
          invoiceNumber: receipt.combinedBillNumber,
          status: 'CREDIT',
          grandTotal: receipt.grandTotal,
          paidAmount: 0,
          customerId: receipt.customerId,
          customerName: receipt.customerName,
          currency: receipt.currency,
          createdAt: receipt.creditedAt,
          creditDueAt: receipt.dueAt,
          // Same reasoning as _submitSessionCredit — a combined credit
          // conversion always starts fresh, nothing paid yet.
          creditStatus: 'OPEN',
        );
        _completedSessionItems = receipt.allItems;
        _completedTickets = null;
        _completedTableSections = receipt.tables;
        // Multi-table: each table gets its own heading via
        // _completedTableSections instead of one top-of-receipt Table row.
        _completedSessionTableNumber = null;
        _completedSessionSubtotal = receipt.subtotal;
        _completedSessionTaxAmount = receipt.taxAmount;
        _completedSessionCustomerName = receipt.customerName;
        _paymentState = PaymentState.completed;
        _isSubmitting = false;
      });

      ref.read(customerDisplayProvider.notifier).broadcastIdle();

      if (mounted) {
        unawaited(_autoPrintSessionIfEnabled(context));
      }
    } catch (e) {
      debugPrint('Combined credit submission failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.paymentScreenCreditSaleFailed('$e')),
            backgroundColor: PosTheme.errorRed,
          ),
        );
        setState(() {
          _paymentState = PaymentState.failed;
          _isSubmitting = false;
        });
      }
    }
  }

  /// Same `YYYY-MM-DD` formatting [SaleService.creditSale] uses — a local
  /// calendar date, not a UTC-shifted instant.
  String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  void _done() {
    // The cart was already cleared after the sale was submitted successfully.
    ref.read(customerDisplayProvider.notifier).broadcastIdle();
    RegisterNavigation.backToRegister(Navigator.of(context));
  }

  void _newSale() {
    // Return to the POS. The completed sale's waiting number remains active.
    ref.read(customerDisplayProvider.notifier).broadcastIdle();
    RegisterNavigation.backToRegister(Navigator.of(context));
  }

  /// Fetches the finalized sale's full receipt (subtotal/tax/discount/
  /// paid/change, all computed server-side) and stores it in
  /// [_completedReceipt]. This is the single source of truth the printed
  /// receipt must use — never re-derived from the cart or from
  /// [_displayTotal] alone, which is only ever the tax-inclusive grand
  /// total and carries no tax/discount breakdown of its own.
  Future<ReceiptResponse?> _fetchCompletedReceipt(int saleId) async {
    try {
      final raw = await ref.read(saleServiceProvider).getReceipt(saleId);
      final receipt = ReceiptResponse.fromJson(raw);
      if (mounted) setState(() => _completedReceipt = receipt);
      return receipt;
    } catch (e) {
      debugPrint('Receipt fetch failed (non-fatal): $e');
      return null;
    }
  }

  /// Returns [_completedReceipt] if it already loaded (the common case —
  /// the background fetch kicked off right after payment success usually
  /// finishes well before the cashier taps Print), otherwise fetches it
  /// fresh rather than letting the receipt print with cart-derived
  /// placeholder values.
  Future<ReceiptResponse?> _ensureCompletedReceipt() async {
    // A session settlement's `_completedSale.id` is the *session* id (or,
    // for a combined payment, just the first selected session's id), not a
    // Sale id (see _submitSessionPayment/_submitSessionCredit/
    // _submitCombinedPayment) — there is no `GET /sales/{id}/receipt` to
    // fetch, and the combined items are already in
    // [_completedSessionItems]. The Print button branches on
    // [_isSessionMode] directly instead of calling this method at all in
    // that case; this guard is a backstop against calling it by mistake.
    if (_isSessionMode) return null;
    final existing = _completedReceipt;
    if (existing != null) return existing;
    final saleId = _completedSale?.id;
    if (saleId == null) return null;
    return _fetchCompletedReceipt(saleId);
  }

  /// Reads Settings → POS → "Auto-print after payment"
  /// (`BusinessSettings.autoPrintReceipt`, off by default) fresh from the
  /// server each time — null if it couldn't be read.
  Future<bool?> _readAutoPrintSetting() async {
    try {
      final pos = await ref.read(settingsServiceProvider).getPosSettings();
      return pos['autoPrintReceipt'] as bool? ?? false;
    } on NetworkUnavailableException {
      try {
        final storeId =
            StoreScopedReads.currentStoreId ?? ref.read(activeStoreIdProvider) ?? 1;
        final cached =
            await ref.read(offlineDatabaseProvider).getCachedSettings(storeId);
        return cached?['autoPrintReceipt'] as bool? ?? false;
      } catch (_) {
        return false;
      }
    } catch (e) {
      debugPrint('Auto-print setting check failed (non-fatal): $e');
      return null;
    }
  }

  /// Runs one auto-print attempt (see [runAutoPrint]) while the completed
  /// screen shows "Printing…" and can't be left — the print needs this
  /// screen mounted (Khmer receipts are rasterized from its context), so
  /// leaving early used to skip the print silently. A failed print (printer
  /// missing/offline, render error, hung past the timeout) is reported via
  /// the app-level messenger, captured up front so the message still shows
  /// even if the screen is gone by then. Nothing is shown when the setting is
  /// off.
  Future<void> _runAutoPrint(
      BuildContext context, Future<PrintOutcome> Function() attemptPrint) async {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    // Set when the print fails because the chosen connection cannot work here (Bluetooth on Windows): shown instead of the
    // generic "check the printer" text, which would send the cashier looking at a printer that is not the problem.
    PrintOutcome? lastResult;
    setState(() => _autoPrintPhase = _AutoPrintPhase.checking);

    var outcome = AutoPrintOutcome.failed;
    try {
      outcome = await runAutoPrint(
        isEnabled: _readAutoPrintSetting,
        attemptPrint: () async {
          if (!mounted) return false;
          lastResult = await attemptPrint();
          return lastResult!.success;
        },
        onPrintStarted: () {
          if (mounted) {
            setState(() => _autoPrintPhase = _AutoPrintPhase.printing);
          }
        },
      );
    } finally {
      if (mounted) setState(() => _autoPrintPhase = _AutoPrintPhase.idle);
    }

    if (outcome == AutoPrintOutcome.failed) {
      final failedText = lastResult?.failureText(l10n, l10n.paymentScreenAutoPrintFailed) ??
          l10n.paymentScreenAutoPrintFailed;
      messenger.showSnackBar(SnackBar(
        content: Text(failedText),
        backgroundColor: PosTheme.errorRed,
        duration: const Duration(seconds: 6),
      ));
    }
  }

  /// Prints [saleId]'s receipt automatically, but only when the auto-print
  /// setting is on — see [_runAutoPrint].
  Future<void> _autoPrintIfEnabled(BuildContext context, int saleId) =>
      _runAutoPrint(context, () async {
        final drawerSettings =
            await ref.read(cashDrawerServiceProvider).loadSettings();
        if (!context.mounted) return (success: false, errorMessage: null);
        return ref.read(printServiceProvider).printReceipt(
              context,
              saleId,
              openCashDrawer: drawerSettings.shouldTriggerOnPrint(
                usedCash: _completedUsedCash,
              ),
            );
      });

  /// Local counterpart of [_autoPrintIfEnabled] for offline checkouts: uses the
  /// already-built [ReceiptResponse] instead of calling `GET /sales/0/receipt`.
  Future<void> _autoPrintOfflineReceipt(
    BuildContext context,
    ReceiptResponse receipt,
  ) =>
      _runAutoPrint(context, () async {
        final drawerSettings =
            await ref.read(cashDrawerServiceProvider).loadSettings();
        if (!context.mounted) return (success: false, errorMessage: null);
        final language = ref.read(appLanguageProvider);
        final l10n = AppLocalizations.of(context);
        final viewModel = ReceiptViewModel.fromReceiptResponse(
          receipt,
          language,
          l10n,
          exchangeRateKhrFallback: _rates['KHR']?.ratePerUsd,
          localKhrUsdRate: ref.read(khrUsdExchangeRateProvider),
        );
        return ref.read(printServiceProvider).printReceiptViewModel(
              context,
              viewModel,
              jobName: 'offline_${receipt.saleNumber ?? 'receipt'}',
              openCashDrawer: drawerSettings.shouldTriggerOnPrint(
                usedCash: _completedUsedCash,
              ),
            );
      });

  /// Session-settlement counterpart to [_autoPrintIfEnabled] — same
  /// Settings gate, but prints straight from [_completedSessionItems] via
  /// [ReceiptViewModel.fromSessionBill]/`printReceiptViewModel` instead of
  /// [PrintService.printReceipt]'s `GET /sales/{id}/receipt` fetch, since a
  /// session settlement has no single Sale id to fetch that for — the
  /// combined items are already fully known from the settlement response.
  Future<void> _autoPrintSessionIfEnabled(BuildContext context) =>
      _runAutoPrint(context, () => _printSessionReceipt(context));

  /// The business identity (name/address/phone/website) for a printed
  /// session receipt, or null when it cannot be read.
  ///
  /// Best-effort on purpose: a missing profile must not stop a receipt from
  /// printing. `companyProfileProvider` already falls back to the
  /// authenticated `/settings/business` endpoint, so a cashier without
  /// the Settings company view still gets the real name/address/phone rather than the
  /// app name.
  Future<Map<String, dynamic>?> _companyProfile() async {
    try {
      return await ref.read(companyProfileProvider.future);
    } catch (_) {
      return null;
    }
  }

  Future<PrintOutcome> _printSessionReceipt(BuildContext context) async {
    final items = _completedSessionItems;
    final sale = _completedSale;
    // Nothing settled to print — not a printer failure, so don't report one.
    if (items == null || sale == null) return (success: true, errorMessage: null);
    final language = ref.read(appLanguageProvider);
    final l10n = AppLocalizations.of(context);
    // The business identity for the printed header. A session settlement has
    // no single Sale to have carried it (unlike a per-sale receipt, whose
    // backend `ReceiptResponse` supplies name/address/phone), so it must come
    // from the company profile — without it this receipt printed the
    // hardcoded app name with no address or phone under it.
    final company = await _companyProfile();
    if (!mounted) return (success: false, errorMessage: null);
    final viewModel = ReceiptViewModel.fromSessionBill(
      language: language,
      l10n: l10n,
      items: items,
      tickets: _completedTickets,
      tableSections: _completedTableSections,
      total: sale.grandTotal,
      subtotal: _completedSessionSubtotal,
      taxAmount: _completedSessionTaxAmount,
      paidAmount: sale.paidAmount,
      invoiceNumber: sale.invoiceNumber,
      cashierName: ref.read(currentUserProvider)?.fullName ?? '',
      businessName: company?['businessName'] as String?,
      businessAddress: company?['address'] as String?,
      businessTaxIdLine: company?['taxIdLine'] as String?,
      businessPhone: company?['phone'] as String?,
      website: company?['website'] as String?,
      currency: sale.currency ?? _currency,
      tableNumber: _completedSessionTableNumber,
      // A session settlement always has a table, so it is dine-in unless a
      // different mode was captured at submit time (see _completedOrderMode).
      orderMode: _completedOrderMode ?? OrderMode.dineIn,
      saleDate: formatReceiptDate(DateTime.now()),
      saleTime: formatReceiptTime(DateTime.now()),
      // Same live rate the on-screen session receipt uses (see the
      // ReceiptPreviewScreen push above in _buildCompleted) — a session
      // settlement has no single Sale to have frozen a rate onto.
      exchangeRateKhr: _rates['KHR']?.ratePerUsd,
      discountAmount: _completedSessionDiscountAmount,
      redeemedRewardName: _completedSessionRedeemedRewardName,
      pointsRedeemed: _completedSessionPointsRedeemed,
      pointsEarned: _completedSessionPointsEarned,
      customerLoyaltyPoints: _completedSessionCustomerLoyaltyPoints,
      customerName: _completedSessionCustomerName,
    );
    final jobSuffix =
        widget.sessionId?.toString() ?? widget.sessionIds?.join('_') ?? '';
    final drawerSettings =
        await ref.read(cashDrawerServiceProvider).loadSettings();
    if (!context.mounted) return (success: false, errorMessage: null);
    return ref.read(printServiceProvider).printReceiptViewModel(
          context,
          viewModel,
          jobName: 'session_$jobSuffix',
          openCashDrawer: drawerSettings.shouldTriggerOnPrint(
            usedCash: _completedUsedCash,
          ),
        );
  }

  /// Prints the not-yet-paid bill from the checkout screen — works for the
  /// live walk-in cart, a single table's dining session, and a combined
  /// multi-table payment. Same document as every other pre-payment bill
  /// (`isBill`), whose Paid row shows 0 since nothing has been charged yet.
  Future<void> _printBillBeforePayment() async {
    final language = ref.read(appLanguageProvider);
    final l10n = AppLocalizations.of(context);
    final now = DateTime.now();
    final cashierName = ref.read(currentUserProvider)?.fullName ?? '';
    final localRate = ref.read(khrUsdExchangeRateProvider);
    final liveKhrRate = _rates['KHR']?.ratePerUsd;

    final ReceiptViewModel receipt;
    final String jobName;
    if (_isSessionMode) {
      final items = widget.sessionItems ?? const <DiningSessionBillItem>[];
      if (items.isEmpty) return;
      final company = await _companyProfile();
      if (!mounted) return;

      final openSessions = ref.read(diningSessionsProvider).sessions;
      final byId = {for (final s in openSessions) s.id: s};
      final sessionIds = widget.sessionIds;
      List<TableBillSection>? tableSections;
      List<BillTicketSummary>? tickets;
      String? tableNumber;
      String? customerName;

      if (sessionIds != null && sessionIds.isNotEmpty) {
        final matched = [
          for (final id in sessionIds)
            if (byId[id] != null) byId[id]!,
        ];
        if (matched.isNotEmpty) {
          tableSections = [
            for (final s in matched)
              TableBillSection(
                sessionId: s.id,
                tableId: s.tableId,
                tableNumber: s.tableNumber,
                saleIds: s.orders.map((o) => o.saleId).toList(),
                items: s.openBill?.items ?? const <DiningSessionBillItem>[],
                tickets: s.openBill?.tickets ?? const <BillTicketSummary>[],
                subtotal: s.openBill?.subtotal ?? 0,
                taxAmount: s.openBill?.taxAmount ?? 0,
                grandTotal: s.openBill?.grandTotal ?? 0,
              ),
          ];
          customerName = matched
              .map((s) => s.openBill?.customerName)
              .firstWhere((n) => n != null && n.isNotEmpty, orElse: () => null);
        }
        jobName = 'combined_bill_${sessionIds.join('_')}';
      } else {
        final session = widget.sessionId != null ? byId[widget.sessionId!] : null;
        tableNumber = session?.tableNumber;
        tickets = session?.openBill?.tickets;
        customerName = session?.openBill?.customerName;
        jobName = 'session_bill_${widget.sessionId ?? ''}';
      }

      final subtotal = widget.sessionSubtotal ??
          items.fold<double>(0, (sum, item) => sum + item.lineTotal);
      receipt = ReceiptViewModel.fromSessionBill(
        language: language,
        l10n: l10n,
        items: items,
        tickets: tickets,
        tableSections: tableSections,
        subtotal: subtotal,
        taxAmount: _sessionTaxAmount,
        discountAmount: _sessionDiscountAmount + _sessionLoyaltyAmount,
        total: _displayTotal,
        paidAmount: 0,
        invoiceNumber: sessionIds != null
            ? 'Combined #${sessionIds.join('+')}'
            : 'Session #${widget.sessionId ?? ''}',
        cashierName: cashierName,
        businessName: company?['businessName'] as String?,
        businessAddress: company?['address'] as String?,
        businessTaxIdLine: company?['taxIdLine'] as String?,
        businessPhone: company?['phone'] as String?,
        website: company?['website'] as String?,
        currency: _currency,
        saleDate: formatReceiptDate(now),
        saleTime: formatReceiptTime(now),
        tableNumber: tableNumber,
        orderMode: OrderMode.dineIn,
        exchangeRateKhr: liveKhrRate,
        localKhrUsdRate: localRate,
        isBill: true,
        isDineIn: true,
        redeemedRewardName: _sessionRedeemedReward == null
            ? null
            : (language == AppLanguage.km &&
                    (_sessionRedeemedReward!.nameKm?.isNotEmpty ?? false)
                ? _sessionRedeemedReward!.nameKm
                : _sessionRedeemedReward!.nameEn),
        customerName: customerName,
      );
    } else {
      final cart = ref.read(cartProvider);
      if (cart.items.isEmpty) return;
      final company = await _companyProfile();
      if (!mounted) return;
      receipt = ReceiptViewModel.fromCart(
        language: language,
        l10n: l10n,
        items: cart.items,
        subtotal: cart.total,
        discountAmount: cart.discountAmount + cart.loyalty,
        taxAmount: cart.taxAmount,
        total: _displayTotal,
        paidAmount: 0,
        invoiceNumber: '',
        cashierName: cashierName,
        businessName: company?['businessName'] as String?,
        businessAddress: company?['address'] as String?,
        businessTaxIdLine: company?['taxIdLine'] as String?,
        businessPhone: company?['phone'] as String?,
        website: company?['website'] as String?,
        currency: _currency,
        saleDate: formatReceiptDate(now),
        saleTime: formatReceiptTime(now),
        tableNumber: ref.read(tableSelectionProvider)?.tableNumber,
        orderMode: cart.orderMode,
        isBill: true,
        showUnpaidNotice: false,
        // Settings' display rate, else the checkout's own KHR tender rate, so
        // the Total $ row still shows when no display rate was saved.
        localKhrUsdRate: localRate ?? liveKhrRate,
        isDineIn: cart.orderMode == OrderMode.dineIn,
      );
      jobName = 'checkout_bill';
    }

    final result = await ref.read(printServiceProvider).printReceiptViewModel(
          context,
          receipt,
          jobName: jobName,
          scaleOffset: ref.read(printFontScaleOffsetProvider),
        );
    if (!mounted) return;
    final ok = result.success;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok
            ? context.l10n.heldTicketsPrintBill
            : result.failureText(context.l10n, context.l10n.printerPrintFailed)),
        backgroundColor: ok ? null : PosTheme.errorRed,
      ),
    );
  }

  /// Show dialog to edit a split's amount.
  Future<void> _showAmountEditor(int index) async {
    final split = _splits[index];
    final ctl = TextEditingController(text: split.amount.toStringAsFixed(2));
    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => HeaderedAlertDialog(
        title: Text(
            ctx.l10n.paymentScreenSplitAmountTitle((index + 1).toString())),
        content: TextField(
          controller: ctl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))
          ],
          decoration: InputDecoration(
            prefixText: '${currencySymbol(_currency)} ',
            border: const OutlineInputBorder(),
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(ctx.l10n.commonCancel)),
          ElevatedButton(
            onPressed: () {
              final amt = double.tryParse(ctl.text) ?? 0;
              Navigator.pop(ctx, amt);
            },
            child: Text(ctx.l10n.commonApply),
          ),
        ],
      ),
    );
    if (result != null && mounted) {
      _updateSplitAmount(index, result.clamp(0, _displayTotal));
    }
    ctl.dispose();
  }

  // ═══════════════════════════════════════════════════════════════
  // BUILD
  // ═══════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    // Blocks the system back gesture while the auto-print attempt is running
    // (see _runAutoPrint) — the AppBar arrow and New Sale button are
    // disabled separately below.
    return PopScope(
      canPop: !_autoPrintBusy,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop || _paymentState == PaymentState.completed) return;
        final display = ref.read(customerDisplayProvider.notifier);
        if (_isSessionMode) {
          display.broadcastIdle();
        } else {
          final cart = ref.read(cartProvider);
          display.broadcastCartState(
            cart,
            currencySymbol: currencySymbol(_currency),
          );
        }
      },
      child: Scaffold(
        backgroundColor: PosTheme.backgroundPageOf(context),
        appBar: _buildAppBar(),
        // Every payment action is blocked while this terminal's store differs from the selected one.
        body: Column(
          children: [
            const TerminalStoreBanner(),
            Expanded(
              child: AbsorbPointer(
                absorbing: ref.watch(terminalStoreMismatchProvider) != null,
                child: _buildBody(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    String title;
    switch (_paymentState) {
      case PaymentState.idle:
        title = context.l10n.posCheckout;
        break;
      case PaymentState.splitting:
        title = context.l10n.paymentScreenSplitPayment;
        break;
      case PaymentState.completed:
        title = context.l10n.paymentScreenPaymentComplete;
        break;
      case PaymentState.failed:
        title = context.l10n.paymentScreenPaymentFailed;
        break;
    }
    return AppBar(
      title: Text(title),
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: _autoPrintBusy
            ? null
            : () {
                if (_paymentState == PaymentState.completed) {
                  RegisterNavigation.backToRegister(Navigator.of(context));
                } else {
                  Navigator.of(context).pop();
                }
              },
      ),
      // No backgroundColor/foregroundColor override here — this bar uses
      // the shared branded-green AppBarTheme (see PosTheme.lightTheme /
      // darkTheme) so it stays consistent with the rest of the app.
      elevation: 0.5,
      actions: [
        if (_paymentState == PaymentState.splitting && _splits.length > 1)
          TextButton(
            onPressed: _resetSplits,
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            child: Text(context.l10n.commonReset),
          ),
      ],
    );
  }

  Widget _buildBody() {
    switch (_paymentState) {
      case PaymentState.idle:
      case PaymentState.splitting:
        return _buildTwoColumn();
      case PaymentState.completed:
        return _buildCompleted();
      case PaymentState.failed:
        return _buildFailed();
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // 2-COLUMN: Left = Cart Items , Right = Payment / Splits
  // ═══════════════════════════════════════════════════════════════
  Widget _buildTwoColumn() {
    final cart = ref.watch(cartProvider);
    final isIdle = _paymentState == PaymentState.idle;
    // See [PaymentScreen.sessionItems]'s doc comment — session/combined
    // mode settles a table's whole bill, not the live local cart, so the
    // panel below must source its item count/list/empty-check from there
    // instead of `cart` whenever it's set.
    final sessionItems = widget.sessionItems;
    final displayItemCount = sessionItems?.length ?? cart.items.length;
    final displayIsEmpty = sessionItems?.isEmpty ?? cart.items.isEmpty;
    // Same "no live local cart in session mode" reasoning as sessionItems
    // above, but for the subtotal/discount/loyalty totals row — see
    // [PaymentScreen.sessionSubtotal]'s doc comment.
    final displaySubtotal =
        _isSessionMode ? (widget.sessionSubtotal ?? 0) : cart.total;
    final displayDiscount =
        _isSessionMode ? _sessionDiscountAmount : cart.discountAmount;
    final displayLoyalty =
        _isSessionMode ? _sessionLoyaltyAmount : cart.loyalty;
    final displayTax = _isSessionMode ? _sessionTaxAmount : cart.taxAmount;

    final Widget cartColumn = Container(
      color: PosTheme.backgroundCardOf(context),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(
                border: Border(
                    bottom:
                        BorderSide(color: PosTheme.dividerColorOf(context)))),
            child: Row(children: [
              Icon(Icons.shopping_cart,
                  size: 18, color: PosTheme.textSecondaryOf(context)),
              const SizedBox(width: 8),
              Text(
                  context.l10n.paymentScreenCartCount(
                      displayItemCount.toString()),
                  style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                  ]),
                ),
                Expanded(
                  child: displayIsEmpty
                      ? Center(
                          child: Text(context.l10n.posEmptyCart,
                              style: TextStyle(
                                  color: PosTheme.textHintOf(context))))
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 8),
                          itemCount: displayItemCount,
                          itemBuilder: (ctx, i) => sessionItems != null
                              ? _sessionItemRow(sessionItems[i])
                              : _cartItemRow(cart.items[i]),
                        ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  decoration: BoxDecoration(
                      border: Border(
                          top: BorderSide(
                              color: PosTheme.dividerColorOf(context)))),
                  child: Column(children: [
                    _calcRow(context.l10n.cartSubtotal,
                        formatAmount(displaySubtotal, _currency)),
                    if (displayDiscount > 0)
                      _calcRow(context.l10n.cartDiscount,
                          '-${formatAmount(displayDiscount, _currency)}',
                          valueColor: PosTheme.errorRed),
                    if (displayLoyalty > 0)
                      _calcRow(context.l10n.loyaltyRewardDiscountLabel,
                          '-${formatAmount(displayLoyalty, _currency)}',
                          valueColor: PosTheme.errorRed),
                    // Only when tax is actually charged.
                    if (displayTax > 0)
                      _calcRow(context.l10n.cartTax,
                          formatAmount(displayTax, _currency)),
                    const Divider(height: 16),
                    _calcRow(context.l10n.cartTotal,
                        formatAmount(_displayTotal, _currency),
                        bold: true, large: true),
                    if (_canPickCustomer) _buildSessionCustomerButton(),
                    if (_effectiveCustomerId != null &&
                        (ref.watch(currentUserProvider)?.hasModule(ModuleKeys.customersLoyalty) ?? true))
                      _buildLoyaltySection(cart, displaySubtotal),
                  ]),
                ),
              ],
            ),
          );

    final Widget paymentPanel = isIdle ? _rightIdle() : _rightSplitPanel();

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 840) {
          return Row(
            children: [
              Expanded(flex: 5, child: cartColumn),
              VerticalDivider(
                  width: 1, color: PosTheme.dividerColorOf(context)),
              Expanded(flex: 5, child: paymentPanel),
            ],
          );
        }
        return Column(
          children: [
            Material(
              color: PosTheme.backgroundCardOf(context),
              child: ExpansionTile(
                leading: Icon(Icons.shopping_cart_outlined,
                    color: PosTheme.primaryGreen),
                title: Text(
                  context.l10n.paymentScreenCartCount(
                      displayItemCount.toString()),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                trailing: Text(
                  formatAmount(_displayTotal, _currency),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: PosTheme.primaryGreen,
                  ),
                ),
                children: [
                  SizedBox(height: 240, child: cartColumn),
                ],
              ),
            ),
            Divider(height: 1, color: PosTheme.dividerColorOf(context)),
            Expanded(child: paymentPanel),
          ],
        );
      },
    );
  }

  Widget _cartItemRow(CartItem item) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: PosTheme.primaryGreen.withOpacity(0.1),
                borderRadius: BorderRadius.circular(6)),
            child: Text('${item.qty}',
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    color: PosTheme.primaryGreen)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.product.localizedName(ref.watch(appLanguageProvider)),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w500),
                ),
                // Show the modifier's own price before the combined
                // (base + modifier) total on the right, so the cashier can
                // see what the modifier actually added.
                if (item.modifierPriceDelta != 0)
                  Text(
                    context.l10n.paymentScreenBaseModifierLine(
                      formatAmount(item.product.price, _currency),
                      formatAmount(item.modifierPriceDelta, _currency),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 11, color: PosTheme.textHintOf(context)),
                  ),
                if (item.modifierSummaryText.isNotEmpty)
                  Text(
                    item.modifierSummaryText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 11,
                        color: PosTheme.textHintOf(context),
                        fontStyle: FontStyle.italic),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(formatAmount(item.lineTotal, _currency),
              style:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
        ]),
      );

  /// Session/combined-mode counterpart to [_cartItemRow] — same layout
  /// (qty badge, name, optional modifier line, trailing line total), but
  /// reading straight from the bill's own [DiningSessionBillItem] instead
  /// of a [CartItem]/[Product], since a session settlement has no local
  /// cart to read those from. See [PaymentScreen.sessionItems].
  Widget _sessionItemRow(DiningSessionBillItem item) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: PosTheme.primaryGreen.withOpacity(0.1),
                borderRadius: BorderRadius.circular(6)),
            child: Text(
                formatQuantity(item.quantity),
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    color: PosTheme.primaryGreen)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.productNameEn ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w500),
                ),
                if ((item.modifierSummary ?? '').isNotEmpty)
                  Text(
                    item.modifierSummary!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 11,
                        color: PosTheme.textHintOf(context),
                        fontStyle: FontStyle.italic),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(formatAmount(item.lineTotal, _currency),
              style:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _calcRow(String label, String value,
          {Color? valueColor, bool bold = false, bool large = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child:
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(label,
              style: TextStyle(
                  fontSize: large ? 15 : 13,
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                  color: PosTheme.textSecondaryOf(context))),
          Text(value,
              style: TextStyle(
                  fontSize: large ? 20 : 14,
                  fontWeight: FontWeight.w800,
                  color: valueColor ?? PosTheme.textPrimaryOf(context))),
        ]),
      );

  /// The customer button on a single table's Pay Bill (see
  /// [_canPickCustomer]): shows whoever this bill is for — the first ticket's
  /// customer unless another was picked — or "Select customer" when no ticket
  /// has one, and opens the customer picker. Picking is optional; leaving it
  /// alone changes nothing.
  Widget _buildSessionCustomerButton() {
    final lang = ref.watch(appLanguageProvider);
    final customerId = _effectiveCustomerId;
    final String label;
    if (customerId == null) {
      label = context.l10n.cartSelectCustomer;
    } else {
      final fallback = context.l10n.cartPanelCustomerFallback('$customerId');
      label = ref.watch(customerByIdProvider(customerId)).when(
            data: (customer) => customer?.localizedName(lang) ?? fallback,
            loading: () => fallback,
            error: (_, __) => fallback,
          );
    }
    // Not once the payment has started — a reward, a card approval or a
    // split may already be tied to whoever the bill was for.
    final enabled = _paymentState == PaymentState.idle && !_isSubmitting;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          key: const ValueKey('payment-session-customer-button'),
          icon: const Icon(Icons.person_outline, size: 18),
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          onPressed: enabled ? _pickSessionCustomer : null,
          style: _outlinedActionStyle(context),
        ),
      ),
    );
  }

  /// Opens the customer picker for [_buildSessionCustomerButton] and makes
  /// the pick the customer of this bill. Cancelling changes nothing, and the
  /// picker hides "Walk-in (no customer)" — a customer already on a ticket
  /// can be replaced, not removed.
  Future<void> _pickSessionCustomer() async {
    final result =
        await showCustomerPickerDialog(context, ref, allowWalkIn: false);
    if (!mounted || result == null || result.customerId == null) return;
    final picked = result.customerId!;
    if (picked == _effectiveCustomerId) return;

    // A reward redeemed for the previous customer was paid for with THEIR
    // points and can't move to someone else — take it back off the bill
    // (same as the "clear reward" button) before switching.
    final hadReward = _sessionRedeemedReward != null;
    final refund = hadReward ? _sessionLoyaltyAmount : 0.0;
    setState(() {
      _pickedCustomerId = picked;
      if (hadReward) {
        _sessionRedeemedReward = null;
        _sessionLoyaltyAmount = 0;
        _displayTotal += refund;
      }
    });
    ref.invalidate(customerByIdProvider(picked));
    if (hadReward) {
      _resetSplits();
      _broadcastAmountDue();
      _refreshSessionBill();
    }
  }

  /// Points balance + redeem/remove-reward row, shown only once a customer
  /// is attached (checkout can't redeem points for a walk-in). Resolves the
  /// live balance via [customerByIdProvider] rather than trusting any
  /// locally-cached figure, since it can change between screens.
  ///
  /// Session/combined-session mode tracks its own redeemed reward in
  /// [_sessionRedeemedReward]/[_sessionLoyaltyAmount] instead of
  /// `cartProvider` — that provider has no meaningful state for a table
  /// settlement (see [PaymentScreen.sessionItems]'s doc comment), so
  /// reading `cart.redeemedRewardId` here would show whatever reward
  /// happened to be left over from an unrelated walk-in sale, and
  /// [displaySubtotal] (not `cart.total`) is what a PERCENT reward's
  /// discount must be resolved against for this bill.
  Widget _buildLoyaltySection(CartState cart, double displaySubtotal) {
    final isOnline = ref.watch(connectivityStatusProvider).online;
    final customerAsync =
        ref.watch(customerByIdProvider(_effectiveCustomerId!));
    final points = customerAsync.valueOrNull?.loyaltyPoints;
    final redeemedRewardId =
        _isSessionMode ? _sessionRedeemedReward?.id : cart.redeemedRewardId;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          if (points != null)
            Text(context.l10n.loyaltyPointsBalance('$points'),
                style: TextStyle(
                    fontSize: 12, color: PosTheme.textSecondaryOf(context))),
          if (redeemedRewardId != null)
            TextButton(
              onPressed: () {
                if (_isSessionMode) {
                  final refund = _sessionLoyaltyAmount;
                  setState(() {
                    _sessionRedeemedReward = null;
                    _sessionLoyaltyAmount = 0;
                    _displayTotal += refund;
                  });
                  // Replaces the estimate above with the backend's exact figure
                  // (tax rises back when the reward comes off).
                  _refreshSessionBill();
                } else {
                  // The cart prices its own total, reward and tax included —
                  // take it from there once the reward is cleared, then
                  // rebalance any split rows against it.
                  ref.read(cartProvider.notifier).clearReward();
                  setState(
                      () => _displayTotal = ref.read(cartProvider).finalTotal);
                }
                _resetSplits();
                _broadcastAmountDue();
              },
              child: Text(context.l10n.loyaltyClearRewardButton),
            )
          else
            TextButton(
              onPressed: !isOnline
                  ? null
                  : () async {
                final result = await showRewardPickerDialog(
                  context,
                  customerId: _effectiveCustomerId!,
                  subtotal: displaySubtotal,
                );
                if (result != null) {
                  if (_isSessionMode) {
                    setState(() {
                      _sessionRedeemedReward = result.reward;
                      _sessionLoyaltyAmount = result.discountAmount;
                      _displayTotal -= result.discountAmount;
                    });
                    // The reward comes off before tax, so the real saving is a
                    // little more than its face value: the backend's exact
                    // figure replaces the estimate above.
                    _refreshSessionBill(reward: result.reward);
                  } else {
                    ref
                        .read(cartProvider.notifier)
                        .applyReward(result.reward, result.discountAmount);
                    // The cart prices its own total with the reward taken off
                    // before tax.
                    setState(() =>
                        _displayTotal = ref.read(cartProvider).finalTotal);
                  }
                  _resetSplits();
                  _broadcastAmountDue();
                }
              },
              child: Text(context.l10n.loyaltyRedeemRewardButton),
            ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // RIGHT PANEL: IDLE
  // ═══════════════════════════════════════════════════════════════
  Widget _rightIdle() => Container(
        color: PosTheme.backgroundPageOf(context),
        // Scrollable so the cash field, quick-cash chips and action buttons
        // remain reachable instead of overflowing when the keyboard opens
        // and shrinks the available height (Spacers below can only shrink
        // to zero — they can't reclaim space from the fixed-height content).
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(children: [
            const SizedBox(height: 8),
            // ── Large total ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Column(children: [
                Text(formatAmount(_displayTotal, _currency),
                    style: TextStyle(
                        fontSize: 48,
                        fontWeight: FontWeight.w800,
                        color: PosTheme.textPrimaryOf(context))),
                const SizedBox(height: 6),
                Text(context.l10n.paymentScreenTotalDue,
                    style: TextStyle(
                        fontSize: 14,
                        color: PosTheme.textSecondaryOf(context))),
              ]),
            ),
            const SizedBox(height: 18),
            // ── Payment method selector (Cash / Card / KHQR / ABA / ...) ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: _activePaymentMethods(ensureIncluded: _selectedMethod)
                    .map((m) {
                  final selected = _selectedMethod == m;
                  return ChoiceChip(
                    key: ValueKey('payment-method-${m.code}'),
                    avatar: Icon(
                      m.icon,
                      size: 16,
                      color: selected ? Colors.white : m.color,
                    ),
                    label: Text(
                      m.label(context.l10n),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: selected
                            ? Colors.white
                            : PosTheme.textPrimaryOf(context),
                      ),
                    ),
                    selected: selected,
                    selectedColor: m.color,
                    showCheckmark: false,
                    onSelected: (_) {
                      setState(() {
                        _selectedMethod = m;
                        if (m != PaymentMethod.cash) {
                          _cashReceived = null;
                          _cashReceivedRaw = null;
                          _cashReceivedCtl.clear();
                        }
                      });
                    },
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 18),
            if (_selectedMethod == PaymentMethod.cash) ...[
            // ── Cash received + change calculator ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Flexible so a long localized label (or a narrow
                      // window) shrinks/ellipsizes instead of pushing the
                      // currency pills off the right edge of the panel.
                      Flexible(
                        child: Text(context.l10n.paymentScreenCashReceived,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: PosTheme.textSecondaryOf(context))),
                      ),
                      // Paid in $ or paid in ៛ — whichever the customer
                      // actually handed over. Horizontally scrollable so a
                      // narrow window can still reach every pill instead of
                      // overflowing the row.
                      Flexible(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            reverse: true,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: (_rates.keys.toList()
                                    ..sort((a, b) => a == _currency ? -1 : 1))
                                  .map((code) {
                                final selected = code == _tenderCurrency;
                                return Padding(
                                  padding: const EdgeInsets.only(left: 14),
                                  // Own hover state: the pill's fill is an opaque
                                  // Container, which would hide an InkWell's tint.
                                  child: HoverBuilder(
                                    builder: (context, hovered) {
                                      // Selected is already the solid main color,
                                      // so hover darkens it; unselected picks up a
                                      // main-color tint, border and label.
                                      final fill = selected
                                          ? (hovered
                                              ? Color.alphaBlend(
                                                  Colors.black
                                                      .withValues(alpha: 0.08),
                                                  PosTheme.primaryGreen)
                                              : PosTheme.primaryGreen)
                                          : (hovered
                                              ? Color.alphaBlend(
                                                  PosTheme.primaryGreen
                                                      .withValues(alpha: 0.10),
                                                  PosTheme.backgroundCardOf(
                                                      context))
                                              : PosTheme.backgroundCardOf(
                                                  context));
                                      return GestureDetector(
                                        onTap: () => _setTenderCurrency(code),
                                        child: AnimatedContainer(
                                          duration:
                                              const Duration(milliseconds: 150),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 14, vertical: 8),
                                          decoration: BoxDecoration(
                                            color: fill,
                                            borderRadius: BorderRadius.circular(
                                                PosTheme.radiusPill),
                                            border: Border.all(
                                                width: selected ? 2 : 1,
                                                color: selected
                                                    ? fill
                                                    : hovered
                                                        ? PosTheme.primaryGreen
                                                        : PosTheme
                                                            .borderColorOf(
                                                                context)),
                                          ),
                                          child: Text(
                                            '${_rates[code]?.symbol ?? code} $code',
                                            style: TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                                color: selected
                                                    ? PosTheme.onPrimaryOf(
                                                        PosTheme.primaryGreen)
                                                    : hovered
                                                        ? PosTheme.primaryGreen
                                                        : PosTheme
                                                            .textSecondaryOf(
                                                                context)),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _cashReceivedCtl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(_tenderCurrency == 'KHR'
                          ? RegExp(r'^\d*')
                          : RegExp(r'^\d*\.?\d{0,2}'))
                    ],
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w700),
                    decoration: InputDecoration(
                      isDense: true,
                      prefixText: _rates[_tenderCurrency]?.symbol ??
                          currencySymbol(_tenderCurrency),
                      hintText: _tenderCurrency == 'KHR' ? '0' : '0.00',
                      border: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(PosTheme.radiusMedium),
                      ),
                    ),
                    onChanged: _onCashReceivedChanged,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _quickCashAmounts().map((amount) {
                      final totalInTender =
                          _convert(_displayTotal, _currency, _tenderCurrency);
                      final tolerance = _tenderCurrency == 'KHR' ? 50 : 0.01;
                      final isExact =
                          (amount - totalInTender).abs() < tolerance;
                      return SizedBox(
                        width: 82,
                        height: 44,
                        child: ElevatedButton(
                          onPressed: () =>
                              _selectCashReceived(amount.toDouble()),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isExact
                                ? PosTheme.primaryGreen
                                : PosTheme.backgroundCardOf(context),
                            foregroundColor: isExact
                                ? PosTheme.onPrimaryOf(PosTheme.primaryGreen)
                                : PosTheme.textPrimaryOf(context),
                            side: BorderSide(
                                color: isExact
                                    ? PosTheme.primaryGreen
                                    : PosTheme.borderColorOf(context)),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(PosTheme.radiusSmall),
                            ),
                            padding: EdgeInsets.zero,
                            elevation: 0,
                          ).copyWith(
                            // Main-color hover/press tint over the button's
                            // own fill; the solid main-color "Exact" chip
                            // darkens instead, since a main-color tint would
                            // be invisible on itself.
                            overlayColor: mainColorOverlay(
                                isExact ? Colors.black : PosTheme.primaryGreen),
                            side: mainColorHoverSide(isExact
                                ? PosTheme.primaryGreen
                                : PosTheme.borderColorOf(context)),
                          ),
                          child: Text(
                            isExact
                                ? context.l10n.paymentScreenExact
                                : formatAmount(amount, _tenderCurrency),
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  if (_cashReceived != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: (_amountShort > 0
                                ? PosTheme.warningAmber
                                : PosTheme.primaryGreen)
                            .withOpacity(0.1),
                        borderRadius:
                            BorderRadius.circular(PosTheme.radiusMedium),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              _amountShort > 0
                                  ? context.l10n.paymentScreenShort
                                  : context.l10n.receiptChange,
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: _amountShort > 0
                                      ? PosTheme.warningAmber
                                      : PosTheme.primaryGreen),
                            ),
                          ),
                          _dualCurrencyAmount(
                            _amountShort > 0 ? _amountShort : _changeDue,
                            color: _amountShort > 0
                                ? PosTheme.warningAmber
                                : PosTheme.primaryGreen,
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),
            // ── Action buttons ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.money, size: 22),
                  label: Text(context.l10n.paymentScreenChargeCash,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w700)),
                  onPressed: _isSubmitting ? null : _chargeCash,
                  style: ElevatedButton.styleFrom(
                      backgroundColor: PosTheme.primaryGreen,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(PosTheme.radiusMedium))),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.call_split, size: 22),
                  label: Text(context.l10n.paymentScreenSplitPayment,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w700)),
                  onPressed: _enterSplitMode,
                  style: ElevatedButton.styleFrom(
                      backgroundColor: PosTheme.accentBlue,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(PosTheme.radiusMedium))),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.payment, size: 22),
                  label: Text(context.l10n.paymentScreenPayFullAmount,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w700)),
                  onPressed: _isSubmitting ? null : _payFullAmount,
                  style: ElevatedButton.styleFrom(
                      backgroundColor: PosTheme.accentBlue,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(PosTheme.radiusMedium))),
                ),
              ),
            ),
            ] else ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: _selectedMethod.color.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
                    border: Border.all(
                      color: _selectedMethod.color.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(_selectedMethod.icon,
                          size: 28, color: _selectedMethod.color),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _selectedMethod.label(context.l10n),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: PosTheme.textPrimaryOf(context),
                          ),
                        ),
                      ),
                      _dualCurrencyAmount(
                        _displayTotal,
                        color: _selectedMethod.color,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: ElevatedButton.icon(
                    key: const ValueKey('payment-charge-selected-method'),
                    icon: Icon(_selectedMethod.icon, size: 22),
                    label: Text(
                      '${_selectedMethod.label(context.l10n)} · ${formatAmount(_displayTotal, _currency)}',
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                    onPressed: _isSubmitting ? null : _payFullAmount,
                    style: ElevatedButton.styleFrom(
                        backgroundColor: _selectedMethod.color,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(PosTheme.radiusMedium))),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.call_split, size: 22),
                    label: Text(context.l10n.paymentScreenSplitPayment,
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w700)),
                    onPressed: _enterSplitMode,
                    style: ElevatedButton.styleFrom(
                        backgroundColor: PosTheme.accentBlue,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(PosTheme.radiusMedium))),
                  ),
                ),
              ),
            ],
            // Pay Later (sell on credit) has no manager-approval path: hidden without POS_REGISTER_PAY_LATER.
            if (PosAccess.canPayLater(ref.watch(currentUserProvider))) ...[
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.schedule, size: 22),
                    label: Text(context.l10n.paymentScreenPayLater,
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w700)),
                    onPressed: _startCreditSale,
                    style: _outlinedActionStyle(context),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: OutlinedButton.icon(
                  key: const ValueKey('payment-print-bill'),
                  icon: const Icon(Icons.print, size: 22),
                  label: Text(context.l10n.heldTicketsPrintBill,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w700)),
                  onPressed: _printBillBeforePayment,
                  style: _outlinedActionStyle(context),
                ),
              ),
            ),
            const SizedBox(height: 24),
          ]),
        ),
      );

  // ═══════════════════════════════════════════════════════════════
  // RIGHT PANEL: SPLITTING
  // ═══════════════════════════════════════════════════════════════
  Widget _rightSplitPanel() {
    final remaining = _displayTotal - _totalPaid;
    return Container(
      color: PosTheme.backgroundPageOf(context),
      child: Column(children: [
        // Header: total + counter
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          color: PosTheme.backgroundCardOf(context),
          child: Row(children: [
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(
                      context.l10n.paymentScreenTotalLabel(
                          formatAmount(_displayTotal, _currency)),
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 18)),
                  Text(
                      remaining > 0
                          ? context.l10n.paymentScreenRemainingLabel(
                              formatAmount(remaining, _currency))
                          : context.l10n.paymentScreenAllPaid,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight:
                              remaining > 0 ? FontWeight.w500 : FontWeight.w700,
                          color: remaining > 0
                              ? PosTheme.warningTextOf(context)
                              : PosTheme.primaryGreen)),
                ])),
            // +/- counter
            Container(
              decoration: BoxDecoration(
                  border: Border.all(color: PosTheme.borderColorOf(context)),
                  borderRadius: BorderRadius.circular(PosTheme.radiusMedium)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                    icon: const Icon(Icons.remove, size: 18),
                    onPressed: _splits.length > 1 ? _decreaseSplits : null),
                SizedBox(
                    width: 36,
                    child: Text('${_splits.length}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 15))),
                IconButton(
                    icon: const Icon(Icons.add, size: 18),
                    onPressed: _splits.length < 6 ? _increaseSplits : null),
              ]),
            ),
          ]),
        ),
        const Divider(height: 1),
        // Split rows
        Expanded(
            child: ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: _splits.length,
          itemBuilder: (ctx, i) => _splitRow(i),
        )),
        // Bottom bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          color: PosTheme.backgroundCardOf(context),
          child: SafeArea(
              child: SizedBox(
            width: double.infinity,
            height: 50,
            child: _allPaid
                ? ElevatedButton.icon(
                    icon: const Icon(Icons.check_circle, size: 22),
                    label: Text(context.l10n.commonDone,
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w700)),
                    onPressed: _isSubmitting ? null : _submitSaleToBackend,
                    style: ElevatedButton.styleFrom(
                        backgroundColor: PosTheme.primaryGreen,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(PosTheme.radiusMedium))),
                  )
                : Row(children: [
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                          Text(context.l10n.paymentScreenRemaining,
                              style: TextStyle(
                                  fontSize: 11,
                                  color: PosTheme.textSecondaryOf(context))),
                          Text(formatAmount(remaining, _currency),
                              style: const TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.w800)),
                        ])),
                    Text(
                        context.l10n.paymentScreenOfAmount(
                            formatAmount(_displayTotal, _currency)),
                        style: TextStyle(
                            fontSize: 13,
                            color: PosTheme.textSecondaryOf(context))),
                  ]),
          )),
        ),
      ]),
    );
  }

  Widget _splitRow(int index) {
    final sp = _splits[index];
    final processing = index == _processingIndex;
    final paid = sp.status == SplitStatus.authorized;
    final canCharge = !paid && _processingIndex < 0;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
            color: paid
                ? PosTheme.primaryGreen
                : (processing
                    ? sp.method.color
                    : PosTheme.borderColorOf(context)),
            width: paid || processing ? 1.5 : 1),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
                color: paid
                    ? PosTheme.primaryGreen
                    : sp.method.color.withOpacity(0.1),
                shape: BoxShape.circle),
            alignment: Alignment.center,
            child: paid
                ? const Icon(Icons.check, size: 18, color: Colors.white)
                : Text('${index + 1}',
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: sp.method.color)),
          ),
          const SizedBox(width: 10),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                paid
                    ? Row(children: [
                        Icon(sp.method.icon,
                            size: 14, color: PosTheme.primaryGreen),
                        const SizedBox(width: 4),
                        Text(sp.method.label(context.l10n),
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: PosTheme.primaryGreen)),
                        const Spacer(),
                        Icon(Icons.check_circle,
                            size: 13, color: PosTheme.primaryGreen),
                        const SizedBox(width: 3),
                        Text(context.l10n.receiptPaid,
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: PosTheme.primaryGreen)),
                      ])
                    : SizedBox(
                        height: 30,
                        child: DropdownButtonHideUnderline(
                            child: DropdownButton<PaymentMethod>(
                          value: sp.method,
                          isExpanded: true,
                          items: _activePaymentMethods(ensureIncluded: sp.method)
                              .map((m) => DropdownMenuItem(
                                    value: m,
                                    child: Row(children: [
                                      Icon(m.icon, size: 14, color: m.color),
                                      const SizedBox(width: 5),
                                      Text(m.label(context.l10n),
                                          style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600))
                                    ]),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) _updateSplitMethod(index, v);
                          },
                        ))),
                const SizedBox(height: 3),
                GestureDetector(
                  onTap: paid ? null : () => _showAmountEditor(index),
                  child: Text(formatAmount(sp.amount, _currency),
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: paid
                              ? PosTheme.primaryGreen
                              : PosTheme.textPrimaryOf(context))),
                ),
              ])),
          if (!paid)
            SizedBox(
                height: 34,
                child: ElevatedButton(
                  onPressed: canCharge ? () => _chargeSplit(index) : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: canCharge
                        ? sp.method.color
                        : sp.method.color.withOpacity(0.3),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6)),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    elevation: 0,
                  ),
                  child: processing
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : Text(context.l10n.paymentScreenCharge,
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700)),
                )),
        ]),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // STATE: COMPLETED
  // ═══════════════════════════════════════════════════════════════
  Widget _buildCompleted() {
    final sale = _completedSale;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          const SizedBox(height: 24),
          Icon(
            _isSubmitting ? Icons.hourglass_top : Icons.check_circle,
            size: 72,
            color:
                _isSubmitting ? PosTheme.warningAmber : PosTheme.primaryGreen,
          ),
          const SizedBox(height: 16),
          Text(
            _isSubmitting
                ? context.l10n.paymentScreenSubmitting
                : (sale?.status == 'CREDIT'
                    ? context.l10n.paymentScreenCreditSaleCreated
                    : context.l10n.paymentScreenPaymentComplete),
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
          ),
          if (sale?.invoiceNumber != null) ...[
            const SizedBox(height: 4),
            Text(
              context.l10n.paymentScreenInvoiceNumber('${sale!.invoiceNumber}'),
              style: TextStyle(
                  fontSize: 16,
                  color: PosTheme.textSecondaryOf(context),
                  fontWeight: FontWeight.w500),
            ),
          ],
          // A table-session settlement (single or combined) has no local
          // waiting-number ticket — this badge only makes sense for the
          // walk-in cart flow.
          if (!_isSessionMode &&
              widget.waitingNumber > 0 &&
              ref.watch(activeStoreFeaturesProvider).waitingNumber) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 8,
              ),
              decoration: BoxDecoration(
                color: PosTheme.primaryGreen.withOpacity(0.1),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: PosTheme.primaryGreen.withOpacity(0.3),
                ),
              ),
              child: Text(
                context.l10n.paymentScreenWaitingNumber(
                    widget.waitingNumber.toString().padLeft(3, '0')),
                style: TextStyle(
                  color: PosTheme.primaryGreen,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
          const SizedBox(height: 24),

          // Receipt card — single receipt with multiple payment types
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(PosTheme.radiusLarge),
              side: BorderSide(color: PosTheme.borderColorOf(context)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Receipt header
                  Center(
                    child: Text(context.l10n.paymentScreenReceiptHeader,
                        style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            letterSpacing: 2)),
                  ),
                  const SizedBox(height: 4),
                  Center(
                    child: Text(
                      DateTime.now().toString().substring(0, 19),
                      style: TextStyle(
                          fontSize: 11, color: PosTheme.textHintOf(context)),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Divider(color: PosTheme.dividerColorOf(context)),
                  const SizedBox(height: 8),

                  ..._completedItemsSection(),

                  // Total
                  _receiptRow(context.l10n.cartTotal,
                      formatAmount(_displayTotal, _currency),
                      bold: true, large: true),
                  const SizedBox(height: 12),
                  Divider(color: PosTheme.dividerColorOf(context)),
                  const SizedBox(height: 8),

                  // Payment breakdown — or, for a credit sale, the due
                  // date/status the customer/cashier need instead (nothing
                  // has been paid yet, so a payment-method breakdown would
                  // just show zero).
                  if (sale?.status == 'CREDIT') ...[
                    _receiptRow(context.l10n.paymentScreenCreditStatusLabel,
                        creditStatusLabel(context.l10n, sale?.creditStatus),
                        bold: true,
                        valueColor: creditStatusColor(sale?.creditStatus)),
                    if (sale?.creditDueAt != null) ...[
                      const SizedBox(height: 6),
                      _receiptRow(
                          context.l10n.paymentScreenCreditDueLabel,
                          formatReceiptDate(
                              parseBackendTimestamp(sale!.creditDueAt) ??
                                  DateTime.now())),
                    ],
                  ] else ...[
                    Text(context.l10n.paymentScreenPayments,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: PosTheme.textSecondaryOf(context))),
                    const SizedBox(height: 8),
                    ..._splits
                        .where((s) => s.status == SplitStatus.authorized)
                        .map((s) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: _receiptRow(s.method.label(context.l10n),
                                  formatAmount(s.amount, _currency),
                                  valueColor: s.method.color),
                            )),
                    const SizedBox(height: 8),
                    Divider(color: PosTheme.dividerColorOf(context)),
                    const SizedBox(height: 8),
                    _receiptRow(context.l10n.receiptPaid,
                        formatAmount(_totalPaid, _currency),
                        bold: true),
                    if (_cashReceived != null) ...[
                      _receiptRow(
                          context.l10n.paymentScreenCashReceived,
                          formatAmount(_cashReceivedRaw ?? _cashReceived!,
                              _tenderCurrency)),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(context.l10n.receiptChange,
                                style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                    color: PosTheme.textSecondaryOf(context))),
                            _dualCurrencyAmount(
                              _changeDue,
                              color: PosTheme.primaryGreen,
                              primaryFontSize: 15,
                              secondaryFontSize: 12,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // Action buttons row
          if (!_isSubmitting) ...[
            // Print receipt button
            SizedBox(
              height: 48,
              width: double.infinity,
              child: OutlinedButton.icon(
                icon: _preparingPrint
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.print, size: 20),
                label: Text(context.l10n.paymentScreenPrintReceipt,
                    style: const TextStyle(fontSize: 16)),
                onPressed: _preparingPrint
                    ? null
                    : () async {
                        // A session settlement has no `GET /sales/{id}/
                        // receipt` to fetch — the combined items/subtotal/
                        // tax are already fully known from the settlement
                        // response (see _submitSessionPayment/
                        // _submitSessionCredit), so build straight from
                        // those instead of going through
                        // _ensureCompletedReceipt (which would otherwise
                        // misread `_completedSale.id` as a Sale id — see
                        // that method's doc comment).
                        if (_isSessionMode) {
                          final sale = _completedSale;
                          // No Sale to carry the business identity (unlike the
                          // per-sale branch below, whose receipt response has
                          // it), so read it from the company profile — the
                          // same source _printSessionReceipt uses. Without it
                          // the preview fell back to the app name.
                          final company = await _companyProfile();
                          if (!mounted) return;
                          Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => ReceiptPreviewScreen(
                              businessName: company?['businessName'] as String?,
                              businessAddress: company?['address'] as String?,
                              businessTaxIdLine: company?['taxIdLine'] as String?,
                              businessPhone: company?['phone'] as String?,
                              website: company?['website'] as String?,
                              total: sale?.grandTotal ?? _displayTotal,
                              subtotal: _completedSessionSubtotal,
                              taxAmount: _completedSessionTaxAmount,
                              discountAmount: _completedSessionDiscountAmount,
                              sessionItems: _completedSessionItems ?? const [],
                              sessionTickets: _completedTickets,
                              sessionTableSections: _completedTableSections,
                              tableNumber: _completedSessionTableNumber,
                              // A session settlement always has a table, so
                              // it is dine-in unless a different mode was
                              // captured at submit time.
                              orderMode: _completedOrderMode ??
                                  (_completedSessionTableNumber != null
                                      ? OrderMode.dineIn
                                      : null),
                              redeemedRewardName:
                                  _completedSessionRedeemedRewardName,
                              pointsRedeemed: _completedSessionPointsRedeemed,
                              pointsEarned: _completedSessionPointsEarned,
                              customerLoyaltyPoints:
                                  _completedSessionCustomerLoyaltyPoints,
                              customerName: _completedSessionCustomerName,
                              splits: _splits
                                  .where(
                                      (s) => s.status == SplitStatus.authorized)
                                  .map((s) => SplitRowReceipt(
                                      methodLabel: s.method.label(context.l10n),
                                      amount: s.amount))
                                  .toList(),
                              paidAmountOverride: sale?.paidAmount,
                              invoiceNumber: sale?.invoiceNumber,
                              cashierName:
                                  ref.read(currentUserProvider)?.fullName ?? '',
                              currency: sale?.currency ?? _currency,
                              exchangeRateKhr: _rates['KHR']?.ratePerUsd,
                              usedCash: _completedUsedCash,
                            ),
                          ));
                          return;
                        }
                        setState(() => _preparingPrint = true);
                        // Block on the authoritative receipt rather than
                        // printing from cart-derived guesses — this is
                        // what actually carries tax/discount/paid/change,
                        // and normally resolves instantly since the
                        // background fetch already started at payment
                        // success.
                        final r = await _ensureCompletedReceipt();
                        if (!mounted) return;
                        setState(() => _preparingPrint = false);

                        String? saleDate;
                        String? saleTime;
                        // r.createdAt is UTC (Instant.toString()) —
                        // parseBackendTimestamp converts to local time; a
                        // bare DateTime.parse() here previously left it UTC
                        // and formatted the UTC clock fields directly.
                        final dt = parseBackendTimestamp(r?.createdAt);
                        if (dt != null) {
                          saleDate = formatReceiptDate(dt);
                          saleTime = formatReceiptTime(dt);
                        }
                        if (!mounted) return;
                        Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => ReceiptPreviewScreen(
                            total: r?.total ?? _displayTotal,
                            subtotal: r?.subtotal ?? _displayTotal,
                            discountAmount: r?.discountAmount ?? 0,
                            taxAmount: r?.taxAmount ?? 0,
                            deliveryCharge: r?.deliveryCharge ?? 0,
                            otherCharge: r?.otherCharge ?? 0,
                            redeemedRewardName: r?.redeemedRewardName,
                            pointsRedeemed: r?.pointsRedeemed ?? 0,
                            pointsEarned: r?.pointsEarned ?? 0,
                            customerLoyaltyPoints: r?.customerLoyaltyPoints,
                            splits: _splits
                                .where(
                                    (s) => s.status == SplitStatus.authorized)
                                .map((s) => SplitRowReceipt(
                                    methodLabel: s.method.label(context.l10n),
                                    amount: s.amount))
                                .toList(),
                            paidAmountOverride: r?.paidAmount,
                            changeAmountOverride: r?.changeAmount,
                            invoiceNumber: _completedSale?.invoiceNumber,
                            cashierName: _completedSale?.cashierName ?? '',
                            saleItems: _savedSaleItems,
                            businessName: r?.businessName,
                            businessAddress: r?.address,
                            businessTaxIdLine: r?.taxIdLine,
                            businessPhone: r?.phone,
                            website: r?.website,
                            currency: r?.currency,
                            footer: r?.footer,
                            saleDate: saleDate,
                            saleTime: saleTime,
                            tableNumber: r?.tableNumber,
                            // Prefer the order type off the backend receipt;
                            // fall back to what was captured when the sale
                            // was submitted, so the row still prints if the
                            // receipt fetch hasn't returned yet.
                            orderMode: orderModeFromBackend(r?.orderMode) ??
                                _completedOrderMode,
                            // Prefer the rate frozen onto the sale itself;
                            // only fall back to the live Settings rate if
                            // the receipt fetch failed outright.
                            exchangeRateKhr:
                                r?.exchangeRateKhr ?? _rates['KHR']?.ratePerUsd,
                            usedCash: _completedUsedCash,
                          ),
                        ));
                      },
                style: _outlinedActionStyle(context),
              ),
            ),
            const SizedBox(height: 12),

            // Email receipt
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
                side: BorderSide(color: PosTheme.borderColorOf(context)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.email_outlined,
                            size: 20, color: PosTheme.textSecondaryOf(context)),
                        const SizedBox(width: 8),
                        Text(context.l10n.paymentScreenEmailReceipt,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 15)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _emailCtl,
                      enabled: !_sendingEmail && (_completedSale?.id ?? 0) > 0,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendCompletedReceiptEmail(),
                      decoration: InputDecoration(
                        hintText: (_completedSale?.id ?? 0) > 0
                            ? 'customer@example.com'
                            : 'Email available after offline sale syncs',
                        suffixIcon: _sendingEmail
                            ? const Padding(
                                padding: EdgeInsets.all(12),
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                ),
                              )
                            : IconButton(
                                tooltip: context.l10n.paymentScreenEmailReceipt,
                                icon: const Icon(Icons.send, size: 20),
                                onPressed: (_completedSale?.id ?? 0) <= 0
                                    ? null
                                    : _sendCompletedReceiptEmail,
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),

            // New Sale button
            SizedBox(
              height: 52,
              width: double.infinity,
              child: ElevatedButton.icon(
                icon: _autoPrintPhase == _AutoPrintPhase.printing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2.5, color: Colors.white),
                      )
                    : const Icon(Icons.add_circle_outline, size: 22),
                label: Text(
                    _autoPrintPhase == _AutoPrintPhase.printing
                        ? context.l10n.paymentScreenPrinting
                        : context.l10n.paymentScreenNewSale,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w700)),
                onPressed: _autoPrintBusy ? null : _newSale,
                style: ElevatedButton.styleFrom(
                  backgroundColor: PosTheme.primaryGreen,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
                  ),
                ),
              ),
            ),
          ] else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: CircularProgressIndicator(color: PosTheme.primaryGreen),
            ),
        ],
      ),
    );
  }

  /// What was just paid for, as Item / Qty / Price / Total rows — a walk-in
  /// sale's cart lines, or a table settlement's bill lines (single or
  /// combined). Empty when nothing is known, so the card simply omits it.
  List<Widget> _completedItemsSection() {
    final language = ref.read(appLanguageProvider);
    final rows = <({String name, double qty, double price, double total})>[
      if (_isSessionMode)
        for (final i in _completedSessionItems ?? const <DiningSessionBillItem>[])
          (
            name: i.productNameEn ?? '',
            qty: i.quantity,
            price: i.unitPrice,
            total: i.lineTotal,
          )
      else
        for (final i in _savedSaleItems)
          (
            name: i.product.localizedName(language),
            qty: i.qty.toDouble(),
            // lineTotal / qty, so Price x Qty always equals the Total column
            // even when modifiers adjust the line.
            price: i.qty > 0 ? i.lineTotal / i.qty : i.product.price,
            total: i.lineTotal,
          ),
    ];
    if (rows.isEmpty) return const [];

    final l10n = context.l10n;
    TextStyle style({bool header = false}) => TextStyle(
          fontSize: header ? 12 : 14,
          fontWeight: header ? FontWeight.w600 : FontWeight.w500,
          color: header
              ? PosTheme.textSecondaryOf(context)
              : PosTheme.textPrimaryOf(context),
        );
    Widget line(String name, String qty, String price, String total,
        {bool header = false}) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
                flex: 5,
                child: Text(name, style: style(header: header))),
            SizedBox(
                width: 44,
                child: Text(qty,
                    textAlign: TextAlign.center, style: style(header: header))),
            Expanded(
                flex: 3,
                child: Text(price,
                    textAlign: TextAlign.right, style: style(header: header))),
            Expanded(
                flex: 3,
                child: Text(total,
                    textAlign: TextAlign.right, style: style(header: header))),
          ],
        ),
      );
    }

    String qtyText(double q) => formatQuantity(q);

    return [
      line(l10n.receiptItem, l10n.receiptQty, l10n.receiptPrice,
          l10n.receiptTotal,
          header: true),
      Divider(color: PosTheme.dividerColorOf(context)),
      for (final r in rows)
        line(r.name, qtyText(r.qty), formatAmount(r.price, _currency),
            formatAmount(r.total, _currency)),
      const SizedBox(height: 4),
      Divider(color: PosTheme.dividerColorOf(context)),
      const SizedBox(height: 8),
    ];
  }

  Widget _receiptRow(String label, String value,
      {Color? valueColor, bool bold = false, bool large = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: large ? 16 : 14,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                color: PosTheme.textSecondaryOf(context))),
        Text(value,
            style: TextStyle(
                fontSize: large ? 20 : 15,
                fontWeight: FontWeight.w800,
                color: valueColor ?? PosTheme.textPrimaryOf(context))),
      ],
    );
  }

  Future<void> _sendCompletedReceiptEmail() async {
    final int? saleId = _completedSale?.id;
    final String email = _emailCtl.text.trim();
    if (saleId == null || saleId <= 0) return;
    if (email.isEmpty || !email.contains('@')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid email address.'),
          backgroundColor: PosTheme.errorRed,
        ),
      );
      return;
    }
    setState(() => _sendingEmail = true);
    try {
      await ref.read(apiServiceProvider).post<dynamic>(
        '/api/pos/sales/$saleId/email',
        data: <String, dynamic>{'email': email},
      );
      if (!mounted) return;
      _emailCtl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Receipt sent to $email'),
          backgroundColor: PosTheme.primaryGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(apiErrorText(context, e)),
          backgroundColor: PosTheme.errorRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _sendingEmail = false);
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // STATE: FAILED
  // ═══════════════════════════════════════════════════════════════
  Widget _buildFailed() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 72, color: PosTheme.errorRed),
            const SizedBox(height: 16),
            Text(context.l10n.paymentScreenPaymentFailed,
                style:
                    const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            if (_failureMessage != null && _failureMessage!.isNotEmpty) ...[
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Text(
                  _failureMessage!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: PosTheme.textSecondaryOf(context),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 28),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                ElevatedButton(
                  onPressed: () {
                    setState(() {
                      _paymentState = _splits.length > 1
                          ? PaymentState.splitting
                          : PaymentState.idle;
                    });
                  },
                  child: Text(context.l10n.paymentScreenTryAgain),
                ),
                if (_splits.length > 1)
                  OutlinedButton(
                    onPressed: _resetSplits,
                    child: const Text('Reset splits'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The neutral full-width outlined action button (dark label, grey border,
/// rounded) with a main-color tint and border on hover/press. Shared by
/// "Pay Later / Credit" on the checkout panel and "Print Receipt" on the
/// completed screen so the two can't drift apart.
ButtonStyle _outlinedActionStyle(BuildContext context) =>
    OutlinedButton.styleFrom(
      foregroundColor: PosTheme.textPrimaryOf(context),
      side: BorderSide(color: PosTheme.borderColorOf(context)),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
      ),
    ).copyWith(
      overlayColor: mainColorOverlay(PosTheme.primaryGreen),
      side: mainColorHoverSide(PosTheme.borderColorOf(context)),
    );

/// Result of the "Pay Later / Credit" dialog — see `_showCreditSaleDialog`.
class _CreditSaleDialogResult {
  final DateTime dueDate;
  final DateTime? expiresAt;
  final String? notes;

  const _CreditSaleDialogResult({
    required this.dueDate,
    this.expiresAt,
    this.notes,
  });
}
