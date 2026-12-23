import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/company_provider.dart';
import '../../../core/providers/currency_provider.dart';
import '../../../core/providers/khr_usd_exchange_rate_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/printing/print_typography.dart';
import '../../../core/services/store_scoped_reads.dart';
import '../../../core/storage/offline_database.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/cart_models.dart';
import '../models/dining_session_models.dart';
import '../models/receipt_models.dart';
import '../providers/cart_provider.dart';
import '../providers/receipt_provider.dart';
import '../providers/table_selection_provider.dart';
import '../screens/printer_settings_page.dart';
import '../utils/held_order_totals.dart';
import 'offline_checkout_service.dart';
import 'print_service.dart';
import 'settings_service.dart';
import 'printing/printer_profile.dart';
import 'printing/receipt_bitmap_renderer.dart';
import 'printing/receipt_view_model.dart';
import 'printing/thermal_printer_service.dart';

/// Why a print did not happen. Each one has its own message, so the cashier
/// knows what to fix instead of seeing a generic "Print failed".
enum PrintFailure { notConfigured, permissionDenied, bluetooth, wifi, other }

class PrintResult {
  const PrintResult.ok() : ok = true, failure = null, detail = null;
  const PrintResult.failed(PrintFailure this.failure, [this.detail])
    : ok = false;

  final bool ok;
  final PrintFailure? failure;
  final String? detail;
}

/// Everything the phone prints goes through here: it checks the printer is set
/// up, runs the job, and turns each kind of failure into a [PrintResult].
///
/// The desktop `PrintService` returns only true/false and swallows the error;
/// that is still used for the System print (PDF) path.
class PrintActions {
  PrintActions(this._ref);

  final Ref _ref;

  String get _currency => _ref
      .read(currencyCodeProvider)
      .maybeWhen(data: (code) => code, orElse: () => 'KHR');

  // ── Running a job ───────────────────────────────────────────────────

  Future<PrintResult> printViewModel(
    BuildContext context,
    ReceiptViewModel receipt, {
    required String jobName,
    bool openCashDrawer = false,
  }) async {
    final thermal = _ref.read(thermalPrinterServiceProvider);
    final config = await thermal.loadConfig();
    if (!context.mounted) return const PrintResult.failed(PrintFailure.other);

    if (config.transportType == PrinterTransportType.pdfDriver) {
      final ok = await _ref
          .read(printServiceProvider)
          .printReceiptViewModel(
            context,
            receipt,
            jobName: jobName,
            scaleOffset: _ref.read(printFontScaleOffsetProvider),
          );
      return ok
          ? const PrintResult.ok()
          : const PrintResult.failed(PrintFailure.other);
    }

    if (_missingTarget(config)) {
      return const PrintResult.failed(PrintFailure.notConfigured);
    }
    try {
      await thermal.printReceipt(
        context,
        receipt,
        config,
        scaleOffset: _ref.read(printFontScaleOffsetProvider),
        openCashDrawer: openCashDrawer,
      );
      return const PrintResult.ok();
    } catch (e) {
      return _classify(e, config);
    }
  }

  bool _missingTarget(PrinterConfig c) =>
      (c.transportType == PrinterTransportType.bluetooth &&
          (c.bluetoothAddress ?? '').isEmpty) ||
      (c.transportType == PrinterTransportType.network &&
          (c.networkHost ?? '').isEmpty);

  PrintResult _classify(Object e, PrinterConfig config) {
    final text = e.toString();
    if (e is StateError) {
      final m = e.message;
      if (m.startsWith('Printer permission denied')) {
        return const PrintResult.failed(PrintFailure.permissionDenied);
      }
      if (m.startsWith('No Bluetooth printer') ||
          m.startsWith('No printer IP')) {
        return const PrintResult.failed(PrintFailure.notConfigured);
      }
    }
    if (e is ReceiptRenderException) {
      return PrintResult.failed(PrintFailure.other, e.message);
    }
    final network = config.transportType == PrinterTransportType.network;
    if (e is SocketException ||
        e is TimeoutException ||
        (network && e is OSError)) {
      return const PrintResult.failed(PrintFailure.wifi);
    }
    if (config.transportType == PrinterTransportType.bluetooth) {
      return const PrintResult.failed(PrintFailure.bluetooth);
    }
    if (network) return const PrintResult.failed(PrintFailure.wifi);
    return PrintResult.failed(PrintFailure.other, text);
  }

  // ── What to print ───────────────────────────────────────────────────

