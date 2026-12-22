import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/stores/store_scope.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/period_picker.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../reports/report_widgets.dart' show ReportCard, ReportEmpty;
import 'operations_api.dart';

String _when(final DateTime? t) => t == null
    ? '—'
    : '${isoDate(t)} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Order Audit Log (`POS_ORDER_AUDIT_VIEW` / `ORDER_AUDIT_VIEW`), ported from POS:
/// tracks who submitted each order (POS App vs Waiter App) with date range, search, and server-side pagination.
class OrderAuditLogScreen extends ConsumerStatefulWidget {
  const OrderAuditLogScreen({super.key});

  @override
  ConsumerState<OrderAuditLogScreen> createState() => _OrderAuditLogScreenState();
}

class _OrderAuditLogScreenState extends ConsumerState<OrderAuditLogScreen> {
  DateSpan _span = PeriodPicker.presets()['week']!;
  final TextEditingController _search = TextEditingController();
  String _searchQuery = '';
  Timer? _searchDebounce;
  int _page = 0;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearchChanged(final String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      final trimmed = value.trim();
      if (trimmed == _searchQuery && _page == 0) return;
      setState(() {
        _searchQuery = trimmed;
        _page = 0;
      });
    });
  }

  OrderAuditQuery get _query => (span: _span, query: _searchQuery, page: _page);

  @override
  Widget build(final BuildContext context) {
    ref.listen<StoreSelection>(storeSelectionProvider, (prev, next) {
      if (prev != next && _page != 0) {
        setState(() => _page = 0);
      }
    });
    final OrderAuditQuery q = _query;
    final AsyncValue<OrderAuditPage> logAsync = ref.watch(orderAuditLogProvider(q));

    final filters = <Widget>[
      PeriodPicker(
        span: _span,
        onChanged: (s) => setState(() {
          _span = s;
          _page = 0;
        }),
      ),
      SizedBox(
        width: 240,
        child: TextField(
          key: const ValueKey('audit-search'),
          controller: _search,
          onChanged: _onSearchChanged,
          decoration: InputDecoration(
            isDense: true,
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.search),
            hintText: 'Order #, table, or staff...',
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: () {
                      _searchDebounce?.cancel();
                      _search.clear();
                      setState(() {
                        _searchQuery = '';
                        _page = 0;
                      });
                    },
                  ),
          ),
        ),
      ),
    ];
    final actions = <Widget>[
      IconButton(
        key: const ValueKey('audit-refresh'),
        tooltip: 'Refresh',
        onPressed: () => ref.invalidate(orderAuditLogProvider(q)),
        icon: const Icon(Icons.refresh),
      ),
    ];

    return DataView(
      filters: filters,
      actions: actions,
      refreshing: logAsync.isRefreshing,
      child: logAsync.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(
          icon: Icons.cloud_off_outlined,
          title: 'Could not load order audit log',
          body: apiErrorText(e),
          onRetry: () => ref.invalidate(orderAuditLogProvider(q)),
        ),
        data: (page) {
          final int first = page.totalElements == 0 ? 0 : page.page * page.size + 1;
          final int last = (page.page * page.size + page.rows.length).clamp(0, page.totalElements);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ReportCard(
                title: 'Order Audit Entries (${page.totalElements})',
                child: page.rows.isEmpty
                    ? const ReportEmpty('No order audit entries in this period.')
                    : DataTable(
                        key: const ValueKey('audit-table'),
                        columns: const [
                          DataColumn(label: Text('Time')),
                          DataColumn(label: Text('Order #')),
                          DataColumn(label: Text('Ticket #')),
                          DataColumn(label: Text('Table')),
                          DataColumn(label: Text('Staff')),
                          DataColumn(label: Text('Source')),
                        ],
                        rows: [
                          for (final r in page.rows)
                            DataRow(cells: [
                              DataCell(Text(_when(r.createdAt), style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]))),
                              DataCell(Text(r.saleNumber, style: const TextStyle(fontWeight: FontWeight.w600))),
                              DataCell(Text(r.ticketNumber ?? '—')),
                              DataCell(Text(r.tableNumber ?? '—')),
                              DataCell(Text(r.actorFullName ?? r.actorEmail ?? '—')),
                              DataCell(Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  r.source == 'WAITER_APP' ? 'Waiter App' : (r.source == 'POS_APP' ? 'POS App' : r.source),
                                  style: const TextStyle(fontSize: 12),
                                ),
                              )),
                            ]),
                        ],
                      ),
              ),
              if (page.totalPages > 1 || _page > 0) ...[
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text('$first–$last of ${page.totalElements}'),
                    const SizedBox(width: 8),
                    IconButton(
                      key: const ValueKey('audit-prev'),
                      tooltip: 'Previous page',
                      onPressed: page.page > 0 ? () => setState(() => _page = page.page - 1) : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    IconButton(
                      key: const ValueKey('audit-next'),
                      tooltip: 'Next page',
                      onPressed: page.page + 1 < page.totalPages ? () => setState(() => _page = page.page + 1) : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
