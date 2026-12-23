import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/connectivity_provider.dart';
import '../../../core/providers/currency_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/approval_coordinator.dart';
import '../../../core/services/store_scoped_reads.dart';
import '../../../core/services/terminal_id_service.dart';
import '../../../core/storage/offline_database.dart';
import '../../../core/sync/outbox_sync_worker.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/cart_models.dart';
import '../models/dining_session_models.dart';
import '../models/payment_models.dart';
import '../models/receipt_models.dart';
import '../providers/cart_provider.dart';
import '../providers/customer_provider.dart';
import '../providers/dining_session_provider.dart';
import '../providers/held_ticket_provider.dart';
import '../providers/product_provider.dart';
import '../providers/receipt_provider.dart';
import '../providers/shift_provider.dart';
import '../services/offline_checkout_service.dart';
import '../services/print_actions.dart';
import '../services/printing/cash_drawer_service.dart';
import '../services/sale_approvals.dart';
import '../services/sale_service.dart';
import '../utils/auto_print_runner.dart';

/// Phone payment: amount due, a payment method, cash received with quick
/// amounts and change, then Charge. Two modes:
///   * a cart sale (optionally from a held ticket), via `createSale`/`paySale`
///   * a table session's whole open bill, via `payOpenBill` ([sessionId] set)
///
/// Not ported yet: split payments, credit (pay later) sales, loyalty rewards,
/// combined multi-table bills. Receipt printing is wired in stage 08.
class PaymentPage extends ConsumerStatefulWidget {
  const PaymentPage({
    super.key,
    required this.total,
    this.saleLines,
    this.customerId,
    this.tableId,
    this.waitingNumber = 0,
    this.heldTicketId,
    this.sessionId,
  });

  final double total;
  final List<Map<String, dynamic>>? saleLines;
  final int? customerId;
  final int? tableId;
  final int waitingNumber;
  final int? heldTicketId;
  final int? sessionId;

  @override
  ConsumerState<PaymentPage> createState() => _PaymentPageState();
}

enum _Phase { idle, submitting, completed }

class _PaymentPageState extends ConsumerState<PaymentPage> {
  _Phase _phase = _Phase.idle;
  PaymentMethod _method = PaymentMethod.cash;
  late double _total = widget.total;
  late final String _clientRef = const Uuid().v4();

  String _currency = 'KHR';
  String _tender = 'KHR';
  Map<String, TenderCurrency> _rates = const {
    'USD': TenderCurrency(code: 'USD', symbol: r'$', ratePerUsd: 1),
    'KHR': TenderCurrency(code: 'KHR', symbol: '៛', ratePerUsd: 4100),
  };
  final _cashCtl = TextEditingController();
  double? _received; // in the store currency

  SaleResponse? _sale;
  SaleResponse? _pendingServerSale;
  ReceiptResponse? _offlineReceipt;
  bool _completedUsedCash = false;
  SessionBillReceipt? _sessionReceipt;
  bool _printing = false;
  bool _printingBill = false;
  double _change = 0;
  bool _requireShiftForSales = false;

  bool get _isSession => widget.sessionId != null;

  @override
  void initState() {
    super.initState();
    _currency = readCurrency(ref);
    _tender = _currency;
    ref
        .read(tenderCurrenciesProvider.future)
        .then((rates) {
          if (mounted && rates.isNotEmpty) {
            setState(() {
              _rates = rates;
              final parsed = double.tryParse(_cashCtl.text);
              if (parsed != null) {
                _received = _roundForCurrency(
                  _convert(parsed, _tender, _currency),
                  _currency,
                );
              }
            });
          }
        })
        .catchError((_) {});
    unawaited(_loadOfflinePolicy());
  }

