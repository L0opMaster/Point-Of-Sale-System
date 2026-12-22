// Printing service for generating and printing receipts.
//
// Two pipelines, chosen by the printer configured in Settings → Printers
// (see [PrinterConfig]):
//  - [PrinterTransportType.pdfDriver]: renders a PDF (with the bundled
//    Khmer font embedded) and hands it to the OS print dialog via the
//    `printing` package — for driver-connected / large-format printers.
//  - bluetooth/usb/network: builds raw ESC/POS bytes (native text, or a
//    Khmer bitmap when needed) via [ThermalPrinterService] and writes them
//    directly to the transport — for thermal printers with no OS driver.
//
// Both pipelines render from the same [ReceiptViewModel] (see
// `printing/receipt_view_model.dart`), and this PDF pipeline draws its
// sections, typography and spacing from `printing/receipt_layout_spec.dart`
// — the same values receipt_preview_screen.dart's on-screen widgets were
// measured from — so the printed PDF cannot silently drift back into a
// different-looking document than what the cashier saw on screen.
import '../../../core/models/daily_close_model.dart';
import 'printing/daily_close_print_document.dart';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/models/daily_report_model.dart';
import '../../../core/models/x_report_model.dart';
import '../../../core/models/z_report_model.dart';
import '../../../core/providers/currency_provider.dart';
import '../../../core/providers/khr_usd_exchange_rate_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/printing/brand_print_logo.dart';
import '../../../core/services/printing/print_typography.dart';
import '../../../core/services/printing/windows_receipt_fit.dart';
import '../../../core/services/printing/windows_dialog_foreground_stub.dart'
    if (dart.library.io) '../../../core/services/printing/windows_dialog_foreground_io.dart';
import '../../../core/utils/khmer_text.dart';
import '../../../core/utils/print_perf.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/receipt_models.dart';
import '../screens/payment_screen.dart' show PaymentMethodX;
import 'printing/escpos_receipt_builder.dart' show thermalCutBytes, bandedImageRaster;
import 'settings_service.dart';
import 'printing/cash_drawer_commands.dart';
import 'printing/khmer_pdf_font.dart';
import 'printing/printer_pdf_format.dart';
import 'printing/printer_platform_support.dart';
import 'printing/printer_profile.dart';
import 'printing/receipt_bitmap_renderer.dart';
import 'printing/receipt_labels.dart';
import 'printing/receipt_layout_spec.dart';
import 'printing/receipt_view_model.dart';
import 'printing/thermal_printer_service.dart';
import 'printing/web_serial_drawer.dart';
import 'printing/daily_report_a4_renderer.dart';
import 'printing/daily_report_print_document.dart';
import 'printing/x_report_a4_renderer.dart';
import 'printing/x_report_print_document.dart';
import 'printing/x_report_thermal_renderer.dart';
import 'printing/z_report_a4_renderer.dart';
import 'printing/z_report_print_document.dart';
import 'printing/ticket_line_widgets.dart';
import 'package:frontend_flutter_pos/core/utils/quantity_format.dart';

/// Price and Total column widths (PDF points) of the `pw.Text` receipt's item
/// table. Narrower than the old single 64pt total column so a Price column
/// fits beside it on a 72mm roll without crushing the item name.
const double _pdfPriceColumnWidth = 46;
const double _pdfTotalColumnWidth = 52;

// Printer output must be pure black — light greys (0xFF999999 / 0xFF666666)
// print faint-to-invisible on real thermal/driver printers, even though
// they read fine as a screen hierarchy. Matches the equivalent flattening
// in receipt_paper_view.dart's `_grey`/`_greyDark`.
const _grey = PdfColors.black;
const _greyDark = PdfColors.black;

/// Bold-vs-normal weight for a given [PrintTextRole], per the shared role
/// table in `print_typography.dart` — the single source of truth every
/// receipt PDF text call in this file resolves its `fontWeight` from.
pw.FontWeight _weightFor(PrintTextRole role) =>
    role.isBold ? pw.FontWeight.bold : pw.FontWeight.normal;

/// The result of a receipt print: whether the job was submitted, and, when it was not because the chosen connection cannot work
/// on this platform (Bluetooth on Windows), the message to show the cashier. [errorMessage] is null for every other failure -
/// the caller then shows its own generic "print failed" text.
typedef PrintOutcome = ({bool success, String? errorMessage});

extension PrintOutcomeText on PrintOutcome {
  /// What to tell the cashier after a failed print: "Print failed: <reason>" when the outcome carries a reason,
  /// otherwise the caller's own generic [fallback].
  String failureText(AppLocalizations l10n, String fallback) =>
      errorMessage == null ? fallback : l10n.xReportPrintFailed(errorMessage!);
}

const PrintOutcome _printed = (success: true, errorMessage: null);
const PrintOutcome _printFailed = (success: false, errorMessage: null);

/// The failure outcome for [e]: its readable message when it is a [PrinterUnsupportedException] (localized where [context] is
/// still mounted), otherwise no message.
PrintOutcome _failureOutcome(BuildContext context, Object e) {
  if (e is! PrinterUnsupportedException) return _printFailed;
  final message = e.transport == PrinterTransportType.bluetooth && context.mounted
      ? AppLocalizations.of(context).printerBluetoothUnsupportedWindows
      : e.message;
  return (success: false, errorMessage: message);
}

class PrintService {
  PrintService(this._api, this._ref,
      {this.bitmapRenderer = const ReceiptBitmapRenderer()});

  /// Prints the PDF for [bytes] in a way that can never freeze the app.
  ///
  /// On macOS the native print panel (`Printing.layoutPdf` → `NSPrintPanel`)
  /// can deadlock this Flutter embedder's experimental "merged UI and
  /// platform thread" mode and/or hide behind the app window (the run log's
  /// recurring `Failed to foreground app; open returned 1`), leaving the POS
  /// frozen on the print step. So on macOS we bypass the modal panel
  /// entirely: write the PDF to a temp file and open it in the default
  /// viewer (Preview). The user can print from there. This never blocks or
  /// crashes the UI.
  ///
  /// On all other platforms we keep the normal OS print dialog but guard it
  /// with [timeout] so a hidden/undismissable sheet still can't hang
  /// forever. Returns `true` if the job was submitted.
  static Future<bool> showNativePrintDialog(
    Uint8List bytes, {
    required String name,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS) {
      return _openPdfWithDefaultViewer(bytes, name: name);
    }
    try {
      // Windows: keep the Print Setup dialog in front of the app.
      unawaited(raiseOwnPrintDialog());
      await Printing.layoutPdf(
        onLayout: (_) => bytes,
        name: name,
      ).timeout(timeout);
      return true;
    } on TimeoutException {
      debugPrint('[Print] Native print dialog timed out after $timeout '
          '(sheet hidden or not completed): $name');
      return false;
    }
  }

  /// macOS-safe print: write [bytes] to a temp file and `open` it in the
  /// default PDF viewer. Returns false only if the file couldn't be written
  /// or opened.
  static Future<bool> _openPdfWithDefaultViewer(
    Uint8List bytes, {
    required String name,
  }) async {
    try {
      final safeName = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final file = File(
        '${Directory.systemTemp.path}/kaknnea_$safeName.pdf',
      );
      await file.writeAsBytes(bytes, flush: true);
      // Always open in Preview (`open -a Preview`) so the receipt never ends
      // up in Chrome or whatever the user's system PDF default happens to be.
      await Process.run('open', ['-a', 'Preview', file.path]);
      return true;
    } catch (e) {
      debugPrint('[Print] Failed to open PDF on macOS: $e');
      return false;
    }
  }

  final ApiService _api;
  final Ref _ref;

  /// Injectable for tests — the same pattern [EscPosReceiptBuilder] already
  /// uses to substitute a fake renderer that skips real off-screen widget
  /// mounting (which needs a live `Overlay`/frame pump; see that class's
  /// test file for why this matters).
  final ReceiptBitmapRenderer bitmapRenderer;

  /// Print a receipt for the given [saleId]. [context] must be mounted —
  /// callers invoking this after an `await` must check `mounted` first,
  /// since it may need to rasterize a Khmer bitmap (see
  /// [ThermalPrinterService.printReceipt]).
  /// Returns whether the print job was submitted; when it was not because the
  /// chosen connection cannot work on this platform (Bluetooth on Windows), the
  /// outcome carries the message to show the cashier (see [PrintOutcome]).
  Future<PrintOutcome> printReceipt(BuildContext context, int saleId,
      {double scaleOffset = 0, bool openCashDrawer = false}) async {
    try {
      final receiptJson = await _api
          .get<Map<String, dynamic>>('/api/pos/sales/$saleId/receipt');
      if (!context.mounted) return _printFailed;
      final receipt = ReceiptResponse.fromJson(receiptJson);
      final language = _ref.read(appLanguageProvider);
      final l10n = AppLocalizations.of(context);
      // Fallback for a sale with no frozen exchangeRateKhr (created before
      // HeldTicketService started freezing one, or before that field
      // existed at all) — without this, reprinting it would permanently
      // show no exchange-rate line no matter what Settings says today. Only
      // used when the sale's own value is null — see
      // ReceiptViewModel.fromReceiptResponse's doc comment.
      double? liveKhrRate;
      try {
        final rates = await _ref.read(tenderCurrenciesProvider.future);
        liveKhrRate = rates['KHR']?.ratePerUsd;
      } catch (_) {
        // No live rate available either — stays null, exchange rate line
        // is simply omitted, same as today.
      }
      if (!context.mounted) return _printFailed;
      final viewModel = ReceiptViewModel.fromReceiptResponse(
          receipt, language, l10n,
          exchangeRateKhrFallback: liveKhrRate,
          localKhrUsdRate: _ref.read(khrUsdExchangeRateProvider));
      return printReceiptViewModel(context, viewModel,
          jobName: 'receipt_$saleId',
          scaleOffset: scaleOffset,
          openCashDrawer: openCashDrawer);
    } catch (e) {
      debugPrint('Print failed: $e');
      return _failureOutcome(context, e);
    }
  }

