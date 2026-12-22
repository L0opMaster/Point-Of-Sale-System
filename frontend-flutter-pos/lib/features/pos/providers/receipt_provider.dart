import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/store_scoped_reads.dart';
import '../../../core/storage/offline_database.dart';
import '../models/dining_session_models.dart';
import '../models/receipt_models.dart';
import '../services/offline_checkout_service.dart';
import '../services/sale_service.dart';
import '../services/shift_service.dart';

/// Which shape the Receipts list/search renders in — every individual
/// ticket (the long-standing default), one row per shared bill number, or
/// one row per shared COMBINED (multi-table) bill number. Purely a display
/// grouping: switching modes never changes what's fetched or which sales
/// exist, only how [ReceiptState.filteredSales] gets presented — see
/// [ReceiptState.bills]/[ReceiptState.combinedBills].
enum ReceiptViewMode { ticket, bill, combinedBill }

/// One row in [ReceiptViewMode.bill] — every [SaleResponse] sharing a
/// `billNumber`, combined into a single summary. Built entirely from the
/// already-fetched sales list (same data [ReceiptViewMode.ticket] already
/// has, no extra round-trip) — tapping one fetches the authoritative
/// itemized breakdown via [ReceiptNotifier.loadBill], the same way tapping
/// a ticket fetches its own full receipt via [ReceiptNotifier.loadReceipt].
class BillSummary {
  const BillSummary({
    required this.billNumber,
    required this.grandTotal,
    required this.ticketCount,
    this.currency,
    this.latestCreatedAt,
    this.status,
    this.tableNumber,
  });

  final String billNumber;
  final double grandTotal;
  final int ticketCount;
  final String? currency;
  final String? latestCreatedAt;
  final String? tableNumber;

  /// "PAID" or "CREDIT" — derived from whichever status the underlying
  /// sales carry. A bill is settled via one "Pay Bill" or one credit call,
  /// never a mix of both (see `SaleService#getBillByNumber`'s doc comment
  /// on the backend), so this is unambiguous in practice.
  final String? status;
}

/// One row in [ReceiptViewMode.combinedBill] — every [SaleResponse] sharing
/// a `combinedBillNumber` (i.e. every table's sales from one combined
/// "Pay Bill" that covered more than one table), combined into a single
/// summary. Same derivation as [BillSummary], just grouped by the other
/// shared number — see [ReceiptState.combinedBills].
class CombinedBillSummary {
  const CombinedBillSummary({
    required this.combinedBillNumber,
    required this.grandTotal,
    required this.tableCount,
    required this.ticketCount,
    this.currency,
    this.latestCreatedAt,
    this.status,
  });

  final String combinedBillNumber;
  final double grandTotal;

  /// Number of distinct tables this combined bill covered — always 2+ in
  /// practice (a single-table settlement never gets a combinedBillNumber).
  final int tableCount;
  final int ticketCount;
  final String? currency;
  final String? latestCreatedAt;
  final String? status;
}

/// The "Refunded" filter/chip represents a family of two real backend
/// statuses — REFUNDED and PARTIALLY_REFUNDED both mean "some refund has
/// happened on this sale" (see SaleService.refund(), which accepts either
/// as a valid starting state) — not a single literal `Sale.status` value.
bool saleMatchesStatusFilter(String saleStatus, String filterStatus) {
  if (filterStatus == 'REFUNDED') {
    return saleStatus == 'REFUNDED' || saleStatus == 'PARTIALLY_REFUNDED';
  }
  return saleStatus == filterStatus;
}

/// The backend's `GET /api/pos/sales?status=` query param only accepts one
/// literal status, so it can't express the REFUNDED filter's two-status
/// family — in that case the fetch is left unfiltered (`null`) and
/// [saleMatchesStatusFilter] does the narrowing client-side instead. PAID
/// and VOID map to themselves unchanged, keeping their existing
/// server-side narrowing.
String? backendStatusQueryFor(String? filterStatus) =>
    filterStatus == 'REFUNDED' ? null : filterStatus;

