import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/format/currency.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/period_picker.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../reports/report_excel_export.dart';
import '../reports/report_widgets.dart';
import '../shell/nav_state.dart';
import 'finance_api.dart';

/// Expenses (FINANCE_EXPENSES_VIEW) and Other income (FINANCE_INCOME_VIEW), ported from the POS's Finance screens as one wide, paged table:
/// date, number, category, what it was (and who paid, for income), amount, payment method, store ("Company-wide" for a row of the whole
/// company), note and who entered it - over the period picked, with its total. Add / Edit open [FinanceFormScreen]; Delete asks first.
/// Each action shows with its own V197 right (_CREATE, _EDIT, _DELETE).
///
/// Store scope: the App Bar's store, every store on "All stores", a branch manager's own (finance_api.dart).
class FinanceListScreen extends ConsumerStatefulWidget {
  const FinanceListScreen({super.key, required this.kind});

  final FinanceKind kind;

  @override
  ConsumerState<FinanceListScreen> createState() => _FinanceListScreenState();
}

class _FinanceListScreenState extends ConsumerState<FinanceListScreen> {
  final TextEditingController _search = TextEditingController();
  DateSpan _span = PeriodPicker.presets()['month']!;
  int? _category;
  static const List<int> _pageSizes = [25, 50, 100];
  int _rowsPerPage = _pageSizes.first;

  FinanceKind get _kind => widget.kind;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _delete(final FinanceEntry e) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (c) => HeaderedAlertDialog(
        title: Text('Delete ${e.number ?? 'this ${_kind.noun.toLowerCase()}'}?'),
        content: Text('${formatAmount(e.amount, ref.read(currencyCodeProvider).valueOrNull)} on ${e.date} is removed from the reports.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Keep it')),
          FilledButton(key: const ValueKey('finance-delete-confirm'), onPressed: () => Navigator.of(c).pop(true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await deleteFinanceEntry(ref.read(authServiceProvider), _kind, e.id);
      messenger.showSnackBar(SnackBar(content: Text('${_kind.noun} deleted')));
    } catch (err) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorText(err))));
    }
    ref.invalidate(financeEntriesProvider((_kind, _span)));
  }

  @override
  Widget build(final BuildContext context) {
    final AdminUser? me = ref.watch(currentUserProvider);
    final AsyncValue<List<FinanceEntry>> rows = ref.watch(financeEntriesProvider((_kind, _span)));
    final List<FinanceCategory> categories = ref.watch(financeCategoriesProvider(_kind)).valueOrNull ?? const [];
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final bool canEdit = _kind.can(me, 'EDIT');
    final bool canDelete = _kind.can(me, 'DELETE');
    final String k = _kind.name;
    final filters = <Widget>[
      PeriodPicker(span: _span, onChanged: (s) => setState(() => _span = s)),
      SizedBox(
        width: 220,
        child: DropdownButtonFormField<int>(
          key: ValueKey('finance-category-${categories.length}'),
          initialValue: categories.any((c) => c.id == _category) ? _category : -1,
          isExpanded: true,
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), prefixIcon: Icon(Icons.filter_list, size: 18)),
          items: [
            const DropdownMenuItem(value: -1, child: Text('Every category')),
            for (final c in categories) DropdownMenuItem(value: c.id, child: Text(c.nameEn)),
          ],
          onChanged: (v) => setState(() => _category = (v == null || v < 0) ? null : v),
        ),
      ),
      SizedBox(
        width: 240,
        child: TextField(
          key: const ValueKey('finance-search'),
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(isDense: true, border: const OutlineInputBorder(), prefixIcon: const Icon(Icons.search),
              hintText: _kind == FinanceKind.income ? 'Payer, description or note...' : 'Description or note...'),
        ),
      ),
    ];
    final String needle = _search.text.trim().toLowerCase();
    final List<FinanceEntry>? visibleForExport = rows.valueOrNull == null
        ? null
        : [
            for (final e in rows.valueOrNull!)
              if ((_category == null || e.categoryId == _category) &&
                  (needle.isEmpty || [e.description, e.payerName, e.note, e.number].any((v) => (v ?? '').toLowerCase().contains(needle))))
                e,
          ];
    final String scope = reportScopeLabel(ref);
    final actions = [
      ExcelExportButton(
        enabled: visibleForExport != null && visibleForExport.isNotEmpty,
        onExport: () => saveAdminWorkbook(
          context,
          ref,
          '${_kind.route}_${AdminReportExcelBuilder.spanFileToken(_span)}.xlsx',
          AdminReportExcelBuilder.financeEntries(
            kind: _kind,
            rows: visibleForExport!,
            span: _span,
            scopeLabel: scope,
            currency: currency,
          ),
        ),
      ),
      if (_kind.can(me, 'CREATE'))
        FilledButton.icon(
          key: const ValueKey('finance-add'),
          onPressed: () => openForm(ref, _kind.formRoute, FinanceFormTarget(_kind)),
          icon: const Icon(Icons.add),
          label: Text('Add ${_kind.noun.toLowerCase()}'),
        ),
      IconButton(key: const ValueKey('finance-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(financeEntriesProvider((_kind, _span))), icon: const Icon(Icons.refresh)),
    ];
    return rows.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        actions: actions,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the ${_kind.title.toLowerCase()}', body: apiErrorText(e),
            onRetry: () => ref.invalidate(financeEntriesProvider((_kind, _span)))),
      ),
      data: (all) {
        final String needle = _search.text.trim().toLowerCase();
        final visible = [
          for (final e in all)
            if ((_category == null || e.categoryId == _category) &&
                (needle.isEmpty || [e.description, e.payerName, e.note, e.number].any((v) => (v ?? '').toLowerCase().contains(needle))))
              e,
        ];
        final double total = visible.fold(0, (s, e) => s + e.amount);
        if (visible.isEmpty) {
          return DataView(filters: filters, actions: actions,
              child: DataViewMessage(key: ValueKey('finance-empty-$k'), icon: Icons.receipt_long_outlined, title: all.isEmpty ? 'Nothing in this period' : 'No row matches'));
        }
        return DataView(
          filters: filters,
          actions: actions,
          child: PaginatedDataTable(
            key: ValueKey('finance-table-$k'),
            header: Text('${visible.length} of ${all.length} · total ${formatAmount(total, currency)}', key: const ValueKey('finance-total')),
            rowsPerPage: visible.length <= _pageSizes.first ? visible.length : _rowsPerPage,
            availableRowsPerPage: _pageSizes,
            onRowsPerPageChanged: visible.length <= _pageSizes.first ? null : (n) => setState(() => _rowsPerPage = n ?? _rowsPerPage),
            showFirstLastButtons: true,
            // the row's actions come first: the table is wide, and Edit / Delete must not hide past the right edge
            columns: [
              const DataColumn(label: Text('#'), numeric: true),
              if (canEdit || canDelete) const DataColumn(label: Text('')),
              const DataColumn(label: Text('Date')),
              const DataColumn(label: Text('Number')),
              const DataColumn(label: Text('Category')),
              DataColumn(label: Text(_kind == FinanceKind.income ? 'Payer · description' : 'Description')),
              const DataColumn(label: Text('Amount'), numeric: true),
              const DataColumn(label: Text('Method')),
              const DataColumn(label: Text('Store')),
              const DataColumn(label: Text('Note')),
              const DataColumn(label: Text('By')),
            ],
            source: _Source(
              rows: visible,
              currency: currency,
              canEdit: canEdit,
              canDelete: canDelete,
              onEdit: (e) => openForm(ref, _kind.formRoute, FinanceFormTarget(_kind, e)),
              onDelete: _delete,
            ),
          ),
        );
      },
    );
  }
}

