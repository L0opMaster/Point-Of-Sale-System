import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/services/printing/print_typography.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/widgets/print_font_scale_control.dart';
import '../../../core/widgets/pos_filter_chip.dart';
import '../../pos/services/settings_service.dart';
import '../../reports/models/report_models.dart';
import '../../../core/providers/store_context_provider.dart';
import '../models/daily_purchase_models.dart';
import '../providers/inventory_store_filter_provider.dart';
import '../providers/inventory_store_provider.dart';
import '../services/inventory_all_stores_service.dart';
import '../widgets/current_store_line.dart';
import '../widgets/store_filter_bar.dart';
import '../models/purchase_totals.dart';
import '../services/daily_purchase_service.dart';
import '../services/inventory_report_pdfs.dart';
import '../../reports/services/report_service.dart';
import '../../reports/widgets/report_filter_bar.dart';
import '../../reports/widgets/report_skeleton.dart';
import 'package:frontend_flutter_pos/core/utils/quantity_format.dart';

/// Inventory Summary: what happened in stock over a period you pick (Today,
/// This week, This month, This year, a custom range...) — purchase orders and
/// goods received (count + value), and the stock that moved in and out.
class InventorySummaryScreen extends ConsumerStatefulWidget {
  const InventorySummaryScreen({super.key});

  @override
  ConsumerState<InventorySummaryScreen> createState() =>
      _InventorySummaryScreenState();
}

/// Which purchases the summary adds up: only what came from suppliers, or those
/// plus the day-to-day purchases made with no supplier.
enum _PurchaseMode { supplier, supplierAndDaily }