class ReceiptState {
  const ReceiptState({
    required this.loading,
    required this.sales,
    this.selectedReceipt,
    this.error,
    this.statusFilter,
    this.searchQuery,
    this.viewMode = ReceiptViewMode.ticket,
    this.selectedBill,
    this.hasMore = false,
    this.isLoadingMore = false,
    this.currentPage = 0,
  });

  final bool loading;
  final List<SaleResponse> sales;
  final ReceiptResponse? selectedReceipt;
  final String? error;
  final String? statusFilter;
  final String? searchQuery;
  final ReceiptViewMode viewMode;
  final BillDetailResponse? selectedBill;

  /// Paging over the current shift's sales — see
  /// [ReceiptNotifier.loadActiveShiftSales]/[ReceiptNotifier.loadMoreActiveShiftSales].
  /// Always false outside that paged mode (e.g. [ReceiptNotifier.loadAllSales],
  /// or a search/filter that fell back to loading the whole shift): there is
  /// nothing more to fetch when [sales] already holds every matching sale.
  final bool hasMore;
  final bool isLoadingMore;
  final int currentPage;

  factory ReceiptState.initial() =>
      const ReceiptState(loading: false, sales: []);

  /// Filtered sales list based on status and search query.
  List<SaleResponse> get filteredSales {
    Iterable<SaleResponse> result = sales;

    final status = statusFilter?.trim();
    if (status != null && status.isNotEmpty) {
      result =
          result.where((sale) => saleMatchesStatusFilter(sale.status, status));
    }

    final query = searchQuery?.trim().toLowerCase();
    if (query != null && query.isNotEmpty) {
      result = result.where((sale) {
        final invoice = sale.invoiceNumber?.toLowerCase() ?? '';
        final billNumber = sale.billNumber?.toLowerCase() ?? '';
        final combinedBillNumber = sale.combinedBillNumber?.toLowerCase() ?? '';
        final customer = sale.customerName?.toLowerCase() ?? '';
        final id = sale.id.toString();

        return invoice.contains(query) ||
            billNumber.contains(query) ||
            combinedBillNumber.contains(query) ||
            customer.contains(query) ||
            id.contains(query);
      });
    }

    return result.toList();
  }

  /// [ReceiptViewMode.bill] rows — [filteredSales] grouped by `billNumber`,
  /// one summary per shared bill, in the same order their first ticket
  /// appears in [filteredSales]. A sale with no `billNumber` (a walk-in, or
  /// a single ticket paid on its own — never part of a "Pay Bill") has
  /// nothing to group into and is simply not represented here; the ticket
  /// list is still the complete record for those.
  List<BillSummary> get bills {
    final byNumber = <String, List<SaleResponse>>{};
    for (final sale in filteredSales) {
      final billNumber = sale.billNumber;
      if (billNumber == null || billNumber.isEmpty) continue;
      (byNumber[billNumber] ??= []).add(sale);
    }
    return byNumber.entries.map((entry) {
      final salesForBill = entry.value;
      final total =
          salesForBill.fold<double>(0, (sum, s) => sum + s.grandTotal);
      // Sales are fetched newest-first, so the first one in each group is
      // already the most recent — no separate date comparison needed.
      final latest = salesForBill.first;
      return BillSummary(
        billNumber: entry.key,
        grandTotal: total,
        ticketCount: salesForBill.length,
        currency: latest.currency,
        latestCreatedAt: latest.createdAt,
        status: latest.status,
        tableNumber: latest.tableNumber,
      );
    }).toList();
  }