  /// Print an already-built [receipt] directly — no backend sale lookup.
  /// Used for [printReceipt] itself (after it fetches and builds the
  /// view model) and for a pre-payment "bill" print of an in-progress cart
  /// (see [ReceiptViewModel.fromCart]), where no sale exists yet. Shares the
  /// exact PDF/thermal transport branching [printReceipt] already used, so a
  /// pre-payment bill and the final paid receipt always come out of the same
  /// pipeline. Returns whether the print job was submitted; a failure caused by
  /// hardware this platform cannot use (Bluetooth on Windows) comes back with
  /// the message to show the cashier, any other failure with none (the caller
  /// shows its own generic text).
  Future<PrintOutcome> printReceiptViewModel(
    BuildContext context,
    ReceiptViewModel receipt, {
    required String jobName,
    double scaleOffset = 0,
    bool openCashDrawer = false,
  }) async {
    try {
      final config =
          await _ref.read(thermalPrinterServiceProvider).loadConfig();
      if (!context.mounted) return _printFailed;
      if (config.transportType == PrinterTransportType.pdfDriver) {
        if (openCashDrawer && kIsWeb) {
          unawaited(WebSerialDrawer.trySendBytes(kCashDrawerKickBytes));
        }
        // Windows: render for the page the driver will actually print on
        // (see windows_receipt_fit.dart) so an 80mm receipt fills the roll
        // instead of being shrunk — and clipped — by fit-to-page.
        final windowsResult = await printReceiptOnWindows(
          name: jobName,
          // Lay the receipt out inside the configured roll's reachable print
          // width (72mm of an 80mm roll), not the driver's reported media —
          // see windowsReceiptPageFormat.
          headPrintableWidthPoints:
              printableReceiptWidthForPaper(config.paperSize.printableWidthMm),
          buildBytes: (pageFormat) => buildReceiptPdf(
            receipt,
            config.paperSize,
            context: context,
            marginLeft: pageFormat.marginLeft / PdfPageFormat.mm,
            marginRight: pageFormat.marginRight / PdfPageFormat.mm,
            scaleOffset: scaleOffset,
            forWindowsDriver: true,
          ),
        );
        if (windowsResult != null) {
          return windowsResult ? _printed : _printFailed;
        }

        final pdfBytes = await buildReceiptPdf(
          receipt,
          config.paperSize,
          context: context,
          marginLeft: config.marginLeft,
          marginRight: config.marginRight,
          scaleOffset: scaleOffset,
        );
        await showNativePrintDialog(pdfBytes, name: jobName);
      } else {
        if (!context.mounted) return _printFailed;
        await _ref.read(thermalPrinterServiceProvider).printReceipt(
              context,
              receipt,
              config,
              scaleOffset: scaleOffset,
              openCashDrawer: openCashDrawer,
            );
      }
      return _printed;
    } catch (e) {
      if (e is ReceiptRenderException) {
        debugPrint('Khmer receipt render failed: ${e.message}');
      } else {
        debugPrint('Print failed: $e');
      }
      return _failureOutcome(context, e);
    }
  }

  /// Prints a compact queue-number ticket — just the number in large print,
  /// not an itemized bill — so a customer can carry it and be called up
  /// when their order is ready. Distinct from [printReceiptViewModel],
  /// which always renders the full receipt layout (header/items/totals)
  /// that a bare number ticket has no use for.
  ///
  /// [heading]/[instruction] are best-effort labels (e.g. "Your Number" /
  /// "Please come to the counter when your number is called") — the PDF
  /// path renders them through [KhmerPdfFont]'s fallback-aware theme same
  /// as every other PDF in the app. Native ESC/POS text has no Khmer glyphs
  /// at all (see [EscPosReceiptBuilder]'s doc comment), so if any of
  /// [businessName]/[heading]/[instruction] is Khmer, the whole ticket is
  /// rasterized as one bitmap via [ReceiptBitmapRenderer.renderWidget]
  /// (see [WaitingNumberTicketContent]) instead of native ESC/POS text — a
  /// fully Latin/English ticket stays fast native text. Returns true if the
  /// print job was submitted successfully.
  Future<bool> printWaitingNumberTicket(
    BuildContext context, {
    required int waitingNumber,
    String? businessName,
    String? heading,
    String? instruction,
  }) async {
    final numberText = '#${waitingNumber.toString().padLeft(3, '0')}';
    // Native pw.Text (PDF) and native ESC/POS text both need this same
    // decision: package:pdf's font-fallback shaping isn't reliable for
    // Khmer (see [_khmerImagePageContent]'s doc comment) and native ESC/POS
    // text has no Khmer glyphs at all — so on EITHER transport, if any of
    // businessName/heading/instruction is Khmer, the whole ticket is
    // rasterized as one Flutter-shaped bitmap via WaitingNumberTicketContent
    // instead of native text. Computed once here so both builders below
    // agree on the same decision.
    final hasKhmer = [businessName, heading, instruction]
        .whereType<String>()
        .any(containsKhmerText);
    try {
      final config =
          await _ref.read(thermalPrinterServiceProvider).loadConfig();
      if (!context.mounted) return false;
      if (config.transportType == PrinterTransportType.pdfDriver) {
        final pdfBytes = await _buildWaitingNumberPdf(
          context,
          numberText,
          config.paperSize,
          hasKhmer: hasKhmer,
          businessName: businessName,
          heading: heading,
          instruction: instruction,
        );
        await showNativePrintDialog(pdfBytes, name: 'ticket_$waitingNumber');
      } else {
        if (!context.mounted) return false;
        final bytes = await _buildWaitingNumberEscPos(
          context,
          numberText,
          config.paperSize,
          hasKhmer: hasKhmer,
          businessName: businessName,
          heading: heading,
          instruction: instruction,
        );
        await _ref.read(thermalPrinterServiceProvider).printRaw(bytes, config);
      }
      return true;
    } catch (e) {
      debugPrint('Waiting number ticket print failed: $e');
      return false;
    }
  }

