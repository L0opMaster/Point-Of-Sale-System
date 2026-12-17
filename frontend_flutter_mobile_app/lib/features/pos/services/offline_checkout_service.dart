import 'dart:convert';

import '../../../core/storage/offline_database.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/tax_calculator.dart';
import '../models/cart_models.dart';
import '../models/receipt_models.dart';
import '../providers/cart_provider.dart';
import 'sale_service.dart';

class OfflineCheckoutResult {
  const OfflineCheckoutResult({
    required this.record,
    required this.saleResponse,
    required this.receiptResponse,
  });

  final OfflineSaleRecord record;
  final SaleResponse saleResponse;
  final ReceiptResponse receiptResponse;
}

/// Finalizes a walk-in/cash/static-QR/card/$0-comp checkout locally when offline:
/// computes TaxCalculator-parity totals, persists atomically to `offline_sales` +
/// `sync_outbox`, decrements local cached stock best-effort, and produces a
/// complete [ReceiptResponse] for local ESC/POS thermal printing.
class OfflineCheckoutService {
  OfflineCheckoutService({required final OfflineDatabase database})
      : _database = database;

  final OfflineDatabase _database;

  Future<OfflineCheckoutResult> completeOfflineCheckout({
    required final String clientRef,
    required final String terminalId,
    required final int storeId,
    required final int? shiftId,
    required final String cashierName,
    final String? offlineCashierEmail,
    required final CartState cart,
    required final List<Map<String, dynamic>> saleLinesPayload,
    required final List<Map<String, dynamic>> paymentsPayload,
    required final int? customerId,
    final String? customerName,
    final String? localHeldTicketId,
  }) async {
    final cachedSettings = await _database.getCachedSettings(storeId);
    final taxInclusive =
        cachedSettings?['taxInclusive'] as bool? ?? cart.taxInclusive;

    final taxLines = <TaxLine>[];
    final receiptLines = <ReceiptLine>[];
    final deductions = <({int productId, double qty})>[];

    for (final item in cart.items) {
      final lineDiscountMinor =
          Money.toMinor((item.discountAmount ?? 0) * item.qty);
      final netMinor =
          (Money.lineTotalMinor(item.unitPrice, item.qty) - lineDiscountMinor)
              .clamp(0, 1 << 52);
      taxLines.add(
        TaxLine(netMinor: netMinor, rate: item.product.effectiveTaxRate),
      );
      deductions.add((productId: item.product.id, qty: item.qty.toDouble()));

      receiptLines.add(
        ReceiptLine(
          nameEn: item.product.nameEn,
          nameKm: item.product.nameKm,
          qty: item.qty.toDouble(),
          unitSymbol: item.product.saleUnitCode,
          unitPrice: item.unitPrice,
          lineTotal: Money.toMajor(netMinor),
          modifierAmount: item.modifierPriceDelta,
          modifierSummary: item.selectedModifiers.isEmpty
              ? null
              : item.selectedModifiers
                    .map((m) => '${m.groupName}: ${m.optionName}')
                    .join(', '),
        ),
      );
    }

    final subtotalMinor = taxLines.fold<int>(0, (sum, l) => sum + l.netMinor);
    final discountMinor = Money.toMinor(
      cart.discountAmount,
    ).clamp(0, subtotalMinor);
    final taxMinor = TaxCalculator.compute(
      taxLines,
      discountMinor: discountMinor,
      inclusive: taxInclusive,
    ).taxMinor;
    final grandTotalMinor = taxInclusive
        ? (subtotalMinor - discountMinor)
        : (subtotalMinor - discountMinor + taxMinor);
    final grandTotal = Money.toMajor(grandTotalMinor);

    final totalTendered = paymentsPayload.fold<double>(
      0.0,
      (sum, p) => sum + ((p['amount'] as num?)?.toDouble() ?? 0.0),
    );
    final appliedAmount =
        totalTendered >= grandTotal ? grandTotal : totalTendered;
    final changeAmount =
        totalTendered > grandTotal ? (totalTendered - grandTotal) : 0.0;

    final nowIso = DateTime.now().toUtc().toIso8601String();
    final syncPayload = <String, dynamic>{
      'clientRef': clientRef,
      'clientCreatedAt': nowIso,
      'storeId': storeId,
      if (shiftId != null) 'shiftId': shiftId,
      'terminalId': terminalId,
      if (offlineCashierEmail != null && offlineCashierEmail.isNotEmpty)
        'offlineCashierEmail': offlineCashierEmail,
      if (customerId != null) 'customerId': customerId,
      'orderMode': cart.orderMode.backendValue,
      if (discountMinor > 0) 'invoiceDiscount': Money.toMajor(discountMinor),
      if (discountMinor > 0 && cart.discountReason != null)
        'discountReason': cart.discountReason,
      'clientGrandTotal': grandTotal,
      'lines': saleLinesPayload,
      'payments': paymentsPayload,
    };

    final shortTerm = terminalId.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    final terminalCode = shortTerm.isEmpty
        ? 'POS'
        : (shortTerm.length > 4
              ? shortTerm.substring(0, 4).toUpperCase()
              : shortTerm.toUpperCase());

    String? resolvedCustomerName = customerName;
    if (customerId != null &&
        (resolvedCustomerName == null || resolvedCustomerName.isEmpty)) {
      resolvedCustomerName = await _lookupCustomerName(_database, customerId);
    }

    final snapshotReceipt = ReceiptResponse(
      businessName:
          cachedSettings?['businessName']?.toString() ?? 'KAKNNEA POS',
      address: cachedSettings?['businessAddress']?.toString(),
      phone: cachedSettings?['businessPhone']?.toString(),
      currency: cachedSettings?['currency']?.toString() ?? 'USD',
      footer: cachedSettings?['receiptFooter']?.toString(),
      taxIdLine: cachedSettings?['taxId']?.toString(),
      logoUrl: cachedSettings?['receiptLogoUrl']?.toString(),
      exchangeRateKhr: (cachedSettings?['exchangeRateKhr'] as num?)?.toDouble(),
      saleId: 0,
      saleNumber: null,
      shiftId: shiftId,
      storeId: storeId,
      createdAt: nowIso,
      cashierName: cashierName,
      customerName: resolvedCustomerName,
      orderMode: cart.orderMode.backendValue,
      status: 'PAID',
      lines: receiptLines,
      payments: paymentsPayload
          .map(
            (p) => ReceiptPayment(
              method: p['method']?.toString() ?? 'CASH',
              amount: (p['amount'] as num?)?.toDouble() ?? 0.0,
            ),
          )
          .toList(),
      subtotal: Money.toMajor(subtotalMinor),
      taxAmount: Money.toMajor(taxMinor),
      discountAmount: Money.toMajor(discountMinor),
      total: grandTotal,
      paidAmount: totalTendered,
      changeAmount: double.parse(changeAmount.toStringAsFixed(2)),
    );

    final record = await _database.recordOfflineSale(
      clientRef: clientRef,
      terminalShortCode: terminalCode,
      storeId: storeId,
      shiftId: shiftId,
      grandTotal: grandTotal,
      paidAmount: appliedAmount,
      syncPayload: syncPayload,
      stockDeductions: deductions,
      consumedLocalHeldTicketId: localHeldTicketId,
      receiptSnapshot: snapshotReceipt.toJson(),
    );

    final paymentSummaries = paymentsPayload
        .map(
          (p) => PaymentSummary(
            method: p['method']?.toString() ?? 'CASH',
            amount: (p['amount'] as num?)?.toDouble() ?? 0.0,
            status: 'COMPLETED',
          ),
        )
        .toList();

    final saleResponse = SaleResponse(
      id: 0,
      invoiceNumber: record.offlineReceiptRef,
      status: 'PAID',
      grandTotal: grandTotal,
      paidAmount: appliedAmount,
      customerId: customerId,
      customerName: resolvedCustomerName,
      cashierName: cashierName,
      createdAt: record.createdAt.toIso8601String(),
      currency: cachedSettings?['currency']?.toString() ?? 'USD',
      payments: paymentSummaries,
    );

    final receiptResponse = ReceiptResponse.fromJson(
      snapshotReceipt.toJson()
        ..['saleNumber'] = record.offlineReceiptRef
        ..['createdAt'] = record.createdAt.toIso8601String(),
    );

    return OfflineCheckoutResult(
      record: record,
      saleResponse: saleResponse,
      receiptResponse: receiptResponse,
    );
  }