  /// Prints a pre-built [ReceiptResponse] locally (used for offline receipts
  /// and offline reprints without hitting `/api/pos/sales/{id}/receipt`).
  Future<PrintResult> printReceiptResponse(
    BuildContext context,
    ReceiptResponse receipt, {
    required String jobName,
    bool openCashDrawer = false,
  }) async {
    double? liveKhrRate;
    try {
      liveKhrRate = (await _ref.read(
        tenderCurrenciesProvider.future,
      ))['KHR']?.ratePerUsd;
    } catch (_) {}
    if (!context.mounted) return const PrintResult.failed(PrintFailure.other);
    final vm = ReceiptViewModel.fromReceiptResponse(
      receipt,
      _ref.read(appLanguageProvider),
      AppLocalizations.of(context),
      exchangeRateKhrFallback: liveKhrRate,
      localKhrUsdRate: _ref.read(khrUsdExchangeRateProvider),
    );
    return printViewModel(
      context,
      vm,
      jobName: jobName,
      openCashDrawer: openCashDrawer,
    );
  }

  /// A finished sale, fetched from the server when online/synced, or built
  /// locally from SQLite when [saleId] <= 0 or offline.
  Future<PrintResult> printSale(
    BuildContext context,
    int saleId, {
    bool openCashDrawer = false,
  }) async {
    try {
      if (saleId <= 0) {
        final localReceipt = await _ref
            .read(receiptProvider.notifier)
            .buildOfflineReceiptResponse(saleId);
        if (localReceipt != null && context.mounted) {
          return printReceiptResponse(
            context,
            localReceipt,
            jobName: 'offline_receipt_$saleId',
            openCashDrawer: openCashDrawer,
          );
        }
        return const PrintResult.failed(
          PrintFailure.other,
          'Offline receipt not found',
        );
      }
      final json = await _ref
          .read(apiServiceProvider)
          .get<Map<String, dynamic>>('/api/pos/sales/$saleId/receipt');
      if (!context.mounted) return const PrintResult.failed(PrintFailure.other);
      final receipt = ReceiptResponse.fromJson(json);
      return printReceiptResponse(
        context,
        receipt,
        jobName: 'receipt_$saleId',
        openCashDrawer: openCashDrawer,
      );
    } on NetworkUnavailableException {
      if (!context.mounted) return const PrintResult.failed(PrintFailure.other);
      final localReceipt = await _ref
          .read(receiptProvider.notifier)
          .buildOfflineReceiptResponse(saleId);
      if (localReceipt != null && context.mounted) {
        return printReceiptResponse(
          context,
          localReceipt,
          jobName: 'offline_receipt_$saleId',
          openCashDrawer: openCashDrawer,
        );
      }
      final matches = await _ref
          .read(offlineDatabaseProvider)
          .listOfflineSales(
            limit: 200,
            storeId: StoreScopedReads.currentStoreId,
          );
      for (final rec in matches) {
        if (rec.serverSaleId == saleId) {
          final rebuilt = await OfflineCheckoutService.buildReceiptFromRecord(
            sale: rec,
            database: _ref.read(offlineDatabaseProvider),
            cashierName: _ref.read(currentUserProvider)?.fullName ?? 'Staff',
            fallbackStoreId: StoreScopedReads.currentStoreId,
            overrideSaleId: saleId,
          );
          if (!context.mounted) {
            return const PrintResult.failed(PrintFailure.other);
          }
          return printReceiptResponse(
            context,
            rebuilt,
            jobName: 'offline_receipt_$saleId',
            openCashDrawer: openCashDrawer,
          );
        }
      }
      return const PrintResult.failed(
        PrintFailure.other,
        'Receipt unavailable offline',
      );
    } catch (e) {
      return PrintResult.failed(PrintFailure.other, e.toString());
    }
  }

  Future<({Map<String, dynamic>? company, double? khrRate})>
  _billContext() async {
    Map<String, dynamic>? company;
    try {
      company = await _ref.read(companyProfileProvider.future);
    } catch (_) {}
    double? khrRate;
    try {
      khrRate = (await _ref.read(
        tenderCurrenciesProvider.future,
      ))['KHR']?.ratePerUsd;
    } catch (_) {}
    return (company: company, khrRate: khrRate);
  }