  Future<void> _loadOfflinePolicy() async {
    if (kIsWeb) return;
    try {
      final db = ref.read(offlineDatabaseProvider);
      final storeId =
          StoreScopedReads.currentStoreId ??
          ref.read(selectedStoreIdProvider) ??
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

  @override
  void dispose() {
    _cashCtl.dispose();
    super.dispose();
  }

  double _roundForCurrency(double amount, String currency) {
    if (currency.toUpperCase() == 'KHR') {
      return amount.roundToDouble();
    }
    return (amount * 100).roundToDouble() / 100;
  }

  double _convert(double amount, String from, String to) {
    final fromRate = _rates[from]?.ratePerUsd ?? 1;
    final toRate = _rates[to]?.ratePerUsd ?? 1;
    return amount / fromRate * toRate;
  }

  List<PaymentMethod> _activePaymentMethods() {
    final dtos = ref.watch(paymentMethodsProvider).valueOrNull;
    if (dtos == null || dtos.isEmpty) {
      return PaymentMethod.values;
    }
    final active = <PaymentMethod>[];
    for (final dto in dtos) {
      if (!dto.active) continue;
      final m = PaymentMethodX.fromCode(dto.code);
      if (!active.contains(m)) {
        active.add(m);
      }
    }
    return active.isEmpty ? PaymentMethod.values : active;
  }

  List<double> get _quick => _tender == 'KHR'
      ? const [1000, 5000, 10000, 20000, 50000, 100000]
      : const [1, 5, 10, 20, 50, 100];

  void _setReceivedRaw(double? raw) => setState(() {
    _received = raw == null
        ? null
        : _roundForCurrency(_convert(raw, _tender, _currency), _currency);
  });

  double get _short {
    final r = _received;
    if (r == null) return _total;
    final d = _total - r;
    return d > 0.005 ? d : 0;
  }

  bool get _canCharge =>
      _phase == _Phase.idle &&
      _total >= 0 &&
      (_total <= 0.005 || _method != PaymentMethod.cash || _short == 0);

  /// Cash may be tendered above the total; the backend records the tendered
  /// amount and works out the change. `$0.00` comps send empty payments.
  List<Map<String, dynamic>> _payments() {
    if (_total <= 0.005) return const <Map<String, dynamic>>[];
    final tendered = _method == PaymentMethod.cash ? _received : null;
    final rawAmount = (tendered != null && tendered > _total)
        ? tendered
        : _total;
    final amount = _roundForCurrency(rawAmount, _currency);
    return [
      {'method': _method.code, 'amount': amount},
    ];
  }

  String _orderMode() {
    switch (ref.read(cartProvider).orderMode) {
      case OrderMode.dineIn:
        return 'DINE_IN';
      case OrderMode.takeaway:
        return 'TAKEAWAY';
      case OrderMode.delivery:
        return 'DELIVERY';
    }
  }

  Future<void> _charge() async {
    if (!_canCharge) return;
    setState(() => _phase = _Phase.submitting);
    final change = _method == PaymentMethod.cash && _received != null
        ? (_received! - _total).clamp(0, double.infinity).toDouble()
        : 0.0;
    try {
      if (_isSession) {
        await _paySession(change);
      } else {
        await _payCart(change);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _phase = _Phase.idle);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.paymentScreenSaleFailed('$e')),
          backgroundColor: PosTheme.errorBannerFill,
          action: SnackBarAction(
            label: context.l10n.commonRetry,
            textColor: Colors.white,
            onPressed: _charge,
          ),
        ),
      );
    }
  }

  Future<void> _paySession(double change) async {
    final l10n = context.l10n;
    if (!kIsWeb && !ref.read(connectivityStatusProvider).online) {
      throw ApiException(l10n.offlineTableBillBlocked);
    }
    final id = widget.sessionId!;
    final SessionBillReceipt receipt;
    try {
      receipt = await ref
          .read(diningSessionsProvider.notifier)
          .payOpenBill(id, _payments(), customerId: widget.customerId);
    } on NetworkUnavailableException {
      throw ApiException(l10n.offlineTableBillBlocked);
    }
    // payOpenBill refreshed the session list; the session's tickets are now
    // PAID too, so reload the held list or they linger on the Tickets tab as
    // plain tickets until a manual refresh.
    await ref.read(heldTicketProvider.notifier).loadHeldTickets();
    if (!mounted) return;
    if (widget.customerId != null) {
      ref.invalidate(customerByIdProvider(widget.customerId!));
    }
    final usedCash = _method == PaymentMethod.cash;
    setState(() {
      _sale = SaleResponse(
        id: id,
        invoiceNumber: receipt.billNumber,
        status: 'PAID',
        grandTotal: receipt.grandTotal,
        paidAmount: receipt.amountPaid,
        currency: receipt.currency,
        createdAt: receipt.paidAt,
      );
      _change = receipt.changeAmount;
      _sessionReceipt = receipt;
      _completedUsedCash = usedCash;
      _phase = _Phase.completed;
    });
    if (usedCash) {
      unawaited(ref.read(cashDrawerServiceProvider).triggerIfConfigured(
            stage: CashDrawerTriggerStage.payment,
            usedCash: usedCash,
          ));
    }
    // The new receipt belongs on the Receipts tab right away, not only once
    // the cashier taps the tab or pulls to refresh.
    unawaited(
      ref.read(receiptProvider.notifier).loadActiveShiftSales(paged: true),
    );
    unawaited(_autoPrint());
  }

  String? _offlineBlockerMessage(
    BuildContext context,
    CartState cart,
    bool isLocalHeldTicket, {
    bool? requireShiftOverride,
  }) {
    final l10n = context.l10n;
    if (widget.sessionId != null || widget.tableId != null || cart.tableId != null) {
      return l10n.offlineTableBillBlocked;
    }
    if (cart.redeemedRewardId != null) {
      return l10n.offlineLoyaltyBlocked;
    }
    if (widget.heldTicketId != null && !isLocalHeldTicket) {
      return l10n.offlineServerTicketBlocked(widget.heldTicketId!);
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
        return l10n.offlineDiscountApprovalBlocked;
      }
    }
    final requireShift = requireShiftOverride ?? _requireShiftForSales;
    if (requireShift && ref.read(shiftProvider).currentShift == null) {
      return l10n.offlineShiftRequiredBlocked;
    }
    return null;
  }

  void _throwIfNotOfflineEligible(
    CartState cart,
    bool isLocalHeldTicket, {
    bool? requireShiftOverride,
  }) {
    final blocker = _offlineBlockerMessage(
      context,
      cart,
      isLocalHeldTicket,
      requireShiftOverride: requireShiftOverride,
    );
    if (blocker != null) {
      throw ApiException(blocker);
    }
  }

  Future<void> _completeOffline({
    required CartState cartSnapshot,
    required List<CartItem> saleItems,
    required OrderMode orderMode,
    required List<Map<String, dynamic>> payments,
    required double change,
    required bool isLocalHeldTicket,
  }) async {
    _throwIfNotOfflineEligible(cartSnapshot, isLocalHeldTicket);
    final db = ref.read(offlineDatabaseProvider);
    final storeId =
        StoreScopedReads.currentStoreId ??
        ref.read(selectedStoreIdProvider) ??
        int.tryParse(await db.getMetadata('last_bootstrap_store_id') ?? '');
    if (storeId == null || storeId <= 0) {
      if (!mounted) return;
      throw ApiException(context.l10n.offlineNoStoreSelected);
    }
    final cachedSettings = await db.getCachedSettings(storeId);
    final requireShift =
        cachedSettings?['requireShiftForSales'] as bool? ?? false;
    if (!mounted) return;
    _throwIfNotOfflineEligible(
      cartSnapshot,
      isLocalHeldTicket,
      requireShiftOverride: requireShift,
    );
    final terminalId = await TerminalIdService.getOrCreate();
    final user = ref.read(currentUserProvider);
    final shiftId = ref.read(shiftProvider).currentShift?.id;

    final result = await OfflineCheckoutService(
      database: ref.read(offlineDatabaseProvider),
    ).completeOfflineCheckout(
      clientRef: _clientRef,
      terminalId: terminalId,
      storeId: storeId,
      shiftId: shiftId,
      cashierName: user?.fullName ?? 'Staff',
      offlineCashierEmail: user?.email,
      cart: cartSnapshot,
      saleLinesPayload: widget.saleLines ?? const <Map<String, dynamic>>[],
      paymentsPayload: payments,
      customerId: widget.customerId,
      localHeldTicketId: isLocalHeldTicket ? widget.heldTicketId!.toString() : null,
    );

    if (!mounted) return;
    final soldByProduct = <int, double>{};
    for (final item in cartSnapshot.items) {
      soldByProduct[item.product.id] =
          (soldByProduct[item.product.id] ?? 0) + item.qty.toDouble();
    }
    ref.read(productsProvider.notifier).decrementLocalStock(soldByProduct);

    if (widget.waitingNumber > 0) {
      try {
        await ref.read(waitingNumberServiceProvider).saveWaitingTicket(
              waitingNumber: widget.waitingNumber,
              items: saleItems,
              orderMode: orderMode,
              status: WaitingTicketStatus.paid,
              total: result.saleResponse.grandTotal,
            );
        ref.invalidate(waitingTicketsProvider);
      } catch (_) {}
    }

    await ref.read(cartProvider.notifier).clear(releaseWaitingNumber: false);
    if (isLocalHeldTicket) {
      try {
        await ref
            .read(waitingNumberServiceProvider)
            .completeOrder(widget.heldTicketId!);
      } catch (_) {}
      unawaited(ref.read(heldTicketProvider.notifier).loadHeldTickets());
    }
    await ref.read(outboxSyncWorkerProvider).refreshQueueCounts();
    final usedCash = _method == PaymentMethod.cash;
    if (!mounted) return;
    setState(() {
      _sale = result.saleResponse;
      _offlineReceipt = result.receiptResponse;
      _change = change;
      _completedUsedCash = usedCash;
      _phase = _Phase.completed;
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
    unawaited(_autoPrint());
  }

  Future<void> _payCart(double change) async {
    final cart = ref.read(cartProvider);
    final saleItems = List<CartItem>.from(cart.items);
    final orderMode = cart.orderMode;
    final saleService = ref.read(saleServiceProvider);
    final payments = _payments();
    final isLocalHeldTicket =
        widget.heldTicketId != null && widget.heldTicketId! < 0;

    if (!kIsWeb &&
        _pendingServerSale == null &&
        !ref.read(connectivityStatusProvider).online) {
      await _completeOffline(
        cartSnapshot: cart,
        saleItems: saleItems,
        orderMode: orderMode,
        payments: payments,
        change: change,
        isLocalHeldTicket: isLocalHeldTicket,
      );
      return;
    }

    final request = <String, dynamic>{
      'lines': widget.saleLines ?? [],
      'clientRef': _clientRef,
      if (widget.customerId != null) 'customerId': widget.customerId,
      if (widget.tableId != null) 'tableId': widget.tableId,
      'orderMode': _orderMode(),
      'payments': payments,
      if (cart.discountAmount > 0) 'invoiceDiscount': cart.discountAmount,
      if (cart.discountAmount > 0 && cart.discountReason != null)
        'discountReason': cart.discountReason,
      if (cart.redeemedRewardId != null)
        'redeemedRewardId': cart.redeemedRewardId,
    };

    try {
      final created = _pendingServerSale ??
          ((widget.heldTicketId != null && !isLocalHeldTicket)
              ? await updateSaleApproved(ref, widget.heldTicketId!, request)
              : await createSaleApproved(ref, request));
      _pendingServerSale = created;

      // The server computes the real total. If it differs from what the cashier
      // was shown, stop and let them review it before any money is taken.
      if ((created.grandTotal - _total).abs() > 0.005) {
        if (!mounted) return;
        setState(() {
          _total = created.grandTotal;
          _received = null;
          _cashCtl.clear();
          _phase = _Phase.idle;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.paymentScreenTotalChanged(
                formatAmount(created.grandTotal, _currency),
              ),
            ),
            backgroundColor: PosTheme.warningBannerFill,
          ),
        );
        return;
      }

      final paid = await saleService.paySale(created.id, payments);
      _pendingServerSale = null;
      if (!mounted) return;

      if (isLocalHeldTicket) {
        await ref
            .read(heldTicketProvider.notifier)
            .releaseTicketById(widget.heldTicketId!);
      }
      if (widget.heldTicketId != null) {
        await ref
            .read(heldTicketProvider.notifier)
            .markTicketPaid(widget.heldTicketId!);
      }
      if (widget.waitingNumber > 0) {
        try {
          await ref
              .read(waitingNumberServiceProvider)
              .saveWaitingTicket(
                waitingNumber: widget.waitingNumber,
                items: saleItems,
                orderMode: orderMode,
                status: WaitingTicketStatus.paid,
                total: _total,
                orderId: created.id,
              );
          ref.invalidate(waitingTicketsProvider);
        } catch (e) {
          // Payment already succeeded; the waiting ticket is a convenience.
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  context.l10n.paymentScreenWaitingTicketSaveFailed('$e'),
                ),
                backgroundColor: PosTheme.warningBannerFill,
              ),
            );
          }
        }
      }
      await ref.read(cartProvider.notifier).clear(releaseWaitingNumber: false);
      if (widget.customerId != null) {
        ref.invalidate(customerByIdProvider(widget.customerId!));
      }
      final usedCash = _method == PaymentMethod.cash;
      if (!mounted) return;
      setState(() {
        _sale = paid;
        _offlineReceipt = null;
        _change = change;
        _completedUsedCash = usedCash;
        _phase = _Phase.completed;
      });
      if (usedCash) {
        unawaited(ref.read(cashDrawerServiceProvider).triggerIfConfigured(
              stage: CashDrawerTriggerStage.payment,
              usedCash: usedCash,
            ));
      }
      // The new receipt belongs on the Receipts tab right away, not only once
      // the cashier taps the tab or pulls to refresh.
      unawaited(
        ref.read(receiptProvider.notifier).loadActiveShiftSales(paged: true),
      );
      unawaited(_autoPrint());
    } on NetworkUnavailableException {
      if (_pendingServerSale != null) {
        final refLabel = _pendingServerSale!.invoiceNumber ??
            '#${_pendingServerSale!.id}';
        throw ApiException(
          mounted
              ? context.l10n.offlineServerSalePendingPayment(refLabel)
              : 'Sale $refLabel was already created on the server.',
        );
      }
      if (kIsWeb) rethrow;
      await _completeOffline(
        cartSnapshot: cart,
        saleItems: saleItems,
        orderMode: orderMode,
        payments: payments,
        change: change,
        isLocalHeldTicket: isLocalHeldTicket,
      );
    }
  }

  Future<PrintResult> _printNow() async {
    final drawerSettings =
        await ref.read(cashDrawerServiceProvider).loadSettings();
    if (!mounted) return const PrintResult.failed(PrintFailure.other);
    final openCashDrawer =
        drawerSettings.shouldTriggerOnPrint(usedCash: _completedUsedCash);
    final session = _sessionReceipt;
    final offline = _offlineReceipt;
    final actions = ref.read(printActionsProvider);
    if (session != null) {
      return actions.printPaidSession(
        context,
        session,
        openCashDrawer: openCashDrawer,
      );
    }
    if (offline != null) {
      return actions.printReceiptResponse(
        context,
        offline,
        jobName: 'offline_${_sale!.invoiceNumber ?? _clientRef}',
        openCashDrawer: openCashDrawer,
      );
    }
    return actions.printSale(
      context,
      _sale!.id,
      openCashDrawer: openCashDrawer,
    );
  }

  Future<void> _printBillBeforePayment() async {
    if (_printingBill) return;
    setState(() => _printingBill = true);
    try {
      final actions = ref.read(printActionsProvider);
      final PrintResult result;
      if (_isSession) {
        final sessions = ref.read(diningSessionsProvider).sessions;
        DiningSession? session;
        for (final s in sessions) {
          if (s.id == widget.sessionId) {
            session = s;
            break;
          }
        }
        if (session == null || session.openBill == null) {
          result = const PrintResult.failed(PrintFailure.other);
        } else {
          result = await actions.printSessionBill(context, session);
        }
      } else {
        final cart = ref.read(cartProvider);
        result = await actions.printCartBill(
          context,
          cart: cart,
          total: _total,
          waitingNumber: widget.waitingNumber,
        );
      }
      if (!mounted) return;
      showPrintResult(context, result);
    } finally {
      if (mounted) setState(() => _printingBill = false);
    }
  }

  /// Prints by hand from the done screen; shows exactly what went wrong.
  Future<void> _printReceipt() async {
    if (_printing) return;
    setState(() => _printing = true);
    final result = await _printNow();
    if (!mounted) return;
    setState(() => _printing = false);
    showPrintResult(context, result);
  }

  /// Prints straight after payment when Settings → POS Settings has
  /// auto-print on. Failing never undoes the sale: it only says why.
  Future<void> _autoPrint() async {
    if (!mounted) return;
    PrintResult? result;
    final outcome = await runAutoPrint(
      isEnabled: ref.read(printActionsProvider).autoPrintEnabled,
      attemptPrint: () async {
        if (!mounted) return false;
        result = await _printNow();
        return result!.ok;
      },
      onPrintStarted: () {
        if (mounted) setState(() => _printing = true);
      },
    );
    if (!mounted) return;
    setState(() => _printing = false);
    if (outcome == AutoPrintOutcome.failed) {
      showPrintResult(
        context,
        result ?? const PrintResult.failed(PrintFailure.other),
      );
    }
  }

  void _finish() {
    // Everything is paid by now — refresh what the tabs behind this screen
    // show (they stay alive and would otherwise keep the pre-payment lists).
    ref.read(heldTicketProvider.notifier).loadHeldTickets();
    ref.read(diningSessionsProvider.notifier).loadOpenSessions();
    ref.read(receiptProvider.notifier).loadActiveShiftSales(paged: true);
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (_phase == _Phase.completed) return _completed(context);

    final busy = _phase == _Phase.submitting;
    final isOffline = !kIsWeb && !ref.watch(connectivityStatusProvider).online;
    final cartSnapshot = ref.watch(cartProvider);
    final isLocalHeldTicket =
        widget.heldTicketId != null && widget.heldTicketId! < 0;
    final offlineBlocker = isOffline
        ? _offlineBlockerMessage(context, cartSnapshot, isLocalHeldTicket)
        : null;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.paymentScreenTotalDue)),
      body: AbsorbPointer(
        absorbing: busy,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (isOffline) ...[
              Semantics(
                liveRegion: true,
                child: Container(
                  key: const ValueKey('payment-offline-banner'),
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: (offlineBlocker != null
                            ? PosTheme.errorRed
                            : PosTheme.warningAmber)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: offlineBlocker != null
                          ? PosTheme.errorTextOf(context)
                          : PosTheme.warningTextOf(context),
                    ),
                  ),
                  child: Row(
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          offlineBlocker != null
                              ? Icons.cloud_off
                              : Icons.info_outline,
                          color: offlineBlocker != null
                              ? PosTheme.errorTextOf(context)
                              : PosTheme.warningTextOf(context),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          offlineBlocker ?? l10n.offlineCheckoutBanner,
                          style: TextStyle(
                            color: offlineBlocker != null
                                ? PosTheme.errorTextOf(context)
                                : PosTheme.warningTextOf(context),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            Center(
              child: Column(
                children: [
                  Text(
                    l10n.paymentScreenTotalDue,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  Text(
                    formatAmount(_total, _currency),
                    style: Theme.of(context).textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (_rates.containsKey('USD') &&
                      _rates.containsKey('KHR') &&
                      _currency != 'USD' &&
                      _currency != 'KHR')
                    const SizedBox.shrink()
                  else if (_rates.containsKey('USD') &&
                      _rates.containsKey('KHR'))
                    Text(
                      '≈ ${formatAmount(_convert(_total, _currency, _currency == 'USD' ? 'KHR' : 'USD'), _currency == 'USD' ? 'KHR' : 'USD')}',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in _activePaymentMethods())
                  ChoiceChip(
                    avatar: Icon(m.icon, size: 18),
                    label: Text(m.label(l10n)),
                    selected: _method == m,
                    onSelected: (_) => setState(() => _method = m),
                  ),
              ],
            ),
            if (_method == PaymentMethod.cash) ...[
              const SizedBox(height: 20),
              if (_rates.containsKey('USD') && _rates.containsKey('KHR'))
                Align(
                  alignment: Alignment.centerLeft,
                  child: SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 'USD', label: Text(r'$ USD')),
                      ButtonSegment(value: 'KHR', label: Text('៛ KHR')),
                    ],
                    selected: {_tender == 'USD' ? 'USD' : 'KHR'},
                    onSelectionChanged: (s) => setState(() {
                      _tender = s.first;
                      _received = null;
                      _cashCtl.clear();
                    }),
                  ),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: _cashCtl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                onChanged: (t) => _setReceivedRaw(double.tryParse(t)),
                decoration: InputDecoration(
                  labelText: l10n.paymentScreenCashReceived,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    label: Text(l10n.paymentScreenExact),
                    onPressed: () {
                      final exact = _convert(_total, _currency, _tender);
                      _cashCtl.text = exact == exact.roundToDouble()
                          ? exact.toStringAsFixed(0)
                          : exact.toStringAsFixed(2);
                      _setReceivedRaw(double.tryParse(_cashCtl.text));
                    },
                  ),
                  for (final a in _quick)
                    ActionChip(
                      label: Text(formatAmount(a, _tender)),
                      onPressed: () {
                        _cashCtl.text = a.toStringAsFixed(0);
                        _setReceivedRaw(a);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (_received != null)
                _short > 0
                    ? Text(
                        '${l10n.paymentScreenShort}: ${formatAmount(_short, _currency)}',
                        style: const TextStyle(
                          color: PosTheme.errorRed,
                          fontWeight: FontWeight.w700,
                        ),
                      )
                    : Text(
                        '${l10n.cartChange}: ${formatAmount(_received! - _total, _currency)}',
                        style: TextStyle(
                          color: PosTheme.primaryGreen,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
            ],
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              OutlinedButton.icon(
                key: const ValueKey('payment-print-bill'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 54),
                ),
                onPressed: busy || _printingBill ? null : _printBillBeforePayment,
                icon: _printingBill
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.print_outlined),
                label: Text(l10n.heldTicketsPrintBill),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(54),
                    backgroundColor: PosTheme.primaryGreen,
                  ),
                  onPressed: _canCharge ? _charge : null,
                  child: busy
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(l10n.paymentScreenSubmitting),
                          ],
                        )
                      : Text(
                          '${l10n.paymentScreenCharge} ${formatAmount(_total, _currency)}',
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _completed(BuildContext context) {
    final l10n = context.l10n;
    final sale = _sale!;
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const Spacer(),
                Icon(
                  Icons.check_circle,
                  size: 88,
                  color: PosTheme.successTextOf(context),
                ),
                const SizedBox(height: 12),
                Text(
                  l10n.paymentScreenPaymentComplete,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                if (sale.invoiceNumber != null)
                  Text(l10n.paymentScreenInvoiceNumber(sale.invoiceNumber!)),
                if (!_isSession && widget.waitingNumber > 0)
                  Text(
                    l10n.paymentScreenWaitingNumber(
                      widget.waitingNumber.toString().padLeft(3, '0'),
                    ),
                  ),
                const SizedBox(height: 20),
                _line(l10n.cartTotal, formatAmount(sale.grandTotal, _currency)),
                _line(
                  l10n.paymentScreenPayments,
                  formatAmount(sale.paidAmount, _currency),
                ),
                if (_change > 0)
                  _line(
                    l10n.cartChange,
                    formatAmount(_change, _currency),
                    bold: true,
                  ),
                const Spacer(),
                OutlinedButton.icon(
                  onPressed: _printing ? null : _printReceipt,
                  icon: _printing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.print_outlined),
                  label: Text(l10n.paymentScreenPrintReceipt),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: _finish,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(54),
                    backgroundColor: PosTheme.primaryGreen,
                  ),
                  child: Text(l10n.paymentScreenNewSale),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _line(String label, String value, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label),
        Text(
          value,
          style: TextStyle(
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            fontSize: bold ? 20 : 16,
          ),
        ),
      ],
    ),
  );
}