  Future<Uint8List> _buildWaitingNumberPdf(
    BuildContext context,
    String numberText,
    PrinterPaperSize paperSize, {
    required bool hasKhmer,
    String? businessName,
    String? heading,
    String? instruction,
  }) async {
    final doc = pw.Document(theme: await KhmerPdfFont.loadTheme());
    final logoImage = await BrandPrintLogo.loadThermalPdfImage();
    final content = hasKhmer && context.mounted
        ? await _khmerImageWidgetContent(
            context,
            WaitingNumberTicketContent(
              businessName: businessName,
              heading: heading,
              numberText: numberText,
              instruction: instruction,
            ),
            paperSize,
          )
        : pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              if (logoImage != null) ...[
                pw.Center(child: pw.Image(logoImage, width: 84, height: 84)),
                pw.SizedBox(height: ReceiptSpacing.smallGap),
              ],
              if (businessName != null && businessName.isNotEmpty) ...[
                pw.Text(businessName,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                        fontSize: 14, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: ReceiptSpacing.smallGap),
              ],
              if (heading != null && heading.isNotEmpty) ...[
                pw.Text(heading,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(fontSize: 13, color: _greyDark)),
                pw.SizedBox(height: ReceiptSpacing.sectionGap),
              ],
              // Bordered box around the number — same "ticket stub" touch
              // as WaitingNumberTicketContent (the Khmer bitmap path's
              // widget), so the printed ticket looks the same regardless
              // of which pipeline produced it. Stretched to the page's full
              // available width (via the outer Column's `stretch`, not
              // wrapped in `pw.Center`) so FittedBox has a genuinely bounded
              // width to shrink into — at a fixed 64pt, "#055" plus this
              // box's own padding doesn't fit `mm58`'s ~136pt usable width
              // (only `mm80`'s ~204pt), so without this the number silently
              // overflowed/clipped on the small paper size specifically.
              pw.Container(
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.black, width: 1.5),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.FittedBox(
                  fit: pw.BoxFit.scaleDown,
                  child: pw.Text(numberText,
                      style: pw.TextStyle(
                          fontSize: 64, fontWeight: pw.FontWeight.bold)),
                ),
              ),
              if (instruction != null && instruction.isNotEmpty) ...[
                pw.SizedBox(height: ReceiptSpacing.sectionGap),
                pw.Text(instruction,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(fontSize: 11, color: _greyDark)),
              ],
            ],
          );
    doc.addPage(
      pw.Page(pageFormat: paperSize.pdfPageFormat, build: (_) => content),
    );
    return doc.save();
  }

  Future<List<int>> _buildWaitingNumberEscPos(
    BuildContext context,
    String numberText,
    PrinterPaperSize paperSize, {
    required bool hasKhmer,
    String? businessName,
    String? heading,
    String? instruction,
  }) async {
    final profile = await CapabilityProfile.load();
    final generator = Generator(paperSize.escPosPaperSize, profile);
    var bytes = <int>[];
    bytes += generator.reset();

    if (hasKhmer) {
      final image = await bitmapRenderer.renderWidget(
        context,
        WaitingNumberTicketContent(
          businessName: businessName,
          heading: heading,
          numberText: numberText,
          instruction: instruction,
        ),
        paperSize,
      );
      bytes += bandedImageRaster(generator, image, align: PosAlign.center);
    } else {
      void line(String text,
          {bool bold = false, PosTextSize size = PosTextSize.size1}) {
        bytes += generator.text(
          text,
          styles: PosStyles(
              align: PosAlign.center, bold: bold, height: size, width: size),
        );
      }

      if (businessName != null && businessName.isNotEmpty) {
        line(businessName, bold: true);
      }
      if (heading != null && heading.isNotEmpty) {
        line(heading);
      }
      bytes += generator.feed(1);
      line(numberText, bold: true, size: PosTextSize.size6);
      bytes += generator.feed(1);
      if (instruction != null && instruction.isNotEmpty) {
        line(instruction);
      }
    }

    bytes += thermalCutBytes(generator);
    return bytes;
  }

  /// Prints a "Credit Payment Receipt" — the transaction-only stub for one
  /// repayment against a credit sale (previous/paid/remaining balance, due
  /// date, method), not the full itemized bill. Distinct from
  /// [printReceiptViewModel] (which prints the itemized sale receipt — used
  /// for the *initial* credit sale) the same way [printWaitingNumberTicket]
  /// is distinct from it: a lightweight, non-[ReceiptViewModel] layout built
  /// directly with the same PDF/ESC-POS primitives.
  ///
  /// Every label is resolved once here via [_CreditPaymentLabels.fromL10n]
  /// and [method] (a raw code like `'CASH'`/`'KHQR'`, see
  /// `payment_screen.dart`'s `PaymentMethod.code`) is resolved to its
  /// display label the same way the payment screen itself does — this used
  /// to hardcode every label in English and print [method] verbatim, so a
  /// Khmer-language store's printed credit-payment stub never matched the
  /// rest of the (localized) app. [customerName]/[cashierName] are
  /// user-entered and can independently be Khmer even when [context]'s
  /// language is English. On a thermal transport, if anything on the ticket
  /// is Khmer, the whole ticket is rasterized as one bitmap via
  /// [ReceiptBitmapRenderer.renderWidget] (see
  /// [CreditPaymentReceiptContent]) instead of native ESC/POS text, which
  /// has no Khmer glyphs at all. Returns true if the print job was
  /// submitted successfully.
  Future<bool> printCreditPaymentReceipt(
    BuildContext context, {
    required String creditSaleNumber,
    required String customerName,
    required double amount,
    required double previousBalance,
    required double remainingBalance,
    DateTime? dueDate,
    required String method,
    String? cashierName,
    String currency = 'KHR',
  }) async {
    try {
      final l10n = AppLocalizations.of(context);
      final labels = _CreditPaymentLabels.fromL10n(l10n);
      final methodLabel = PaymentMethodX.fromCode(method).label(l10n);
      final dueDateText = dueDate == null ? null : _formatDate(dueDate);
      // Native pw.Text (PDF) and native ESC/POS text both need this same
      // decision: package:pdf's font-fallback shaping isn't reliable for
      // Khmer (see [_khmerImagePageContent]'s doc comment) and native
      // ESC/POS text has no Khmer glyphs at all. Once the receipt's own
      // labels are localized, a Khmer-language store has Khmer text on
      // nearly every row (not just an occasional Khmer customer name), so
      // rather than decide per-row, check once here and, if anything at
      // all is Khmer, rasterize the whole ticket as one Flutter-shaped
      // bitmap via CreditPaymentReceiptContent on EITHER transport. Native
      // text stays the fast path for a fully Latin/English ticket.
      final hasKhmer = <String>[
        labels.title,
        labels.creditSale,
        labels.customer,
        labels.cashier,
        labels.previousBalance,
        labels.payment,
        labels.remaining,
        labels.dueDate,
        labels.method,
        customerName,
        cashierName ?? '',
        methodLabel,
      ].any(containsKhmerText);
      final config =
          await _ref.read(thermalPrinterServiceProvider).loadConfig();
      if (!context.mounted) return false;
      if (config.transportType == PrinterTransportType.pdfDriver) {
        // Windows: render for the driver's real page (windows_receipt_fit.dart).
        final windowsResult = await printReceiptOnWindows(
          name: 'credit_payment_$creditSaleNumber',
          buildBytes: (pageFormat) => _buildCreditPaymentPdf(
            context,
            config.paperSize,
            hasKhmer: hasKhmer,
            labels: labels,
            creditSaleNumber: creditSaleNumber,
            customerName: customerName,
            amount: amount,
            previousBalance: previousBalance,
            remainingBalance: remainingBalance,
            dueDateText: dueDateText,
            methodLabel: methodLabel,
            cashierName: cashierName,
            currency: currency,
            forWindowsDriver: true,
          ),
        );
        if (windowsResult != null) return windowsResult;

        final pdfBytes = await _buildCreditPaymentPdf(
          context,
          config.paperSize,
          hasKhmer: hasKhmer,
          labels: labels,
          creditSaleNumber: creditSaleNumber,
          customerName: customerName,
          amount: amount,
          previousBalance: previousBalance,
          remainingBalance: remainingBalance,
          dueDateText: dueDateText,
          methodLabel: methodLabel,
          cashierName: cashierName,
          currency: currency,
        );
        await showNativePrintDialog(
          pdfBytes,
          name: 'credit_payment_$creditSaleNumber',
        );
      } else {
        if (!context.mounted) return false;
        final bytes = await _buildCreditPaymentEscPos(
          context,
          config.paperSize,
          hasKhmer: hasKhmer,
          labels: labels,
          creditSaleNumber: creditSaleNumber,
          customerName: customerName,
          amount: amount,
          previousBalance: previousBalance,
          remainingBalance: remainingBalance,
          dueDateText: dueDateText,
          methodLabel: methodLabel,
          cashierName: cashierName,
          currency: currency,
        );
        await _ref.read(thermalPrinterServiceProvider).printRaw(bytes, config);
      }
      return true;
    } catch (e) {
      debugPrint('Credit payment receipt print failed: $e');
      return false;
    }
  }

  Future<Uint8List> _buildCreditPaymentPdf(
    BuildContext context,
    PrinterPaperSize paperSize, {
    required bool hasKhmer,
    required _CreditPaymentLabels labels,
    required String creditSaleNumber,
    required String customerName,
    required double amount,
    required double previousBalance,
    required double remainingBalance,
    String? dueDateText,
    required String methodLabel,
    String? cashierName,
    required String currency,
    bool forWindowsDriver = false,
  }) async {
    final doc = pw.Document(theme: await KhmerPdfFont.loadTheme());
    final creditLogo = await BrandPrintLogo.loadThermalPdfImage();
    // Every row on this thermal receipt is bold (700) — regular-weight
    // strokes render too faintly on thermal paper — so [bold] no longer
    // toggles weight.
    pw.Widget row(String label, String value, {bool bold = false}) =>
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 3),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(label,
                  style: pw.TextStyle(
                      fontSize: 11, fontWeight: pw.FontWeight.bold)),
              pw.Text(value,
                  style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.black)),
            ],
          ),
        );
    final content = hasKhmer && context.mounted
        ? await _khmerImageWidgetContent(
            context,
            CreditPaymentReceiptContent(
              title: labels.title,
              creditSaleLabel: labels.creditSale,
              creditSaleNumber: creditSaleNumber,
              customerLabel: labels.customer,
              customerName: customerName,
              cashierLabel: labels.cashier,
              cashierName: cashierName,
              previousBalanceLabel: labels.previousBalance,
              previousBalanceValue: formatAmount(previousBalance, currency),
              paymentLabel: labels.payment,
              paymentValue: formatAmount(amount, currency),
              remainingLabel: labels.remaining,
              remainingValue: formatAmount(remainingBalance, currency),
              dueDateLabel: labels.dueDate,
              dueDateValue: dueDateText,
              methodFieldLabel: labels.method,
              methodValue: methodLabel,
            ),
            paperSize,
          )
        : pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              if (creditLogo != null) ...[
                pw.Center(child: pw.Image(creditLogo, width: 84, height: 84)),
                pw.SizedBox(height: ReceiptSpacing.smallGap),
              ],
              pw.Text(labels.title,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                      fontSize: 16, fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: ReceiptSpacing.sectionGap),
              row(labels.creditSale, creditSaleNumber),
              row(labels.customer, customerName),
              if (cashierName != null && cashierName.isNotEmpty)
                row(labels.cashier, cashierName),
              pw.SizedBox(height: ReceiptSpacing.smallGap),
              pw.Divider(color: PdfColors.black, thickness: 0.75, height: 1),
              pw.SizedBox(height: ReceiptSpacing.smallGap),
              row(labels.previousBalance,
                  formatAmount(previousBalance, currency)),
              row(labels.payment, formatAmount(amount, currency), bold: true),
              row(labels.remaining, formatAmount(remainingBalance, currency),
                  bold: true),
              if (dueDateText != null) row(labels.dueDate, dueDateText),
              row(labels.method, methodLabel),
            ],
          );
    // Same Windows paper-size fit as the main receipt PDF — see
    // windows_receipt_fit.dart.
    if (forWindowsDriver) {
      final format = rotatedReceiptPageFormat(
          contentWidthPoints: paperSize.printableWidthMm * PdfPageFormat.mm);
      doc.addPage(
        pw.Page(
          pageFormat: format,
          build: (_) => fitReceiptContentForPrint(content),
        ),
      );
    } else {
      doc.addPage(
        pw.Page(pageFormat: paperSize.pdfPageFormat, build: (_) => content),
      );
    }
    return doc.save();
  }

  Future<List<int>> _buildCreditPaymentEscPos(
    BuildContext context,
    PrinterPaperSize paperSize, {
    required bool hasKhmer,
    required _CreditPaymentLabels labels,
    required String creditSaleNumber,
    required String customerName,
    required double amount,
    required double previousBalance,
    required double remainingBalance,
    String? dueDateText,
    required String methodLabel,
    String? cashierName,
    required String currency,
  }) async {
    final previousBalanceText = formatAmount(previousBalance, currency);
    final amountText = formatAmount(amount, currency);
    final remainingText = formatAmount(remainingBalance, currency);

    final profile = await CapabilityProfile.load();
    final generator = Generator(paperSize.escPosPaperSize, profile);
    var bytes = <int>[];
    bytes += generator.reset();

    if (hasKhmer) {
      final image = await bitmapRenderer.renderWidget(
        context,
        CreditPaymentReceiptContent(
          title: labels.title,
          creditSaleLabel: labels.creditSale,
          creditSaleNumber: creditSaleNumber,
          customerLabel: labels.customer,
          customerName: customerName,
          cashierLabel: labels.cashier,
          cashierName: cashierName,
          previousBalanceLabel: labels.previousBalance,
          previousBalanceValue: previousBalanceText,
          paymentLabel: labels.payment,
          paymentValue: amountText,
          remainingLabel: labels.remaining,
          remainingValue: remainingText,
          dueDateLabel: labels.dueDate,
          dueDateValue: dueDateText,
          methodFieldLabel: labels.method,
          methodValue: methodLabel,
        ),
        paperSize,
      );
      bytes += bandedImageRaster(generator, image, align: PosAlign.left);
    } else {
      void line(String text,
          {PosAlign align = PosAlign.left, bool bold = false}) {
        bytes +=
            generator.text(text, styles: PosStyles(align: align, bold: bold));
      }

      void row(String left, String right, {bool bold = false}) {
        bytes += generator.row([
          PosColumn(
              text: left,
              width: 6,
              styles: PosStyles(bold: bold, align: PosAlign.left)),
          PosColumn(
              text: right,
              width: 6,
              styles: PosStyles(bold: bold, align: PosAlign.right)),
        ]);
      }

      line(labels.title, align: PosAlign.center, bold: true);
      bytes += generator.hr();
      row(labels.creditSale, creditSaleNumber);
      row(labels.customer, customerName);
      if (cashierName != null && cashierName.isNotEmpty) {
        row(labels.cashier, cashierName);
      }
      bytes += generator.hr(ch: '-');
      row(labels.previousBalance, previousBalanceText);
      row(labels.payment, amountText, bold: true);
      row(labels.remaining, remainingText, bold: true);
      if (dueDateText != null) row(labels.dueDate, dueDateText);
      row(labels.method, methodLabel);
    }

    bytes += thermalCutBytes(generator);
    return bytes;
  }

  /// Prints the X Report [report] - the snapshot the X Report screen already holds - on the configured 80mm thermal
  /// printer. It never fetches anything: the bytes come only from [report] (see [XReportThermalRenderer]).
  ///
  /// Throws when printing fails (permission, connection, render ...) so the screen can say so and allow a retry;
  /// nothing about the shift or the report changes either way. Goes through the same serialized print queue as every
  /// other ESC/POS job. With the PDF-driver transport the same layout is sent to the system print dialog instead.
  Future<void> printXReportThermal(BuildContext context, XReport report) async {
    final labels = XReportPrintLabels.fromL10n(AppLocalizations.of(context));
    final currency = _ref.read(currencyCodeProvider).valueOrNull ?? 'KHR';
    final businessName = await _xReportBusinessName();
    final config = await _ref.read(thermalPrinterServiceProvider).loadConfig();
    if (!context.mounted) throw StateError('The screen closed before the X Report could be printed');
    final doc = XReportPrintDocument.fromReport(report, labels, currency: currency, businessName: businessName);
    if (config.transportType == PrinterTransportType.pdfDriver) {
      final pdf = pw.Document(theme: await KhmerPdfFont.loadTheme());
      final content = await _khmerImageWidgetContent(context, XReportThermalContent(doc), config.paperSize);
      pdf.addPage(pw.Page(pageFormat: config.paperSize.pdfPageFormat, build: (_) => content));
      final ok = await showNativePrintDialog(await pdf.save(), name: 'x_report_${report.shift.shiftId}');
      if (!ok) throw StateError('The print dialog was not completed');
      return;
    }
    final bytes = await XReportThermalRenderer(bitmapRenderer: bitmapRenderer)
        .buildFromDocument(context, doc, config.paperSize);
    await _ref.read(thermalPrinterServiceProvider).printRaw(bytes, config);
  }

  /// Prints the X Report [report] as an A4 PDF through the system print dialog. Like [printXReportThermal] it prints
  /// only what [report] contains. Throws if the PDF cannot be built or the dialog is not completed.
  Future<void> printXReportA4(BuildContext context, XReport report) async {
    final labels = XReportPrintLabels.fromL10n(AppLocalizations.of(context));
    final currency = _ref.read(currencyCodeProvider).valueOrNull ?? 'KHR';
    final businessName = await _xReportBusinessName();
    final bytes = await const XReportA4Renderer()
        .build(report, labels, currency: currency, businessName: businessName);
    final ok = await showNativePrintDialog(bytes, name: 'x_report_${report.shift.shiftId}');
    if (!ok) throw StateError('The print dialog was not completed');
  }

  /// Prints the Z Report [report] - the stored snapshot the Z Report screen already holds - on the configured 80mm
  /// thermal printer. It never fetches anything: the bytes come only from [report] (see [ZReportThermalRenderer]),
  /// printed in the currency frozen into it. Same serialized print queue and transports as every other ESC/POS job;
  /// with the PDF-driver transport the same layout goes to the system print dialog instead.
  ///
  /// Throws when printing fails so the screen can say so and allow a retry; the report is never changed either way.
  Future<void> printZReportThermal(BuildContext context, ZReport report) async {
    final labels = ZReportPrintLabels.fromL10n(AppLocalizations.of(context));
    final currency = _ref.read(currencyCodeProvider).valueOrNull ?? 'KHR';
    final businessName = await _xReportBusinessName();
    final config = await _ref.read(thermalPrinterServiceProvider).loadConfig();
    if (!context.mounted) throw StateError('The screen closed before the Z Report could be printed');
    final doc = ZReportPrintDocument.fromReport(report, labels, currency: currency, businessName: businessName);
    if (config.transportType == PrinterTransportType.pdfDriver) {
      final pdf = pw.Document(theme: await KhmerPdfFont.loadTheme());
      final content = await _khmerImageWidgetContent(context, XReportThermalContent(doc), config.paperSize);
      pdf.addPage(pw.Page(pageFormat: config.paperSize.pdfPageFormat, build: (_) => content));
      final ok = await showNativePrintDialog(await pdf.save(), name: 'z_report_${report.shift.shiftId}');
      if (!ok) throw StateError('The print dialog was not completed');
      return;
    }
    final bytes = await XReportThermalRenderer(bitmapRenderer: bitmapRenderer)
        .buildFromDocument(context, doc, config.paperSize);
    await _ref.read(thermalPrinterServiceProvider).printRaw(bytes, config);
  }

  /// Prints the Z Report [report] as an A4 PDF through the system print dialog. Like [printZReportThermal] it prints
  /// only what [report] contains. Throws if the PDF cannot be built or the dialog is not completed.
  Future<void> printZReportA4(BuildContext context, ZReport report) async {
    final labels = ZReportPrintLabels.fromL10n(AppLocalizations.of(context));
    final currency = _ref.read(currencyCodeProvider).valueOrNull ?? 'KHR';
    final businessName = await _xReportBusinessName();
    final bytes = await const ZReportA4Renderer()
        .build(report, labels, currency: currency, businessName: businessName);
    final ok = await showNativePrintDialog(bytes, name: 'z_report_${report.shift.shiftId}');
    if (!ok) throw StateError('The print dialog was not completed');
  }

  /// Prints the store daily close [close] (multi-store decision 38) on the configured 80mm thermal printer, under the store's header.
  /// Like the Z Report it prints only what [close] contains.
  Future<void> printDailyCloseThermal(BuildContext context, DailyClose close) async {
    final labels = ZReportPrintLabels.fromL10n(AppLocalizations.of(context));
    final currency = _ref.read(currencyCodeProvider).valueOrNull ?? 'KHR';
    final businessName = await _xReportBusinessName();
    final config = await _ref.read(thermalPrinterServiceProvider).loadConfig();
    if (!context.mounted) throw StateError('The screen closed before the daily close could be printed');
    final doc = DailyClosePrintDocument.fromClose(close, labels, currency: currency, businessName: businessName);
    if (config.transportType == PrinterTransportType.pdfDriver) {
      final pdf = pw.Document(theme: await KhmerPdfFont.loadTheme());
      final content = await _khmerImageWidgetContent(context, XReportThermalContent(doc), config.paperSize);
      pdf.addPage(pw.Page(pageFormat: config.paperSize.pdfPageFormat, build: (_) => content));
      final ok = await showNativePrintDialog(await pdf.save(), name: 'daily_close_${close.date}');
      if (!ok) throw StateError('The print dialog was not completed');
      return;
    }
    final bytes = await XReportThermalRenderer(bitmapRenderer: bitmapRenderer)
        .buildFromDocument(context, doc, config.paperSize);
    await _ref.read(thermalPrinterServiceProvider).printRaw(bytes, config);
  }

  /// Prints the store daily close [close] as an A4 PDF through the system print dialog.
  Future<void> printDailyCloseA4(BuildContext context, DailyClose close) async {
    final labels = ZReportPrintLabels.fromL10n(AppLocalizations.of(context));
    final currency = _ref.read(currencyCodeProvider).valueOrNull ?? 'KHR';
    final businessName = await _xReportBusinessName();
    final doc = DailyClosePrintDocument.fromClose(close, labels, currency: currency, businessName: businessName);
    final bytes = await const ZReportA4Renderer().buildFromDocument(doc, labels);
    final ok = await showNativePrintDialog(bytes, name: 'daily_close_${close.date}');
    if (!ok) throw StateError('The print dialog was not completed');
  }

  /// Prints the Daily Report [report] - the one the Daily Report screen is showing, with its filters - on the configured
  /// 80mm thermal printer. It never fetches anything: the bytes come only from [report] (see
  /// [DailyReportThermalRenderer]), through the same serialized print queue and transports as every other ESC/POS job;
  /// with the PDF-driver transport the same layout goes to the system print dialog instead.
  ///
  /// Throws when printing fails so the screen can say so and allow a retry; the report is never changed either way.
  Future<void> printDailyReportThermal(BuildContext context, DailyReport report) async {
    final labels = DailyReportPrintLabels.fromL10n(AppLocalizations.of(context));
    final currency = _ref.read(currencyCodeProvider).valueOrNull ?? 'KHR';
    final businessName = await _xReportBusinessName();
    final config = await _ref.read(thermalPrinterServiceProvider).loadConfig();
    if (!context.mounted) throw StateError('The screen closed before the Daily Report could be printed');
    final doc = DailyReportPrintDocument.fromReport(report, labels, currency: currency, businessName: businessName);
    if (config.transportType == PrinterTransportType.pdfDriver) {
      final pdf = pw.Document(theme: await KhmerPdfFont.loadTheme());
      final content = await _khmerImageWidgetContent(context, XReportThermalContent(doc), config.paperSize);
      pdf.addPage(pw.Page(pageFormat: config.paperSize.pdfPageFormat, build: (_) => content));
      final ok = await showNativePrintDialog(await pdf.save(), name: 'daily_report_${report.date}');
      if (!ok) throw StateError('The print dialog was not completed');
      return;
    }
    final bytes = await XReportThermalRenderer(bitmapRenderer: bitmapRenderer)
        .buildFromDocument(context, doc, config.paperSize);
    await _ref.read(thermalPrinterServiceProvider).printRaw(bytes, config);
  }

  /// Prints the Daily Report [report] as an A4 PDF through the system print dialog. Like [printDailyReportThermal] it
  /// prints only what [report] contains. Throws if the PDF cannot be built or the dialog is not completed.
  Future<void> printDailyReportA4(BuildContext context, DailyReport report) async {
    final labels = DailyReportPrintLabels.fromL10n(AppLocalizations.of(context));
    final currency = _ref.read(currencyCodeProvider).valueOrNull ?? 'KHR';
    final businessName = await _xReportBusinessName();
    final bytes = await const DailyReportA4Renderer()
        .build(report, labels, currency: currency, businessName: businessName);
    final ok = await showNativePrintDialog(bytes, name: 'daily_report_${report.date}');
    if (!ok) throw StateError('The print dialog was not completed');
  }

  /// The store name for the printed header; the plain brand name is used when settings cannot be read.
  Future<String?> _xReportBusinessName() async {
    try {
      final company = await _ref.read(settingsServiceProvider).getCompanyProfile();
      final name = company['businessName'];
      return name is String && name.trim().isNotEmpty ? name : null;
    } catch (_) {
      return null;
    }
  }

  /// Generate a PDF receipt from an already-localized [ReceiptViewModel],
  /// sized and margined for [paperSize] (see `printing/printer_pdf_format.dart`)
  /// and typeset from `printing/receipt_layout_spec.dart` — the single
  /// production receipt PDF builder. Used for the immediate post-sale print
  /// (receipt_preview_screen.dart), reprints (receipts_screen.dart), and the
  /// developer print test screen, so there is exactly one PDF receipt design
  /// in the app, matching the on-screen preview section-for-section.
  ///
  /// [context], when given, is used only for a Khmer receipt: the page is
  /// rendered as a Flutter-shaped bitmap (see [ReceiptBitmapRenderer]) and
  /// embedded as an image, instead of `pw.Text` + a Khmer font fallback that
  /// package:pdf doesn't shape as reliably as Flutter's own text engine (see
  /// `printing/khmer_pdf_font.dart`'s doc comment). An English-only receipt
  /// always uses the fast native `pw.Text` path regardless of [context].
  /// Without a [context], a Khmer receipt still renders — via the older
  /// `pw.Text` path — rather than failing to produce a PDF at all.
  /// Builds a receipt PDF for [r] on [paperSize].
  ///
  /// ## The page grows with the receipt
  ///
  /// For a Khmer receipt the content is one tall bitmap, and the page is sized
  /// to it — a longer order gets a **taller page**, not smaller text. That is
  /// how a roll printer behaves: the paper simply keeps feeding, exactly as the
  /// working direct-thermal (bluetooth/usb/network) paths do, which stream raw
  /// ESC/POS and never negotiate a page at all.
  ///
  /// Earlier revisions instead clamped the content to a fixed page and shrank it
  /// to fit. That made a 13-item receipt print noticeably smaller than a 2-item
  /// one — the wrong trade: the fix for "content too long for the page" is a
  /// taller page, not smaller content. Where a page *must* stay inside a driver's
  /// form, [windowsReceiptPageFormat] still bounds it — but the content is laid
  /// out for the page it is actually given, so it is not shrunk to fit.
  Future<Uint8List> buildReceiptPdf(
    ReceiptViewModel r,
    PrinterPaperSize paperSize, {
    BuildContext? context,
    double? marginLeft,
    double? marginRight,
    double scaleOffset = 0,
    bool forWindowsDriver = false,
  }) async {
    final doc = pw.Document(theme: await KhmerPdfFont.loadTheme());
    var format = forWindowsDriver
        ? rotatedReceiptPageFormat(
            contentWidthPoints: paperSize.printableWidthMm * PdfPageFormat.mm,
          )
        : paperSize.pdfPageFormatWithMargins(
            marginLeft: marginLeft, marginRight: marginRight);

    // For the bitmap path, measure the receipt first so the page can be made
    // tall enough for it. `_pageContent` renders the same bitmap, and the
    // renderer is deterministic, so the measurement matches what gets drawn.
    if (r.containsKhmer && context != null && context.mounted) {
      format = await _growPageToFitBitmap(context, r, paperSize, format,
          scaleOffset: scaleOffset, forWindowsDriver: forWindowsDriver);
    }

    final rawContent = await _pageContent(
        context, r, paperSize, format, scaleOffset,
        forWindowsDriver: forWindowsDriver);
    final content = rawContent;

    doc.addPage(
      pw.Page(
        pageFormat: format,
        build: (_) => content,
      ),
    );

    return timePrintStage('receiptPdfDocSave', () => doc.save());
  }

  /// Returns [format] with its **height grown** so the receipt's bitmap fits
  /// without being scaled down.
  ///
  /// Only ever grows: a short receipt keeps the page it was given. This is what
  /// makes paper usage track the order — two items use little paper, thirteen
  /// items use more — instead of squeezing a long order into a short page.
  Future<PdfPageFormat> _growPageToFitBitmap(
    BuildContext context,
    ReceiptViewModel r,
    PrinterPaperSize paperSize,
    PdfPageFormat format, {
    required double scaleOffset,
    required bool forWindowsDriver,
  }) async {
    final decoded = await bitmapRenderer.renderImage(context, r, paperSize,
        scaleOffset: scaleOffset);

    // The bitmap is drawn at the printable width; its height follows from the
    // bitmap's own aspect ratio, which is the whole point — the receipt gets
    // the length it needs.
    final contentWidth = forWindowsDriver
        ? paperSize.printableWidthMm * PdfPageFormat.mm
        : format.availableWidth;
    if (contentWidth <= 0 || decoded.width <= 0) return format;

    // Windows driver page: exactly the bitmap's height — no extra padding and
    // no minimum length. The bitmap already carries its own small top/bottom
    // margin (see ReceiptBitmapRenderer.trimVerticalWhitespace), so any
    // further paper is blank space before the cut. A short slip used to be
    // padded up to the default page length (80.5mm) plus 24pt. Other page
    // formats (open-ended rolls, formats with their own margins) still only
    // ever grow.
    final neededHeight = contentWidth * decoded.height / decoded.width;

    if (!neededHeight.isFinite || neededHeight <= 0) return format;
    if (forWindowsDriver
        ? (neededHeight - format.height).abs() < 0.01
        : neededHeight <= format.height) {
      return format;
    }

    if (kDebugMode) {
      debugPrint('[Print] receipt page sized to the receipt: '
          '${(format.height / PdfPageFormat.mm).toStringAsFixed(1)}mm -> '
          '${(neededHeight / PdfPageFormat.mm).toStringAsFixed(1)}mm '
          '(${decoded.height}px tall raster)');
    }

    // Preserve the page's own width and margins; only the length changes. A
    // Windows driver page never gets margins (they would only be blank paper).
    if (forWindowsDriver) {
      return PdfPageFormat(format.width, neededHeight, marginAll: 0);
    }
    return PdfPageFormat(
      format.width,
      neededHeight,
      marginLeft: format.marginLeft,
      marginRight: format.marginRight,
      marginTop: format.marginTop,
      marginBottom: format.marginBottom,
    );
  }

  /// Builds ONE PDF document containing every receipt in [receipts], each
  /// on its own page (in `package:pdf`, a fresh [pw.Page] is a hard page
  /// boundary — the same boundary a single-receipt job already gets, just
  /// repeated). Used by "Print All" on [ReceiptsScreen] so a PDF/driver
  /// printer gets exactly one print job — and one OS print dialog — no
  /// matter how many receipts are in the batch, instead of one job per
  /// receipt. Each page reuses the identical layout [buildReceiptPdf] draws
  /// for a single receipt (via [_receiptPageContent]), so a batch-printed
  /// receipt is pixel-for-pixel the same as one printed individually.
  ///
  /// Note: nothing in the `pw`/OS-driver pipeline can command a physical
  /// receipt-printer's cutter between logical receipts — the page boundary
  /// only separates *pages*, not "cut here" instructions a driver-attached
  /// printer will act on. For roll printers with an auto-cutter, use the
  /// direct ESC/POS transport (bluetooth/usb/network) instead, where
  /// [ThermalPrinterService.printReceipts] issues a real cut after each
  /// receipt.
  ///
  /// [context] is threaded through to [buildReceiptPdf]'s Khmer bitmap path
  /// — see that method's doc comment. Receipts are rendered one at a time,
  /// in order (not `Future.wait`), the same sequential discipline
  /// [ThermalPrinterService.printReceipts] already uses for its batch, since
  /// concurrent off-screen widget mounts race against each other.
  Future<Uint8List> buildReceiptsPdf(
    List<ReceiptViewModel> receipts,
    PrinterPaperSize paperSize, {
    BuildContext? context,
    double? marginLeft,
    double? marginRight,
    double scaleOffset = 0,
    bool forWindowsDriver = false,
  }) async {
    final doc = pw.Document(theme: await KhmerPdfFont.loadTheme());
    final format = forWindowsDriver
        ? rotatedReceiptPageFormat(
            contentWidthPoints: paperSize.printableWidthMm * PdfPageFormat.mm,
          )
        : paperSize.pdfPageFormatWithMargins(
            marginLeft: marginLeft, marginRight: marginRight);

    await timePrintStage('receiptsPdfContentTotal', () async {
      for (final r in receipts) {
        final rawContent = await _pageContent(
            context, r, paperSize, format, scaleOffset,
            forWindowsDriver: forWindowsDriver);
        // Rotated only for the Windows driver — see windows_receipt_fit.dart.
        final content = forWindowsDriver
            ? fitReceiptContentForPrint(rawContent)
            : rawContent;
        doc.addPage(
          pw.Page(
            pageFormat: format,
            build: (_) => content,
          ),
        );
      }
    });

    return timePrintStage('receiptsPdfDocSave', () => doc.save());
  }

  /// [context] present and [r] Khmer → Flutter-rendered bitmap embedded as
  /// a `pw.Image`. Otherwise → the existing `pw.Text`-based layout.
  ///
  /// [forWindowsDriver] sizes the embedded Khmer bitmap against the rotated
  /// (landscape) page and rotates the raster back upright — see
  /// `windows_receipt_fit.dart`.
  Future<pw.Widget> _pageContent(
    BuildContext? context,
    ReceiptViewModel r,
    PrinterPaperSize paperSize,
    PdfPageFormat format,
    double scaleOffset, {
    bool forWindowsDriver = false,
  }) async {
    if (r.containsKhmer && context != null && context.mounted) {
      return _khmerImagePageContent(context, r, paperSize, format,
          scaleOffset: scaleOffset, forWindowsDriver: forWindowsDriver);
    }
    final receiptLogo = await BrandPrintLogo.loadThermalPdfImage();
    return _receiptPageContent(r, paperSize,
        scaleOffset: scaleOffset, logoImage: receiptLogo);
  }

  /// Renders [r] via [ReceiptBitmapRenderer] (the same renderer the ESC/POS
  /// thermal path uses for Khmer receipts — see `escpos_receipt_builder
  /// .dart`) and embeds it as a single full-page image, sized to exactly
  /// fill the receipt's printable content width
  /// (`paperSize.pdfPageFormat.availableWidth`) with height computed from
  /// the source image's own aspect ratio, so it's never stretched/distorted
  /// and never needs a second resize pass after rendering.
  ///
  /// Embeds the decoded `image` package raster directly via [pw.ImageImage]
  /// instead of going through [pw.MemoryImage] with a PNG-encoded byte
  /// array. `package:pdf`'s underlying `PdfImage` only ever wants raw RGBA
  /// pixels — [pw.MemoryImage] exists to accept an already-*encoded* file
  /// (e.g. a PNG downloaded from a server), and internally decodes it
  /// straight back to raw pixels before embedding (`PdfImage.file` →
  /// `image.decodeImage`). Round-tripping our own freshly-rendered pixels
  /// through a PNG encode only to have `doc.save()` immediately decode that
  /// same PNG again was profiled at ~2.3s encode plus a large share of a
  /// ~4.3s `doc.save()` for one receipt (see `[PrintPerf]` logs) — pure
  /// waste, since [pw.ImageImage] accepts [decoded] as-is and skips both
  /// the encode and the redundant decode.
  Future<pw.Widget> _khmerImagePageContent(
    BuildContext context,
    ReceiptViewModel r,
    PrinterPaperSize paperSize,
    PdfPageFormat format, {
    double scaleOffset = 0,
    bool forWindowsDriver = false,
  }) async {
    // render() (not renderImage()) — same contrast/gamma darkening pass
    // the thermal path already gets (see ReceiptBitmapRenderer
    // .prepareForThermal's doc comment). Anti-aliased edges on a
    // multi-diacritic Khmer word (e.g. "សរុបរង") are semi-transparent
    // blends with the white background by construction — without this
    // pass a real printer renders those edges as visibly faint/grey
    // rather than solid black, even though the source color is opaque
    // black. This still embeds as a continuous-tone image (not 1-bit —
    // that thresholding is thermal-only, inside escpos_receipt_builder
    // .dart's generator.imageRaster(), never called here), just darkened.
    final decoded = await timePrintStage(
        'receiptPdfBitmapRender',
        () => bitmapRenderer.render(context, r, paperSize,
            scaleOffset: scaleOffset));
    if (kDebugMode) {
      debugPrint('[PrintPerf] receiptPdfBitmapDimensions='
          '${decoded.width}x${decoded.height} '
          'rawBytes=${decoded.width * decoded.height * 4}');
    }
    // The receipt's printable WIDTH is its narrow axis, and on the Windows page
    // that is the page's own width — the page is portrait and the content is
    // upright (see windows_receipt_fit.dart), so no rotation is involved.
    //
    // Sized from the head's printable width rather than `format.availableWidth`
    // so it can never be influenced by the page's proportions: an earlier
    // landscape page made `availableWidth` the page's *length* (~291mm), which
    // sized the bitmap to ~291 x 521mm and overflowed the 72mm-tall page
    // entirely — a blank receipt with a single black sliver.
    final targetWidth = forWindowsDriver
        ? paperSize.printableWidthMm * PdfPageFormat.mm
        : format.availableWidth;

    // The receipt's height follows its own aspect ratio — a longer order is a
    // taller image, which is what gives a roll printer more paper to feed.
    //
    // Deliberately NOT clamped to the page here. An earlier revision shrank the
    // bitmap to fit a fixed page, which made a 13-item receipt print smaller
    // than a 2-item one; the correct answer to "the content is longer than the
    // page" is a *taller page* (see `buildReceiptPdf`'s `_growPageToFitBitmap`),
    // so the content keeps its size. `pw.Image` would clip an overflow, so the
    // page is grown to match this height rather than the height being reduced.
    final targetHeight = targetWidth * decoded.height / decoded.width;

    // Upright, matching the page. Nothing rotates this, so its long side runs
    // down the page exactly as the on-screen preview shows it.
    return pw.Image(
      pw.ImageImage(decoded),
      width: targetWidth,
      height: targetHeight,
      fit: pw.BoxFit.fill,
    );
  }

  /// [_khmerImagePageContent], generalized to an arbitrary Flutter [child]
  /// widget instead of a [ReceiptViewModel] — used by the waiting-number
  /// ticket and credit-payment receipt PDF builders, which have no
  /// [ReceiptViewModel] of their own but need the exact same "never send
  /// Khmer through pw.Text + font-fallback shaping" treatment (see this
  /// class's doc comment above [_khmerImagePageContent] for why that's
  /// unreliable for Khmer specifically).
  Future<pw.Widget> _khmerImageWidgetContent(
    BuildContext context,
    Widget child,
    PrinterPaperSize paperSize,
  ) async {
    // renderWidget() (not renderWidgetImage()) — see _khmerImagePageContent's
    // doc comment: same darkening pass as thermal, so anti-aliased Khmer
    // edges print solid black instead of visibly grey/faint.
    final decoded = await timePrintStage('receiptPdfBitmapRender',
        () => bitmapRenderer.renderWidget(context, child, paperSize));
    if (kDebugMode) {
      debugPrint('[PrintPerf] receiptPdfBitmapDimensions='
          '${decoded.width}x${decoded.height} '
          'rawBytes=${decoded.width * decoded.height * 4}');
    }
    final targetWidth = paperSize.pdfPageFormat.availableWidth;
    final targetHeight = targetWidth * decoded.height / decoded.width;
    return pw.Image(
      pw.ImageImage(decoded),
      width: targetWidth,
      height: targetHeight,
      fit: pw.BoxFit.fill,
    );
  }

  /// The compact pre-payment ticket slip for the `pw.Text` PDF path — only the
  /// table, ticket number, order status and the item/qty lines.
  ///
  /// The `pw.Text` counterpart to `ReceiptContent._ticketSlip`. Item and Qty
  /// alone, with no price column: qty is a fixed-width right-aligned cell so
  /// the numbers line up under the `Qty` heading exactly as they do on the
  /// full bill.
  pw.Widget _ticketSlipPageContent(
      ReceiptViewModel r, ReceiptTypography t, ReceiptLabels labels) {
    final itemStyle = pw.TextStyle(
        fontSize: t.itemName,
        fontWeight: _weightFor(PrintTextRole.itemName),
        color: PdfColors.black);
    final qtyStyle = pw.TextStyle(
        fontSize: t.itemQty,
        fontWeight: _weightFor(PrintTextRole.itemName),
        color: PdfColors.black);
    final headStyle = pw.TextStyle(
        fontSize: t.tableHeader,
        fontWeight: _weightFor(PrintTextRole.tableColumnHeader),
        color: _greyDark);

    pw.Widget itemRow(
            {required String name, required String qty, bool header = false}) =>
        pw.Row(children: [
          // ClipRect: an unbroken long name has nowhere to wrap, and
          // `pw.Text`'s own clip does not stop it painting over the Qty cell.
          pw.Expanded(
              child: pw.ClipRect(
                  child: _clipped(header ? labels.item : name,
                      header ? headStyle : itemStyle))),
          // Same 5pt gap as `ReceiptPaperView._itemQtyGap`. It was 64, which
          // starved the name column and pushed Qty off a 58mm slip.
          pw.SizedBox(width: 5),
          pw.SizedBox(
              // The same qty column width `ReceiptPaperView`'s
              // `_qtyColumnWidthFor` uses (34 + 1% of the 300px content
              // width), inlined because that helper is private to that file.
              // Kept in step manually: `test/receipt_amount_truncation_test.dart`
              // fails if the `Qty` header stops fitting the shared column, and
              // this slip uses the same number so a qty lines up with the
              // printed widget path either way.
              width: 34 + 300 * 0.01,
              child: _clipped(
                  header ? labels.qty : qty, header ? headStyle : qtyStyle,
                  textAlign: pw.TextAlign.right)),
        ]);

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.SizedBox(height: ReceiptSpacing.sectionGap),

        // ── Table (leads the slip) ──
        if (r.tableNumber != null && r.tableNumber!.isNotEmpty) ...[
          _clipped(
              r.tableNumber!.toUpperCase(),
              pw.TextStyle(
                  fontSize: t.businessTitle,
                  fontWeight: _weightFor(PrintTextRole.brand),
                  color: PdfColors.black),
              textAlign: pw.TextAlign.center),
          pw.SizedBox(height: ReceiptSpacing.smallGap),
        ],

        // ── Ticket number ──
        _clipped(
            r.invoiceNumber,
            pw.TextStyle(
                fontSize: t.businessInfo,
                fontWeight: _weightFor(PrintTextRole.body),
                color: PdfColors.black),
            textAlign: pw.TextAlign.center),

        // ── Order status, when the order carries one ──
        if (r.orderModeLabel != null)
          _clipped(
              r.orderModeLabel!,
              pw.TextStyle(
                  fontSize: t.businessInfo,
                  fontWeight: _weightFor(PrintTextRole.body),
                  color: PdfColors.black),
              textAlign: pw.TextAlign.center),

        pw.SizedBox(height: ReceiptSpacing.dividerGap),
        pw.Divider(color: PdfColors.black, thickness: 0.75, height: 1),
        pw.SizedBox(height: ReceiptSpacing.dividerGap),

        ..._ticketSlipItemBlocks(r, labels, t, itemRow, itemStyle),

        pw.SizedBox(height: ReceiptSpacing.sectionGap),
      ],
    );
  }

  /// The item blocks for a ticket slip — one `Item/Qty` heading per ticket.
  ///
  /// A session slip spans several tickets, so each group is labelled with its
  /// own number; a single ticket prints one heading with no redundant number
  /// label (the number is already at the top of the slip).
  ///
  /// Split out of [_ticketSlipPageContent] to keep that method readable. The
  /// Flutter widget path (`ReceiptContent._ticketSlip`) and ESC/POS
  /// (`EscPosReceiptBuilder._buildLatinText`) branch the same way — all three
  /// must agree on what a multi-ticket slip looks like.
  List<pw.Widget> _ticketSlipItemBlocks(
    ReceiptViewModel r,
    ReceiptLabels labels,
    ReceiptTypography t,
    pw.Widget Function({required String name, required String qty, bool header})
        itemRow,
    pw.TextStyle itemStyle,
  ) {
    final smallGap = pw.SizedBox(height: ReceiptSpacing.smallGap);
    final dividerGap = pw.SizedBox(height: ReceiptSpacing.dividerGap);
    final rule = pw.Divider(color: PdfColors.black, thickness: 0.75, height: 1);

    pw.Widget heading() => pw.Column(children: [
          itemRow(name: '', qty: '', header: true),
          smallGap,
          rule,
          dividerGap,
        ]);

    List<pw.Widget> lineWidgets(ReceiptLineViewModel line, bool isLast) => [
          itemRow(name: line.name, qty: formatQuantity(line.qty)),
          // Modifiers/notes are part of WHAT was ordered, so unlike prices
          // they belong on a picking slip.
          if (line.modifierSummary != null && line.modifierSummary!.isNotEmpty)
            _clipped(
                line.modifierSummary!,
                pw.TextStyle(
                    fontSize: t.itemNote,
                    fontWeight: _weightFor(PrintTextRole.body),
                    color: _grey)),
          if (line.note != null && line.note!.isNotEmpty)
            _clipped(
                line.note!,
                pw.TextStyle(
                    fontSize: t.itemNote,
                    fontWeight: _weightFor(PrintTextRole.body),
                    color: _grey)),
          if (!isLast) smallGap,
        ];

    List<pw.Widget> groupWidgets(ReceiptTicketGroup group, bool first) => [
          if (!first) ...[smallGap, rule, smallGap],
          if (group.ticketNumber != null && group.ticketNumber!.isNotEmpty) ...[
            _clipped(
                group.ticketNumber!,
                pw.TextStyle(
                    fontSize: t.itemName,
                    fontWeight: _weightFor(PrintTextRole.itemName),
                    color: PdfColors.black)),
            smallGap,
          ],
          heading(),
          ...group.lines.expand((l) => lineWidgets(l, l == group.lines.last)),
        ];

    final tableGroups = r.tableGroups;
    if (tableGroups != null && tableGroups.isNotEmpty) {
      return [
        for (var ti = 0; ti < tableGroups.length; ti++) ...[
          if (ti > 0) ...[smallGap, rule, smallGap],
          if (tableGroups[ti].tableNumber != null &&
              tableGroups[ti].tableNumber!.isNotEmpty) ...[
            _clipped(
                '${labels.table.toUpperCase()}  ${tableGroups[ti].tableNumber}',
                pw.TextStyle(
                    fontSize: t.itemName,
                    fontWeight: _weightFor(PrintTextRole.itemName),
                    color: PdfColors.black)),
            smallGap,
          ],
          for (var gi = 0; gi < tableGroups[ti].tickets.length; gi++)
            ...groupWidgets(tableGroups[ti].tickets[gi], gi == 0),
        ],
      ];
    }

    final ticketGroups = r.ticketGroups;
    if (ticketGroups != null && ticketGroups.isNotEmpty) {
      return [
        for (var gi = 0; gi < ticketGroups.length; gi++)
          ...groupWidgets(ticketGroups[gi], gi == 0),
      ];
    }

    if (r.lines.isEmpty) {
      return [
        _clipped(labels.emptyCart, itemStyle, textAlign: pw.TextAlign.center),
      ];
    }

    return [
      heading(),
      ...r.lines.expand((l) => lineWidgets(l, l == r.lines.last)),
    ];
  }

  pw.Widget _receiptPageContent(ReceiptViewModel r, PrinterPaperSize paperSize,
      {double scaleOffset = 0, pw.ImageProvider? logoImage}) {
    final t =
        paperSize.receiptTypography(scaleOffset: scaleOffset, forPrint: true);
    final labels = r.labels;

    // ── COMPACT PRE-PAYMENT TICKET SLIP ──
    // Only the table, ticket number, order status and the item/qty lines —
    // see [ReceiptViewModel.isTicketSlip]. This path is the non-Khmer text
    // fallback (the Khmer/bitmap path renders the shared Flutter widget, which
    // carries the same layout itself), so it needs its own minimal branch.
    if (r.isTicketSlip) return _ticketSlipPageContent(r, t, labels);

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        // ── Bill banner (pre-payment bill only) ──
        if (r.isBill) ...[
          _clipped(
            labels.billHeaderTitle,
            pw.TextStyle(
                fontSize: t.businessInfo,
                fontWeight: _weightFor(PrintTextRole.body),
                color: PdfColors.black),
            textAlign: pw.TextAlign.center,
          ),
          pw.SizedBox(height: ReceiptSpacing.sectionGap),
        ],

        // ── Header ──
        if (logoImage != null) ...[
          pw.Center(child: pw.Image(logoImage, width: 96, height: 96)),
          pw.SizedBox(height: ReceiptSpacing.smallGap),
        ],
        _clipped(
          r.businessName,
          pw.TextStyle(
              fontSize: t.businessTitle,
              fontWeight: _weightFor(PrintTextRole.brand)),
          textAlign: pw.TextAlign.center,
        ),
        if (r.address != null && r.address!.isNotEmpty) ...[
          pw.SizedBox(height: ReceiptSpacing.smallGap),
          _clipped(
              r.address!,
              pw.TextStyle(
                  fontSize: t.businessInfo,
                  fontWeight: _weightFor(PrintTextRole.address),
                  color: _grey),
              textAlign: pw.TextAlign.center),
        ],
        if (r.phone != null && r.phone!.isNotEmpty)
          _clipped(
              labels.telFormat(r.phone!),
              pw.TextStyle(
                  fontSize: t.businessInfo,
                  fontWeight: _weightFor(PrintTextRole.address),
                  color: _grey),
              textAlign: pw.TextAlign.center),
        if (r.taxIdLine != null)
          _clipped(
              r.taxIdLine!,
              pw.TextStyle(
                  fontSize: t.businessInfo,
                  fontWeight: _weightFor(PrintTextRole.address),
                  color: _grey),
              textAlign: pw.TextAlign.center),
        pw.SizedBox(height: ReceiptSpacing.smallGap),
        _dashedDivider(),
        pw.SizedBox(height: ReceiptSpacing.sectionGap),

        // ── Table / order type (pre-payment bill only) ──
        if (r.isBill && r.tableDisplayValue != null) ...[
          _billTableBanner(r, labels, t),
          pw.SizedBox(height: ReceiptSpacing.sectionGap),
        ],

        // ── Invoice metadata ──
        _metadataRow(
            r.isBill ? labels.ticket : labels.invoiceNumber, r.invoiceNumber, t,
            role: PrintTextRole.invoiceNumber),
        _metadataRow(labels.date, r.date, t, role: PrintTextRole.date),
        _metadataRow(labels.time, r.time, t, role: PrintTextRole.date),
        if (r.cashierName != null)
          _metadataRow(labels.cashier, r.cashierName!, t,
              role: PrintTextRole.cashier),
        if (r.tableDisplayValue != null)
          _metadataRow(labels.table, r.tableDisplayValue!, t,
              role: PrintTextRole.cashier),
        // Order type on every document — pre-payment bill, paid receipt and
        // reprint alike (see [ReceiptViewModel.orderMode]).
        if (r.orderModeLabel != null)
          _metadataRow(labels.orderType, r.orderModeLabel!, t,
              role: PrintTextRole.cashier),
        pw.SizedBox(height: ReceiptSpacing.sectionGap),
        _dashedDivider(),
        pw.SizedBox(height: ReceiptSpacing.sectionGap),

        // ── Items header ──
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Expanded(
                child: _clipped(
                    labels.item,
                    pw.TextStyle(
                        fontSize: t.tableHeader,
                        fontWeight: _weightFor(PrintTextRole.tableColumnHeader),
                        color: _greyDark))),
            pw.SizedBox(
                width: 32,
                child: _clipped(
                    labels.qty,
                    pw.TextStyle(
                        fontSize: t.tableHeader,
                        fontWeight: _weightFor(PrintTextRole.tableColumnHeader),
                        color: _greyDark),
                    textAlign: pw.TextAlign.right)),
            pw.SizedBox(
                width: _pdfPriceColumnWidth,
                child: _clipped(
                    labels.price,
                    pw.TextStyle(
                        fontSize: t.tableHeader,
                        fontWeight: _weightFor(PrintTextRole.tableColumnHeader),
                        color: _greyDark),
                    textAlign: pw.TextAlign.right)),
            pw.SizedBox(
                width: _pdfTotalColumnWidth,
                child: _clipped(
                    labels.total,
                    pw.TextStyle(
                        fontSize: t.tableHeader,
                        fontWeight: _weightFor(PrintTextRole.tableColumnHeader),
                        color: _greyDark),
                    textAlign: pw.TextAlign.right)),
          ],
        ),
        pw.SizedBox(height: ReceiptSpacing.smallGap),
        pw.Divider(color: PdfColors.black, thickness: 0.75, height: 1),
        pw.SizedBox(height: ReceiptSpacing.dividerGap),

        // ── Line items ──
        if (r.lines.isEmpty)
          _clipped(
              '—',
              pw.TextStyle(
                  fontSize: t.itemName,
                  fontWeight: _weightFor(PrintTextRole.itemName),
                  color: _grey),
              textAlign: pw.TextAlign.center)
        else if (r.ticketGroups != null)
          ..._ticketGroupsPdf(r.ticketGroups!, r, t)
        else
          ...r.lines.expand((line) sync* {
            yield _itemRow(line, r, t);
            if (line != r.lines.last) {
              yield pw.SizedBox(height: ReceiptSpacing.rowGap);
            }
          }),

        pw.SizedBox(height: ReceiptSpacing.sectionGap),
        _dashedDivider(),
        pw.SizedBox(height: ReceiptSpacing.sectionGap),

        // ── Totals ──
        // No Subtotal row: the Total below is the only amount on the document,
        // so there is nothing for a Subtotal to be a step towards. Adjustments
        // (discount/tax/charges) are still listed, because without them the
        // Total would not be reconcilable.
        for (final adj in r.adjustments) ...[
          _summaryRow(adj.type.labelFrom(labels), r.fmtAdjustment(adj), t,
              role: PrintTextRole.body),
          pw.SizedBox(height: ReceiptSpacing.smallGap),
        ],
        pw.SizedBox(height: ReceiptSpacing.smallGap),
        _totalRow(labels.total, r.fmt(r.total), t),
        pw.SizedBox(height: ReceiptSpacing.sectionGap),
        _dashedDivider(),
        pw.SizedBox(height: ReceiptSpacing.sectionGap),

        // ── Payment (or UNPAID status, for a pre-payment bill) ──
        if (r.isBill) ...[
          if (!r.isTicketSlip) ...[
            _summaryRow(labels.paid, r.fmt(r.paidAmount), t,
                role: PrintTextRole.body),
            pw.SizedBox(height: ReceiptSpacing.smallGap),
            if (r.khrToUsdDisplay != null) ...[
              _summaryRow(labels.totalUsd, r.khrToUsdDisplay!.usdAmountText, t,
                  role: PrintTextRole.body),
              pw.SizedBox(height: ReceiptSpacing.smallGap),
            ],
          ],
          if (r.showUnpaidNotice) ...[
          _clipped(
              labels.paymentStatus,
              pw.TextStyle(
                  fontSize: t.summaryLabel,
                  fontWeight: _weightFor(PrintTextRole.body),
                  color: _greyDark),
              textAlign: pw.TextAlign.center),
          pw.SizedBox(height: ReceiptSpacing.smallGap),
          _clipped(
              labels.unpaid,
              pw.TextStyle(
                  fontSize: t.totalValue,
                  fontWeight: _weightFor(PrintTextRole.body),
                  color: PdfColors.black),
              textAlign: pw.TextAlign.center),
          pw.SizedBox(height: ReceiptSpacing.dividerGap),
          _clipped(
              labels.billDisclaimer,
              pw.TextStyle(
                  fontSize: t.itemNote,
                  fontWeight: _weightFor(PrintTextRole.body),
                  color: _grey),
              textAlign: pw.TextAlign.center),
          pw.SizedBox(height: ReceiptSpacing.smallGap),
          _clipped(
              labels.billCashierNotice,
              pw.TextStyle(
                  fontSize: t.summaryLabel,
                  fontWeight: _weightFor(PrintTextRole.body),
                  color: PdfColors.black),
              textAlign: pw.TextAlign.center),
          ],
          pw.SizedBox(height: ReceiptSpacing.sectionGap),
          _dashedDivider(),
          pw.SizedBox(height: ReceiptSpacing.sectionGap),
        ] else ...[
          _summaryRow(labels.paid, r.fmt(r.paidAmount), t,
              role: PrintTextRole.body),
          // The USD equivalent of a KHR sale, directly under Paid — the bare
          // "1$ = 4050៛" rate line used to print at the bottom and answered
          // nothing on its own. See `ReceiptContent`'s PAYMENT section.
          if (r.khrToUsdDisplay != null) ...[
            pw.SizedBox(height: ReceiptSpacing.smallGap),
            _summaryRow(labels.totalUsd, r.khrToUsdDisplay!.usdAmountText, t,
                role: PrintTextRole.body),
          ],
          if (r.changeAmount > 0) ...[
            // Cash Received (= paidAmount + changeAmount, what the customer
            // actually handed over) makes Change legible — Paid alone is the
            // amount APPLIED to the sale (never more than the total), so
            // Change would otherwise look like it appeared from nowhere.
            pw.SizedBox(height: ReceiptSpacing.smallGap),
            _summaryRow(
                labels.cashReceived, r.fmt(r.paidAmount + r.changeAmount), t,
                role: PrintTextRole.body),
            pw.SizedBox(height: ReceiptSpacing.smallGap),
            _summaryRow(labels.change, r.fmt(r.changeAmount), t,
                role: PrintTextRole.body, color: PdfColors.black),
            pw.SizedBox(height: ReceiptSpacing.sectionGap),
            _dashedDivider(),
            pw.SizedBox(height: ReceiptSpacing.sectionGap),
          ],
        ],

        // ── Credit ── (only for a sale that is/was a credit sale)
        if (r.creditStatus != null) ...[
          _summaryRow(
              labels.creditStatus, r.creditStatusDisplay ?? r.creditStatus!, t,
              role: PrintTextRole.body),
          if (r.creditDueAt != null) ...[
            pw.SizedBox(height: ReceiptSpacing.smallGap),
            _summaryRow(labels.dueDate, r.creditDueAt!, t,
                role: PrintTextRole.body),
          ],
          if (r.remainingBalance != null && r.remainingBalance! > 0) ...[
            pw.SizedBox(height: ReceiptSpacing.smallGap),
            _summaryRow(labels.remaining, r.fmt(r.remainingBalance!), t,
                role: PrintTextRole.body, color: PdfColors.black),
          ],
          pw.SizedBox(height: ReceiptSpacing.sectionGap),
          _dashedDivider(),
          pw.SizedBox(height: ReceiptSpacing.sectionGap),
        ],

        // ── Exchange rate: REMOVED ──
        // Both blocks used to print here (the KHR→USD pair and the USD→KHR
        // pair). A bare rate answers nothing — only the figure it produces
        // does, and that is now the single "Total $" row under Paid (see the
        // PAYMENT section above). `khrToUsdDisplay`/`showExchangeRate` are
        // still populated; only their rendering here was removed.

        // ── Footer ──
        pw.SizedBox(height: ReceiptSpacing.footerGap),
        _clipped(
            r.footer,
            pw.TextStyle(
                fontSize: t.footer,
                fontWeight: _weightFor(PrintTextRole.footer)),
            textAlign: pw.TextAlign.center),
        // Settings → Company Profile's "Website" field — never a hardcoded
        // placeholder, and never rendered at all when unset.
        if (r.website != null && r.website!.isNotEmpty) ...[
          pw.SizedBox(height: ReceiptSpacing.smallGap),
          _clipped(
              r.website!,
              pw.TextStyle(
                  fontSize: t.footerSmall,
                  fontWeight: _weightFor(PrintTextRole.footer),
                  color: _grey),
              textAlign: pw.TextAlign.center),
        ],
        pw.SizedBox(height: 2),
        _clipped(
            labels.poweredBy,
            pw.TextStyle(
                fontSize: t.footerSmall,
                fontWeight: _weightFor(PrintTextRole.footer),
                color: _grey),
            textAlign: pw.TextAlign.center),
      ],
    );
  }

  /// PDF counterpart of receipt_paper_view.dart's `_billTableBanner` —
  /// bordered "TABLE T05 / DINE IN" block for a pre-payment bill.
  pw.Widget _billTableBanner(
      ReceiptViewModel r, ReceiptLabels labels, ReceiptTypography t) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.symmetric(vertical: 6),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.black),
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Column(
        children: [
          _clipped(
              r.tableDisplayValue!.toUpperCase(),
              pw.TextStyle(
                  fontSize: t.businessInfo,
                  fontWeight: _weightFor(PrintTextRole.body)),
              textAlign: pw.TextAlign.center),
          if (r.isDineIn) ...[
            pw.SizedBox(height: 2),
            _clipped(
                (r.orderModeLabel ?? labels.dineIn).toUpperCase(),
                pw.TextStyle(
                    fontSize: t.metadataLabel,
                    fontWeight: _weightFor(PrintTextRole.body),
                    color: _greyDark),
                textAlign: pw.TextAlign.center),
          ],
        ],
      ),
    );
  }

  pw.Widget _metadataRow(String label, String value, ReceiptTypography t,
      {PrintTextRole role = PrintTextRole.body}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1),
      child: _safeRow(
        _clipped(
            label,
            pw.TextStyle(
                fontSize: t.metadataLabel,
                fontWeight: _weightFor(role),
                color: _grey)),
        _clipped(
            value,
            pw.TextStyle(
                fontSize: t.metadataValue, fontWeight: _weightFor(role))),
      ),
    );
  }

  pw.Widget _summaryRow(
    String label,
    String value,
    ReceiptTypography t, {
    PrintTextRole role = PrintTextRole.body,
    PdfColor? color,
  }) {
    return _safeRow(
      _clipped(label,
          pw.TextStyle(fontSize: t.summaryLabel, fontWeight: _weightFor(role))),
      _clipped(
          value,
          pw.TextStyle(
              fontSize: t.summaryValue,
              fontWeight: _weightFor(role),
              color: color)),
    );
  }

  // REMOVED: `_subtotalRow`. Nothing renders a Subtotal any more — the Total
  // below the adjustments is the only amount on the document (per-ticket
  // subtotals and the order subtotal were both dropped), so a row builder for
  // a row that never appears was dead code.

  pw.Widget _totalRow(String label, String value, ReceiptTypography t) {
    return _safeRow(
      _clipped(
          label,
          pw.TextStyle(
              fontSize: t.totalLabel,
              fontWeight: _weightFor(PrintTextRole.summaryLabelValue))),
      _clipped(
          value,
          pw.TextStyle(
              fontSize: t.totalValue,
              fontWeight: _weightFor(PrintTextRole.summaryLabelValue))),
    );
  }

  pw.Widget _itemRow(
      ReceiptLineViewModel line, ReceiptViewModel r, ReceiptTypography t) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
                child: _clipped(
                    line.name,
                    pw.TextStyle(
                        fontSize: t.itemName,
                        fontWeight: _weightFor(PrintTextRole.itemName)))),
            pw.SizedBox(
                width: 32,
                child: _clipped(
                    formatQuantity(line.qty),
                    pw.TextStyle(
                        fontSize: t.itemQty,
                        fontWeight: _weightFor(PrintTextRole.itemName)),
                    textAlign: pw.TextAlign.right)),
            pw.SizedBox(
                width: _pdfPriceColumnWidth,
                child: _clipped(
                    r.fmt(line.qty > 0 ? line.lineTotal / line.qty : line.unitPrice),
                    pw.TextStyle(
                        fontSize: t.itemPrice,
                        fontWeight: _weightFor(PrintTextRole.itemName)),
                    textAlign: pw.TextAlign.right)),
            pw.SizedBox(
                width: _pdfTotalColumnWidth,
                child: _clipped(
                    r.fmt(line.lineTotal),
                    pw.TextStyle(
                        fontSize: t.itemPrice,
                        fontWeight: _weightFor(PrintTextRole.itemName)),
                    textAlign: pw.TextAlign.right)),
          ],
        ),
        if (line.modifierSummary != null && line.modifierSummary!.isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 1),
            child: _clipped(
                line.modifierSummary!,
                pw.TextStyle(
                    fontSize: t.itemNote,
                    fontWeight: _weightFor(PrintTextRole.body),
                    color: _grey)),
          ),
        if (line.note != null && line.note!.isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 1),
            child: _clipped(
                line.note!,
                pw.TextStyle(
                    fontSize: t.itemNote,
                    fontWeight: pw.FontWeight.bold,
                    color: _grey)),
          ),
      ],
    );
  }

  /// PDF counterpart of `ReceiptContent._buildTicketGroups` (on-screen
  /// widget) — one block per [ReceiptTicketGroup]: a black-fill ticket-
  /// number tag, its lines, then its own Subtotal/Discount/Total, dashed
  /// divider between tickets. See [ReceiptViewModel.ticketGroups]/
  /// [ReceiptViewModel.tableGroups]. Pure black ink throughout (a
  /// black-background tag with white text, never a grey fill) so the
  /// hierarchy survives an actual black-and-white thermal print.
  List<pw.Widget> _ticketGroupsPdf(
      List<ReceiptTicketGroup> groups, ReceiptViewModel r, ReceiptTypography t) {
    final widgets = <pw.Widget>[];
    for (var i = 0; i < groups.length; i++) {
      final group = groups[i];
      for (final line in group.lines) {
        widgets.add(_itemRow(line, r, t));
        if (line != group.lines.last) {
          widgets.add(pw.SizedBox(height: ReceiptSpacing.rowGap));
        }
      }
      // No per-ticket Subtotal/Total: the only money on the document is the
      // order's grand total below, so a guest reading their own ticket's block
      // is not shown a second amount that could be mistaken for what they owe.
      if (i < groups.length - 1) {
        widgets.add(pw.SizedBox(height: ReceiptSpacing.sectionGap));
        widgets.add(_dashedDivider());
        widgets.add(pw.SizedBox(height: ReceiptSpacing.sectionGap));
      }
    }
    return widgets;
  }
}

