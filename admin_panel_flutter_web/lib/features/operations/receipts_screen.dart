import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/format/currency.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/period_picker.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../reports/report_widgets.dart' show reportScopeLabel;
import 'operations_api.dart';

String _when(final DateTime? t) => t == null
    ? '—'
    : '${isoDate(t)} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Receipts (`POS_RECEIPTS_VIEW` / `_VIEW_ALL`), ported from the POS for the Back Office:
/// filter by date span, status, and search text; open any receipt to view items, payments, email PDF, or issue a partial/full refund.
class ReceiptsScreen extends ConsumerStatefulWidget {
  const ReceiptsScreen({super.key});

  @override
  ConsumerState<ReceiptsScreen> createState() => _ReceiptsScreenState();
}

class _ReceiptsScreenState extends ConsumerState<ReceiptsScreen> {
  DateSpan _span = PeriodPicker.presets()['week']!;
  String? _status;
  final TextEditingController _search = TextEditingController();
  static const List<int> _pageSizes = [25, 50, 100];
  int _rowsPerPage = _pageSizes.first;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  ReceiptsQuery get _query => (span: _span, status: _status, query: _search.text.trim());

  @override
  Widget build(final BuildContext context) {
    final AdminUser? me = ref.watch(currentUserProvider);
    final bool canRefund = me?.canAny(const ['POS_RECEIPTS_REFUND', 'POS_REFUND']) ?? false;
    final ReceiptsQuery q = _query;
    final AsyncValue<List<ReceiptSummaryRow>> receipts = ref.watch(receiptsListProvider(q));
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';

    final filters = <Widget>[
      PeriodPicker(span: _span, onChanged: (s) => setState(() => _span = s)),
      SizedBox(
        width: 200,
        child: DropdownButtonFormField<String>(
          key: const ValueKey('receipts-status'),
          initialValue: _status ?? '',
          isExpanded: true,
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), prefixIcon: Icon(Icons.filter_list, size: 18)),
          items: const [
            DropdownMenuItem(value: '', child: Text('Every status')),
            DropdownMenuItem(value: 'PAID', child: Text('Paid')),
            DropdownMenuItem(value: 'PARTIALLY_REFUNDED', child: Text('Partially refunded')),
            DropdownMenuItem(value: 'REFUNDED', child: Text('Refunded')),
            DropdownMenuItem(value: 'VOIDED', child: Text('Voided')),
            DropdownMenuItem(value: 'CREDIT', child: Text('Credit')),
          ],
          onChanged: (v) => setState(() => _status = (v == null || v.isEmpty) ? null : v),
        ),
      ),
      SizedBox(
        width: 240,
        child: TextField(
          key: const ValueKey('receipts-search'),
          controller: _search,
          onSubmitted: (_) => setState(() {}),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            isDense: true,
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.search),
            hintText: 'Invoice or customer...',
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: () {
                      _search.clear();
                      setState(() {});
                    },
                  ),
          ),
        ),
      ),
      Chip(key: const ValueKey('receipts-scope'), avatar: const Icon(Icons.store_outlined, size: 18), label: Text(reportScopeLabel(ref))),
    ];
    final actions = <Widget>[
      IconButton(
        key: const ValueKey('receipts-refresh'),
        tooltip: 'Refresh',
        onPressed: () => ref.invalidate(receiptsListProvider(q)),
        icon: const Icon(Icons.refresh),
      ),
    ];

    Future<void> openDetail(final ReceiptSummaryRow row) async {
      final bool? changed = await showDialog<bool>(
        context: context,
        builder: (_) => _ReceiptDetailDialog(
          row: row,
          currency: row.currency ?? currency,
          canRefund: canRefund,
          defaultManagerEmail: me?.email ?? '',
        ),
      );
      if (changed == true) {
        ref.invalidate(receiptsListProvider(q));
      }
    }

    return receipts.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        actions: actions,
        child: DataViewMessage(
          icon: Icons.cloud_off_outlined,
          title: 'Could not load receipts',
          body: apiErrorText(e),
          onRetry: () => ref.invalidate(receiptsListProvider(q)),
        ),
      ),
      data: (rows) {
        if (rows.isEmpty) {
          return DataView(
            filters: filters,
            actions: actions,
            refreshing: receipts.isRefreshing,
            child: const DataViewMessage(key: ValueKey('receipts-empty'), icon: Icons.receipt_long_outlined, title: 'No receipts in this period'),
          );
        }
        return DataView(
          filters: filters,
          actions: actions,
          refreshing: receipts.isRefreshing,
          child: PaginatedDataTable(
            key: const ValueKey('receipts-table'),
            header: Text('${rows.length} receipts', key: const ValueKey('receipts-count')),
            rowsPerPage: rows.length <= _pageSizes.first ? rows.length : _rowsPerPage,
            availableRowsPerPage: _pageSizes,
            onRowsPerPageChanged: rows.length <= _pageSizes.first ? null : (n) => setState(() => _rowsPerPage = n ?? _rowsPerPage),
            showFirstLastButtons: true,
            columns: const [
              DataColumn(label: Text('#'), numeric: true),
              DataColumn(label: Text('')),
              DataColumn(label: Text('Invoice')),
              DataColumn(label: Text('Date')),
              DataColumn(label: Text('Customer')),
              DataColumn(label: Text('Cashier')),
              DataColumn(label: Text('Mode')),
              DataColumn(label: Text('Status')),
              DataColumn(label: Text('Total'), numeric: true),
            ],
            source: _ReceiptSource(rows, currency, Theme.of(context).colorScheme, openDetail),
          ),
        );
      },
    );
  }
}