Color? _hex(final String? c) {
  if (c == null || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(c)) return null;
  return Color(int.parse('ff${c.substring(1)}', radix: 16));
}

class _Source extends DataTableSource {
  _Source({required this.rows, required this.currency, required this.canEdit, required this.canDelete, required this.onEdit, required this.onDelete});

  final List<FinanceEntry> rows;
  final String currency;
  final bool canEdit;
  final bool canDelete;
  final void Function(FinanceEntry) onEdit;
  final void Function(FinanceEntry) onDelete;

  @override
  DataRow? getRow(final int index) {
    if (index >= rows.length) return null;
    final FinanceEntry e = rows[index];
    final String what = [if (e.payerName != null && e.payerName!.isNotEmpty) e.payerName!, e.description].where((s) => s.isNotEmpty).join(' · ');
    return DataRow.byIndex(index: index, cells: [
      DataCell(Text('${index + 1}')),
      if (canEdit || canDelete)
        DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
          if (canEdit) IconButton(key: ValueKey('finance-edit-${e.id}'), tooltip: 'Edit', icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => onEdit(e)),
          if (canDelete) IconButton(key: ValueKey('finance-delete-${e.id}'), tooltip: 'Delete', icon: const Icon(Icons.delete_outline, size: 20), onPressed: () => onDelete(e)),
        ])),
      DataCell(Text(e.date)),
      DataCell(Text(e.number ?? '#${e.id}', style: const TextStyle(fontWeight: FontWeight.w600))),
      DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.circle, size: 10, color: _hex(e.categoryColor) ?? Colors.grey),
        const SizedBox(width: 6),
        Text(e.categoryName ?? '—'),
      ])),
      DataCell(Text(what)),
      DataCell(Text(formatAmount(e.amount, currency), key: ValueKey('finance-amount-${e.id}'))),
      DataCell(Text(e.paymentMethod.replaceAll('_', ' '))),
      DataCell(Text(e.companyWide ? 'Company-wide' : (e.storeName ?? '—'))),
      DataCell(Text(e.note ?? '')),
      DataCell(Text(e.createdBy ?? '')),
    ]);
  }

  @override
  bool get isRowCountApproximate => false;

  @override
  int get rowCount => rows.length;

  @override
  int get selectedRowCount => 0;
}
