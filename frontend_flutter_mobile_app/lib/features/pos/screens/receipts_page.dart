import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../providers/receipt_provider.dart';
import '../services/sale_service.dart';
import '../utils/receipt_status.dart';
import 'bill_detail_page.dart';
import 'receipt_detail_page.dart';

/// Phone Receipts tab: this shift's sales with search and status filters;
/// tap one to open [ReceiptDetailPage].
///
/// Not ported yet: the Bill and Combined-bill view modes, Print All, and the
/// pick-a-date filter. Only the Ticket view (one row per sale) exists.
class ReceiptsPage extends ConsumerStatefulWidget {
  const ReceiptsPage({super.key});

  @override
  ConsumerState<ReceiptsPage> createState() => _ReceiptsPageState();
}

class _ReceiptsPageState extends ConsumerState<ReceiptsPage> {
  static const _statusFilters = <String?>[
    null,
    'PAID',
    'CREDIT',
    'VOID',
    'REFUNDED',
  ];

  final _scroll = ScrollController();
  final _searchCtl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    Future.microtask(
      () =>
          ref.read(receiptProvider.notifier).loadActiveShiftSales(paged: true),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    _searchCtl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final state = ref.read(receiptProvider);
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 200 &&
        state.hasMore &&
        !state.isLoadingMore) {
      ref.read(receiptProvider.notifier).loadMoreActiveShiftSales();
    }
  }

  Future<void> _refresh() =>
      ref.read(receiptProvider.notifier).loadActiveShiftSales(paged: true);

  String _filterLabel(String? status) {
    final l10n = context.l10n;
    switch (status) {
      case 'PAID':
        return l10n.receiptPaid;
      case 'CREDIT':
        return l10n.receiptsScreenStatusCredit;
      case 'VOID':
        return l10n.receiptsScreenStatusVoid;
      case 'REFUNDED':
        return l10n.receiptsScreenStatusRefunded;
      default:
        return l10n.commonAll;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(receiptProvider);
    final sales = state.filteredSales;
    // One list in every mode: tickets, or the bills / combined bills built
    // from the same loaded sales.
    final bills = state.bills;
    final combined = state.combinedBills;
    final rowCount = switch (state.viewMode) {
      ReceiptViewMode.ticket => sales.length,
      ReceiptViewMode.bill => bills.length,
      ReceiptViewMode.combinedBill => combined.length,
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.navReceipts),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(152),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ReceiptViewMode>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    segments: [
                      ButtonSegment(
                        value: ReceiptViewMode.ticket,
                        label: Text(l10n.receiptsScreenViewModeTicket),
                      ),
                      ButtonSegment(
                        value: ReceiptViewMode.bill,
                        label: Text(l10n.receiptsScreenViewModeBill),
                      ),
                      ButtonSegment(
                        value: ReceiptViewMode.combinedBill,
                        label: Text(l10n.receiptsScreenViewModeCombinedBill),
                      ),
                    ],
                    selected: {state.viewMode},
                    onSelectionChanged: (v) =>
                        ref.read(receiptProvider.notifier).setViewMode(v.first),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: TextField(
                  controller: _searchCtl,
                  onChanged: (q) =>
                      ref.read(receiptProvider.notifier).setSearchQuery(q),
                  decoration: InputDecoration(
                    hintText: l10n.commonSearch,
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        PosTheme.radiusMedium,
                      ),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final s in _statusFilters)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(_filterLabel(s)),
                          selected: state.statusFilter == s,
                          onSelected: (_) {
                            final notifier = ref.read(receiptProvider.notifier);
                            notifier.setStatusFilter(s);
                            if (s == 'CREDIT' || s == 'VOID' || s == 'REFUNDED') {
                              notifier.loadAllSales(status: backendStatusQueryFor(s));
                            } else {
                              notifier.loadActiveShiftSales(paged: true);
                            }
                          },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
      body: state.loading && state.sales.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _refresh,
              child: rowCount == 0
                  ? ListView(
                      children: [
                        const SizedBox(height: 120),
                        Center(
                          child: Text(
                            state.error ?? l10n.receiptsScreenEmptyTitle,
                          ),
                        ),
                        if (state.error == null)
                          Center(
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Text(l10n.receiptsScreenEmptySubtitle),
                            ),
                          ),
                      ],
                    )
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.all(12),
                      itemCount: rowCount + (state.isLoadingMore ? 1 : 0),
                      itemBuilder: (_, i) {
                        if (i >= rowCount) {
                          return const Padding(
                            padding: EdgeInsets.all(16),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        switch (state.viewMode) {
                          case ReceiptViewMode.ticket:
                            return SaleCard(sale: sales[i]);
                          case ReceiptViewMode.bill:
                            return _BillCard(bill: bills[i]);
                          case ReceiptViewMode.combinedBill:
                            return _BillCard(combined: combined[i]);
                        }
                      },
                    ),
            ),
    );
  }
}

class SaleCard extends StatelessWidget {
  const SaleCard({required this.sale});

  final SaleResponse sale;

  @override
  Widget build(BuildContext context) {
    final color = receiptStatusColor(
      sale.status,
      creditStatus: sale.creditStatus,
    );
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ReceiptDetailPage(saleId: sale.id),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.12),
                child: Icon(receiptStatusIcon(sale.status), color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sale.invoiceNumber ??
                          context.l10n.receiptsScreenSaleFallback(
                            sale.id.toString(),
                          ),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      [
                        if (sale.customerName != null) sale.customerName!,
                        if (sale.tableNumber != null) sale.tableNumber!,
                        if (sale.createdAt != null)
                          receiptRelativeDate(context, sale.createdAt!),
                      ].join(' · '),
                      style: Theme.of(context).textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatAmount(sale.grandTotal, sale.currency),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  Text(
                    receiptStatusLabel(
                      context,
                      sale.status,
                      creditStatus: sale.creditStatus,
                    ),
                    style: TextStyle(
                      fontSize: 11,
                      color: color,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One row of the Bill view ([bill]) or CBill view ([combined]): the bill
/// number, how many tickets/tables it covered, its total and status. Tap to
/// open [BillDetailPage].
class _BillCard extends StatelessWidget {
  const _BillCard({this.bill, this.combined})
    : assert(bill != null || combined != null);

  final BillSummary? bill;
  final CombinedBillSummary? combined;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final number = bill?.billNumber ?? combined!.combinedBillNumber;
    final total = bill?.grandTotal ?? combined!.grandTotal;
    final currency = bill?.currency ?? combined!.currency;
    final status = bill?.status ?? combined!.status ?? 'PAID';
    final createdAt = bill?.latestCreatedAt ?? combined!.latestCreatedAt;
    final color = receiptStatusColor(status);
    final tickets = bill?.ticketCount ?? combined!.ticketCount;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                BillDetailPage(billNumber: number, combined: combined != null),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.12),
                child: Icon(
                  combined != null
                      ? Icons.table_restaurant_outlined
                      : Icons.receipt_long,
                  color: color,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      number,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      [
                        if (bill?.tableNumber != null)
                          '${l10n.receiptTable} ${bill!.tableNumber}',
                        if (combined != null)
                          '${combined!.tableCount} ${l10n.receiptTable}',
                        '$tickets ${l10n.receiptTicketNumber}',
                        if (createdAt != null)
                          receiptRelativeDate(context, createdAt),
                      ].join(' · '),
                      style: Theme.of(context).textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatAmount(total, currency),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  Text(
                    receiptStatusLabel(context, status),
                    style: TextStyle(
                      fontSize: 11,
                      color: color,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