class _ReceiptSource extends DataTableSource {
  _ReceiptSource(this.rows, this.fallbackCurrency, this.scheme, this.onOpen);

  final List<ReceiptSummaryRow> rows;
  final String fallbackCurrency;
  final ColorScheme scheme;
  final ValueChanged<ReceiptSummaryRow> onOpen;

  @override
  DataRow? getRow(final int index) {
    if (index >= rows.length) return null;
    final ReceiptSummaryRow r = rows[index];
    final String cur = r.currency ?? fallbackCurrency;
    return DataRow.byIndex(index: index, cells: [
      DataCell(Text('${index + 1}', style: TextStyle(color: scheme.onSurfaceVariant))),
      DataCell(TextButton(key: ValueKey('receipt-view-${r.id}'), onPressed: () => onOpen(r), child: const Text('View'))),
      DataCell(Text(r.invoiceNumber ?? '#${r.id}', style: const TextStyle(fontWeight: FontWeight.w600)), onTap: () => onOpen(r)),
      DataCell(Text(_when(r.createdAt), style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]))),
      DataCell(Text(r.customerName ?? 'Walk-in')),
      DataCell(Text(r.cashierName ?? '—')),
      DataCell(Text((r.orderMode ?? '—').replaceAll('_', ' '))),
      DataCell(_statusChip(r.status)),
      DataCell(Text(formatAmount(r.grandTotal, cur), style: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()]))),
    ]);
  }

  Widget _statusChip(final String status) {
    final (String label, Color? bg, Color? fg) = switch (status) {
      'PAID' => ('Paid', scheme.primaryContainer, scheme.onPrimaryContainer),
      'PARTIALLY_REFUNDED' => ('Part. refunded', Colors.amber.shade100, Colors.amber.shade900),
      'REFUNDED' => ('Refunded', scheme.errorContainer, scheme.onErrorContainer),
      'VOIDED' => ('Voided', scheme.surfaceContainerHighest, scheme.onSurfaceVariant),
      'CREDIT' => ('Credit', Colors.blue.shade100, Colors.blue.shade900),
      _ => (status.replaceAll('_', ' '), null, null),
    };
    return Chip(visualDensity: VisualDensity.compact, backgroundColor: bg, label: Text(label, style: TextStyle(fontSize: 12, color: fg)));
  }

  @override
  bool get isRowCountApproximate => false;

  @override
  int get rowCount => rows.length;

  @override
  int get selectedRowCount => 0;
}

class _ReceiptDetailDialog extends ConsumerStatefulWidget {
  const _ReceiptDetailDialog({
    required this.row,
    required this.currency,
    required this.canRefund,
    required this.defaultManagerEmail,
  });