  /// [ReceiptViewMode.combinedBill] rows — [filteredSales] grouped by
  /// `combinedBillNumber`, one summary per shared combined bill. A sale
  /// with no `combinedBillNumber` (paid alone, or as part of a
  /// single-table bill) has nothing to group into and is simply not
  /// represented here — see [bills] for that case.
  List<CombinedBillSummary> get combinedBills {
    final byNumber = <String, List<SaleResponse>>{};
    for (final sale in filteredSales) {
      final combinedBillNumber = sale.combinedBillNumber;
      if (combinedBillNumber == null || combinedBillNumber.isEmpty) continue;
      (byNumber[combinedBillNumber] ??= []).add(sale);
    }
    return byNumber.entries.map((entry) {
      final salesForBill = entry.value;
      final total =
          salesForBill.fold<double>(0, (sum, s) => sum + s.grandTotal);
      final latest = salesForBill.first;
      final tableCount = salesForBill
          .map((s) => s.tableNumber)
          .whereType<String>()
          .toSet()
          .length;
      return CombinedBillSummary(
        combinedBillNumber: entry.key,
        grandTotal: total,
        tableCount: tableCount,
        ticketCount: salesForBill.length,
        currency: latest.currency,
        latestCreatedAt: latest.createdAt,
        status: latest.status,
      );
    }).toList();
  }

  ReceiptState copyWith({
    bool? loading,
    List<SaleResponse>? sales,
    ReceiptResponse? selectedReceipt,
    String? error,
    String? statusFilter,
    String? searchQuery,
    ReceiptViewMode? viewMode,
    BillDetailResponse? selectedBill,
    bool? hasMore,
    bool? isLoadingMore,
    int? currentPage,
    bool clearSelectedReceipt = false,
    bool clearError = false,
    bool clearStatusFilter = false,
    bool clearSearchQuery = false,
    bool clearSelectedBill = false,
  }) {
    return ReceiptState(
      loading: loading ?? this.loading,
      sales: sales ?? this.sales,
      selectedReceipt:
          clearSelectedReceipt ? null : selectedReceipt ?? this.selectedReceipt,
      error: clearError ? null : error ?? this.error,
      statusFilter:
          clearStatusFilter ? null : statusFilter ?? this.statusFilter,
      searchQuery: clearSearchQuery ? null : searchQuery ?? this.searchQuery,
      viewMode: viewMode ?? this.viewMode,
      selectedBill:
          clearSelectedBill ? null : selectedBill ?? this.selectedBill,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      currentPage: currentPage ?? this.currentPage,
    );
  }
}

class ReceiptNotifier extends StateNotifier<ReceiptState> {
  ReceiptNotifier(
    this._service, [
    this._shifts,
    OfflineDatabase? database,
    String Function()? cashierNameReader,
  ])  : _database = database ?? OfflineDatabase.instance,
        _cashierNameReader = cashierNameReader,
        super(ReceiptState.initial());

  final SaleService _service;

  /// Looks up the open shifts of a store other than this device's ([loadOpenShiftSalesOfStore]).
  final ShiftService? _shifts;
  final OfflineDatabase _database;
  final String Function()? _cashierNameReader;
  final Map<int, OfflineSaleRecord> _offlineRecordsById = <int, OfflineSaleRecord>{};

