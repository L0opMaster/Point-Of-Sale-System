import 'dart:async';

import 'package:flutter/material.dart';
import '../../inventory/widgets/current_store_line.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/connectivity_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../widgets/void_reason_dialog.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/approval_coordinator.dart';
import '../../../core/utils/api_error_text.dart';
import '../../../core/utils/customers_access.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/services/printing/print_typography.dart';
import '../../../core/services/printing/windows_receipt_fit.dart';
import '../../../core/utils/bounded_concurrency.dart';
import '../../../core/config/currency_utils.dart';
import '../../../core/providers/khr_usd_exchange_rate_provider.dart';
import '../../../core/providers/company_provider.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../../../core/widgets/hover_button_styles.dart';
import '../../../core/widgets/print_font_scale_control.dart';
import '../models/cart_models.dart';
import '../models/dining_session_models.dart';
import '../models/receipt_models.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/services/store_scoped_reads.dart';
import '../providers/receipt_provider.dart';
import '../services/print_service.dart';
import '../services/printing/printer_profile.dart';
import '../services/printing/receipt_bitmap_renderer.dart';
import '../services/printing/receipt_layout_spec.dart';
import '../services/printing/receipt_view_model.dart';
import '../services/printing/thermal_printer_service.dart';
import '../services/sale_service.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/pos_access.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/widgets/admin_list_skeleton.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../utils/credit_status.dart';
import '../widgets/credit_repayment_dialog.dart';
import '../widgets/receipt_paper_view.dart';
import '../../../core/widgets/dialog_header.dart';

/// Progress shown while "Print All" is preparing (fetching full receipt
/// detail per sale) or printing (building/emitting the batch print job).
class _PrintAllProgress {
  const _PrintAllProgress(this.done, this.total, this.stage);
  final int done;
  final int total;
  final String stage;
}

class ReceiptsScreen extends ConsumerStatefulWidget {
  final int? initialSaleId;
  final int? initialCustomerId;
  final String? initialCustomerName;

  /// When set, opens straight into that single calendar day's sales (see
  /// [ReceiptNotifier.loadSalesForDate]) instead of the current shift —
  /// used when drilling into a Sales Summary "Daily Breakdown" row.
  final DateTime? initialDate;
  const ReceiptsScreen({
    super.key,
    this.initialSaleId,
    this.initialCustomerId,
    this.initialCustomerName,
    this.initialDate,
  });
  @override
  ConsumerState<ReceiptsScreen> createState() => _ReceiptsScreenState();
}

class _ReceiptsScreenState extends ConsumerState<ReceiptsScreen> {
  final TextEditingController _searchCtl = TextEditingController();
  bool _showAllSales = false;

  /// Top Management looking at a store other than the one this device is bound to (the top-bar switcher). The "Shift" list is the
  /// open shift of THIS device's register (`GET /api/pos/sales/active-shift`, resolved by the server from the device binding), so it
  /// cannot show another store: the open shift(s) of that store are looked up (`GET /api/shifts?storeId=`) and their sales read by
  /// shift id. A cashier has no switcher, so the active store is always the device's and nothing changes for them.
  bool get _viewingOtherStore {
    final active = ref.read(activeStoreIdProvider);
    final device = StoreScopedReads.deviceStoreId;
    return active != null && device != null && active != device;
  }

  /// Set from [ReceiptsScreen.initialDate] — while non-null, [_refresh] and
  /// the AppBar title reflect that this is a single day's drill-down, not
  /// the current shift or the (unfiltered) "All" toggle. Cleared if the
  /// cashier explicitly switches the Shift/All segmented control, since
  /// that's an explicit request to leave the date-filtered view.
  DateTime? _filterDate;

  /// Tracks [ReceiptState.sales]' length across builds so
  /// [_loadMoreReceiptsIfShort] fires only when a page actually arrived (or
  /// a search/filter/refresh replaced the list), not on every rebuild —
  /// same reasoning as `ProductGrid.didUpdateWidget`'s own guard.
  int _lastReceiptCount = -1;
  static const List<String?> _statusFilters = [
    null,
    'PAID',
    'CREDIT',
    'VOID',
    'REFUNDED'
  ];
  final ScrollController _listScrollCtl = ScrollController();

  /// Sale ids with an in-flight "Print One" — disables that row's button
  /// and prevents a repeated tap from firing a second print job.
  final Set<int> _printingIds = {};

  /// Bill numbers with an in-flight "Print One" (see [_printOneBill]) —
  /// same purpose as [_printingIds], keyed by billNumber since a
  /// [BillSummary] row has no single sale id.
  final Set<String> _printingBillNumbers = {};

  /// Combined bill numbers with an in-flight "Print One" (see
  /// [_printOneCombinedBill]) — same purpose as [_printingBillNumbers],
  /// keyed by combinedBillNumber.
  final Set<String> _printingCombinedBillNumbers = {};

  /// True while "Print All" is running (fetching details, building the
  /// batch job, or printing) — disables the Print All button itself.
  bool _printAllRunning = false;

  @override
  void initState() {
    super.initState();
    _filterDate = widget.initialDate;
    _listScrollCtl.addListener(_onReceiptListScroll);
    Future.microtask(() {
      _refresh();
      if (widget.initialSaleId != null) {
        ref.read(receiptProvider.notifier).loadReceipt(widget.initialSaleId!);
      }
    });
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    _listScrollCtl.removeListener(_onReceiptListScroll);
    _listScrollCtl.dispose();
    super.dispose();
  }

  /// Triggers `loadMoreActiveShiftSales` when scrolled within 200px of the
  /// bottom — same trigger/threshold as `ProductGrid`'s own scroll-to-load
  /// (see product_grid.dart). Only meaningful for the current-shift ticket
  /// list: "Show All Sales" and the bill/combined-bill groupings aren't
  /// paged (see `ReceiptNotifier.loadActiveShiftSales`'s doc comment).
  void _onReceiptListScroll() {
    if (_showAllSales || !_listScrollCtl.hasClients) return;
    final state = ref.read(receiptProvider);
    if (state.viewMode != ReceiptViewMode.ticket) return;
    final maxScroll = _listScrollCtl.position.maxScrollExtent;
    final currentScroll = _listScrollCtl.position.pixels;
    if (currentScroll >= maxScroll - 200 &&
        state.hasMore &&
        !state.isLoadingMore) {
      ref.read(receiptProvider.notifier).loadMoreActiveShiftSales();
    }
  }

