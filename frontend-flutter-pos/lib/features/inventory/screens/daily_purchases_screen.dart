import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/models/auth_models.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/utils/inventory_access.dart';
import '../../../core/services/printing/print_typography.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/widgets/print_font_scale_control.dart';
import '../../../core/widgets/pos_filter_chip.dart';
import '../../pos/services/settings_service.dart';
import '../../reports/models/report_models.dart';
import '../../reports/widgets/report_filter_bar.dart';
import '../../reports/widgets/report_skeleton.dart';
import '../../../core/providers/store_context_provider.dart';
import '../models/daily_purchase_models.dart';
import '../providers/inventory_store_filter_provider.dart';
import '../providers/inventory_store_provider.dart';
import '../services/daily_purchase_service.dart';
import '../services/inventory_all_stores_service.dart';
import '../widgets/current_store_line.dart';
import '../widgets/store_filter_bar.dart';
import '../services/inventory_report_pdfs.dart';
import 'daily_purchase_dialog.dart';
import 'package:frontend_flutter_pos/core/utils/quantity_format.dart';
import '../../../core/widgets/dialog_header.dart';

/// Daily Purchases: things bought day to day with no supplier (market, shop).
/// Pick a period, see what was spent, add / edit / delete a purchase.
class DailyPurchasesScreen extends ConsumerStatefulWidget {
  const DailyPurchasesScreen({super.key});

  @override
  ConsumerState<DailyPurchasesScreen> createState() =>
      _DailyPurchasesScreenState();
}

class _DailyPurchasesScreenState extends ConsumerState<DailyPurchasesScreen> {
  ReportFilterState _filter = ReportFilterState.resolvePeriod(
    ReportFilterState.initial(),
    ReportPeriod.today,
  );
  List<DailyPurchase> _rows = const [];
  bool _loading = true;
  String? _error;

  /// Only the newest request may write its result, so a quick period change
  /// can't end with the older period's list on screen.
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
      final List<DailyPurchase> rows;
      if (ref.read(inventoryAllStoresActiveProvider)) {
        // "All stores": every store together, read only
        rows = await ref.read(inventoryAllStoresServiceProvider).allDailyPurchases(from: _filter.fromStr, to: _filter.toStr);
      } else if (ref.read(canSwitchStoreProvider)) {
        // a user who can switch stores follows the filter bar's store
        final storeId = ref.read(inventoryStoreIdProvider);
        rows = storeId == null
            ? const <DailyPurchase>[]
            : await ref
                .read(inventoryAllStoresServiceProvider)
                .dailyPurchasesOfStore(from: _filter.fromStr, to: _filter.toStr, storeId: storeId);
      } else {
        rows = await ref.read(dailyPurchaseServiceProvider).list(from: _filter.fromStr, to: _filter.toStr);
      }
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _rows = rows;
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

  bool get _showingAll => _filter.period == ReportPeriod.all;

  /// "Show all": every purchase ever recorded, not just one period. Tapping it
  /// again goes back to Today. The range runs to tomorrow because the form
  /// allows a purchase dated tomorrow, and "all" must not hide it.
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