  Future<List<SaleResponse>> _loadOfflineSalesFallback({
    bool includeSynced = true,
    DateTime? dateFrom,
    DateTime? dateTo,
    String? status,
  }) async {
    try {
      final records = await _database.listOfflineSales(
        limit: 200,
        storeId: StoreScopedReads.currentStoreId,
      );
      _offlineRecordsById.clear();
      final out = <SaleResponse>[];
      Map<int, String>? cachedCustomerNames;
      for (int i = 0; i < records.length; i++) {
        final rec = records[i];
        if (!includeSynced && rec.syncStatus == SyncOutboxStatus.synced) {
          continue;
        }
        if (status != null && !saleMatchesStatusFilter(rec.status, status)) {
          continue;
        }
        if (dateFrom != null || dateTo != null) {
          final createdLocal = rec.createdAt.toLocal();
          if (dateFrom != null && createdLocal.isBefore(dateFrom)) continue;
          if (dateTo != null && !createdLocal.isBefore(dateTo)) continue;
        }
        final syntheticId = rec.serverSaleId ?? -(i + 1);
        _offlineRecordsById[syntheticId] = rec;
        String? currency;
        int? customerId;
        String? customerName;
        List<PaymentSummary> payments = const <PaymentSummary>[];
        try {
          final payload = jsonDecode(rec.payloadJson);
          if (payload is Map) {
            customerId = (payload['customerId'] as num?)?.toInt();
            if (payload['payments'] is List) {
              payments = (payload['payments'] as List)
                  .whereType<Map>()
                  .map((p) => PaymentSummary(
                        method: p['method']?.toString() ?? 'CASH',
                        amount: (p['amount'] as num?)?.toDouble() ?? 0.0,
                        status: 'COMPLETED',
                      ))
                  .toList();
            }
          }
          final snapRaw = await _database.getMetadata('receipt_snap_${rec.clientRef}');
          if (snapRaw != null && snapRaw.isNotEmpty) {
            final snap = jsonDecode(snapRaw);
            if (snap is Map) {
              customerName = snap['customerName']?.toString();
              currency ??= snap['currency']?.toString();
            }
          }
          if (customerId != null && (customerName == null || customerName.isEmpty)) {
            if (cachedCustomerNames == null) {
              final rows = await _database.queryCachedCustomers();
              cachedCustomerNames = <int, String>{
                for (final c in rows)
                  if (c['id'] is num)
                    (c['id'] as num).toInt():
                        (c['displayName']?.toString() ?? c['nameEn']?.toString() ?? ''),
              };
            }
            final matched = cachedCustomerNames[customerId];
            if (matched != null && matched.isNotEmpty) {
              customerName = matched;
            }
          }
          if (currency == null && rec.storeId != null) {
            final settings = await _database.getCachedSettings(rec.storeId!);
            currency = settings?['currency']?.toString();
          }
        } catch (_) {}
        out.add(SaleResponse(
          id: syntheticId,
          invoiceNumber: rec.serverInvoiceNumber ?? rec.offlineReceiptRef,
          status: rec.status,
          grandTotal: rec.grandTotal,
          paidAmount: rec.paidAmount,
          customerId: customerId,
          customerName: customerName,
          createdAt: rec.createdAt.toIso8601String(),
          currency: currency,
          payments: payments,
        ));
      }
      return out;
    } catch (_) {
      return const <SaleResponse>[];
    }
  }

  Future<void> _applyOfflineSalesFallback(
    int requestId,
    NetworkUnavailableException error, {
    bool resetPaging = false,
    DateTime? dateFrom,
    DateTime? dateTo,
  }) async {
    if (kIsWeb) {
      state = state.copyWith(
        loading: false,
        error: error.toString(),
        clearSelectedReceipt: true,
      );
      return;
    }
    final offlineSales = await _loadOfflineSalesFallback(
      dateFrom: dateFrom,
      dateTo: dateTo,
    );
    if (!mounted || requestId != _requestId) return;
    state = state.copyWith(
      loading: false,
      sales: offlineSales,
      hasMore: resetPaging ? false : null,
      currentPage: resetPaging ? 0 : null,
      clearSelectedReceipt: true,
    );
  }

  String _resolveCashierName(OfflineSaleRecord rec) {
    final active = _cashierNameReader?.call().trim();
    if (active != null && active.isNotEmpty) return active;
    try {
      final decoded = jsonDecode(rec.payloadJson);
      if (decoded is Map) {
        final email = decoded['offlineCashierEmail']?.toString().trim();
        if (email != null && email.isNotEmpty) return email;
      }
    } catch (_) {}
    return 'Staff';
  }

  Future<ReceiptResponse?> buildOfflineReceiptResponse(int saleId) async {
    final rec = _offlineRecordsById[saleId];
    if (rec == null) return null;
    return OfflineCheckoutService.buildReceiptFromRecord(
      sale: rec,
      database: _database,
      cashierName: _resolveCashierName(rec),
      fallbackStoreId: StoreScopedReads.currentStoreId,
      overrideSaleId: saleId,
    );
  }

  /// Page size of the receipts list's own load-a-little-then-more-on-scroll
  /// mode ([loadActiveShiftSales] with `paged: true`).
  static const int _pageSize = 30;