  /// Pre-payment slip for the active cart on PaymentPage before charging.
  Future<PrintResult> printCartBill(
    BuildContext context, {
    required CartState cart,
    required double total,
    int waitingNumber = 0,
    String? tableNumber,
  }) async {
    try {
      final ctx = await _billContext();
      if (!context.mounted) return const PrintResult.failed(PrintFailure.other);
      final now = DateTime.now();
      final itemDiscounts = cart.items.fold<double>(
        0,
        (s, item) => s + ((item.discountAmount ?? 0) * item.qty),
      );
      final subtotalBeforeItemDiscounts = cart.total + itemDiscounts;
      final vm = ReceiptViewModel.fromCart(
        language: _ref.read(appLanguageProvider),
        l10n: AppLocalizations.of(context),
        total: total,
        subtotal: subtotalBeforeItemDiscounts,
        discountAmount: itemDiscounts + cart.discountAmount,
        taxAmount: cart.taxAmount,
        items: cart.items,
        paidAmount: 0,
        invoiceNumber: waitingNumber > 0
            ? '#${waitingNumber.toString().padLeft(3, '0')}'
            : '',
        cashierName: _ref.read(currentUserProvider)?.fullName ?? '',
        businessName: ctx.company?['businessName'] as String?,
        businessAddress: ctx.company?['address'] as String?,
        businessTaxIdLine: ctx.company?['taxIdLine'] as String?,
        businessPhone: ctx.company?['phone'] as String?,
        website: ctx.company?['website'] as String?,
        currency: _currency,
        exchangeRateKhr: ctx.khrRate,
        localKhrUsdRate: _ref.read(khrUsdExchangeRateProvider),
        saleDate: formatReceiptDate(now),
        saleTime: formatReceiptTime(now),
        tableNumber: tableNumber,
        isBill: true,
        isDineIn: tableNumber != null,
        isTicketSlip: true,
        orderMode: cart.orderMode,
      );
      return printViewModel(context, vm, jobName: 'bill_cart');
    } catch (e) {
      return PrintResult.failed(PrintFailure.other, e.toString());
    }
  }

  /// Pre-payment slip for one held ticket (table, number and item/qty only).
  Future<PrintResult> printHeldTicketBill(
    BuildContext context,
    HeldOrder ticket,
  ) async {
    try {
      final items = ticket.cartItems ?? const <CartItem>[];
      final totals = heldOrderTotals(ticket);
      final ctx = await _billContext();
      final waitingNumber = await _ref
          .read(waitingNumberServiceProvider)
          .getNumberForOrder(ticket.id);
      if (!context.mounted) return const PrintResult.failed(PrintFailure.other);
      final now = DateTime.now();
      final vm = ReceiptViewModel.fromCart(
        language: _ref.read(appLanguageProvider),
        l10n: AppLocalizations.of(context),
        total: totals.total,
        subtotal: totals.subtotal + totals.itemDiscounts,
        discountAmount: totals.itemDiscounts + totals.discount,
        taxAmount: totals.tax,
        items: items,
        paidAmount: 0,
        invoiceNumber:
            '#${(waitingNumber ?? ticket.id).toString().padLeft(3, '0')}',
        cashierName: _ref.read(currentUserProvider)?.fullName ?? '',
        businessName: ctx.company?['businessName'] as String?,
        businessAddress: ctx.company?['address'] as String?,
        businessTaxIdLine: ctx.company?['taxIdLine'] as String?,
        businessPhone: ctx.company?['phone'] as String?,
        website: ctx.company?['website'] as String?,
        currency: _currency,
        exchangeRateKhr: ctx.khrRate,
        localKhrUsdRate: _ref.read(khrUsdExchangeRateProvider),
        saleDate: formatReceiptDate(now),
        saleTime: formatReceiptTime(now),
        tableNumber: ticket.table?.displayText,
        isBill: true,
        isDineIn: ticket.table != null,
        isTicketSlip: true,
        orderMode:
            ticket.orderMode ??
            (ticket.table != null ? OrderMode.dineIn : null),
      );
      return printViewModel(context, vm, jobName: 'bill_${ticket.id}');
    } catch (e) {
      return PrintResult.failed(PrintFailure.other, e.toString());
    }
  }