  static Future<String?> _lookupCustomerName(
    final OfflineDatabase database,
    final int customerId,
  ) async {
    try {
      final customers = await database.queryCachedCustomers();
      for (final c in customers) {
        if ((c['id'] as num?)?.toInt() == customerId) {
          return c['displayName']?.toString() ?? c['nameEn']?.toString();
        }
      }
    } catch (_) {}
    return null;
  }

  /// Reconstructs a full [ReceiptResponse] for any saved [OfflineSaleRecord]
  /// (used by `/offline-sync` and `ReceiptsPage` offline view/reprint).
  static Future<ReceiptResponse> buildReceiptFromRecord({
    required final OfflineSaleRecord sale,
    required final OfflineDatabase database,
    required final String cashierName,
    final int? fallbackStoreId,
    final int? overrideSaleId,
  }) async {
    try {
      final rawSnap = await database.getMetadata(
        'receipt_snap_${sale.clientRef}',
      );
      if (rawSnap != null && rawSnap.isNotEmpty) {
        final decoded = Map<String, dynamic>.from(jsonDecode(rawSnap) as Map);
        decoded['saleId'] = overrideSaleId ?? sale.serverSaleId ?? 0;
        decoded['saleNumber'] =
            sale.serverInvoiceNumber ?? sale.offlineReceiptRef;
        decoded['status'] = sale.status;
        decoded['createdAt'] = sale.createdAt.toIso8601String();
        if (cashierName.isNotEmpty) {
          decoded['cashierName'] = cashierName;
        }
        return ReceiptResponse.fromJson(decoded);
      }
    } catch (_) {}

    final payload = jsonDecode(sale.payloadJson) as Map<String, dynamic>;
    final lastBootstrapStoreId = int.tryParse(
      await database.getMetadata('last_bootstrap_store_id') ?? '',
    );
    final storeId =
        sale.storeId ??
        (payload['storeId'] as num?)?.toInt() ??
        fallbackStoreId ??
        lastBootstrapStoreId ??
        0;
    final cachedSettings = await database.getCachedSettings(storeId);
    final cachedProducts = await database.queryCachedProducts(storeId: storeId);
    final byId = <int, Map<String, dynamic>>{
      for (final p in cachedProducts)
        if (p['id'] is num) (p['id'] as num).toInt(): p,
    };

    final taxInclusive = cachedSettings?['taxInclusive'] as bool? ?? false;
    final rawLines = (payload['lines'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    final taxLines = <TaxLine>[];
    final lines = <ReceiptLine>[];
    for (final l in rawLines) {
      final pid = (l['productId'] as num?)?.toInt();
      final prod = pid != null ? byId[pid] : null;
      final qty = (l['quantity'] as num?)?.toDouble() ?? 1.0;
      final unitPrice =
          (l['unitPrice'] as num?)?.toDouble() ??
          (prod?['price'] as num?)?.toDouble() ??
          0.0;
      final lineDiscount = (l['lineDiscount'] as num?)?.toDouble() ?? 0.0;
      final netMinor = (Money.toMinor(unitPrice * qty) -
              Money.toMinor(lineDiscount))
          .clamp(0, 1 << 52);
      final effRate = (prod?['effectiveTaxRate'] as num?)?.toDouble() ?? 0.0;
      taxLines.add(TaxLine(netMinor: netMinor, rate: effRate));
      lines.add(
        ReceiptLine(
          nameEn: prod?['nameEn']?.toString() ?? 'Item #$pid',
          nameKm: prod?['nameKm']?.toString(),
          qty: qty,
          unitSymbol: prod?['saleUnitCode']?.toString(),
          unitPrice: unitPrice,
          lineTotal: Money.toMajor(netMinor),
          modifierSummary: l['modifierSummary']?.toString(),
        ),
      );
    }

    final subtotalMinor = taxLines.fold<int>(0, (s, l) => s + l.netMinor);
    final discountMinor = Money.toMinor(
      (payload['invoiceDiscount'] as num?)?.toDouble() ?? 0.0,
    ).clamp(0, subtotalMinor);
    final taxMinor = TaxCalculator.compute(
      taxLines,
      discountMinor: discountMinor,
      inclusive: taxInclusive,
    ).taxMinor;

    final rawPayments =
        (payload['payments'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
    final customerId = (payload['customerId'] as num?)?.toInt();
    final customerName = customerId != null
        ? await _lookupCustomerName(database, customerId)
        : null;
    final totalTendered = rawPayments.fold<double>(
      0.0,
      (sum, p) => sum + ((p['amount'] as num?)?.toDouble() ?? 0.0),
    );
    final change = totalTendered > sale.grandTotal
        ? (totalTendered - sale.grandTotal)
        : 0.0;

    return ReceiptResponse(
      businessName:
          cachedSettings?['businessName']?.toString() ?? 'KAKNNEA POS',
      address: cachedSettings?['businessAddress']?.toString(),
      phone: cachedSettings?['businessPhone']?.toString(),
      currency: cachedSettings?['currency']?.toString() ?? 'USD',
      footer: cachedSettings?['receiptFooter']?.toString(),
      taxIdLine: cachedSettings?['taxId']?.toString(),
      logoUrl: cachedSettings?['receiptLogoUrl']?.toString(),
      exchangeRateKhr: (cachedSettings?['exchangeRateKhr'] as num?)?.toDouble(),
      saleId: overrideSaleId ?? sale.serverSaleId ?? 0,
      saleNumber: sale.serverInvoiceNumber ?? sale.offlineReceiptRef,
      shiftId: sale.shiftId,
      storeId: storeId,
      createdAt: sale.createdAt.toIso8601String(),
      cashierName: cashierName,
      customerName: customerName,
      orderMode: payload['orderMode']?.toString(),
      status: sale.status,
      lines: lines,
      payments: rawPayments
          .map(
            (p) => ReceiptPayment(
              method: p['method']?.toString() ?? 'CASH',
              amount: (p['amount'] as num?)?.toDouble() ?? 0.0,
            ),
          )
          .toList(),
      subtotal: Money.toMajor(subtotalMinor),
      taxAmount: Money.toMajor(taxMinor),
      discountAmount: Money.toMajor(discountMinor),
      total: sale.grandTotal,
      paidAmount: totalTendered,
      changeAmount: double.parse(change.toStringAsFixed(2)),
    );
  }
}