  /// Set by [loadActiveShiftSales] and read by [setSearchQuery]/
  /// [setStatusFilter]: whether the currently-loaded [ReceiptState.sales]
  /// is only a prefix of the shift (paged) rather than the whole thing.
  bool _pagedMode = false;

  /// Fetches the current shift's sales (status defaults to PAID server-side,
  /// same as always).
  ///
  /// [paged]: the receipts screen's list loads [_pageSize] sales now and
  /// the rest on demand through [loadMoreActiveShiftSales] — for the
  /// default view, where a long-running shift's full history would
  /// otherwise all be fetched at once. Leaving it off (the "show all
  /// sales" view's refresh, and the fallback below) is the WHOLE shift in
  /// one call, exactly as before.
  Future<void> loadActiveShiftSales({bool paged = false}) async {
    _pagedMode = paged;
    state = state.copyWith(
      loading: true,
      clearError: true,
      currentPage: 0,
      hasMore: true,
      // A loadMore still in flight is about to be discarded as stale (see
      // loadMoreActiveShiftSales' requestId) and would never get to clear
      // its own flag — reset it here so a superseded load can't leave
      // pagination blocked for good.
      isLoadingMore: false,
    );
    final requestId = ++_requestId;
    try {
      final sales = await _service.getActiveShiftSales(
        page: paged ? 0 : null,
        size: paged ? _pageSize : null,
      );
      if (!mounted || requestId != _requestId) return;
      final pendingOffline = kIsWeb
          ? const <SaleResponse>[]
          : await _loadOfflineSalesFallback(includeSynced: false);
      if (!mounted || requestId != _requestId) return;
      final merged = <SaleResponse>[...pendingOffline, ...sales];
      state = state.copyWith(
        loading: false,
        sales: merged,
        hasMore: paged && sales.length == _pageSize,
        currentPage: 0,
        clearSelectedReceipt: merged.isEmpty,
      );
    } on NetworkUnavailableException catch (e) {
      if (!mounted || requestId != _requestId) return;
      await _applyOfflineSalesFallback(requestId, e, resetPaging: true);
    } catch (e) {
      if (!mounted || requestId != _requestId) return;
      state = state.copyWith(
        loading: false,
        error: e.toString(),
        clearSelectedReceipt: true,
      );
    }
  }

  /// The "Shift" list of a store OTHER than the one this device is bound to (Top Management, top-bar switcher). The server resolves
  /// `/api/pos/sales/active-shift` from the device's own register, so it cannot answer for another store: the store's OPEN shifts are
  /// looked up (`GET /api/shifts?storeId=`) and each one's sales read by id (`GET /api/pos/sales?shiftId=`), newest first. No open
  /// shift gives an empty list (the screen's empty state), not the device's shift. Not paged.
  Future<void> loadOpenShiftSalesOfStore(int storeId, {String status = 'PAID'}) async {
    _pagedMode = false;
    state = state.copyWith(loading: true, clearError: true, hasMore: false, isLoadingMore: false, currentPage: 0);
    final requestId = ++_requestId;
    try {
      final shifts = await _shifts!.listShifts(storeId: storeId);
      final open = shifts.where((shift) => shift.isOpen);
      final sales = <SaleResponse>[];
      for (final shift in open) {
        sales.addAll(await _service.listShiftSales(shift.id, status: status));
      }
      sales.sort((a, b) => b.id.compareTo(a.id));
      if (!mounted || requestId != _requestId) return;
      state = state.copyWith(loading: false, sales: sales, clearSelectedReceipt: sales.isEmpty);
    } catch (e) {
      if (!mounted || requestId != _requestId) return;
      state = state.copyWith(loading: false, error: e.toString(), clearSelectedReceipt: true);
    }
  }

  // Bumped on every loadActiveShiftSales() call — same reasoning as
  // ProductNotifier's own _requestId: discards a stale loadMore/load whose
  // response arrives after a newer request already replaced the list, so
  // the two can't leapfrog each other and grow the list without bound.
  int _requestId = 0;