  /// A first page that doesn't overflow the viewport leaves nothing to
  /// scroll, so no scroll event would ever ask for the next one — a big
  /// screen, or a short shift-start list, shows a whole first page without
  /// scrolling. Check once layout is done and keep going, page after page,
  /// until the list overflows (or there is nothing more to load).
  void _loadMoreReceiptsIfShort() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onReceiptListScroll();
    });
  }

  // ─────────────────────────────────────────────
  // BUILD
  // ─────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(receiptProvider);
    final displaySales = state.filteredSales;
    // The store the app works in changed (the owner's top-bar switcher, or the device moved to another register): the list on screen
    // and the receipt open beside it belong to the previous store - drop the receipt and read the list again for the new one.
    ref.listen<int?>(activeStoreIdProvider, (previous, next) {
      if (previous == null || next == null || previous == next || !mounted) return;
      ref.read(receiptProvider.notifier).clearSelection();
      _refresh();
    });
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: true,
        title: Text(_filterDate != null
            ? '${context.l10n.navReceipts} — ${formatReceiptDate(_filterDate!)}'
            : context.l10n.navReceipts),
        actions: [
          const PrintFontScaleControl(),
          IconButton(
            icon: _printAllRunning
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.print_outlined),
            tooltip: context.l10n.receiptsScreenPrintAllTooltip,
            onPressed: displaySales.isEmpty || _printAllRunning
                ? null
                : () => _printAllReceipts(displaySales.where((s) => _mayReprint(s.createdAt)).toList()),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
          ),
        ],
      ),
      body: Column(children: [const CurrentStoreLine(), Expanded(child: Column(
        children: [
          _buildSearchAndToggle(state),
          _buildViewModeToggle(state),
          _buildStatusFilterChips(state),
          _buildErrorAndCount(state, displaySales),
          Expanded(child: _buildReceiptListOrDetail(state, displaySales)),
        ],
      ))]),
    );
  }

  void _refresh() {
    if (_filterDate != null) {
      ref.read(receiptProvider.notifier).loadSalesForDate(_filterDate!);
    } else if (_showAllSales) {
      ref.read(receiptProvider.notifier).loadAllSales(
          status:
              backendStatusQueryFor(ref.read(receiptProvider).statusFilter));
    } else {
      _loadShiftList();
    }
  }

  /// The "Shift" list: this device's register shift, or - Top Management looking at another store - that store's open shift(s).
  Future<void> _loadShiftList() {
    final notifier = ref.read(receiptProvider.notifier);
    if (_viewingOtherStore) {
      return notifier.loadOpenShiftSalesOfStore(ref.read(activeStoreIdProvider)!);
    }
    return notifier.loadActiveShiftSales(paged: true);
  }

  /// May the user print / save / e-mail a receipt created at [createdAt]? A user without the reprint-any right (POS_RECEIPTS_REPRINT_ANY)
  /// is limited to the current shift and today - the server refuses an older one, so the button is not offered (it has no
  /// approval path). The "Shift" list is the open shift's own sales; the "All" list and a date filter can reach older receipts.
  bool _mayReprint(String? createdAt) => PosAccess.canReprint(ref.read(currentUserProvider), createdAt,
      inActiveShift: !_showAllSales && _filterDate == null);

  // ─────────────────────────────────────────────
  // PRINT ONE — reuses PrintService.printReceipt(context, saleId)
  // unchanged (same call the post-checkout auto-print uses), so this
  // screen never grows a second receipt-printing pipeline.
  // ─────────────────────────────────────────────

  Future<void> _printOne(SaleResponse sale) async {
    if (_printingIds.contains(sale.id)) return; // guard double-tap
    setState(() => _printingIds.add(sale.id));
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final label = sale.invoiceNumber ?? '#${sale.id}';
    try {
      if (sale.id < 0) {
        final offlineReceipt = await ref
            .read(receiptProvider.notifier)
            .buildOfflineReceiptResponse(sale.id);
        if (!mounted) return;
        if (offlineReceipt == null) {
          messenger.showSnackBar(
              SnackBar(content: Text(l10n.receiptsScreenLoadReceiptFailed(label))));
          return;
        }
        final vm = ReceiptViewModel.fromReceiptResponse(
          offlineReceipt,
          ref.read(appLanguageProvider),
          l10n,
          localKhrUsdRate: ref.read(khrUsdExchangeRateProvider),
        );
        final result = await ref.read(printServiceProvider).printReceiptViewModel(
              context,
              vm,
              jobName: offlineReceipt.saleNumber ?? 'offline_receipt',
              scaleOffset: ref.read(printFontScaleOffsetProvider),
            );
        if (!result.success && mounted) {
          messenger.showSnackBar(SnackBar(
              content: Text(result.failureText(
                  l10n, l10n.receiptsScreenPrintReceiptFailed))));
        }
        return;
      }
      // Fetch first, on its own, so a load failure gets its own message —
      // PrintService.printReceipt bundles "couldn't fetch the receipt" and
      // "couldn't reach the printer" into a single bool and can't tell
      // them apart from the caller's side.
      try {
        await ref.read(saleServiceProvider).getReceipt(sale.id);
      } catch (e) {
        debugPrint('Print One: failed to load receipt $label: $e');
        if (mounted) {
          messenger.showSnackBar(SnackBar(
              content: Text(l10n.receiptsScreenLoadReceiptFailed(label))));
        }
        return;
      }
      if (!mounted) return;
      final result = await ref.read(printServiceProvider).printReceipt(
          context, sale.id,
          scaleOffset: ref.read(printFontScaleOffsetProvider));
      if (!result.success && mounted) {
        messenger.showSnackBar(SnackBar(
            content: Text(result.failureText(
                l10n, l10n.receiptsScreenPrintReceiptFailed))));
      }
    } finally {
      if (mounted) setState(() => _printingIds.remove(sale.id));
    }
  }

  /// [ReceiptViewMode.bill] counterpart to [_printOne] — a [BillSummary]
  /// row only carries totals/counts (see its doc comment), so printing it
  /// needs the same `getBillByNumber` fetch [_buildBillView] uses before a
  /// [ReceiptViewModel] can be built and handed to
  /// [PrintService.printReceiptViewModel].
  Future<void> _printOneBill(BillSummary bill) async {
    if (_printingBillNumbers.contains(bill.billNumber)) return;
    setState(() => _printingBillNumbers.add(bill.billNumber));
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final BillDetailResponse detail;
      try {
        detail = await ref
            .read(saleServiceProvider)
            .getBillByNumber(bill.billNumber);
      } catch (e) {
        debugPrint(
            'Print One Bill: failed to load bill ${bill.billNumber}: $e');
        if (mounted) {
          messenger.showSnackBar(SnackBar(
              content:
                  Text(l10n.receiptsScreenLoadReceiptFailed(bill.billNumber))));
        }
        return;
      }
      final vm = _billViewModel(
        detail,
        language: ref.read(appLanguageProvider),
        l10n: l10n,
        khrRate: ref.read(khrUsdExchangeRateProvider),
        company: await _companyProfile(),
      );
      final result = await ref.read(printServiceProvider).printReceiptViewModel(
            context,
            vm,
            jobName: detail.billNumber,
            scaleOffset: ref.read(printFontScaleOffsetProvider),
          );
      if (!result.success && mounted) {
        messenger.showSnackBar(SnackBar(
            content: Text(result.failureText(
                l10n, l10n.receiptsScreenPrintReceiptFailed))));
      }
    } finally {
      if (mounted) setState(() => _printingBillNumbers.remove(bill.billNumber));
    }
  }

  /// [ReceiptViewMode.combinedBill] counterpart to [_printOneBill] — same
  /// shape, fetching via `getCombinedBillByNumber` instead so the printed
  /// receipt keeps its per-table [BillDetailResponse.tableSections]
  /// grouping (see [_billViewModel]).
  Future<void> _printOneCombinedBill(CombinedBillSummary bill) async {
    if (_printingCombinedBillNumbers.contains(bill.combinedBillNumber)) return;
    setState(() => _printingCombinedBillNumbers.add(bill.combinedBillNumber));
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final BillDetailResponse detail;
      try {
        detail = await ref
            .read(saleServiceProvider)
            .getCombinedBillByNumber(bill.combinedBillNumber);
      } catch (e) {
        debugPrint(
            'Print One Combined Bill: failed to load bill ${bill.combinedBillNumber}: $e');
        if (mounted) {
          messenger.showSnackBar(SnackBar(
              content: Text(l10n
                  .receiptsScreenLoadReceiptFailed(bill.combinedBillNumber))));
        }
        return;
      }
      if (!mounted) return;
      final vm = _billViewModel(
        detail,
        language: ref.read(appLanguageProvider),
        l10n: l10n,
        khrRate: ref.read(khrUsdExchangeRateProvider),
        company: await _companyProfile(),
      );
      final result = await ref.read(printServiceProvider).printReceiptViewModel(
            context,
            vm,
            jobName: detail.billNumber,
            scaleOffset: ref.read(printFontScaleOffsetProvider),
          );
      if (!result.success && mounted) {
        messenger.showSnackBar(SnackBar(
            content: Text(result.failureText(
                l10n, l10n.receiptsScreenPrintReceiptFailed))));
      }
    } finally {
      if (mounted) {
        setState(
            () => _printingCombinedBillNumbers.remove(bill.combinedBillNumber));
      }
    }
  }

  /// Shared [ReceiptViewModel] construction for a settled/paid
  /// [BillDetailResponse] — used by both [_buildBillView] (on-screen
  /// preview) and [_printOneBill]/[_printOneCombinedBill] (per-row print
  /// from the list), so they never drift apart. Deliberately omits
  /// `isBill`/`isDineIn`: those only apply to a pre-payment bill printed
  /// before any payment exists (see [ReceiptViewModel.isBill]'s doc
  /// comment) — this bill is already paid/credited, so it must render with
  /// the normal Paid/Cash Received/Change section, not the "UNPAID" notice.
  /// Passes [BillDetailResponse.tableSections] straight through when
  /// present (a combined multi-table bill), so it renders grouped by table
  /// exactly like it originally printed — see [ReceiptViewModel.tableGroups].
  ///
  /// [company] is the store profile (name/address/phone/website). A bill has no
  /// backend `ReceiptResponse` behind it — `BillDetailResponse` carries the
  /// money and the items but not the business identity — so without this the
  /// header printed the hardcoded app name with no address or phone beneath it,
  /// and never reflected a later business-name change. Best-effort: a null
  /// profile just means the fallback name, never a failure to print.
  ReceiptViewModel _billViewModel(
    BillDetailResponse bill, {
    required AppLanguage language,
    required AppLocalizations l10n,
    required double? khrRate,
    Map<String, dynamic>? company,
  }) {
    final settledAt =
        parseBackendTimestamp(bill.isCredit ? bill.creditedAt : bill.paidAt);
    return ReceiptViewModel.fromSessionBill(
      language: language,
      l10n: l10n,
      items: bill.items,
      tickets: bill.tickets,
      tableSections: bill.tableSections,
      subtotal: bill.subtotal,
      discountAmount: bill.discountAmount,
      taxAmount: bill.taxAmount,
      total: bill.grandTotal,
      paidAmount: bill.paidAmount,
      invoiceNumber: bill.billNumber,
      businessName: company?['businessName'] as String?,
      businessAddress: company?['address'] as String?,
      businessTaxIdLine: company?['taxIdLine'] as String?,
      businessPhone: company?['phone'] as String?,
      website: company?['website'] as String?,
      tableNumber: bill.tableNumber,
      // A table-session bill is always a dine-in order.
      orderMode: OrderMode.dineIn,
      currency: bill.currency,
      saleDate: settledAt != null ? formatReceiptDate(settledAt) : '',
      saleTime: settledAt != null ? formatReceiptTime(settledAt) : '',
      localKhrUsdRate: khrRate,
      customerName: bill.customerName,
    );
  }

  /// The store profile, or null when it cannot be read.
  ///
  /// Best-effort: a bill must still print without it. The provider itself falls
  /// back to the authenticated `/settings/business` endpoint, so this works for
  /// a cashier who lacks the Settings company view.
  Future<Map<String, dynamic>?> _companyProfile() async {
    try {
      return await ref.read(companyProfileProvider.future);
    } catch (_) {
      return null;
    }
  }

  /// Exports a single receipt to a shareable PDF file, via the exact same
  /// [PrintService.buildReceiptPdf] the print pipelines use — no second PDF
  /// template.
  Future<void> _savePdf(ReceiptResponse receipt) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final language = ref.read(appLanguageProvider);
      final viewModel = ReceiptViewModel.fromReceiptResponse(
          receipt, language, l10n,
          localKhrUsdRate: ref.read(khrUsdExchangeRateProvider));
      final config = await ref.read(thermalPrinterServiceProvider).loadConfig();
      final bytes = await ref.read(printServiceProvider).buildReceiptPdf(
          viewModel, config.paperSize,
          context: context,
          scaleOffset: ref.read(printFontScaleOffsetProvider));
      await Printing.sharePdf(
          bytes: bytes, filename: '${viewModel.invoiceNumber}.pdf');
    } catch (e) {
      debugPrint('Save PDF failed: $e');
      if (mounted) {
        final message = e is ReceiptRenderException
            ? e.message
            : l10n.receiptsScreenPrintReceiptFailed;
        messenger.showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }

  // ─────────────────────────────────────────────
  // PRINT ALL — every sale matching the screen's CURRENT filters
  // (state.filteredSales, already unbounded — see receipt_provider.dart,
  // this screen's list endpoints have no pagination to walk), not just
  // what's on screen. Fetches full detail per sale (bounded concurrency),
  // then emits ONE PDF job (driver) or ONE connect/print/disconnect batch
  // (thermal) — never one job/connection per receipt.
  // ─────────────────────────────────────────────

  Future<void> _printAllReceipts(List<SaleResponse> sales) async {
    final l10n = context.l10n;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => HeaderedAlertDialog(
        title: Text(l10n.receiptsScreenPrintAllConfirmTitle),
        content: Text(l10n.receiptsScreenPrintAllConfirmBody(sales.length)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.commonCancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.receiptsScreenPrintAll),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    // Defensive de-dupe by id: this screen's sale list has no pagination to
    // overlap, but keeping the guarantee explicit costs nothing and avoids
    // silently trusting that invariant forever.
    final ids = {for (final s in sales) s.id}.toList();

    setState(() => _printAllRunning = true);
    final progress = ValueNotifier(
        _PrintAllProgress(0, ids.length, l10n.receiptsScreenPreparingReceipts));
    var cancelled = false;

    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: ValueListenableBuilder<_PrintAllProgress>(
          valueListenable: progress,
          builder: (ctx, p, __) => AlertDialog(
            content: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.stage),
                      const SizedBox(height: 4),
                      Text(
                        l10n.receiptsScreenPrintAllProgress(p.done, p.total),
                        style: TextStyle(color: Colors.grey[600], fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: p.stage == l10n.receiptsScreenPreparingReceipts
                ? [
                    TextButton(
                      onPressed: () => cancelled = true,
                      child: Text(l10n.commonCancel),
                    ),
                  ]
                : const [],
          ),
        ),
      ),
    ));

    final failedLabels = <String>[];
    final viewModels = <ReceiptViewModel>[];
    var printJobFailed = false;
    String? printJobFailureMessage;
    final language = ref.read(appLanguageProvider);
    final saleService = ref.read(saleServiceProvider);
    final localKhrUsdRate = ref.read(khrUsdExchangeRateProvider);

    try {
      // ── Prepare: full detail per sale, bounded concurrency (Step 14) ──
      final results = await mapBounded<int, ReceiptViewModel>(
        ids,
        (id) async {
          final ReceiptResponse receipt;
          if (id < 0) {
            final offlineReceipt = await ref
                .read(receiptProvider.notifier)
                .buildOfflineReceiptResponse(id);
            if (offlineReceipt == null) {
              throw StateError('Offline receipt #$id not found');
            }
            receipt = offlineReceipt;
          } else {
            final raw = await saleService.getReceipt(id);
            receipt = ReceiptResponse.fromJson(raw);
          }
          return ReceiptViewModel.fromReceiptResponse(receipt, language, l10n,
              localKhrUsdRate: localKhrUsdRate);
        },
        isCancelled: () => cancelled,
        onProgress: (done, total) => progress.value = _PrintAllProgress(
            done, total, l10n.receiptsScreenPreparingReceipts),
      );

      if (cancelled) return;
      for (final r in results) {
        if (r.isOk) {
          viewModels.add(r.value!);
        } else {
          debugPrint(
              'Print All: failed to load receipt id=${r.item}: ${r.error}');
          failedLabels.add('#${r.item}');
        }
      }
      if (viewModels.isEmpty) return;

      // ── Print: one PDF job, or one connect/disconnect thermal batch ──
      progress.value = _PrintAllProgress(
          0, viewModels.length, l10n.receiptsScreenPrintingReceipts);
      final config = await ref.read(thermalPrinterServiceProvider).loadConfig();
      if (!mounted) return;

      final scaleOffset = ref.read(printFontScaleOffsetProvider);
      if (config.transportType == PrinterTransportType.pdfDriver) {
        // Windows: render each receipt for the page the driver will really
        // print on, so an 80mm batch isn't shrunk and clipped by fit-to-page
        // (see windows_receipt_fit.dart). Falls straight through to the
        // normal path on every other platform.
        final windowsResult = await printReceiptOnWindows(
          name: 'receipts_batch',
          // Size each receipt to the configured roll's reachable print width
          // (72mm of an 80mm roll) — see windowsReceiptPageFormat.
          headPrintableWidthPoints:
              printableReceiptWidthForPaper(config.paperSize.printableWidthMm),
          buildBytes: (pageFormat) =>
              ref.read(printServiceProvider).buildReceiptsPdf(
                    viewModels,
                    config.paperSize,
                    context: context,
                    scaleOffset: scaleOffset,
                    forWindowsDriver: true,
                  ),
        );
        progress.value = _PrintAllProgress(viewModels.length, viewModels.length,
            l10n.receiptsScreenPrintingReceipts);
        if (windowsResult != null) return;

        final bytes = await ref.read(printServiceProvider).buildReceiptsPdf(
            viewModels, config.paperSize,
            context: context, scaleOffset: scaleOffset);
        progress.value = _PrintAllProgress(viewModels.length, viewModels.length,
            l10n.receiptsScreenPrintingReceipts);
        await Printing.layoutPdf(
            onLayout: (_) => bytes, name: 'receipts_batch');
      } else {
        if (!mounted) return;
        await ref.read(thermalPrinterServiceProvider).printReceipts(
              context,
              viewModels,
              config,
              onProgress: (d, t) => progress.value =
                  _PrintAllProgress(d, t, l10n.receiptsScreenPrintingReceipts),
              scaleOffset: scaleOffset,
            );
      }
    } catch (e) {
      debugPrint('Print All failed: $e');
      printJobFailed = true;
      if (e is ReceiptRenderException) printJobFailureMessage = e.message;
    } finally {
      navigator.pop(); // close the progress dialog
      progress.dispose();
      if (mounted) setState(() => _printAllRunning = false);
    }

    if (!mounted || cancelled) return;
    if (printJobFailed) {
      messenger.showSnackBar(SnackBar(
          content: Text(printJobFailureMessage ??
              l10n.receiptsScreenPrintReceiptFailed)));
      return;
    }
    if (viewModels.isEmpty) {
      messenger.showSnackBar(SnackBar(
          content:
              Text(l10n.receiptsScreenPrintAllPartialFailure(ids.length))));
      return;
    }
    messenger.showSnackBar(SnackBar(
        content: Text(
            l10n.receiptsScreenPrintAllDone(viewModels.length, ids.length))));
    if (failedLabels.isNotEmpty) {
      messenger.showSnackBar(SnackBar(
          content: Text(
              l10n.receiptsScreenPrintAllPartialFailure(failedLabels.length))));
    }
  }

  // ─────────────────────────────────────────────
  // SEARCH + TOGGLE
  // ─────────────────────────────────────────────

  Widget _buildSearchAndToggle(ReceiptState state) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _searchCtl,
              decoration: InputDecoration(
                hintText: context.l10n.receiptsScreenSearchHint,
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchCtl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          _searchCtl.clear();

                          ref.read(receiptProvider.notifier).setSearchQuery('');

                          setState(() {});
                        },
                      )
                    : null,
                filled: true,
                fillColor: PosTheme.backgroundPageOf(context),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(
                    PosTheme.radiusMedium,
                  ),
                  borderSide: BorderSide.none,
                ),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 0,
                ),
              ),
              style: const TextStyle(fontSize: 14),
              onChanged: (value) {
                ref.read(receiptProvider.notifier).setSearchQuery(value);

                setState(() {});
              },
            ),
          ),
          const SizedBox(width: 12),
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(
                value: false,
                label: Text(context.l10n.receiptsScreenShiftSegment),
              ),
              ButtonSegment(
                value: true,
                label: Text(context.l10n.commonAll),
              ),
            ],
            selected: {_showAllSales},
            onSelectionChanged: (v) {
              setState(() {
                _showAllSales = v.first;
                _filterDate = null;
              });
              if (v.first) {
                ref.read(receiptProvider.notifier).loadAllSales(
                    status: backendStatusQueryFor(state.statusFilter));
              } else {
                _loadShiftList();
              }
            },
            style: _segmentedButtonStyle().copyWith(
              visualDensity: VisualDensity.compact,
              textStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12)),
            ),
          ),
        ],
      ),
    );
  }

  /// A selected segment gets a SOLID (opaque) main-color background —
  /// SegmentedButton's own default instead paints the selected segment
  /// with `colorScheme.secondaryContainer`, which this app never sets, so
  /// it falls back to `colorScheme.secondary` (accentBlue) — a color with
  /// nothing to do with the app's chosen main color. This is the same
  /// branded/opaque "currently active" treatment as the language menu (see
  /// pos_screen.dart's `_languageMenuItem` doc comment for why it's opaque
  /// rather than reusing the app's translucent hover/press colors).
  ButtonStyle _segmentedButtonStyle() {
    return ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected) ? PosTheme.primaryGreen : null),
      foregroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected) ? Colors.white : null),
      side: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? BorderSide(color: PosTheme.primaryGreen)
              : null),
      // Without this, hovering/pressing a segment falls back to
      // SegmentedButton's own default overlay — `colorScheme
      // .onSecondaryContainer`/`.onSurface` at low opacity (see Flutter's
      // `_SegmentedButtonDefaultsM3.overlayColor`), an M3 baseline color
      // unrelated to the main color. On the SELECTED segment that default
      // painted on top of the solid green background above visibly washed
      // it out toward blue/gray on hover — same "not main-color-tinted"
      // bug the rest of pos_theme.dart's hoverColor/splashColor already
      // fixed everywhere else, just not reachable here since
      // SegmentedButton (like other Material buttons) resolves its own
      // overlayColor instead of falling through to `Theme.of(context)
      // .hoverColor`. Same dark-overlay-on-a-colored-fill reasoning as
      // category_tabs.dart's selected pill for the selected segment; the
      // app's usual main-color tint for the unselected one.
      overlayColor: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        if (states.contains(WidgetState.pressed)) {
          return selected
              ? Colors.black.withValues(alpha: 0.12)
              : PosTheme.primaryGreen.withValues(alpha: 0.12);
        }
        if (states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.focused)) {
          return selected
              ? Colors.black.withValues(alpha: 0.08)
              : PosTheme.primaryGreen.withValues(alpha: 0.08);
        }
        return null;
      }),
    );
  }

  // ─────────────────────────────────────────────
  // STATUS FILTER CHIPS
  // ─────────────────────────────────────────────

  /// Ticket/Bill segmented toggle — switches [ReceiptState.filteredSales]
  /// (every order, unchanged) for [ReceiptState.bills] (the same sales
  /// grouped by shared `billNumber`), so a table's whole "Pay Bill"
  /// settlement can be found and viewed as the one combined receipt it was
  /// shown as at payment time, not just as separate TKT rows that happen
  /// to reference it.
  Widget _buildViewModeToggle(ReceiptState state) {
    if (!ref.watch(activeStoreFeaturesProvider).diningTables) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SegmentedButton<ReceiptViewMode>(
          segments: [
            ButtonSegment(
              value: ReceiptViewMode.ticket,
              label: Text(context.l10n.receiptsScreenViewModeTicket),
              icon: const Icon(Icons.receipt_outlined, size: 16),
            ),
            ButtonSegment(
              value: ReceiptViewMode.bill,
              label: Text(context.l10n.receiptsScreenViewModeBill),
              icon: const Icon(Icons.receipt_long_outlined, size: 16),
            ),
            ButtonSegment(
              value: ReceiptViewMode.combinedBill,
              label: Text(context.l10n.receiptsScreenViewModeCombinedBill),
              icon: const Icon(Icons.table_restaurant_outlined, size: 16),
            ),
          ],
          selected: {state.viewMode},
          showSelectedIcon: false,
          style: _segmentedButtonStyle()
              .copyWith(visualDensity: VisualDensity.compact),
          onSelectionChanged: (selection) =>
              ref.read(receiptProvider.notifier).setViewMode(selection.first),
        ),
      ),
    );
  }

  Widget _buildStatusFilterChips(ReceiptState state) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: _statusFilters.map((status) {
            final selected = state.statusFilter == status;
            return Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(
                label: Text(
                  _statusFilterLabel(context, status),
                  style: TextStyle(
                      fontSize: 12,
                      color: selected ? Colors.white : Colors.black),
                ),
                selected: selected,
                onSelected: (_) =>
                    ref.read(receiptProvider.notifier).setStatusFilter(status),
                selectedColor: PosTheme.primaryGreen,
                checkmarkColor: Colors.white,
                visualDensity: VisualDensity.compact,
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  /// Label for a filter chip's own key — `null` is "All", 'REFUNDED' here
  /// means the whole refund family (see saleMatchesStatusFilter), not just
  /// the literal REFUNDED status.
  String _statusFilterLabel(BuildContext context, String? filterStatus) {
    switch (filterStatus) {
      case 'PAID':
        return context.l10n.receiptPaid;
      case 'CREDIT':
        return context.l10n.receiptsScreenStatusCredit;
      case 'VOID':
        return context.l10n.receiptsScreenStatusVoid;
      case 'REFUNDED':
        return context.l10n.receiptsScreenStatusRefunded;
      default:
        return context.l10n.commonAll;
    }
  }

  /// Readable label for an actual sale's status (badges) — every real
  /// backend status (see SaleService) gets a distinct label; anything
  /// unmapped falls back to its raw value rather than showing blank.
  /// [creditStatus] (OPEN/PARTIALLY_PAID/PAID/OVERDUE/EXPIRED/CANCELLED —
  /// see `SaleResponse.creditStatus`/`ReceiptResponse.creditStatus`) refines
  /// the generic 'CREDIT' [status] into the finer label a credit sale
  /// actually needs (e.g. "Overdue" instead of just "Credit"). Falls back to
  /// the plain CREDIT label when it isn't available yet (still loading).
  String _statusBadgeLabel(BuildContext context, String status,
      {String? creditStatus}) {
    if (status == 'CREDIT' && creditStatus != null) {
      return creditStatusLabel(context.l10n, creditStatus);
    }
    switch (status) {
      case 'PAID':
        return context.l10n.receiptPaid;
      case 'VOID':
        return context.l10n.receiptsScreenStatusVoid;
      case 'REFUNDED':
        return context.l10n.receiptsScreenStatusRefunded;
      case 'PARTIALLY_REFUNDED':
        return context.l10n.receiptsScreenStatusPartiallyRefunded;
      case 'CREDIT':
        return context.l10n.receiptsScreenStatusCredit;
      case 'DRAFT':
        return context.l10n.receiptsScreenStatusDraft;
      case 'HOLD':
        return context.l10n.receiptsScreenStatusHold;
      default:
        return status;
    }
  }

  /// Distinct color per status family so VOID/REFUNDED/etc. don't all
  /// collapse into the same "not paid" orange. A CREDIT sale defers to
  /// [creditStatusColor] (red once overdue/expired) instead of the flat grey
  /// every other unmapped status gets.
  Color _statusColor(String status, {String? creditStatus}) {
    if (status == 'CREDIT') return creditStatusColor(creditStatus);
    switch (status) {
      case 'PAID':
        return Colors.green;
      case 'VOID':
        return Colors.red;
      case 'REFUNDED':
      case 'PARTIALLY_REFUNDED':
        return Colors.orange;
      default:
        return Colors.grey;
    }
  }

  /// A clock/"pending" icon for VOID (a cancelled ticket) reads as "still
  /// waiting", which is wrong — this maps each status to a fitting icon
  /// instead of the old binary paid/not-paid check.
  IconData _statusIcon(String status) {
    switch (status) {
      case 'PAID':
        return Icons.check_circle_rounded;
      case 'CREDIT':
        return Icons.schedule_rounded;
      case 'VOID':
        return Icons.block_rounded;
      case 'REFUNDED':
      case 'PARTIALLY_REFUNDED':
        return Icons.replay_rounded;
      default:
        return Icons.access_time_rounded;
    }
  }

  // ─────────────────────────────────────────────
  // ERROR + COUNT
  // ─────────────────────────────────────────────

  Widget _buildErrorAndCount(
      ReceiptState state, List<SaleResponse> displaySales) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (state.error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(state.error!,
                style: const TextStyle(color: Colors.red, fontSize: 12)),
          ),
        if (!state.loading)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              context.l10n.receiptsScreenReceiptCount(
                displaySales.length.toString(),
              ),
              style: TextStyle(fontSize: 12, color: PosTheme.textSecondary),
            ),
          ),
      ],
    );
  }

  // ─────────────────────────────────────────────
  // RECEIPT LIST + DETAIL SPLIT VIEW
  // ─────────────────────────────────────────────

  Widget _buildReceiptListOrDetail(
      ReceiptState state, List<SaleResponse> displaySales) {
    if (state.loading && state.sales.isEmpty) {
      return const SingleChildScrollView(
        child: AdminListSkeleton(rowCount: 8),
      );
    }
    final bills = state.bills;
    final combinedBills = state.combinedBills;
    return LayoutBuilder(
      builder: (context, constraints) {
        Future<void> refresh() async {
          if (_showAllSales) {
            await ref.read(receiptProvider.notifier).loadAllSales(
                status: backendStatusQueryFor(state.statusFilter));
          } else {
            await _loadShiftList();
          }
        }

        final Widget listPane;
        switch (state.viewMode) {
          case ReceiptViewMode.bill:
            listPane = RefreshIndicator(
              onRefresh: refresh,
              child: bills.isEmpty
                  ? ListView(children: [_buildEmptyState()])
                  : ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: bills.length,
                      itemBuilder: (_, i) => _buildBillCard(bills[i]),
                    ),
            );
          case ReceiptViewMode.combinedBill:
            listPane = RefreshIndicator(
              onRefresh: refresh,
              child: combinedBills.isEmpty
                  ? ListView(children: [_buildEmptyState()])
                  : ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: combinedBills.length,
                      itemBuilder: (_, i) =>
                          _buildCombinedBillCard(combinedBills[i]),
                    ),
            );
          case ReceiptViewMode.ticket:
            if (state.sales.length != _lastReceiptCount) {
              _lastReceiptCount = state.sales.length;
              _loadMoreReceiptsIfShort();
            }
            final tail = !_showAllSales && state.hasMore ? 1 : 0;
            listPane = RefreshIndicator(
              onRefresh: refresh,
              child: displaySales.isEmpty
                  ? ListView(children: [_buildEmptyState()])
                  : ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      controller: _listScrollCtl,
                      itemCount: displaySales.length + tail,
                      itemBuilder: (_, i) => i >= displaySales.length
                          ? const Padding(
                              padding: EdgeInsets.symmetric(vertical: 16),
                              child: Center(
                                child: SizedBox(
                                  width: 20,
                                  height: 20,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                ),
                              ),
                            )
                          : _buildSaleCard(displaySales[i]),
                    ),
            );
        }
        final Widget detailPane;
        switch (state.viewMode) {
          case ReceiptViewMode.bill:
          case ReceiptViewMode.combinedBill:
            detailPane = state.selectedBill == null
                ? _buildSelectHint()
                : _buildBillView(state.selectedBill!);
          case ReceiptViewMode.ticket:
            detailPane = state.selectedReceipt == null
                ? _buildSelectHint()
                : _buildReceiptView(state.selectedReceipt!);
        }
        if (constraints.maxWidth < 900) {
          return Column(
            children: [
              Expanded(flex: 4, child: listPane),
              Container(height: 1, color: PosTheme.dividerColor),
              Expanded(flex: 5, child: detailPane),
            ],
          );
        }
        return Row(
          children: [
            Expanded(flex: 4, child: listPane),
            Container(width: 1, color: PosTheme.dividerColor),
            Expanded(flex: 5, child: detailPane),
          ],
        );
      },
    );
  }

  // ─────────────────────────────────────────────
  // EMPTY STATE
  // ─────────────────────────────────────────────

  Widget _buildEmptyState() {
    return SizedBox(
      height: 240,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.receipt_long_outlined,
                size: 56, color: Colors.grey[300]),
            const SizedBox(height: 16),
            Text(context.l10n.receiptsScreenEmptyTitle,
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey[500])),
            const SizedBox(height: 6),
            Text(context.l10n.receiptsScreenEmptySubtitle,
                style: TextStyle(fontSize: 13, color: Colors.grey[400])),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectHint() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.touch_app, size: 40, color: Colors.grey[300]),
          const SizedBox(height: 12),
          Text(context.l10n.receiptsScreenSelectHint,
              style: TextStyle(color: Colors.grey[500], fontSize: 14)),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────
  // SALE LIST CARD
  // ─────────────────────────────────────────────

  Widget _buildSaleCard(SaleResponse sale) {
    final statusColor =
        _statusColor(sale.status, creditStatus: sale.creditStatus);
    final fmt = (double v) => formatAmount(v, sale.currency);
    // Highlighted so the row showing on the right is obvious at a glance —
    // a main-color border, no fill (a translucent fill on a Material 3
    // Card compounds with the Card's own automatic elevation-based surface
    // tint instead of rendering as the flat color it's given, which read
    // as a muddy/dull tint rather than a clean one; a border sidesteps
    // that entirely).
    final selected =
        ref.watch(receiptProvider).selectedReceipt?.saleId == sale.id;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      elevation: 0.5,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selected
              ? PosTheme.primaryGreen
              : PosTheme.dividerColor.withValues(alpha: 0.8),
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(10),
        // Without these, Flutter's own defaults take over: a plain
        // translucent-black press/hover/focus tint (instead of this app's
        // main color, which the rest of the theme already uses — see
        // ThemeData.focusColor/hoverColor in pos_theme.dart) muddies the
        // selected fill above into grey, and tapping requests keyboard
        // focus, which drew a distracting outline around the row. Neither
        // is needed here — the persistent border/fill above already shows
        // which row is active.
        overlayColor: mainColorOverlay(PosTheme.primaryGreen),
        onTap: () => ref.read(receiptProvider.notifier).loadReceipt(sale.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              // Left: status icon + info
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: statusColor.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        _statusIcon(sale.status),
                        size: 18,
                        color: statusColor,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sale.invoiceNumber ??
                                context.l10n.receiptsScreenSaleFallback(
                                  sale.id.toString(),
                                ),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  sale.customerName ??
                                      context.l10n.receiptsScreenWalkIn,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: PosTheme.textSecondaryOf(context)),
                                ),
                              ),
                              if (sale.createdAt != null) ...[
                                const SizedBox(width: 8),
                                Text(
                                  _formatDate(sale.createdAt!),
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: PosTheme.textSecondaryOf(context)),
                                ),
                              ],
                            ],
                          ),
                          if (sale.billNumber != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              context.l10n
                                  .receiptsScreenBillNumber(sale.billNumber!),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: PosTheme.accentBlue),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // Right: total
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    fmt(sale.grandTotal),
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  const SizedBox(height: 2),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      _statusBadgeLabel(context, sale.status,
                          creditStatus: sale.creditStatus),
                      style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: statusColor),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 4),
              if (_mayReprint(sale.createdAt))
              _printingIds.contains(sale.id)
                  ? const Padding(
                      padding: EdgeInsets.all(8),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      icon: const Icon(Icons.print_outlined, size: 18),
                      tooltip: context.l10n.receiptsScreenPrintReceipt,
                      color: Colors.grey[500],
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _printOne(sale),
                    ),
              Icon(Icons.chevron_right, size: 18, color: Colors.grey[400]),
            ],
          ),
        ),
      ),
    );
  }

  /// One row in [ReceiptViewMode.bill] — see [BillSummary]'s doc comment.
  /// Same visual shape as [_buildSaleCard] (status color, icon, total,
  /// chevron) so switching modes doesn't feel like a different screen, but
  /// keyed on `billNumber`/ticket count instead of a single sale.
  Widget _buildBillCard(BillSummary bill) {
    final statusColor = _statusColor(bill.status ?? '');
    final fmt = (double v) => formatAmount(v, bill.currency);
    // Same selected-row treatment as _buildSaleCard/_buildCombinedBillCard —
    // see that doc comment.
    final selected =
        ref.watch(receiptProvider).selectedBill?.billNumber == bill.billNumber;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      elevation: 0.5,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selected
              ? PosTheme.primaryGreen
              : PosTheme.dividerColor.withValues(alpha: 0.8),
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(10),
        // See _buildSaleCard's matching comment.
        overlayColor: mainColorOverlay(PosTheme.primaryGreen),
        onTap: () =>
            ref.read(receiptProvider.notifier).loadBill(bill.billNumber),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: statusColor.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(Icons.receipt_long_outlined,
                          size: 18, color: statusColor),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          bill.billNumber,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            if (bill.tableNumber != null) ...[
                              Text(
                                context.l10n.receiptsScreenBillTableLabel(
                                    bill.tableNumber!),
                                style: TextStyle(
                                    fontSize: 12,
                                    color: PosTheme.textSecondary),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Text(
                              context.l10n.receiptsScreenBillTicketCount(
                                  bill.ticketCount.toString()),
                              style: TextStyle(
                                  fontSize: 12, color: PosTheme.textSecondary),
                            ),
                            if (bill.latestCreatedAt != null) ...[
                              const SizedBox(width: 8),
                              Text(
                                _formatDate(bill.latestCreatedAt!),
                                style: TextStyle(
                                    fontSize: 11, color: PosTheme.textHint),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    fmt(bill.grandTotal),
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  const SizedBox(height: 2),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      _statusBadgeLabel(context, bill.status ?? ''),
                      style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: statusColor),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 4),
              if (_mayReprint(bill.latestCreatedAt))
              _printingBillNumbers.contains(bill.billNumber)
                  ? const Padding(
                      padding: EdgeInsets.all(8),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      icon: const Icon(Icons.print_outlined, size: 18),
                      tooltip: context.l10n.receiptsScreenPrintReceipt,
                      color: Colors.grey[500],
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _printOneBill(bill),
                    ),
              Icon(Icons.chevron_right, size: 18, color: Colors.grey[400]),
            ],
          ),
        ),
      ),
    );
  }

  /// One row in [ReceiptViewMode.combinedBill] — see [CombinedBillSummary]'s
  /// doc comment. Same visual shape as [_buildBillCard], keyed on
  /// `combinedBillNumber`/table count instead of a single table's own
  /// billNumber.
  Widget _buildCombinedBillCard(CombinedBillSummary bill) {
    final statusColor = _statusColor(bill.status ?? '');
    final fmt = (double v) => formatAmount(v, bill.currency);
    // Same selected-row treatment as _buildSaleCard/_buildBillCard — see
    // that doc comment. loadCombinedBill echoes the requested combined
    // bill number back as selectedBill.billNumber (same DTO shape as a
    // single-table bill), so this matches the same way _buildBillCard's
    // does.
    final selected = ref.watch(receiptProvider).selectedBill?.billNumber ==
        bill.combinedBillNumber;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      elevation: 0.5,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selected
              ? PosTheme.primaryGreen
              : PosTheme.dividerColor.withValues(alpha: 0.8),
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(10),
        // See _buildSaleCard's matching comment.
        overlayColor: mainColorOverlay(PosTheme.primaryGreen),
        onTap: () => ref
            .read(receiptProvider.notifier)
            .loadCombinedBill(bill.combinedBillNumber),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: statusColor.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(Icons.table_restaurant_outlined,
                          size: 18, color: statusColor),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          bill.combinedBillNumber,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Text(
                              context.l10n.receiptsScreenCombinedBillTableCount(
                                  bill.tableCount.toString()),
                              style: TextStyle(
                                  fontSize: 12, color: PosTheme.textSecondary),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              context.l10n.receiptsScreenBillTicketCount(
                                  bill.ticketCount.toString()),
                              style: TextStyle(
                                  fontSize: 12, color: PosTheme.textSecondary),
                            ),
                            if (bill.latestCreatedAt != null) ...[
                              const SizedBox(width: 8),
                              Text(
                                _formatDate(bill.latestCreatedAt!),
                                style: TextStyle(
                                    fontSize: 11, color: PosTheme.textHint),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    fmt(bill.grandTotal),
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  const SizedBox(height: 2),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      _statusBadgeLabel(context, bill.status ?? ''),
                      style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: statusColor),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 4),
              if (_mayReprint(bill.latestCreatedAt))
              _printingCombinedBillNumbers.contains(bill.combinedBillNumber)
                  ? const Padding(
                      padding: EdgeInsets.all(8),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      icon: const Icon(Icons.print_outlined, size: 18),
                      tooltip: context.l10n.receiptsScreenPrintReceipt,
                      color: Colors.grey[500],
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _printOneCombinedBill(bill),
                    ),
              Icon(Icons.chevron_right, size: 18, color: Colors.grey[400]),
            ],
          ),
        ),
      ),
    );
  }

  String _formatDate(String iso) {
    try {
      // .difference() below is correct either way (it subtracts absolute
      // instants), but the '${dt.month}/${dt.day}' fallback reads local
      // calendar fields directly — those must be converted from the raw
      // UTC (Instant.toString()) value first, or a receipt from just after
      // local midnight can show the previous UTC day.
      final dt = DateTime.parse(iso).toLocal();
      final now = DateTime.now();
      final diff = now.difference(dt);
      if (diff.inMinutes < 1) return context.l10n.receiptsScreenJustNow;
      if (diff.inHours < 1) {
        return context.l10n.receiptsScreenMinutesAgo(
          diff.inMinutes.toString(),
        );
      }
      if (diff.inHours < 24) {
        return context.l10n.receiptsScreenHoursAgo(diff.inHours.toString());
      }
      if (diff.inDays < 7) {
        return context.l10n.receiptsScreenDaysAgo(diff.inDays.toString());
      }
      return '${dt.month}/${dt.day}';
    } catch (_) {
      return iso;
    }
  }

  // ─────────────────────────────────────────────
  // RECEIPT DETAIL VIEW
  // ─────────────────────────────────────────────

  Widget _buildReceiptView(ReceiptResponse receipt) {
    final language = ref.watch(appLanguageProvider);
    final vm = ReceiptViewModel.fromReceiptResponse(
        receipt, language, context.l10n,
        localKhrUsdRate: ref.watch(khrUsdExchangeRateProvider));
    final scaleOffset = ref.watch(printFontScaleOffsetProvider);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ═══ RECEIPT — same design as the printed/on-screen preview ═══
              ReceiptPaperView(
                receipt: vm,
                width: 380,
                typography: ReceiptTypography.from(
                    ReceiptFontSizes.mm80.scaled(scaleOffset)),
              ),
              const SizedBox(height: 14),

              // ═══ STATUS ═══
              if (receipt.status != null)
                Center(
                  child: Text(
                    _statusBadgeLabel(context, receipt.status!,
                        creditStatus: receipt.creditStatus),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.5,
                      color: _statusColor(receipt.status!,
                          creditStatus: receipt.creditStatus),
                    ),
                  ),
                ),
              if (receipt.voided) ...[
                const SizedBox(height: 8),
                Center(
                  child: Text(
                    context.l10n.receiptVoidedLabel,
                    style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.5,
                        color: Colors.red),
                  ),
                ),
                Text(
                  context.l10n.receiptVoidedDetail(
                      formatReceiptDate(parseBackendTimestamp(receipt.voidedAt) ?? DateTime.now()),
                      receipt.voidReason ?? '-'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12),
                ),
                Text(
                  context.l10n.receiptVoidedBy(
                      receipt.voidedBy ?? '-', receipt.voidApprover ?? '-'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12),
                ),
              ],
              const SizedBox(height: 14),

              // ═══ THREE-DOT MENU + ACTIONS ═══
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // PARTIALLY_REFUNDED can still be refunded further — the
                  // backend's refund() explicitly allows either PAID or
                  // PARTIALLY_REFUNDED as a starting state (see
                  // SaleService.refund's guard) — this used to only show
                  // for PAID (or the dead 'COMPLETED' status), which hid a
                  // real, already-supported action.
                  // A CREDIT sale can be refunded too: the backend cancels debt
                  // first and only hands back cash already paid beyond that.
                  if (receipt.saleId > 0 &&
                      ref.watch(connectivityStatusProvider).online &&
                      (receipt.status == 'PAID' ||
                          receipt.status == 'CREDIT' ||
                          receipt.status == 'PARTIALLY_REFUNDED'))
                    TextButton.icon(
                      onPressed: () => _showRefundDialog(context, receipt),
                      icon: const Icon(Icons.replay, size: 16),
                      label: Text(context.l10n.receiptsScreenRefund,
                          style: const TextStyle(fontSize: 13)),
                      style: TextButton.styleFrom(
                          foregroundColor: Colors.redAccent),
                    ),
                  // Void of a completed sale = a full refund of everything paid, with a reason and VOID_SALE or a manager's approval.
                  if (receipt.saleId > 0 &&
                      ref.watch(connectivityStatusProvider).online &&
                      receipt.status == 'PAID')
                    TextButton.icon(
                      key: const ValueKey('receipt-void'),
                      onPressed: () => _voidSale(receipt),
                      icon: const Icon(Icons.block, size: 16),
                      label: Text(context.l10n.receiptsScreenVoidAction,
                          style: const TextStyle(fontSize: 13)),
                      style: TextButton.styleFrom(
                          foregroundColor: Colors.redAccent),
                    ),
                  // collecting is its own right (CUSTOMERS_CREDIT_COLLECT)
                  if (receipt.saleId > 0 &&
                      ref.watch(connectivityStatusProvider).online &&
                      receipt.status == 'CREDIT' &&
                      (receipt.remainingBalance ?? 0) > 0 &&
                      CustomersAccess.canCollect(ref.watch(currentUserProvider)))
                    TextButton.icon(
                      key: const ValueKey('receipt-record-payment'),
                      onPressed: () => _recordCreditPayment(receipt),
                      icon: const Icon(Icons.payments_outlined, size: 16),
                      label: Text(
                          context.l10n.receiptsScreenRecordPaymentAction,
                          style: const TextStyle(fontSize: 13)),
                      style: TextButton.styleFrom(
                          foregroundColor: PosTheme.primaryGreen),
                    ),
                  // Reverses a mistaken cancellation — see
                  // SaleService#restore's doc comment (backend) for why
                  // this is limited to a ticket that was never actually
                  // paid; the backend rejects (with a clear message shown
                  // in the dialog) the one theoretical case that isn't.
                  if (receipt.saleId > 0 &&
                      ref.watch(connectivityStatusProvider).online &&
                      receipt.status == 'VOID')
                    TextButton.icon(
                      onPressed: () => _showRestoreDialog(context, receipt),
                      icon: const Icon(Icons.restore, size: 16),
                      label: Text(context.l10n.receiptsScreenRestoreAction,
                          style: const TextStyle(fontSize: 13)),
                      style: TextButton.styleFrom(
                          foregroundColor: PosTheme.primaryGreen),
                    ),
                  // print / save PDF / e-mail are all reprints: the server limits them to the current shift or today without the reprint-any right
                  if (_mayReprint(receipt.createdAt))
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_horiz, color: Colors.grey),
                    onSelected: (value) async {
                      if (value == 'print') {
                        final messenger = ScaffoldMessenger.of(context);
                        final PrintOutcome result;
                        if (receipt.saleId < 0) {
                          final l10n = context.l10n;
                          final vm = ReceiptViewModel.fromReceiptResponse(
                            receipt,
                            ref.read(appLanguageProvider),
                            l10n,
                            localKhrUsdRate: ref.read(khrUsdExchangeRateProvider),
                          );
                          result = await ref
                              .read(printServiceProvider)
                              .printReceiptViewModel(
                                context,
                                vm,
                                jobName: receipt.saleNumber ?? 'offline_receipt',
                                scaleOffset:
                                    ref.read(printFontScaleOffsetProvider),
                              );
                        } else {
                          result = await ref
                              .read(printServiceProvider)
                              .printReceipt(context, receipt.saleId);
                        }
                        if (!result.success && mounted) {
                          messenger.showSnackBar(SnackBar(
                              content: Text(result.failureText(context.l10n,
                                  context.l10n.receiptsScreenPrintReceiptFailed))));
                        }
                      } else if (value == 'savePdf') {
                        await _savePdf(receipt);
                      } else if (value == 'email' && receipt.saleId > 0) {
                        _showEmailDialog(context, receipt);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                          value: 'print',
                          child: ListTile(
                              leading: const Icon(Icons.print, size: 20),
                              title:
                                  Text(context.l10n.receiptsScreenPrintReceipt),
                              dense: true,
                              contentPadding: EdgeInsets.zero)),
                      PopupMenuItem(
                          value: 'savePdf',
                          child: ListTile(
                              leading:
                                  const Icon(Icons.picture_as_pdf, size: 20),
                              title: Text(context.l10n.receiptsScreenSavePdf),
                              dense: true,
                              contentPadding: EdgeInsets.zero)),
                      if (receipt.saleId > 0)
                        PopupMenuItem(
                          value: 'email',
                          child: ListTile(
                              leading: const Icon(Icons.email, size: 20),
                              title:
                                  Text(context.l10n.receiptsScreenSendByEmail),
                              dense: true,
                              contentPadding: EdgeInsets.zero)),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// [ReceiptViewMode.bill] counterpart to [_buildReceiptView] — renders the
  /// combined view a "Pay Bill"/credit settlement was originally shown as
  /// right after paying, fetched again by billNumber (see
  /// [ReceiptNotifier.loadBill]). Reuses the exact same [ReceiptPaperView]
  /// print layout via [ReceiptViewModel.fromSessionBill] — the same factory
  /// `payment_screen.dart` feeds from a fresh settlement response — so a
  /// bill looked back up later prints/previews identically to how it looked
  /// the moment it was paid. No refund/void/credit-repayment actions here:
  /// those apply to one Sale at a time (see [_buildReceiptView]) — find the
  /// individual TKT row in Ticket mode for that.
  Widget _buildBillView(BillDetailResponse bill) {
    final language = ref.watch(appLanguageProvider);
    final l10n = context.l10n;
    // `watch` + `valueOrNull`, not `await`: this is a build method, so it must
    // not suspend. The profile is already cached by the time a bill is opened
    // from the list, and a miss simply leaves the header on its fallback name
    // for this frame rather than showing nothing.
    final company = ref.watch(companyProfileProvider).valueOrNull;
    final vm = _billViewModel(
      bill,
      language: language,
      l10n: l10n,
      khrRate: ref.watch(khrUsdExchangeRateProvider),
      company: company,
    );
    final scaleOffset = ref.watch(printFontScaleOffsetProvider);
    final status = bill.isCredit ? 'CREDIT' : 'PAID';
    final statusColor = _statusColor(status);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ReceiptPaperView(
                receipt: vm,
                width: 380,
                typography: ReceiptTypography.from(
                    ReceiptFontSizes.mm80.scaled(scaleOffset)),
              ),
              const SizedBox(height: 14),
              Center(
                child: Text(
                  _statusBadgeLabel(context, status),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.5,
                    color: statusColor,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Center(
                child: Text(
                  l10n.receiptsScreenBillTicketCount(
                      bill.saleIds.length.toString()),
                  style: TextStyle(fontSize: 12, color: PosTheme.textSecondary),
                ),
              ),
              if (bill.isCredit && bill.customerName != null) ...[
                const SizedBox(height: 2),
                Center(
                  child: Text(
                    bill.customerName!,
                    style:
                        TextStyle(fontSize: 12, color: PosTheme.textSecondary),
                  ),
                ),
              ],
              if (_mayReprint(bill.paidAt ?? bill.creditedAt)) ...[
              const SizedBox(height: 14),
              Center(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final result = await ref
                        .read(printServiceProvider)
                        .printReceiptViewModel(
                          context,
                          vm,
                          jobName: bill.billNumber,
                          scaleOffset: scaleOffset,
                        );
                    if (!result.success && mounted) {
                      messenger.showSnackBar(SnackBar(
                          content: Text(result.failureText(
                              l10n, l10n.receiptsScreenPrintReceiptFailed))));
                    }
                  },
                  icon: const Icon(Icons.print_outlined, size: 16),
                  label: Text(l10n.receiptsScreenPrintReceipt),
                ),
              ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Opens the shared credit-repayment dialog (same one the Customer Credit
  /// Detail screen uses — see `credit_repayment_dialog.dart`) for the sale
  /// currently shown in the receipt detail view. [ReceiptResponse] doesn't
  /// carry every [SaleResponse] field, but it has everything the dialog
  /// actually needs (id/invoiceNumber/total/paidAmount/customerName/credit
  /// fields), so it's translated into one here rather than issuing a second
  /// `getSale` fetch just to get the same data in a different shape.
  Future<void> _recordCreditPayment(ReceiptResponse receipt) async {
    final sale = SaleResponse(
      id: receipt.saleId,
      invoiceNumber: receipt.saleNumber,
      status: receipt.status ?? 'CREDIT',
      grandTotal: receipt.total,
      paidAmount: receipt.paidAmount,
      customerName: receipt.customerName,
      currency: receipt.currency,
      creditDueAt: receipt.creditDueAt,
      creditExpiresAt: receipt.creditExpiresAt,
      creditStatus: receipt.creditStatus,
    );
    final updated = await showCreditRepaymentDialog(context, ref, sale: sale);
    if (updated == null || !mounted) return;
    await ref.read(receiptProvider.notifier).loadReceipt(receipt.saleId);
    _refresh();
  }

  void _showEmailDialog(BuildContext context, ReceiptResponse receipt) {
    final emailCtl = TextEditingController();
    bool sending = false;
    String? error;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => HeaderedAlertDialog(
          closeEnabled: !sending,
          title: Text(context.l10n.receiptsScreenEmailDialogTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.receiptsScreenEmailDialogBody),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('receipt-email-input'),
                controller: emailCtl,
                enabled: !sending,
                decoration: InputDecoration(
                  hintText: context.l10n.receiptsScreenEmailHint,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                keyboardType: TextInputType.emailAddress,
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: sending ? null : () => Navigator.pop(ctx),
              child: Text(context.l10n.commonCancel),
            ),
            ElevatedButton(
              key: const ValueKey('receipt-email-send'),
              onPressed: sending
                  ? null
                  : () async {
                      final email = emailCtl.text.trim();
                      if (email.isEmpty || !email.contains('@')) {
                        setDialogState(() => error = 'Please enter a valid email address.');
                        return;
                      }
                      setDialogState(() {
                        sending = true;
                        error = null;
                      });
                      try {
                        await ref.read(apiServiceProvider).post<Map<String, dynamic>>(
                          '/api/pos/sales/${receipt.saleId}/email',
                          data: <String, String>{'email': email},
                        );
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(context.l10n.receiptsScreenReceiptSentTo(email)),
                              backgroundColor: Colors.green,
                            ),
                          );
                        }
                      } catch (e) {
                        if (!ctx.mounted) return;
                        setDialogState(() {
                          sending = false;
                          error = apiErrorText(context, e);
                        });
                      }
                    },
              child: sending
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(context.l10n.receiptsScreenSendButton),
            ),
          ],
        ),
      ),
    );
  }

  /// Voids a completed sale: a reason is required, a user without VOID_SALE gets the shared manager approval dialog first (even in
  /// AUDIT mode), and the server gives everything paid back and records who voided it, why and who approved.
  Future<void> _voidSale(ReceiptResponse receipt) async {
    final l10n = context.l10n;
    final label = receipt.saleNumber ?? l10n.receiptsScreenRefundReceiptFallback(receipt.saleId.toString());
    final reason = await askVoidReason(
      context,
      title: l10n.receiptsScreenVoidTitle,
      message: l10n.receiptsScreenVoidConfirm(label),
      confirmLabel: l10n.receiptsScreenVoidConfirmButton,
    );
    if (reason == null || !mounted) return;
    try {
      await ApprovalCoordinator.run<SaleResponse>(
        (tokens) => ref.read(saleServiceProvider).voidSale(
              receipt.saleId,
              reason: reason,
              approvalToken: tokens.isEmpty ? null : tokens.first,
            ),
        upfront: ApprovalRules.voidNeedsApproval(ref.read(currentUserProvider))
            ? [
                ApprovalRequest(
                  actionType: 'VOID_SALE',
                  targetId: receipt.saleId,
                  amount: ApprovalRules.round2(receipt.total),
                  label: label,
                ),
              ]
            : const [],
      );
      await ref.read(receiptProvider.notifier).loadReceipt(receipt.saleId);
      _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.receiptsScreenVoidDone), backgroundColor: Colors.green),
        );
      }
    } on ApprovalCancelled {
      // Cashier cancelled manager approval dialog — stay quietly on receipt.
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(apiErrorText(context, e)), backgroundColor: PosTheme.errorRed),
        );
      }
    }
  }

  void _showRefundDialog(BuildContext context, ReceiptResponse receipt) {
    final remaining = receipt.total - receipt.refundedAmount;
    final cur = readCurrency(ref);
    final amountCtl = TextEditingController(
      text: remaining == remaining.roundToDouble()
          ? remaining.toStringAsFixed(0)
          : remaining.toStringAsFixed(2),
    );
    final reasonCtl = TextEditingController();
    String selectedMethod = 'CASH';
    const refundMethods = <String, String>{
      'CASH': 'Cash',
      'CARD': 'Card',
      'KHQR': 'KHQR',
      'ABA': 'ABA',
      'BANK_TRANSFER': 'Bank Transfer',
    };
    bool submitting = false;
    String? error;
    final holdsRight = ApprovalRules.holdsRefundRight(ref.read(currentUserProvider));

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final parsedAmount = double.tryParse(amountCtl.text.trim()) ?? remaining;
          final effectiveAmount = parsedAmount > 0 ? parsedAmount : remaining;
          final needsToken = ApprovalRules.refundNeedsApproval(
            ref.read(currentUserProvider),
            ref.read(storePolicyProvider),
            ApprovalRules.round2(effectiveAmount),
          );

          Future<void> submit() async {
            final amt = double.tryParse(amountCtl.text.trim());
            if (amt == null || amt <= 0 || amt > remaining + 0.0001) {
              setDialogState(() => error = 'Enter a refund amount between 0 and ${formatAmount(remaining, cur)}.');
              return;
            }
            setDialogState(() {
              submitting = true;
              error = null;
            });
            try {
              await ApprovalCoordinator.run<SaleResponse>(
                (tokens) => ref.read(saleServiceProvider).refundSale(
                      receipt.saleId,
                      amount: amt,
                      method: selectedMethod,
                      reason: reasonCtl.text.trim(),
                      approvalToken: tokens.isEmpty ? null : tokens.first,
                    ),
                upfront: needsToken
                    ? [
                        ApprovalRequest(
                          actionType: 'POS_REFUND',
                          targetId: receipt.saleId,
                          amount: ApprovalRules.round2(amt),
                          label: receipt.saleNumber,
                        ),
                      ]
                    : const [],
              );
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              await ref
                  .read(receiptProvider.notifier)
                  .loadReceipt(receipt.saleId);
              _refresh();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(context.l10n.receiptsScreenRefundSubmitted),
                    backgroundColor: Colors.green,
                  ),
                );
              }
            } on ApprovalCancelled {
              if (!ctx.mounted) return;
              setDialogState(() {
                submitting = false;
                error = null;
              });
            } catch (e) {
              if (!ctx.mounted) return;
              setDialogState(() {
                submitting = false;
                error = apiErrorText(context, e);
              });
            }
          }

          return HeaderedAlertDialog(
            closeEnabled: !submitting,
            title: Text(context.l10n.receiptsScreenRefund),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${context.l10n.receiptsScreenRefundConfirmPrefix(receipt.saleNumber ?? context.l10n.receiptsScreenRefundReceiptFallback(receipt.saleId.toString()))}\n\n'
                    '${context.l10n.receiptsScreenRefundTotalLine(formatAmount(receipt.total, cur))}'
                    '${receipt.refundedAmount > 0 ? '\n${context.l10n.receiptsScreenRefundAlreadyRefundedLine(formatAmount(receipt.refundedAmount, cur))}' : ''}'
                    '\n${context.l10n.receiptsScreenRefundAmountLine(formatAmount(remaining, cur))}',
                  ),
                  const SizedBox(height: 8),
                  // The refund is money only: no stock comes back, so COGS stays.
                  Text(
                    context.l10n.receiptsScreenRefundAmountOnlyNotice,
                    key: const ValueKey('refund-amount-only-notice'),
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('refund-amount-input'),
                    controller: amountCtl,
                    enabled: !submitting,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setDialogState(() {}),
                    decoration: InputDecoration(
                      labelText: context.l10n.receiptAmount,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    key: const ValueKey('refund-method-select'),
                    value: selectedMethod,
                    decoration: const InputDecoration(
                      labelText: 'Refund Method',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: refundMethods.entries
                        .map((e) => DropdownMenuItem<String>(value: e.key, child: Text(e.value)))
                        .toList(),
                    onChanged: submitting
                        ? null
                        : (v) {
                            if (v != null) setDialogState(() => selectedMethod = v);
                          },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: reasonCtl,
                    enabled: !submitting,
                    decoration: InputDecoration(
                        labelText:
                            context.l10n.receiptsScreenReasonOptionalLabel,
                        isDense: true),
                  ),
                  if (holdsRight) ...[
                    const SizedBox(height: 8),
                    Text(
                      needsToken
                          ? context.l10n.refundConfirmNeedsApproval
                          : context.l10n.refundConfirmNoApproval,
                      key: const ValueKey('refund-approval-note'),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(error!,
                        style:
                            const TextStyle(color: Colors.red, fontSize: 12)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: submitting ? null : () => Navigator.pop(ctx),
                child: Text(context.l10n.commonCancel),
              ),
              ElevatedButton(
                key: const ValueKey('refund-confirm'),
                onPressed: submitting || remaining <= 0 ? null : submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: PosTheme.errorRed,
                  foregroundColor: Colors.white,
                ),
                child: submitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : Text(context.l10n.receiptsScreenConfirmRefundButton),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Same manager-approval shape as [_showRefundDialog] — reversing a
  /// cancellation is sensitive the same way refunding one is (see
  /// SaleService#restore's doc comment, backend).
  void _showRestoreDialog(BuildContext context, ReceiptResponse receipt) {
    final managerEmailCtl = TextEditingController();
    final managerPasswordCtl = TextEditingController();
    bool submitting = false;
    String? error;
    // Without VOID_SALE a manager approves through the shared dialog; a holder of the right types a manager's credentials here.
    final needsToken = ApprovalRules.voidNeedsApproval(ref.read(currentUserProvider));

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> submit() async {
            setDialogState(() {
              submitting = true;
              error = null;
            });
            try {
              await ApprovalCoordinator.run<SaleResponse>(
                (tokens) => ref.read(saleServiceProvider).restoreSale(
                      receipt.saleId,
                      managerEmail: needsToken ? null : managerEmailCtl.text.trim(),
                      managerPassword: needsToken ? null : managerPasswordCtl.text,
                      approvalToken: tokens.isEmpty ? null : tokens.first,
                    ),
                upfront: needsToken
                    ? [
                        ApprovalRequest(
                          actionType: 'RESTORE_SALE',
                          targetId: receipt.saleId,
                          amount: ApprovalRules.round2(receipt.total),
                          label: receipt.saleNumber,
                        ),
                      ]
                    : const [],
              );
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              await ref
                  .read(receiptProvider.notifier)
                  .loadReceipt(receipt.saleId);
              _refresh();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(context.l10n.receiptsScreenRestoreSubmitted),
                    backgroundColor: Colors.green,
                  ),
                );
              }
            } catch (e) {
              if (!ctx.mounted) return;
              setDialogState(() {
                submitting = false;
                error = apiErrorText(context, e);
              });
            }
          }

          return HeaderedAlertDialog(
            closeEnabled: !submitting,
            title: Text(context.l10n.receiptsScreenRestoreAction),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.receiptsScreenRestoreConfirmPrefix(
                        receipt.saleNumber ??
                            context.l10n.receiptsScreenRefundReceiptFallback(
                                receipt.saleId.toString())),
                  ),
                  if (!needsToken) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: managerEmailCtl,
                      enabled: !submitting,
                      decoration: InputDecoration(
                          labelText: context.l10n.receiptsScreenManagerEmailLabel,
                          isDense: true),
                      keyboardType: TextInputType.emailAddress,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: managerPasswordCtl,
                      enabled: !submitting,
                      decoration: InputDecoration(
                          labelText:
                              context.l10n.receiptsScreenManagerPasswordLabel,
                          isDense: true),
                      obscureText: true,
                    ),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(error!,
                        style:
                            const TextStyle(color: Colors.red, fontSize: 12)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: submitting ? null : () => Navigator.pop(ctx),
                child: Text(context.l10n.commonCancel),
              ),
              ElevatedButton(
                onPressed: submitting ? null : submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: PosTheme.primaryGreen,
                  foregroundColor: Colors.white,
                ),
                child: submitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : Text(context.l10n.receiptsScreenConfirmRestoreButton),
              ),
            ],
          );
        },
      ),
    ).whenComplete(() {
      managerEmailCtl.dispose();
      managerPasswordCtl.dispose();
    });
  }
}
