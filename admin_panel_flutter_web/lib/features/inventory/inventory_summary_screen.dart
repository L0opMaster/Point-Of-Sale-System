import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/currency.dart';
import '../../core/widgets/data_view.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'inventory_insights_api.dart';
import 'inventory_scope.dart';
import 'movements_table.dart' show movementTypeLabel, signedQty;
import '../../core/widgets/period_picker.dart';

/// Inventory Summary (INV_SUMMARY_VIEW), ported from the POS's `InventorySummaryScreen` for the desktop: for the period picked, a row of
/// figures (purchase orders, goods receipts, ordered and received value, stock in / out / net) over two wide tables side by side - the
/// purchases per day and the net stock change per movement type.
///
/// Store scope (inventory_scope.dart): the App Bar's store, every store together on "All stores", a branch manager's own - the reports'
/// store scope on the server decides again.
class InventorySummaryScreen extends ConsumerStatefulWidget {
  const InventorySummaryScreen({super.key});

  @override
  ConsumerState<InventorySummaryScreen> createState() => _InventorySummaryScreenState();
}

class _InventorySummaryScreenState extends ConsumerState<InventorySummaryScreen> {
  DateSpan _span = DateSpan.today();
  bool _includeDaily = false;

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<InventorySummary> summary = ref.watch(inventorySummaryProvider(_span));
    final AsyncValue<List<DailyPurchase>> daily =
        _includeDaily ? ref.watch(dailyPurchasesProvider(_span)) : const AsyncValue.data([]);
    final InventoryReadScope scope = ref.watch(inventoryReadScopeProvider);
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final filters = <Widget>[
      PeriodPicker(span: _span, onChanged: (s) => setState(() => _span = s)),
      FilterChip(
        key: const ValueKey('summary-mode-supplier'),
        label: const Text('Supplier'),
        selected: !_includeDaily,
        onSelected: (_) => setState(() => _includeDaily = false),
      ),
      FilterChip(
        key: const ValueKey('summary-mode-supplier-daily'),
        label: const Text('Supplier + Daily'),
        selected: _includeDaily,
        onSelected: (_) => setState(() => _includeDaily = true),
      ),
      Text(scope.allStores ? 'Every store' : (scope.storeId == null ? 'Your store' : 'The selected store'), key: const ValueKey('summary-scope')),
    ];
    final actions = [
      IconButton(
        key: const ValueKey('summary-refresh'),
        tooltip: 'Refresh',
        onPressed: () {
          ref.invalidate(inventorySummaryProvider(_span));
          if (_includeDaily) ref.invalidate(dailyPurchasesProvider(_span));
        },
        icon: const Icon(Icons.refresh),
      ),
    ];
    return summary.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        actions: actions,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the summary', body: apiErrorText(e), onRetry: () => ref.invalidate(inventorySummaryProvider(_span))),
      ),
      data: (s) {
        final double dailyTotal =
            _includeDaily ? (daily.valueOrNull ?? const []).fold(0.0, (acc, d) => acc + d.total) : 0.0;
        return DataView(
        filters: filters,
        actions: actions,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _Figure('summary-orders', 'Purchase orders', '${s.totals.orders}', Icons.shopping_cart_outlined),
                _Figure('summary-receipts', 'Goods receipts', '${s.totals.receipts}', Icons.move_to_inbox_outlined),
                _Figure('summary-ordered', 'Ordered value', formatAmount(s.totals.orderedValue, currency), Icons.request_quote_outlined),
                _Figure('summary-received', 'Received value', formatAmount(s.totals.receivedValue, currency), Icons.inventory_2_outlined),
                if (_includeDaily) ...[
                  _Figure('summary-daily', 'Daily purchases', formatAmount(dailyTotal, currency), Icons.shopping_basket_outlined),
                  _Figure('summary-combined', 'Received + Daily', formatAmount(s.totals.receivedValue + dailyTotal, currency), Icons.account_balance_wallet_outlined),
                ],
                _Figure('summary-in', 'Stock in', signedQty(s.stockIn), Icons.south_west),
                _Figure('summary-out', 'Stock out', signedQty(-s.stockOut), Icons.north_east),
                _Figure('summary-net', 'Net change', signedQty(s.net), Icons.swap_vert),
              ],
            ),
            const SizedBox(height: 20),
            LayoutBuilder(
              builder: (context, c) {
                final Widget days = _Card(
                  title: 'Purchases per day',
                  child: s.days.isEmpty
                      ? const _Empty('No purchase order or goods receipt in this period')
                      : DataTable(
                          key: const ValueKey('summary-days'),
                          columns: const [
                            DataColumn(label: Text('Date')),
                            DataColumn(label: Text('Orders'), numeric: true),
                            DataColumn(label: Text('Receipts'), numeric: true),
                            DataColumn(label: Text('Ordered'), numeric: true),
                            DataColumn(label: Text('Received'), numeric: true),
                          ],
                          rows: [
                            for (final d in s.days)
                              DataRow(cells: [
                                DataCell(Text(d.date)),
                                DataCell(Text('${d.orders}')),
                                DataCell(Text('${d.receipts}')),
                                DataCell(Text(formatAmount(d.orderedValue, currency))),
                                DataCell(Text(formatAmount(d.receivedValue, currency))),
                              ]),
                          ],
                        ),
                );
                final Widget types = _Card(
                  title: 'Stock change by type · ${s.movements} movements',
                  child: s.byType.isEmpty
                      ? const _Empty('No stock moved in this period')
                      : DataTable(
                          key: const ValueKey('summary-types'),
                          columns: const [DataColumn(label: Text('Type')), DataColumn(label: Text('Net quantity'), numeric: true)],
                          rows: [
                            for (final e in s.byType)
                              DataRow(cells: [DataCell(Text(movementTypeLabel(e.key))), DataCell(Text(signedQty(e.value), key: ValueKey('summary-type-${e.key}')))]),
                          ],
                        ),
                );
                if (c.maxWidth < 1000) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [days, const SizedBox(height: 16), types]);
                return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 3, child: days),
                  const SizedBox(width: 16),
                  Expanded(flex: 2, child: types),
                ]);
              },
            ),
          ],
        ),
      );
      },
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.id, this.label, this.value, this.icon);

  final String id;
  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(final BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 220,
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Icon(icon, color: scheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: TextStyle(color: scheme.onSurfaceVariant)),
                const SizedBox(height: 4),
                Text(value, key: ValueKey(id), style: Theme.of(context).textTheme.titleLarge),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(final BuildContext context) => Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
          SingleChildScrollView(scrollDirection: Axis.horizontal, child: child),
        ]),
      );
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);

  final String text;

  @override
  Widget build(final BuildContext context) =>
      Padding(padding: const EdgeInsets.all(24), child: Text(text, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)));
}