  final ReceiptSummaryRow row;
  final String currency;
  final bool canRefund;
  final String defaultManagerEmail;

  @override
  ConsumerState<_ReceiptDetailDialog> createState() => _ReceiptDetailDialogState();
}

class _ReceiptDetailDialogState extends ConsumerState<_ReceiptDetailDialog> {
  Future<void> _sendEmail() async {
    final messenger = ScaffoldMessenger.of(context);
    final String? email = await showDialog<String>(
      context: context,
      builder: (_) => const _EmailReceiptDialog(),
    );
    if (email == null || email.isEmpty || !mounted) return;
    try {
      await emailReceipt(ref.read(authServiceProvider), widget.row.id, email);
      messenger.showSnackBar(SnackBar(content: Text('Receipt sent to $email')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
    }
  }

  Future<void> _openRefund(final ReceiptDetail detail) async {
    final messenger = ScaffoldMessenger.of(context);
    final bool? refunded = await showDialog<bool>(
      context: context,
      builder: (_) => _RefundDialog(
        saleId: widget.row.id,
        maxAmount: detail.remainingRefundable,
        currency: detail.currency ?? widget.currency,
        defaultManagerEmail: widget.defaultManagerEmail,
      ),
    );
    if (refunded == true && mounted) {
      messenger.showSnackBar(const SnackBar(content: Text('Refund processed')));
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<ReceiptDetail> detailAsync = ref.watch(receiptDetailProvider(widget.row.id));
    final bool refundable = widget.canRefund && (widget.row.status == 'PAID' || widget.row.status == 'PARTIALLY_REFUNDED');
    final Size screen = MediaQuery.sizeOf(context);
    return HeaderedAlertDialog(
      key: const ValueKey('receipt-detail-dialog'),
      title: Text('Receipt · ${widget.row.invoiceNumber ?? '#${widget.row.id}'}'),
      content: SizedBox(
        width: (screen.width - 64).clamp(320, 620),
        height: (screen.height * 0.68).clamp(320, 560),
        child: detailAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load receipt', body: apiErrorText(e)),
          data: (d) {
            final String cur = d.currency ?? widget.currency;
            return SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(d.storeName ?? d.businessName ?? 'Receipt', style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${_when(d.createdAt)} · Cashier: ${d.cashierName ?? '—'} · Customer: ${d.customerName ?? 'Walk-in'}'),
                ),
                const Divider(),
                for (final l in d.lines)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${l.qty == l.qty.roundToDouble() ? l.qty.toInt() : l.qty} × ${l.name}'),
                          if (l.modifierSummary != null && l.modifierSummary!.isNotEmpty)
                            Text(l.modifierSummary!, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                        ]),
                      ),
                      Text(formatAmount(l.lineTotal, cur), style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
                    ]),
                  ),
                const Divider(),
                _row('Subtotal', formatAmount(d.subtotal, cur)),
                if (d.discountAmount > 0) _row('Discount', '-${formatAmount(d.discountAmount, cur)}'),
                if (d.taxAmount > 0) _row('Tax', formatAmount(d.taxAmount, cur)),
                _row('Total', formatAmount(d.grandTotal, cur), bold: true),
                if (d.payments.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('Payments', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 4),
                  for (final p in d.payments) _row(p.method.replaceAll('_', ' '), formatAmount(p.amount, cur)),
                ],
              ]),
            );
          },
        ),
      ),
      actions: [
        OutlinedButton.icon(key: const ValueKey('receipt-email-btn'), onPressed: _sendEmail, icon: const Icon(Icons.email_outlined, size: 18), label: const Text('Email')),
        if (refundable && detailAsync.hasValue)
          FilledButton.icon(
            key: const ValueKey('receipt-refund-btn'),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => _openRefund(detailAsync.value!),
            icon: const Icon(Icons.undo, size: 18),
            label: const Text('Refund'),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Close')),
      ],
    );
  }

  Widget _row(final String label, final String value, {final bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(fontWeight: bold ? FontWeight.w700 : null))),
          Text(value, style: TextStyle(fontWeight: bold ? FontWeight.w700 : null, fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
      );
}

