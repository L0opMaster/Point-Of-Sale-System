import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';

import '../../../core/providers/khr_usd_exchange_rate_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/services/printing/print_typography.dart';
import '../../../core/services/printing/windows_receipt_fit.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../../core/widgets/print_font_scale_control.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/cart_models.dart';
import '../models/dining_session_models.dart';
import 'dart:async';

import '../services/print_service.dart';
import '../services/printing/cash_drawer_service.dart';
import '../services/printing/printer_platform_support.dart';
import '../services/printing/printer_profile.dart';
import '../services/printing/receipt_bitmap_renderer.dart';
import '../services/printing/receipt_layout_spec.dart';
import '../services/printing/receipt_view_model.dart';
import '../services/printing/thermal_printer_service.dart';
import 'receipt_paper_view.dart';
import 'package:frontend_flutter_pos/core/utils/quantity_format.dart';

/// Minimalist thermal receipt preview inspired by Apple / MUJI design.
/// Black text on white, generous spacing, clean alignment. Optimised for
/// 58 mm and 80 mm thermal receipt printers.
///
/// Renders from a single [ReceiptViewModel] (built in [build] from the raw
/// constructor params below) — the same model the PDF and ESC/POS/bitmap
/// pipelines render from, so this preview never drifts from what actually
/// gets printed.
class ReceiptPreviewScreen extends ConsumerWidget {
  final double total;
  final double subtotal;
  final double discountAmount;
  final double taxAmount;
  final double deliveryCharge;
  final double otherCharge;
  final List<SplitRowReceipt> splits;
  final String? invoiceNumber;
  final String cashierName;
  final List<CartItem>? saleItems;

  /// Table-session combined bill items — when non-null, used INSTEAD of
  /// [saleItems] to build the view model (see [_buildViewModel]), via
  /// [ReceiptViewModel.fromSessionBill]. Set by the table-session Pay/
  /// Credit flow (`payment_screen.dart`'s session branch) so the printed
  /// receipt shows every order's items, not just one Sale's.
  final List<DiningSessionBillItem>? sessionItems;

  /// [sessionItems] grouped by underlying ticket (see
  /// [ReceiptViewModel.ticketGroups]) — set for a single-table session
  /// settlement. Null for a combined multi-table settlement, which sets
  /// [sessionTableSections] instead.
  final List<BillTicketSummary>? sessionTickets;

  /// Set only for a combined multi-table settlement — each table's own
  /// tickets (see [ReceiptViewModel.tableGroups]). Takes precedence over
  /// [sessionTickets] when non-null.
  final List<TableBillSection>? sessionTableSections;
  final String? businessName;
  final String? businessAddress;
  final String? businessTaxIdLine;
  final String? businessPhone;
  final String? website;
  final String? currency;
  final String? footer;
  final String? saleDate;
  final String? saleTime;
  final String? tableNumber;

  /// How this order is served (Dine In / Takeaway / Delivery) — printed as
  /// an "Order Type" row on the bill preview, the paid receipt and a
  /// reprint alike (see [ReceiptViewModel.orderMode]). Null omits the row.
  final OrderMode? orderMode;

  /// Overrides the splits-derived paid/change amounts with the backend's
  /// authoritative values (`ReceiptResponse.paidAmount`/`.changeAmount`)
  /// once the finalized sale has loaded. Null falls back to computing from
  /// [splits] (amount applied vs. [total]) — used only for the brief window
  /// before the backend receipt is available.
  final double? paidAmountOverride;
  final double? changeAmountOverride;

  /// KHR-per-USD rate frozen onto this sale at the time it was created —
  /// never the live Settings rate, so an old receipt keeps showing the
  /// rate that was actually in effect when it was made. Null if the
  /// backend receipt hasn't loaded yet (skips the riel line entirely).
  final double? exchangeRateKhr;

  /// Customer loyalty — see ReceiptViewModel.hasLoyaltyActivity. Shared by
  /// both the single-sale ([saleItems]) and session-bill ([sessionItems])
  /// paths below; [discountAmount] above already covers the reward's
  /// currency value for both.
  final String? redeemedRewardName;
  final int pointsRedeemed;
  final int pointsEarned;
  final int? customerLoyaltyPoints;