/// A left widget that fills all remaining row width, and a right widget
/// pinned to its natural (intrinsic) width — used instead of a plain
/// `pw.Row(mainAxisAlignment: spaceBetween, ...)` so the row's total width
/// can never exceed the page's content width: an oversized [left] wraps or
/// clips against its `Expanded` bound instead of pushing [right] off the
/// page. See [_clipped] for the matching text-overflow guarantee.
pw.Widget _safeRow(pw.Widget left, pw.Widget right) {
  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Expanded(child: left),
      right,
    ],
  );
}

/// A [pw.Text] with `overflow: clip` instead of the document theme's
/// default `TextOverflow.visible`. `package:pdf` only knows how to wrap on
/// whitespace (`RegExp(r'\s')`); Khmer script is traditionally written
/// without spaces between words, so an unbroken long Khmer name has no
/// internal wrap point at all. Without an explicit `clip`, that name would
/// render past the receipt's content width (see
/// `printing/printer_pdf_format.dart`) instead of staying inside it. Normal
/// text with spaces still wraps across lines exactly as before — this only
/// changes what happens to the (rare) unbreakable token that doesn't fit.
pw.Widget _clipped(
  String text,
  pw.TextStyle style, {
  pw.TextAlign? textAlign,
}) {
  return pw.Text(
    text,
    style: style,
    textAlign: textAlign,
    overflow: pw.TextOverflow.clip,
  );
}