class _InventorySummaryScreenState
    extends ConsumerState<InventorySummaryScreen> {
  ReportFilterState _filter = ReportFilterState.resolvePeriod(
    ReportFilterState.initial(),
    ReportPeriod.today,
  );
  PurchaseSummaryReport? _purchases;
  StockMovementTotals? _movements;
  List<DailyPurchase> _daily = const [];
  _PurchaseMode _mode = _PurchaseMode.supplier;
  bool get _withDaily => _mode == _PurchaseMode.supplierAndDaily;
  bool _loading = true;
  String? _error;

  /// Only the newest request may write its result, so picking Week and then
  /// quickly Month can't end with Week's numbers on screen.
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final svc = ref.read(reportServiceProvider);
      final allSvc = ref.read(inventoryAllStoresServiceProvider);
      final all = ref.read(inventoryAllStoresActiveProvider); // top management's "All stores": every store together
      final storeId = ref.read(canSwitchStoreProvider) ? ref.read(inventoryStoreIdProvider) : null; // else the server's own store
      final from = _filter.fromStr;
      final to = _filter.toStr;
      final results = await Future.wait<Object>([
        all ? allSvc.allPurchaseSummary(from: from, to: to) : svc.purchaseSummary(from: from, to: to),
        all ? allSvc.allStockMovementRows(from: from, to: to) : svc.stockMovements(from: from, to: to),
        // Day-to-day purchases only matter in the "Supplier + Daily" view.
        if (_withDaily)
          all
              ? allSvc.allDailyPurchases(from: from, to: to)
              : storeId != null
                  ? allSvc.dailyPurchasesOfStore(from: from, to: to, storeId: storeId)
                  : ref.read(dailyPurchaseServiceProvider).list(from: from, to: to),
      ]);
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _purchases = results[0] as PurchaseSummaryReport;
        _daily = _withDaily ? results[2] as List<DailyPurchase> : const [];
        _movements = StockMovementTotals.of(
          results[1] as List<StockMovementRow>,
        );
        _loading = false;
      });
    } catch (e) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _applyFilter(ReportFilterState filter) {
    setState(() => _filter = filter);
    _load();
  }

  void _setMode(_PurchaseMode mode) {
    if (mode == _mode) return;
    setState(() => _mode = mode);
    _load();
  }

  bool get _showingAll => _filter.period == ReportPeriod.all;

  /// "Show all": everything since the beginning, not just one period. Tapping
  /// it again goes back to Today. The range runs to tomorrow so nothing dated a
  /// day ahead is left out.
  void _toggleShowAll() {
    if (_showingAll) {
      _applyFilter(
        ReportFilterState.resolvePeriod(_filter, ReportPeriod.today),
      );
      return;
    }
    final all = ReportFilterState.resolvePeriod(_filter, ReportPeriod.all);
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    _applyFilter(
      all.copyWith(to: DateTime(tomorrow.year, tomorrow.month, tomorrow.day)),
    );
  }

  static String _qty(double v) => formatQuantity(v);

  bool _generatingPdf = false;

  bool get _canExport => !_loading && _error == null && _purchases != null;

  /// What to print: the numbers on screen, for the period and view shown.
  Future<Uint8List> _buildPdf() async {
    final l10n = context.l10n;
    final currency = readCurrency(ref);
    final fontScale = ref.read(printFontScaleOffsetProvider);
    final company = await ref.read(settingsServiceProvider).getCompanyProfile();
    return buildInventorySummaryPdf(
      l10n: l10n,
      currency: currency,
      purchases: _purchases ?? const PurchaseSummaryReport(),
      movements: _movements ?? const StockMovementTotals(),
      daily: _daily,
      withDaily: _withDaily,
      periodLabel: _showingAll
          ? l10n.dailyPurchasesShowAll
          : '${_filter.fromStr} — ${_filter.toStr}',
      company: company,
      generatedAt: DateTime.now(),
      fontScaleOffset: fontScale,
    );
  }

  /// A4 print dialog.
  Future<void> _printReport() => _export(
        (bytes) => Printing.layoutPdf(
            onLayout: (_) => bytes, name: 'inventory_summary'),
      );

  /// Save / share the PDF as a file.
  Future<void> _savePdf() => _export(
        (bytes) =>
            Printing.sharePdf(bytes: bytes, filename: 'inventory_summary.pdf'),
      );

  Future<void> _export(Future<void> Function(Uint8List bytes) output) async {
    if (_generatingPdf || !_canExport) return;
    setState(() => _generatingPdf = true);
    try {
      await output(await _buildPdf());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${context.l10n.printerPrintFailed}: $e'),
            backgroundColor: PosTheme.errorRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _generatingPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // The scope changed (all stores on / off, or another store): read the summary again.
    ref.listen<bool>(inventoryAllStoresActiveProvider, (_, __) => _load());
    ref.listen<int?>(inventoryStoreIdProvider, (prev, next) {
      if (prev != next) _load();
    });
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.posDrawerInventorySummary),
        actions: [
          const PrintFontScaleControl(),
          if (_generatingPdf)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else ...[
            IconButton(
              key: const ValueKey('export-print'),
              icon: const Icon(Icons.print_outlined),
              tooltip: l10n.commonPrint,
              onPressed: _canExport ? _printReport : null,
            ),
            IconButton(
              key: const ValueKey('export-pdf'),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              tooltip: l10n.commonSavePdf,
              onPressed: _canExport ? _savePdf : null,
            ),
          ],
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: l10n.commonRetry,
            onPressed: _load,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const StoreFilterBar(),
            const CurrentStoreLine(readsAllStores: true),
            ReportFilterBar(
              value: _filter,
              onChanged: _applyFilter,
              showEmployeeFilter: false,
              showHourFilter: false,
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              // The shared filter pill: solid main colour + white text when
              // on, plain outline when off.
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  PosFilterChip(
                    key: const ValueKey('summary-show-all'),
                    label: l10n.dailyPurchasesShowAll,
                    selected: _showingAll,
                    onTap: _toggleShowAll,
                  ),
                  PosFilterChip(
                    key: const ValueKey('summary-mode-supplier'),
                    label: l10n.inventorySummaryModeSupplier,
                    selected: !_withDaily,
                    onTap: () => _setMode(_PurchaseMode.supplier),
                  ),
                  PosFilterChip(
                    key: const ValueKey('summary-mode-combined'),
                    label: l10n.inventorySummaryModeSupplierDaily,
                    selected: _withDaily,
                    onTap: () => _setMode(_PurchaseMode.supplierAndDaily),
                  ),
                ],
              ),
            ),
            if (_loading)
              const ReportSkeleton()
            else if (_error != null)
              _errorView()
            else
              _content(),
          ],
        ),
      ),
    );
  }

  Widget _errorView() => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48, color: PosTheme.errorRed),
            const SizedBox(height: 12),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: PosTheme.errorRed),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _load,
              child: Text(context.l10n.commonRetry),
            ),
          ],
        ),
      );

  Widget _content() {
    final l10n = context.l10n;
    final cur = watchCurrency(ref);
    final p = _purchases ?? const PurchaseSummaryReport();
    final m = _movements ?? const StockMovementTotals();
    // Supplier rows, plus the day-to-day purchases in the combined view.
    final days = combinePurchaseDays(p.rows, _daily);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _StatCard(
              icon: Icons.shopping_cart_outlined,
              color: PosTheme.accentBlue,
              label: l10n.inventorySummaryPurchaseOrders,
              value: '${p.purchaseOrders}',
              sub:
                  '${l10n.inventorySummaryOrderedValue}: ${formatAmount(p.orderedValue, cur)}',
            ),
            _StatCard(
              icon: Icons.move_to_inbox_outlined,
              color: PosTheme.primaryGreen,
              label: l10n.inventorySummaryGoodsReceived,
              value: '${p.goodsReceipts}',
              sub:
                  '${l10n.inventorySummaryReceivedValue}: ${formatAmount(p.receivedValue, cur)}',
            ),
            if (_withDaily) ...[
              _StatCard(
                icon: Icons.shopping_basket_outlined,
                color: PosTheme.warningAmber,
                label: l10n.inventorySummaryDailyPurchases,
                value: '${_daily.length}',
                sub:
                    '${l10n.inventorySummaryDailyTotal}: ${formatAmount(_daily.fold<double>(0, (a, d) => a + d.totalPrice), cur)}',
              ),
              _StatCard(
                icon: Icons.account_balance_wallet_outlined,
                color: PosTheme.primaryGreenDark,
                label: l10n.inventorySummaryTotalPurchases,
                value: formatAmount(
                  totalPurchases(
                    supplierReceivedValue: p.receivedValue,
                    daily: _daily,
                  ),
                  cur,
                ),
                sub: l10n.inventorySummaryTotalPurchasesSub(
                  formatAmount(p.receivedValue, cur),
                  formatAmount(
                    _daily.fold<double>(0, (a, d) => a + d.totalPrice),
                    cur,
                  ),
                ),
              ),
            ],
            _StatCard(
              icon: Icons.south_west,
              color: PosTheme.successGreen,
              label: l10n.inventorySummaryStockIn,
              value: _qty(m.stockIn),
              sub: '${l10n.inventorySummaryMovements}: ${m.count}',
            ),
            _StatCard(
              icon: Icons.north_east,
              color: PosTheme.errorRed,
              label: l10n.inventorySummaryStockOut,
              value: _qty(m.stockOut),
              sub:
                  '${l10n.inventorySummaryNetChange}: ${m.net >= 0 ? '+' : ''}${_qty(m.net)}',
            ),
          ],
        ),
        if (m.byType.isNotEmpty) ...[
          const SizedBox(height: 24),
          _SectionTitle(l10n.inventorySummaryByType),
          _Panel(
            children: [
              for (final e in m.byType)
                _line(
                  e.key.replaceAll('_', ' '),
                  '${e.value >= 0 ? '+' : ''}${_qty(e.value)}',
                  valueColor:
                      e.value >= 0 ? PosTheme.successGreen : PosTheme.errorRed,
                ),
            ],
          ),
        ],
        if (days.isNotEmpty) ...[
          const SizedBox(height: 24),
          _SectionTitle(l10n.inventorySummaryByDay),
          _Panel(
            children: [
              for (final r in days)
                _line(
                  r.date,
                  '${l10n.inventorySummaryOrders} ${r.purchaseOrders}'
                  ' · ${formatAmount(r.orderedValue, cur)}'
                  '   |   ${l10n.inventorySummaryReceipts} ${r.goodsReceipts}'
                  ' · ${formatAmount(r.receivedValue, cur)}'
                  '${_withDaily ? '   |   ${l10n.inventorySummaryDaily} ${r.dailyCount} · ${formatAmount(r.dailyAmount, cur)}' : ''}',
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _line(String label, String value, {Color? valueColor}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style:
                    TextStyle(fontWeight: FontWeight.w600, color: valueColor),
              ),
            ),
          ],
        ),
      );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          text,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: PosTheme.backgroundCardOf(context),
          borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
          border: Border.all(color: PosTheme.borderColorOf(context)),
        ),
        child: Column(children: children),
      );
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.sub,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final String sub;

  @override
  Widget build(BuildContext context) => Container(
        width: 260,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color),
            const SizedBox(height: 8),
            Text(
              value,
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            Text(label,
                style: TextStyle(fontWeight: FontWeight.w600, color: color)),
            const SizedBox(height: 4),
            Text(sub, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      );
}