  /// Pre-payment slip for a whole table session (every order together), or
  /// just [only] one of its orders.
  Future<PrintResult> printSessionBill(
    BuildContext context,
    DiningSession session, {
    BillTicketSummary? only,
  }) async {
    final bill = session.openBill;
    if (bill == null) return const PrintResult.failed(PrintFailure.other);
    try {
      final ctx = await _billContext();
      if (!context.mounted) return const PrintResult.failed(PrintFailure.other);
      final now = DateTime.now();
      final table = session.tableNumber ?? '#${session.id}';
      final vm = ReceiptViewModel.fromSessionBill(
        language: _ref.read(appLanguageProvider),
        l10n: AppLocalizations.of(context),
        items: only?.items ?? bill.items,
        tickets: only == null ? bill.tickets : null,
        total: only?.grandTotal ?? bill.grandTotal,
        subtotal: only?.subtotal ?? bill.subtotal,
        discountAmount: only?.discountAmount ?? bill.discountAmount,
        taxAmount: only?.taxAmount ?? bill.taxAmount,
        paidAmount: 0,
        invoiceNumber: only == null
            ? 'Session #${session.id}'
            : (only.saleNumber ?? '#${only.saleId ?? session.id}'),
        cashierName: _ref.read(currentUserProvider)?.fullName ?? '',
        businessName: ctx.company?['businessName'] as String?,
        businessAddress: ctx.company?['address'] as String?,
        businessTaxIdLine: ctx.company?['taxIdLine'] as String?,
        businessPhone: ctx.company?['phone'] as String?,
        website: ctx.company?['website'] as String?,
        currency: bill.currency ?? _currency,
        saleDate: formatReceiptDate(now),
        saleTime: formatReceiptTime(now),
        tableNumber: table,
        orderMode: OrderMode.dineIn,
        exchangeRateKhr: ctx.khrRate,
        localKhrUsdRate: _ref.read(khrUsdExchangeRateProvider),
        isBill: true,
        isDineIn: true,
        isTicketSlip: true,
        customerName: bill.customerName,
      );
      return printViewModel(
        context,
        vm,
        jobName:
            'bill_session${session.id}${only == null ? '' : '_${only.saleId}'}',
      );
    } catch (e) {
      return PrintResult.failed(PrintFailure.other, e.toString());
    }
  }

  /// The receipt for a table session that was just paid (all its orders).
  Future<PrintResult> printPaidSession(
    BuildContext context,
    SessionBillReceipt receipt, {
    bool openCashDrawer = false,
  }) async {
    try {
      final ctx = await _billContext();
      if (!context.mounted) return const PrintResult.failed(PrintFailure.other);
      final now = DateTime.now();
      final vm = ReceiptViewModel.fromSessionBill(
        language: _ref.read(appLanguageProvider),
        l10n: AppLocalizations.of(context),
        items: receipt.items,
        tickets: receipt.tickets,
        total: receipt.grandTotal,
        subtotal: receipt.subtotal,
        taxAmount: receipt.taxAmount,
        paidAmount: receipt.amountPaid,
        invoiceNumber: receipt.billNumber,
        cashierName: _ref.read(currentUserProvider)?.fullName ?? '',
        businessName: ctx.company?['businessName'] as String?,
        businessAddress: ctx.company?['address'] as String?,
        businessTaxIdLine: ctx.company?['taxIdLine'] as String?,
        businessPhone: ctx.company?['phone'] as String?,
        website: ctx.company?['website'] as String?,
        currency: receipt.currency ?? _currency,
        tableNumber: receipt.tableNumber,
        orderMode: OrderMode.dineIn,
        saleDate: formatReceiptDate(now),
        saleTime: formatReceiptTime(now),
        exchangeRateKhr: ctx.khrRate,
        localKhrUsdRate: _ref.read(khrUsdExchangeRateProvider),
        discountAmount: receipt.discountAmount,
        redeemedRewardName: receipt.redeemedRewardName,
        pointsRedeemed: receipt.pointsRedeemed,
        pointsEarned: receipt.pointsEarned,
        customerLoyaltyPoints: receipt.customerLoyaltyPoints,
        customerName: receipt.customerName,
      );
      return printViewModel(
        context,
        vm,
        jobName: 'session_${receipt.sessionId}',
        openCashDrawer: openCashDrawer,
      );
    } catch (e) {
      return PrintResult.failed(PrintFailure.other, e.toString());
    }
  }