class _RefundDialog extends ConsumerStatefulWidget {
  const _RefundDialog({required this.saleId, required this.maxAmount, required this.currency, required this.defaultManagerEmail});

  final int saleId;
  final double maxAmount;
  final String currency;
  final String defaultManagerEmail;

  @override
  ConsumerState<_RefundDialog> createState() => _RefundDialogState();
}

class _RefundDialogState extends ConsumerState<_RefundDialog> {
  late final TextEditingController _amount = TextEditingController(text: widget.maxAmount.toStringAsFixed(2));
  final TextEditingController _reason = TextEditingController();
  late final TextEditingController _email = TextEditingController(text: widget.defaultManagerEmail);
  final TextEditingController _password = TextEditingController();
  final String _idempotencyKey = TerminalIdStore.uuidV4();
  String _method = 'CASH';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final double? amt = double.tryParse(_amount.text.trim());
    if (amt == null || amt <= 0 || amt > widget.maxAmount + 0.001) {
      return setState(() => _error = 'Enter an amount between 0.01 and ${widget.maxAmount.toStringAsFixed(2)}.');
    }
    if (_reason.text.trim().isEmpty) return setState(() => _error = 'Reason is required.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await refundReceipt(
        ref.read(authServiceProvider),
        widget.saleId,
        amount: amt,
        method: _method,
        reason: _reason.text,
        managerEmail: _email.text,
        managerPassword: _password.text,
        idempotencyKey: _idempotencyKey,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = apiErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(final BuildContext context) => HeaderedAlertDialog(
        key: const ValueKey('receipt-refund-dialog'),
        closeEnabled: !_busy,
        title: const Text('Refund receipt'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(
                key: const ValueKey('refund-amount'),
                controller: _amount,
                enabled: !_busy,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'Refund amount (${widget.currency}) *', helperText: 'Max: ${formatAmount(widget.maxAmount, widget.currency)}'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const ValueKey('refund-method'),
                initialValue: _method,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Refund method *'),
                items: const [
                  DropdownMenuItem(value: 'CASH', child: Text('Cash')),
                  DropdownMenuItem(value: 'CARD', child: Text('Card')),
                  DropdownMenuItem(value: 'KHQR', child: Text('KHQR')),
                  DropdownMenuItem(value: 'ABA', child: Text('ABA')),
                  DropdownMenuItem(value: 'BANK_TRANSFER', child: Text('Bank transfer')),
                ],
                onChanged: _busy ? null : (v) => setState(() => _method = v ?? _method),
              ),
              const SizedBox(height: 12),
              TextField(key: const ValueKey('refund-reason'), controller: _reason, enabled: !_busy, maxLines: 2, decoration: const InputDecoration(labelText: 'Reason *')),
              const SizedBox(height: 12),
              TextField(key: const ValueKey('refund-manager-email'), controller: _email, enabled: !_busy, decoration: const InputDecoration(labelText: 'Manager email (if approval required)')),
              const SizedBox(height: 12),
              TextField(key: const ValueKey('refund-manager-password'), controller: _password, enabled: !_busy, obscureText: true, decoration: const InputDecoration(labelText: 'Manager password (if approval required)')),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, key: const ValueKey('refund-error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('refund-submit'),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: _busy ? null : _submit,
            child: Text(_busy ? 'Processing...' : 'Confirm refund'),
          ),
        ],
      );
}

class _EmailReceiptDialog extends StatefulWidget {
  const _EmailReceiptDialog();

  @override
  State<_EmailReceiptDialog> createState() => _EmailReceiptDialogState();
}

class _EmailReceiptDialogState extends State<_EmailReceiptDialog> {
  final TextEditingController _ctl = TextEditingController();

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) => HeaderedAlertDialog(
        key: const ValueKey('receipt-email-dialog'),
        title: const Text('Email receipt'),
        content: SizedBox(
          width: 380,
          child: TextField(
            key: const ValueKey('receipt-email-input'),
            controller: _ctl,
            autofocus: true,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Recipient email *', hintText: 'customer@example.com'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('receipt-email-send'),
            onPressed: () => Navigator.of(context).pop(_ctl.text.trim()),
            child: const Text('Send'),
          ),
        ],
      );
}