  /// The customer this bill was billed to, if any — a table sale never
  /// requires one. Only meaningful alongside [sessionItems]; ignored on the
  /// [saleItems] path (`ReceiptViewModel.fromCart` resolves that receipt's
  /// own customer separately). Null means no "Customer" line is printed.
  final String? customerName;
  final bool usedCash;

  const ReceiptPreviewScreen({
    super.key,
    required this.total,
    this.subtotal = 0,
    this.discountAmount = 0,
    this.taxAmount = 0,
    this.deliveryCharge = 0,
    this.otherCharge = 0,
    required this.splits,
    this.invoiceNumber,
    this.cashierName = '',
    this.saleItems,
    this.sessionItems,
    this.sessionTickets,
    this.sessionTableSections,
    this.businessName,
    this.businessAddress,
    this.businessTaxIdLine,
    this.businessPhone,
    this.website,
    this.currency,
    this.footer,
    this.saleDate,
    this.saleTime,
    this.tableNumber,
    this.orderMode,
    this.paidAmountOverride,
    this.changeAmountOverride,
    this.exchangeRateKhr,
    this.redeemedRewardName,
    this.pointsRedeemed = 0,
    this.pointsEarned = 0,
    this.customerLoyaltyPoints,
    this.customerName,
    this.usedCash = false,
  });

  ReceiptViewModel _buildViewModel(
      AppLanguage language, AppLocalizations l10n, double? localKhrUsdRate) {
    final items = saleItems ?? [];
    final splitsPaid = splits.fold(0.0, (sum, s) => sum + s.amount);
    final totalPaid = paidAmountOverride ?? splitsPaid;
    final change =
        changeAmountOverride ?? (splitsPaid > total ? splitsPaid - total : 0.0);
    final now = DateTime.now();
    final dispDate = saleDate ?? formatReceiptDate(now);
    final dispTime = saleTime ?? formatReceiptTime(now);

    final sessionBillItems = sessionItems;
    if (sessionBillItems != null) {
      return ReceiptViewModel.fromSessionBill(
        language: language,
        l10n: l10n,
        items: sessionBillItems,
        tickets: sessionTickets,
        tableSections: sessionTableSections,
        total: total,
        subtotal: subtotal,
        taxAmount: taxAmount,
        paidAmount: totalPaid,
        changeAmount: change,
        invoiceNumber: invoiceNumber,
        cashierName: cashierName,
        businessName: businessName,
        businessAddress: businessAddress,
        businessTaxIdLine: businessTaxIdLine,
        businessPhone: businessPhone,
        website: website,
        currency: currency,
        saleDate: dispDate,
        saleTime: dispTime,
        tableNumber: tableNumber,
        orderMode: orderMode,
        exchangeRateKhr: exchangeRateKhr,
        localKhrUsdRate: localKhrUsdRate,
        discountAmount: discountAmount,
        redeemedRewardName: redeemedRewardName,
        pointsRedeemed: pointsRedeemed,
        pointsEarned: pointsEarned,
        customerLoyaltyPoints: customerLoyaltyPoints,
        customerName: customerName,
      );
    }

    return ReceiptViewModel.fromCart(
      language: language,
      l10n: l10n,
      total: total,
      subtotal: subtotal,
      discountAmount: discountAmount,
      taxAmount: taxAmount,
      deliveryCharge: deliveryCharge,
      otherCharge: otherCharge,
      items: items,
      paidAmount: totalPaid,
      changeAmount: change,
      invoiceNumber: invoiceNumber,
      cashierName: cashierName,
      businessName: businessName,
      businessAddress: businessAddress,
      businessTaxIdLine: businessTaxIdLine,
      businessPhone: businessPhone,
      website: website,
      currency: currency,
      footer: footer,
      saleDate: dispDate,
      saleTime: dispTime,
      tableNumber: tableNumber,
      orderMode: orderMode,
      exchangeRateKhr: exchangeRateKhr,
      localKhrUsdRate: localKhrUsdRate,
      redeemedRewardName: redeemedRewardName,
      pointsRedeemed: pointsRedeemed,
      pointsEarned: pointsEarned,
      customerLoyaltyPoints: customerLoyaltyPoints,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final language = ref.watch(appLanguageProvider);
    final localKhrUsdRate = ref.watch(khrUsdExchangeRateProvider);
    final receipt = _buildViewModel(language, l10n, localKhrUsdRate);
    final scaleOffset = ref.watch(printFontScaleOffsetProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF8F8F6),
      appBar: AppBar(
        title: Text(l10n.receiptTitle),
        // backgroundColor: Colors.white,
        // foregroundColor: Colors.black87,
        elevation: 0.5,
        actions: [
          const PrintFontScaleControl(),
          IconButton(
            icon: const Icon(Icons.content_copy, size: 20),
            tooltip: l10n.commonClose,
            onPressed: () => _printReceipt(context, ref, receipt, scaleOffset),
          ),
          IconButton(
            icon: const Icon(Icons.print, size: 22),
            tooltip: l10n.receiptPrint,
            onPressed: () => _printReceipt(context, ref, receipt, scaleOffset),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 22),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
          child: ReceiptPaperView(
            receipt: receipt,
            width: 300,
            typography: ReceiptTypography.from(
                ReceiptFontSizes.mm80.scaled(scaleOffset)),
          ),
        ),
      ),
    );
  }

