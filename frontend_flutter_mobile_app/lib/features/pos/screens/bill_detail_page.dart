import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/dining_session_models.dart';
import '../services/print_actions.dart';
import '../services/sale_service.dart';
import 'package:frontend_flutter_mobile_app/core/utils/quantity_format.dart';

/// One settled bill (Receipts → Bill) or combined multi-table bill
/// (Receipts → CBill): every ticket it covered with its items, the totals, and
/// a Print button.
///
/// Keeps its own copy of the bill in local state (never `receiptProvider`'s
/// shared one), so opening a bill can't change what the Receipts tab shows.
class BillDetailPage extends ConsumerStatefulWidget {
  const BillDetailPage({
    super.key,
    required this.billNumber,
    this.combined = false,
  });

  final String billNumber;

  /// True for a combined bill number — fetched from the combined-bill endpoint,
  /// which keeps each table's items in its own section.
  final bool combined;

  @override
  ConsumerState<BillDetailPage> createState() => _BillDetailPageState();
}

class _BillDetailPageState extends ConsumerState<BillDetailPage> {
  BillDetailResponse? _bill;
  bool _loading = true;
  bool _printing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final service = ref.read(saleServiceProvider);
      final bill = widget.combined
          ? await service.getCombinedBillByNumber(widget.billNumber)
          : await service.getBillByNumber(widget.billNumber);
      if (!mounted) return;
      setState(() {
        _bill = bill;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _print() async {
    final bill = _bill;
    if (bill == null || _printing) return;
    setState(() => _printing = true);
    final result = await ref
        .read(printActionsProvider)
        .printBillDetail(context, bill);
    if (!mounted) return;
    setState(() => _printing = false);
    showPrintResult(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final bill = _bill;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.billNumber),
        actions: [
          if (bill != null)
            IconButton(
              tooltip: l10n.receiptPrint,
              onPressed: _printing ? null : _print,
              icon: _printing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.print_outlined),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : bill == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error ?? '', textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                      label: Text(l10n.commonRetry),
                    ),
                  ],
                ),
              ),
            )
          : _content(context, bill),
    );
  }

  Widget _content(BuildContext context, BillDetailResponse bill) {
    final l10n = context.l10n;
    final cur = bill.currency;
    final sections = bill.tableSections;

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        _Panel(
          children: [
            _row(
              context,
              l10n.receiptPaymentStatus,
              bill.isCredit
                  ? l10n.receiptsScreenStatusCredit
                  : l10n.receiptPaid,
            ),
            if (bill.tableNumber != null)
              _row(context, l10n.receiptTable, bill.tableNumber!),
            if (bill.customerName != null)
              _row(context, l10n.receiptCustomer, bill.customerName!),
            if (bill.paidAt != null || bill.creditedAt != null)
              _row(
                context,
                l10n.receiptDate,
                _dateTime(bill.paidAt ?? bill.creditedAt!),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (sections != null && sections.isNotEmpty)
          for (final section in sections) ...[
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Text(
                '${l10n.receiptTable} ${section.tableNumber ?? '#${section.sessionId}'}',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
            ),
            for (final t in section.tickets) _ticket(context, t, cur),
          ]
        else
          for (final t in bill.tickets) _ticket(context, t, cur),
        _Panel(
          children: [
            _row(
              context,
              l10n.receiptSubtotal,
              formatAmount(bill.subtotal, cur),
            ),
            if (bill.discountAmount > 0)
              _row(
                context,
                l10n.receiptDiscount,
                '-${formatAmount(bill.discountAmount, cur)}',
              ),
            if (bill.taxAmount > 0)
              _row(context, l10n.receiptTax, formatAmount(bill.taxAmount, cur)),
            const Divider(),
            _row(
              context,
              l10n.receiptTotal,
              formatAmount(bill.grandTotal, cur),
              bold: true,
            ),
            _row(context, l10n.receiptPaid, formatAmount(bill.paidAmount, cur)),
          ],
        ),
      ],
    );
  }

  Widget _ticket(BuildContext context, BillTicketSummary t, String? cur) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _Panel(
        children: [
          Row(
            children: [
              const Icon(Icons.receipt_long_outlined, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  t.saleNumber ?? '#${t.saleId ?? ''}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                formatAmount(t.grandTotal, cur),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const Divider(height: 16),
          for (final item in t.items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 34, child: Text('${_qty(item.quantity)}×')),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.productNameEn ?? ''),
                        if (item.modifierSummary != null &&
                            item.modifierSummary!.isNotEmpty)
                          Text(
                            item.modifierSummary!,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  Text(formatAmount(item.lineTotal, cur)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _qty(double q) => formatQuantity(q);

  static String _dateTime(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return iso;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  Widget _row(
    BuildContext context,
    String label,
    String value, {
    bool bold = false,
  }) {
    final style = TextStyle(
      fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
      fontSize: bold ? 18 : 14,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          const SizedBox(width: 12),
          Flexible(
            child: Text(value, style: style, textAlign: TextAlign.end),
          ),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: PosTheme.backgroundCardOf(context),
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        border: Border.all(color: PosTheme.borderColorOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}