  /// Loads the next page and appends sales. Called on scroll-to-bottom —
  /// only meaningful right after a [loadActiveShiftSales] with `paged: true`
  /// ([ReceiptState.hasMore] is false otherwise, so this is a no-op).
  Future<void> loadMoreActiveShiftSales() async {
    if (state.isLoadingMore || !state.hasMore) return;

    final requestId = _requestId;
    state = state.copyWith(isLoadingMore: true);
    final nextPage = state.currentPage + 1;

    try {
      final sales = await _service.getActiveShiftSales(
        page: nextPage,
        size: _pageSize,
      );
      if (!mounted || requestId != _requestId) return;
      final existingIds = state.sales.map((s) => s.id).toSet();
      final updated = [
        ...state.sales,
        ...sales.where((s) => !existingIds.contains(s.id)),
      ];
      state = state.copyWith(
        sales: updated,
        isLoadingMore: false,
        hasMore: sales.length == _pageSize,
        currentPage: nextPage,
      );
    } catch (e) {
      if (!mounted || requestId != _requestId) return;
      state = state.copyWith(isLoadingMore: false);
    }
  }

  /// [status] is the backend query param to request (already resolved via
  /// [backendStatusQueryFor] by the caller) — it intentionally does NOT
  /// also set `state.statusFilter`. Those used to be coupled, which broke
  /// once the REFUNDED chip needed to fetch unfiltered (status: null)
  /// while still keeping "REFUNDED" as the active chip selection; the chip
  /// selection is owned exclusively by [setStatusFilter] now.
  Future<void> loadAllSales({String? status}) async {
    // A different endpoint/list entirely (every sale, not just this shift's)
    // — the active-shift paging fallback below must never fire for it.
    _pagedMode = false;
    state = state.copyWith(
      loading: true,
      clearError: true,
      hasMore: false,
      isLoadingMore: false,
    );
    final requestId = ++_requestId;
    try {
      final sales = await _service.listSales(status: status);
      if (!mounted || requestId != _requestId) return;
      final pendingOffline = kIsWeb
          ? const <SaleResponse>[]
          : await _loadOfflineSalesFallback(
              includeSynced: false,
              status: status,
            );
      if (!mounted || requestId != _requestId) return;
      final merged = <SaleResponse>[...pendingOffline, ...sales];
      state = state.copyWith(
        loading: false,
        sales: merged,
        clearSelectedReceipt: merged.isEmpty,
      );
    } on NetworkUnavailableException catch (e) {
      if (!mounted || requestId != _requestId) return;
      await _applyOfflineSalesFallback(requestId, e);
    } catch (e) {
      if (!mounted || requestId != _requestId) return;
      state = state.copyWith(
        loading: false,
        error: e.toString(),
        clearSelectedReceipt: true,
      );
    }
  }

  /// Every sale created on [day] (local calendar date, time-of-day ignored)
  /// — used when drilling into a single row of the Sales Summary report's
  /// Daily Breakdown (see `sales_summary_report_screen.dart`), so tapping
  /// "2026-09-17" shows exactly that day's orders rather than the current
  /// shift's. [day]'s local midnight through the next day's local midnight
  /// (exclusive) is sent as UTC, matching `SaleRepository#findFiltered`'s
  /// `createdAt >= dateFrom AND createdAt < dateTo`.
  Future<void> loadSalesForDate(DateTime day) async {
    _pagedMode = false;
    state = state.copyWith(
      loading: true,
      clearError: true,
      hasMore: false,
      isLoadingMore: false,
    );
    final requestId = ++_requestId;
    final from = DateTime(day.year, day.month, day.day);
    final to = from.add(const Duration(days: 1));
    try {
      final sales = await _service.listSales(dateFrom: from, dateTo: to);
      if (!mounted || requestId != _requestId) return;
      final pendingOffline = kIsWeb
          ? const <SaleResponse>[]
          : await _loadOfflineSalesFallback(
              includeSynced: false,
              dateFrom: from,
              dateTo: to,
            );
      if (!mounted || requestId != _requestId) return;
      final merged = <SaleResponse>[...pendingOffline, ...sales];
      state = state.copyWith(
        loading: false,
        sales: merged,
        clearSelectedReceipt: merged.isEmpty,
      );
    } on NetworkUnavailableException catch (e) {
      if (!mounted || requestId != _requestId) return;
      await _applyOfflineSalesFallback(
        requestId,
        e,
        dateFrom: from,
        dateTo: to,
      );
    } catch (e) {
      if (!mounted || requestId != _requestId) return;
      state = state.copyWith(
        loading: false,
        error: e.toString(),
        clearSelectedReceipt: true,
      );
    }
  }