/// Mirrors the on-screen preview's `_dashed` divider (receipt_preview_screen
/// .dart) — a row of short dashes rather than a solid `pw.Divider`, used
/// between major receipt sections. `pw.Divider`'s own `BorderStyle.dashed`
/// draws through `Container`'s border painter, which is the more reliable
/// way to get a dashed line in package:pdf than hand-building one from
/// SizedBoxes (what the Flutter-side widget does, since Flutter's Container
/// has no built-in dashed-border support).
pw.Widget _dashedDivider() => pw.Divider(
      color: PdfColors.black,
      thickness: 0.75,
      height: 1,
      borderStyle: pw.BorderStyle.dashed,
    );

/// `YYYY-MM-DD`, used by the credit payment receipt's due-date row on both
/// the PDF and ESC-POS/bitmap paths — plain digits, so it never needs
/// localization or Khmer rendering of its own.
String _formatDate(DateTime date) => '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// Labels for [PrintService.printCreditPaymentReceipt], resolved once via
/// [fromL10n] at the point a [BuildContext]/[AppLocalizations] is
/// available, then threaded as plain strings into the context-free PDF
/// builder and (for the fast native-text case) the ESC-POS builder — same
/// pattern `ReceiptLabels` already established for the main itemized
/// receipt, which had the identical "hardcoded English regardless of app
/// language" bug before that class existed.
class _CreditPaymentLabels {
  const _CreditPaymentLabels({
    required this.title,
    required this.creditSale,
    required this.customer,
    required this.cashier,
    required this.previousBalance,
    required this.payment,
    required this.remaining,
    required this.dueDate,
    required this.method,
  });

  factory _CreditPaymentLabels.fromL10n(AppLocalizations l10n) =>
      _CreditPaymentLabels(
        title: l10n.creditPaymentReceiptTitle,
        creditSale: l10n.creditPaymentReceiptCreditSaleLabel,
        customer: l10n.receiptCustomer,
        cashier: l10n.receiptCashier,
        previousBalance: l10n.creditPaymentReceiptPreviousBalanceLabel,
        payment: l10n.creditPaymentReceiptPaymentLabel,
        remaining: l10n.creditRepaymentRemainingLabel,
        dueDate: l10n.paymentScreenCreditDueLabel,
        method: l10n.receiptPaymentMethod,
      );

  final String title;
  final String creditSale;
  final String customer;
  final String cashier;
  final String previousBalance;
  final String payment;
  final String remaining;
  final String dueDate;
  final String method;
}

final printServiceProvider = Provider<PrintService>((ref) {
  return PrintService(ref.read(apiServiceProvider), ref);
});