  /// A settled bill looked up from the Receipts tab's Bill / CBill views —
  /// every ticket it covered, printed together (per table for a combined bill).
  Future<PrintResult> printBillDetail(
    BuildContext context,
    BillDetailResponse bill,
  ) async {
    try {
      final ctx = await _billContext();
      if (!context.mounted) return const PrintResult.failed(PrintFailure.other);
      final when = DateTime.tryParse(bill.paidAt ?? bill.creditedAt ?? '');
      final at = when?.toLocal() ?? DateTime.now();
      final sections = bill.tableSections;
      final vm = ReceiptViewModel.fromSessionBill(
        language: _ref.read(appLanguageProvider),
        l10n: AppLocalizations.of(context),
        items: bill.items,
        tickets: sections == null ? bill.tickets : null,
        tableSections: sections,
        total: bill.grandTotal,
        subtotal: bill.subtotal,
        taxAmount: bill.taxAmount,
        paidAmount: bill.paidAmount,
        invoiceNumber: bill.billNumber,
        cashierName: _ref.read(currentUserProvider)?.fullName ?? '',
        businessName: ctx.company?['businessName'] as String?,
        businessAddress: ctx.company?['address'] as String?,
        businessTaxIdLine: ctx.company?['taxIdLine'] as String?,
        businessPhone: ctx.company?['phone'] as String?,
        website: ctx.company?['website'] as String?,
        currency: bill.currency ?? _currency,
        tableNumber: bill.tableNumber,
        orderMode: OrderMode.dineIn,
        saleDate: formatReceiptDate(at),
        saleTime: formatReceiptTime(at),
        exchangeRateKhr: ctx.khrRate,
        localKhrUsdRate: _ref.read(khrUsdExchangeRateProvider),
        discountAmount: bill.discountAmount,
        customerName: bill.customerName,
      );
      return printViewModel(context, vm, jobName: 'bill_${bill.billNumber}');
    } catch (e) {
      return PrintResult.failed(PrintFailure.other, e.toString());
    }
  }

  /// Whether Settings → POS Settings → auto-print is on (null if unreadable).
  Future<bool?> autoPrintEnabled() async {
    try {
      final pos = await _ref.read(settingsServiceProvider).getPosSettings();
      return pos['autoPrintReceipt'] as bool? ?? false;
    } catch (_) {
      if (kIsWeb) return null;
      try {
        final storeId =
            StoreScopedReads.currentStoreId ??
            int.tryParse(
              await OfflineDatabase.instance.getMetadata(
                    'last_bootstrap_store_id',
                  ) ??
                  '',
            );
        if (storeId == null || storeId <= 0) return null;
        final cached = await OfflineDatabase.instance.getCachedSettings(
          storeId,
        );
        if (cached != null && cached.containsKey('autoPrintReceipt')) {
          return cached['autoPrintReceipt'] as bool? ?? false;
        }
      } catch (_) {}
      return null;
    }
  }

  /// One cart line on its own as a kitchen slip ("fire this item").
  Future<PrintResult> printItemSlip(BuildContext context, CartItem item) {
    final cart = _ref.read(cartProvider);
    final vm = ReceiptViewModel.fromCart(
      language: _ref.read(appLanguageProvider),
      l10n: AppLocalizations.of(context),
      items: [item],
      total: item.lineTotal,
      subtotal: item.lineTotal,
      paidAmount: 0,
      invoiceNumber: '',
      tableNumber: _ref.read(tableSelectionProvider)?.tableNumber,
      orderMode: cart.orderMode,
      isBill: true,
      isDineIn: cart.orderMode == OrderMode.dineIn,
      isTicketSlip: true,
    );
    return printViewModel(context, vm, jobName: 'item_${item.id}');
  }
}

final printActionsProvider = Provider<PrintActions>((ref) => PrintActions(ref));

/// Shows the outcome of a print as a snackbar. A failure names the problem and
/// offers a shortcut to the printer settings when that is the fix.
void showPrintResult(
  BuildContext context,
  PrintResult result, {
  String? successMessage,
}) {
  if (!context.mounted) return;
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  if (result.ok) {
    messenger.showSnackBar(
      SnackBar(content: Text(successMessage ?? l10n.mobilePrintDone)),
    );
    return;
  }
  final message = switch (result.failure!) {
    PrintFailure.notConfigured => l10n.mobilePrintNotConfigured,
    PrintFailure.permissionDenied => l10n.mobilePrintPermissionDenied,
    PrintFailure.bluetooth => l10n.mobilePrintBluetoothFailed,
    PrintFailure.wifi => l10n.mobilePrintWifiFailed,
    PrintFailure.other =>
      result.detail == null
          ? l10n.printerPrintFailed
          : l10n.mobilePrintFailed(result.detail!),
  };
  final settingsFix = result.failure != PrintFailure.other;
  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: PosTheme.errorRed,
      duration: const Duration(seconds: 6),
      action: settingsFix
          ? SnackBarAction(
              label: l10n.mobilePrintOpenSettings,
              textColor: Colors.white,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PrinterSettingsPage(),
                ),
              ),
            )
          : null,
    ),
  );
}
