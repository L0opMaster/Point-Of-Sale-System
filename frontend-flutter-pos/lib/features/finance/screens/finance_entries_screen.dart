import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/models/auth_models.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/utils/financial_access.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../reports/models/report_models.dart';
import '../../reports/services/report_excel_export_service.dart';
import '../../reports/widgets/report_filter_bar.dart';
import '../../reports/widgets/report_skeleton.dart';
import '../models/finance_models.dart';
import '../services/finance_service.dart';
import 'finance_entry_dialog.dart';
import '../../../core/widgets/dialog_header.dart';

/// Expenses, or other income: pick a period, see the total and the entries,
/// add / edit / delete. Both are the same screen over different endpoints.
///
/// Entries are saved already approved (the backend decides that), so they count
/// in the Profit & Loss straight away. Who may add, edit or delete is also the
/// backend's call; a refusal is shown as the error.
class FinanceEntriesScreen extends ConsumerStatefulWidget {
  const FinanceEntriesScreen({super.key, required this.kind});

  final FinanceKind kind;

  @override
  ConsumerState<FinanceEntriesScreen> createState() =>
      _FinanceEntriesScreenState();
}

class _FinanceEntriesScreenState extends ConsumerState<FinanceEntriesScreen> {
  ReportFilterState _filter = ReportFilterState.resolvePeriod(
    ReportFilterState.initial(),
    ReportPeriod.thisMonth,
  );
  List<FinanceEntry> _rows = const [];
  bool _loading = true;
  String? _error;

  /// Only the newest request may write its result.
  int _requestId = 0;

  bool get _isExpense => widget.kind == FinanceKind.expense;

  /// Seeing the list is the section's _VIEW; add, edit and delete are three separate rights (V197), so an
  /// accountant can read expenses without being offered any of them, and a clerk may add without being able to edit or delete.
  /// "All stores" (top management's store bar) is a read-only consolidated list: a new entry, or a change, needs one store.
  bool _may(bool Function(User? user) expense, bool Function(User? user) income) {
    if (ref.watch(storeContextProvider.select((c) => c.allStores))) return false;
    final user = ref.watch(currentUserProvider);
    return _isExpense ? expense(user) : income(user);
  }

  bool get _canAdd => _may(FinancialAccess.canAddExpense, FinancialAccess.canAddOtherIncome);
  bool get _canEdit => _may(FinancialAccess.canEditExpense, FinancialAccess.canEditOtherIncome);
  bool get _canDelete => _may(FinancialAccess.canDeleteExpense, FinancialAccess.canDeleteOtherIncome);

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
      final rows = await ref
          .read(financeServiceProvider)
          .list(widget.kind, from: _filter.fromStr, to: _filter.toStr);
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