  /// The receipt (or bill) open in the detail pane belongs to the store that was just left: close it.
  void clearSelection() {
    state = state.copyWith(clearSelectedReceipt: true, clearSelectedBill: true);
  }

  void setSearchQuery(String query) {
    final value = query.trim();

    state = state.copyWith(
      searchQuery: value.isEmpty ? null : value,
      clearSearchQuery: value.isEmpty,
    );
    _loadRestIfSearchingPagedList();
  }

  void setStatusFilter(String? status) {
    state =
        state.copyWith(statusFilter: status, clearStatusFilter: status == null);
    _loadRestIfSearchingPagedList();
  }

  /// Guards [_loadRestIfSearchingPagedList] against firing one HTTP request
  /// per keystroke: the search box has no debounce (it never needed one —
  /// filtering was purely local — see `receipts_screen.dart`'s `onChanged`),
  /// so several calls can land before the first fetch it kicks off returns.
  bool _fetchingRestForFilter = false;

  /// A search/status filter narrows [ReceiptState.filteredSales] from
  /// whatever [ReceiptState.sales] currently holds — but there's no
  /// server-side search on the active-shift endpoint, so while [_pagedMode]
  /// only the pages scrolled through so far are there to filter. Falls back
  /// to fetching the REST of the shift so filtering/search still covers
  /// every sale, same as before paging existed. Fires once: [_pagedMode]
  /// goes false once it has fetched everything, and [_fetchingRestForFilter]
  /// covers the window before that while a fetch is already in flight.
  void _loadRestIfSearchingPagedList() {
    final hasActiveFilter =
        (state.searchQuery?.isNotEmpty ?? false) || state.statusFilter != null;
    if (_pagedMode &&
        state.hasMore &&
        hasActiveFilter &&
        !_fetchingRestForFilter) {
      _fetchingRestForFilter = true;
      unawaited(_fetchRestSilently());
    }
  }

  /// Fetches the WHOLE shift, silently (no [ReceiptState.loading] flip,
  /// which would swap the list for its skeleton and lose the cashier's
  /// scroll position and typed search) — see [_loadRestIfSearchingPagedList].
  Future<void> _fetchRestSilently() async {
    final requestId = ++_requestId;
    try {
      final sales = await _service.getActiveShiftSales();
      if (!mounted || requestId != _requestId) return;
      final pendingOffline = kIsWeb
          ? const <SaleResponse>[]
          : await _loadOfflineSalesFallback(includeSynced: false);
      if (!mounted || requestId != _requestId) return;
      _pagedMode = false;
      final merged = <SaleResponse>[...pendingOffline, ...sales];
      state = state.copyWith(
        sales: merged,
        hasMore: false,
        currentPage: 0,
        isLoadingMore: false,
        clearSelectedReceipt: merged.isEmpty,
      );
    } catch (_) {
      if (!mounted || requestId != _requestId) return;
      // Keep showing what's loaded so far; the filter still applies to it,
      // and the next search/filter change or an explicit refresh retries.
    } finally {
      // Unconditional, unlike the loading/list updates above: this flag
      // only guards against firing a second `_fetchRestSilently` call
      // while THIS one is in flight, whether or not its own result ends up
      // superseded by some other request that landed in the meantime.
      _fetchingRestForFilter = false;
    }
  }