  // ── Print action ─────────────────────────────────
  // Copies plain text to the clipboard as a fallback, then prints via
  // whichever transport is configured in Settings → Printers: PDF (with the
  // Khmer font embedded) for driver-connected printers, or raw ESC/POS
  // (native text, or a Khmer bitmap when needed) for direct thermal
  // Bluetooth/USB/Network printers — same pipeline as PrintService.

  void _printReceipt(
    BuildContext context,
    WidgetRef ref,
    ReceiptViewModel receipt,
    double scaleOffset,
  ) {
    HapticFeedback.mediumImpact();
    Clipboard.setData(ClipboardData(text: _plainTextReceipt(receipt)));
    _printPdfOrThermal(context, ref, receipt, scaleOffset);
  }

  String _plainTextReceipt(ReceiptViewModel r) {
    final labels = r.labels;
    final buf = StringBuffer()
      ..writeln()
      ..writeln('       ${r.businessName}')
      ..writeln();
    if (r.address != null) buf.writeln('  ${r.address}');
    if (r.phone != null) buf.writeln('  ${labels.telFormat(r.phone!)}');
    if (r.taxIdLine != null) buf.writeln('  ${r.taxIdLine}');
    buf.writeln();
    buf.writeln('  ${r.invoiceNumber}');
    buf.writeln('  ${r.date} ${r.time}');
    if (r.cashierName != null) buf.writeln('  ${r.cashierName}');
    if (r.tableNumber != null) buf.writeln('  ${r.tableNumber}');
    buf.writeln();
    for (final line in r.lines) {
      buf.writeln(
          '  ${line.name.padRight(20)} ${formatQuantity(line.qty)}${r.fmt(line.lineTotal).padLeft(8)}');
      if (line.modifierSummary != null) {
        buf.writeln('    ${line.modifierSummary}');
      }
    }
    buf.writeln();
    buf.writeln('  ${labels.subtotal}${r.fmt(r.subtotal).padLeft(24)}');
    for (final adj in r.adjustments) {
      final label = adj.type.labelFrom(labels);
      buf.writeln('  $label${r.fmtAdjustment(adj).padLeft(32 - label.length)}');
    }
    buf.writeln('  ${labels.total.toUpperCase()}${r.fmt(r.total).padLeft(28)}');
    buf.writeln();
    buf.writeln('  ${labels.paid}${r.fmt(r.paidAmount).padLeft(28)}');
    if (r.changeAmount > 0) {
      buf.writeln(
          '  ${labels.cashReceived}${r.fmt(r.paidAmount + r.changeAmount).padLeft(19)}');
      buf.writeln('  ${labels.change}${r.fmt(r.changeAmount).padLeft(26)}');
    }
    if (r.showExchangeRate) {
      buf.writeln();
      buf.writeln(
          '  ${labels.exchangeRate}   ${labels.exchangeRateValueFormat(ReceiptViewModel.khrGroup(r.exchangeRateKhr!))}');
      buf.writeln(
          '  ${labels.totalRiel}${ReceiptViewModel.khrGroup(r.khrTotal).padLeft(20)} ៛');
    }
    buf.writeln();
    buf.writeln('       ${r.footer}');
    return buf.toString();
  }