  void _toast(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? PosTheme.errorRed : PosTheme.successGreen,
      ),
    );
  }

  Future<void> _add() async {
    final entry = await showFinanceEntryDialog(
      context,
      kind: widget.kind,
      initialDate: _filter.toStr,
    );
    if (entry == null || !mounted) return;
    await _save(
      () => ref.read(financeServiceProvider).create(widget.kind, entry),
    );
  }

  Future<void> _edit(FinanceEntry existing) async {
    final entry = await showFinanceEntryDialog(
      context,
      kind: widget.kind,
      existing: existing,
    );
    if (entry == null || !mounted) return;
    await _save(
      () => ref.read(financeServiceProvider).update(widget.kind, entry),
    );
  }

  Future<void> _save(Future<FinanceEntry> Function() action) async {
    try {
      await action();
      if (!mounted) return;
      _toast(context.l10n.financeSaved);
      await _load();
    } catch (e) {
      if (mounted) _toast('$e', error: true);
    }
  }

  Future<void> _delete(FinanceEntry row) async {
    final l10n = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => HeaderedAlertDialog(
        title: Text(l10n.financeDeleteTitle),
        content: Text(l10n.financeDeleteMessage(row.description)),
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
      await ref.read(financeServiceProvider).delete(widget.kind, row.id!);
      if (!mounted) return;
      _toast(context.l10n.financeDeleted);
      await _load();
    } catch (e) {
      if (mounted) _toast('$e', error: true);
    }
  }

  Future<void> _exportExcel() async {
    if (_rows.isEmpty) return;
    final wb = PosReportExcelBuilder.financeEntries(
      l10n: context.l10n,
      language: ref.read(appLanguageProvider),
      kind: widget.kind,
      currency: readCurrency(ref),
      periodLabel: '${_filter.fromStr} - ${_filter.toStr}',
      rows: _rows,
    );
    final prefix = _isExpense ? 'expenses' : 'other_income';
    await saveExcelWorkbook(
      context: context,
      ref: ref,
      filename: '${prefix}_${_filter.fromStr}_${_filter.toStr}.xlsx',
      workbook: wb,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isExpense ? l10n.financeExpensesTitle : l10n.financeOtherIncomeTitle,
        ),
        actions: [
          IconButton(
            key: const ValueKey('finance-export-excel'),
            icon: const Icon(Icons.table_view_outlined),
            tooltip: l10n.commonExportExcel,
            onPressed: _rows.isEmpty ? null : _exportExcel,
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: l10n.commonRetry,
            onPressed: _load,
          ),
        ],
      ),
      floatingActionButton: !_canAdd
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey('finance-add'),
              onPressed: _add,
              icon: const Icon(Icons.add),
              label: Text(
                _isExpense ? l10n.financeAddExpense : l10n.financeAddIncome,
              ),
            ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
          children: [
            ReportFilterBar(
              value: _filter,
              onChanged: _applyFilter,
              showEmployeeFilter: false,
              showHourFilter: false,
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
                  child: Center(child: Text(l10n.financeNoEntries)),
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
                onPressed: _load, child: Text(context.l10n.commonRetry)),
          ],
        ),
      );

  /// The total counts approved entries only — the ones the reports count.
  Widget _totalCard() {
    final l10n = context.l10n;
    final cur = watchCurrency(ref);
    final approved = _rows.where((r) => r.isApproved).toList();
    final total = approved.fold<double>(0, (sum, r) => sum + r.amount);
    final cashTotal = approved
        .where((r) => r.paymentMethod.toUpperCase() == 'CASH')
        .fold<double>(0, (sum, r) => sum + r.amount);
    final nonCashTotal = total - cashTotal;
    final color = _isExpense ? PosTheme.errorRed : PosTheme.successGreen;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
      ),
      child: Row(
        children: [
          Icon(
            _isExpense ? Icons.receipt_long_outlined : Icons.savings_outlined,
            color: color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.financeTotal,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  l10n.financeCount(_rows.length),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (approved.isNotEmpty)
                  Text(
                    '${l10n.dailyReportCash}: ${formatAmount(cashTotal, cur)}  ·  ${l10n.dailyReportNonCash}: ${formatAmount(nonCashTotal, cur)}',
                    key: const ValueKey('finance-cash-bank-split'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
          Text(
            formatAmount(total, cur),
            key: const ValueKey('finance-total'),
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _rowCard(FinanceEntry r) {
    final l10n = context.l10n;
    final cur = watchCurrency(ref);
    final khmer = Localizations.localeOf(context).languageCode == 'km';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: PosTheme.borderColorOf(context)),
      ),
      child: ListTile(
        isThreeLine: true,
        onTap: _canEdit ? () => _edit(r) : null,
        title: Text(
          r.description,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          [
            r.categoryName(khmer: khmer),
            r.date,
            r.paymentMethod.replaceAll('_', ' '),
            if (r.companyWide) l10n.financeCompanyWideOption else if (r.storeName.isNotEmpty) r.storeName,
            if (r.payerName.isNotEmpty) r.payerName,
            if (r.reference.isNotEmpty) r.reference,
            if (!r.isApproved) l10n.financeStatusDraft,
          ].where((e) => e.isNotEmpty).join('  ·  '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatAmount(r.amount, cur),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            ),
            if (_canEdit || _canDelete)
              PopupMenuButton<String>(
                key: ValueKey('finance-row-menu-${r.id}'),
                onSelected: (a) => a == 'edit' ? _edit(r) : _delete(r),
                itemBuilder: (_) => [
                  if (_canEdit)
                    PopupMenuItem(value: 'edit', child: Text(l10n.commonEdit)),
                  if (_canDelete)
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        l10n.commonDelete,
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