  void _toast(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? PosTheme.errorRed : PosTheme.successGreen,
      ),
    );
  }

  Future<void> _add() async {
    final purchase = await showDailyPurchaseDialog(
      context,
      initialDate: _filter.toStr,
    );
    if (purchase == null || !mounted) return;
    await _save(() => ref.read(dailyPurchaseServiceProvider).create(purchase));
  }

  Future<void> _edit(DailyPurchase existing) async {
    final purchase = await showDailyPurchaseDialog(context, existing: existing);
    if (purchase == null || !mounted) return;
    await _save(() => ref.read(dailyPurchaseServiceProvider).update(purchase));
  }

  Future<void> _save(Future<DailyPurchase> Function() action) async {
    try {
      await action();
      if (!mounted) return;
      _toast(context.l10n.dailyPurchasesSaved);
      await _load();
    } catch (e) {
      if (mounted) _toast('$e', error: true);
    }
  }

  Future<void> _delete(DailyPurchase row) async {
    final l10n = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => HeaderedAlertDialog(
        title: Text(l10n.dailyPurchasesDeleteTitle),
        content: Text(l10n.dailyPurchasesDeleteConfirm(row.itemName)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              l10n.commonDelete,
              style: const TextStyle(color: PosTheme.errorRed),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref.read(dailyPurchaseServiceProvider).delete(row.id!);
      if (mounted) await _load();
    } catch (e) {
      if (mounted) _toast('$e', error: true);
    }
  }

  static String _qty(double v) => formatQuantity(v);

  bool _generatingPdf = false;

  bool get _canExport => !_loading && _error == null && _rows.isNotEmpty;

  /// What to print: the purchases currently listed, for the period shown.
  Future<Uint8List> _buildPdf() async {
    final l10n = context.l10n;
    final currency = readCurrency(ref);
    final fontScale = ref.read(printFontScaleOffsetProvider);
    final company = await ref.read(settingsServiceProvider).getCompanyProfile();
    return buildDailyPurchasesPdf(
      l10n: l10n,
      currency: currency,
      rows: _rows,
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
        (bytes) =>
            Printing.layoutPdf(onLayout: (_) => bytes, name: 'daily_purchases'),
      );

  /// Save / share the PDF as a file.
  Future<void> _savePdf() => _export(
        (bytes) =>
            Printing.sharePdf(bytes: bytes, filename: 'daily_purchases.pdf'),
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

  User? _user;

  /// Level 3 of the inventory permissions: may the signed-in user press this action's button? (see InventoryAccess)
  bool _can(String action) => InventoryAccess.can(_user, action);

  @override
  Widget build(BuildContext context) {
    _user = ref.watch(currentUserProvider);
    final l10n = context.l10n;
    // "All stores" (top management's filter bar) is a read-only consolidated list: adding, editing or deleting needs one store.
    final all = ref.watch(inventoryAllStoresActiveProvider);
    // The scope changed (all stores on / off, or another store): read the list again.
    ref.listen<bool>(inventoryAllStoresActiveProvider, (_, __) => _load());
    ref.listen<int?>(inventoryStoreIdProvider, (prev, next) {
      if (prev != next) _load();
    });
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.posDrawerDailyPurchases),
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
      floatingActionButton: Visibility(visible: _can(InventoryAccess.dailyPurchaseManage), child: FloatingActionButton.extended(
        onPressed: all ? null : _add,
        icon: const Icon(Icons.add),
        label: Text(l10n.dailyPurchasesAdd),
      )),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            const StoreFilterBar(),
            const CurrentStoreLine(readsAllStores: true),
            ReportFilterBar(
              value: _filter,
              onChanged: _applyFilter,
              showEmployeeFilter: false,
              showHourFilter: false,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                // The shared filter pill: solid main colour + white text when on,
                // plain outline when off.
                child: PosFilterChip(
                  key: const ValueKey('dp-show-all'),
                  label: l10n.dailyPurchasesShowAll,
                  selected: _showingAll,
                  onTap: _toggleShowAll,
                ),
              ),
            ),
            if (_loading)
              const ReportSkeleton()
            else if (_error != null)
              _errorView()
            else ...[
              const SizedBox(height: 16),
              _totalCard(),
              const SizedBox(height: 12),
              if (_rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: Text(l10n.dailyPurchasesEmpty)),
                )
              else
                for (final r in _rows) _rowCard(r),
            ],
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

  Widget _totalCard() {
    final l10n = context.l10n;
    final cur = watchCurrency(ref);
    final total = _rows.fold<double>(0, (sum, r) => sum + r.totalPrice);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PosTheme.primaryGreen.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
      ),
      child: Row(
        children: [
          Icon(Icons.shopping_basket_outlined, color: PosTheme.primaryGreen),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.dailyPurchasesTotalSpent,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  l10n.dailyPurchasesCount(_rows.length),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          Text(
            formatAmount(total, cur),
            key: const ValueKey('dp-total-spent'),
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: PosTheme.primaryGreen,
            ),
          ),
        ],
      ),
    );
  }

  Widget _rowCard(DailyPurchase r) {
    final cur = watchCurrency(ref);
    final unit = (r.unit == null || r.unit!.isEmpty) ? '' : ' ${r.unit}';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: PosTheme.borderColorOf(context)),
      ),
      child: ListTile(
        onTap: ref.watch(inventoryAllStoresActiveProvider) || !_can(InventoryAccess.dailyPurchaseManage) ? null : () => _edit(r),
        title: Text(
          r.itemName,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          [
            '${_qty(r.quantity)}$unit × ${formatAmount(r.unitPrice, cur)}',
            r.purchaseDate,
            if (r.note != null && r.note!.isNotEmpty) r.note!,
          ].join('  ·  '),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatAmount(r.totalPrice, cur),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            ),
            if (_can(InventoryAccess.dailyPurchaseManage) || _can(InventoryAccess.dailyPurchaseDelete))
              PopupMenuButton<String>(
                enabled: !ref.watch(inventoryAllStoresActiveProvider),
                onSelected: (a) => a == 'edit' ? _edit(r) : _delete(r),
                itemBuilder: (_) => [
                  if (_can(InventoryAccess.dailyPurchaseManage))
                    PopupMenuItem(
                      value: 'edit',
                      child: Text(context.l10n.commonEdit),
                    ),
                  if (_can(InventoryAccess.dailyPurchaseDelete))
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        context.l10n.commonDelete,
                        style: const TextStyle(color: PosTheme.errorRed),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