  Future<void> _printPdfOrThermal(
    BuildContext context,
    WidgetRef ref,
    ReceiptViewModel receipt,
    double scaleOffset,
  ) async {
    try {
      final config = await ref.read(thermalPrinterServiceProvider).loadConfig();
      final drawerSettings =
          await ref.read(cashDrawerServiceProvider).loadSettings();
      final openDrawerOnPrint =
          drawerSettings.shouldTriggerOnPrint(usedCash: usedCash);
      if (!context.mounted) return;

      if (config.transportType == PrinterTransportType.pdfDriver) {
        // Windows: render for the page the driver will really print on, so an
        // 80mm receipt fills the roll's printable width instead of being
        // clipped by fit-to-page — see windows_receipt_fit.dart. This has to
        // go through printReceiptOnWindows (not showNativePrintDialog on a
        // pre-built PDF) because only that path is given the driver's own
        // page geometry inside `Printing.layoutPdf`'s layout callback.
        final windowsResult = await printReceiptOnWindows(
          name: 'receipt_${invoiceNumber ?? "preview"}',
          headPrintableWidthPoints:
              printableReceiptWidthForPaper(config.paperSize.printableWidthMm),
          buildBytes: (pageFormat) => ref
              .read(printServiceProvider)
              .buildReceiptPdf(receipt, config.paperSize,
                  context: context,
                  marginLeft: pageFormat.marginLeft / PdfPageFormat.mm,
                  marginRight: pageFormat.marginRight / PdfPageFormat.mm,
                  scaleOffset: scaleOffset,
                  forWindowsDriver: true),
        );
        if (windowsResult != null) {
          if (windowsResult && openDrawerOnPrint) {
            unawaited(ref.read(cashDrawerServiceProvider).triggerIfConfigured(
                  stage: CashDrawerTriggerStage.print,
                  usedCash: usedCash,
                ));
          }
          if (!windowsResult && context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(context.l10n.printerPrintFailed)),
            );
          }
          return;
        }

        // Non-Windows, or the Windows path couldn't reach the driver: fall
        // back to the ordinary PDF route.
        final pdfBytes = await ref.read(printServiceProvider).buildReceiptPdf(
            receipt, config.paperSize,
            context: context, scaleOffset: scaleOffset);
        final ok = await PrintService.showNativePrintDialog(
          pdfBytes,
          name: 'receipt_${invoiceNumber ?? "preview"}',
        );
        if (ok && openDrawerOnPrint) {
          unawaited(ref.read(cashDrawerServiceProvider).triggerIfConfigured(
                stage: CashDrawerTriggerStage.print,
                usedCash: usedCash,
              ));
        }
        if (!ok && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.l10n.printerPrintFailed)),
          );
        }
      } else {
        await ref.read(thermalPrinterServiceProvider).printReceipt(
              context,
              receipt,
              config,
              scaleOffset: scaleOffset,
              openCashDrawer: openDrawerOnPrint,
            );
      }
    } catch (e) {
      debugPrint('Print failed: $e');
      if (context.mounted) {
        final message = e is ReceiptRenderException
            ? e.message
            : e is PrinterUnsupportedException
                // Bluetooth on Windows: say so, instead of sending the cashier to look at a printer that is not the problem.
                ? context.l10n.xReportPrintFailed(e.transport == PrinterTransportType.bluetooth
                    ? context.l10n.printerBluetoothUnsupportedWindows
                    : e.message)
                : context.l10n.printerPrintFailed;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
    }
  }
}

class SplitRowReceipt {
  final String methodLabel;
  final double amount;
  SplitRowReceipt({required this.methodLabel, required this.amount});
}