  /// Switches which shape the list renders in ([ReceiptViewMode.ticket] vs
  /// [ReceiptViewMode.bill] vs [ReceiptViewMode.combinedBill]) — clears
  /// whichever detail pane belongs to the OTHER shape, since a selection
  /// made in one shape has no counterpart selection in another.
  /// [ReceiptViewMode.bill] and [ReceiptViewMode.combinedBill] share
  /// [ReceiptState.selectedBill] (both fetch the same [BillDetailResponse]
  /// shape — see [loadBill]/[loadCombinedBill]), so switching between just
  /// those two leaves it as-is until the next row tap replaces it.
  void setViewMode(ReceiptViewMode mode) {
    state = state.copyWith(
      viewMode: mode,
      clearSelectedReceipt: mode != ReceiptViewMode.ticket,
      clearSelectedBill: mode == ReceiptViewMode.ticket,
    );
  }

  Future<void> loadReceipt(int saleId) async {
    state = state.copyWith(
        loading: true, clearError: true, clearSelectedBill: true);
    if (saleId < 0) {
      final offlineReceipt = await buildOfflineReceiptResponse(saleId);
      if (!mounted) return;
      if (offlineReceipt != null) {
        state = state.copyWith(loading: false, selectedReceipt: offlineReceipt);
        return;
      }
    }
    try {
      final raw = await _service.getReceipt(saleId);
      if (!mounted) return;
      final receipt = ReceiptResponse.fromJson(raw);
      state = state.copyWith(loading: false, selectedReceipt: receipt);
    } on NetworkUnavailableException catch (e) {
      final offlineReceipt = await buildOfflineReceiptResponse(saleId);
      if (!mounted) return;
      if (offlineReceipt != null) {
        state = state.copyWith(loading: false, selectedReceipt: offlineReceipt);
        return;
      }
      state = state.copyWith(
        loading: false,
        error: e.toString(),
        clearSelectedReceipt: true,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        loading: false,
        error: e.toString(),
        clearSelectedReceipt: true,
      );
    }
  }

  /// Fetches the combined, itemized view of every ticket a "Pay Bill"/
  /// credit settlement stamped with [billNumber] — `GET
  /// /api/pos/sales/bill/{billNumber}` (see SaleService#getBillByNumber,
  /// backend). This is the authoritative source for the [BillSummary] row
  /// tapped to trigger it: [ReceiptState.bills] is built client-side from
  /// already-fetched sales and only has totals/counts, never the actual
  /// line items, so this call is what makes the combined bill actually
  /// viewable/printable again after settlement — not just labeled.
  Future<void> loadBill(String billNumber) async {
    state = state.copyWith(
        loading: true, clearError: true, clearSelectedReceipt: true);
    try {
      final bill = await _service.getBillByNumber(billNumber);
      if (!mounted) return;
      state = state.copyWith(loading: false, selectedBill: bill);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        loading: false,
        error: e.toString(),
        clearSelectedBill: true,
      );
    }
  }

  /// [ReceiptViewMode.combinedBill] counterpart to [loadBill] — fetches the
  /// combined multi-table view via `GET
  /// /api/pos/sales/combined-bill/{combinedBillNumber}` (see
  /// SaleService#getCombinedBillByNumber, backend), whose
  /// [BillDetailResponse.tableSections] keeps each table's items distinct
  /// instead of flattening them together.
  Future<void> loadCombinedBill(String combinedBillNumber) async {
    state = state.copyWith(
        loading: true, clearError: true, clearSelectedReceipt: true);
    try {
      final bill = await _service.getCombinedBillByNumber(combinedBillNumber);
      if (!mounted) return;
      state = state.copyWith(loading: false, selectedBill: bill);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        loading: false,
        error: e.toString(),
        clearSelectedBill: true,
      );
    }
  }
}

final receiptProvider =
    StateNotifierProvider<ReceiptNotifier, ReceiptState>((ref) {
  ref.watch(currentUserProvider.select((u) => u?.id));
  return ReceiptNotifier(
    ref.watch(saleServiceProvider),
    ref.watch(shiftServiceProvider),
    ref.watch(offlineDatabaseProvider),
    () => ref.read(currentUserProvider)?.fullName ?? '',
  );
});
