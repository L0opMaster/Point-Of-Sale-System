import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/format/currency.dart';
import '../../core/widgets/data_view.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../reports/report_widgets.dart';
import 'dining_operations_api.dart';

/// Held / Open Tickets management: inspect open tickets, view items, and void or release with a reason.
class OpenTicketsScreen extends ConsumerStatefulWidget {
  const OpenTicketsScreen({super.key});

  @override
  ConsumerState<OpenTicketsScreen> createState() => _OpenTicketsScreenState();
}

class _OpenTicketsScreenState extends ConsumerState<OpenTicketsScreen> {
  void _refresh() => ref.invalidate(openTicketsProvider);

  Future<void> _showItems(final HeldTicket ticket, final String cur) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Ticket ${ticket.code}'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460, maxHeight: 420),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if ((ticket.tableName ?? '').isNotEmpty) Text('Table: ${ticket.tableName}'),
                  if ((ticket.comment ?? '').isNotEmpty) Text('Note: ${ticket.comment}'),
                  const Divider(),
                  if (ticket.items.isEmpty)
                    const Text('No line items.')
                  else
                    for (final item in ticket.items)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Expanded(child: Text('${item.name} × ${item.quantity == item.quantity.roundToDouble() ? item.quantity.toInt() : item.quantity}')),
                            Text(formatAmount(item.lineTotal, cur)),
                          ],
                        ),
                      ),
                  const Divider(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Total', style: TextStyle(fontWeight: FontWeight.w600)),
                      Text(formatAmount(ticket.total, cur), style: const TextStyle(fontWeight: FontWeight.w600)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
        ),
      );

  Future<void> _promptAction(final HeldTicket ticket, {required final bool isVoid}) async {
    final bool? done = await showDialog<bool>(
      context: context,
      builder: (_) => _TicketReasonDialog(
        auth: ref.read(authServiceProvider),
        ticket: ticket,
        isVoid: isVoid,
      ),
    );
    if (done == true && mounted) {
      _refresh();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ticket ${ticket.code} ${isVoid ? 'voided' : 'released'}.')),
      );
    }
  }

  @override
  Widget build(final BuildContext context) {
    final AdminUser? user = ref.watch(currentUserProvider);
    final bool canVoid = user?.canAny(const ['DINING_TICKETS_VOID', 'VOID_SALE', 'POS_RECEIPTS_VOID', 'POS_REGISTER_SELL']) ?? false;
    final bool canRelease = user?.canAny(const ['DINING_TICKETS_RELEASE', 'HELD_TICKET_RELEASE']) ?? false;

    final AsyncValue<List<HeldTicket>> async = ref.watch(openTicketsProvider);
    final String cur = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';

    return DataView(
      filters: [
        Chip(avatar: const Icon(Icons.store_outlined, size: 18), label: Text(reportScopeLabel(ref))),
      ],
      actions: [
        IconButton(tooltip: 'Refresh', onPressed: _refresh, icon: const Icon(Icons.refresh)),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(
          icon: Icons.cloud_off_outlined,
          title: 'Could not load held tickets',
          body: apiErrorText(e),
          onRetry: _refresh,
        ),
        data: (tickets) => ReportCard(
          title: 'Held Tickets (${tickets.length})',
          child: tickets.isEmpty
              ? const ReportEmpty('No open or held tickets.')
              : DataTable(
                  key: const ValueKey('open-tickets-table'),
                  columns: const [
                    DataColumn(label: Text('Code')),
                    DataColumn(label: Text('Table / Label')),
                    DataColumn(label: Text('Mode / Source')),
                    DataColumn(label: Text('Items'), numeric: true),
                    DataColumn(label: Text('Total'), numeric: true),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Actions')),
                  ],
                  rows: [
                    for (final t in tickets)
                      DataRow(cells: [
                        DataCell(Text(t.code, style: const TextStyle(fontWeight: FontWeight.w600))),
                        DataCell(Text(t.tableName ?? t.displayName ?? '—')),
                        DataCell(Text([if ((t.orderMode ?? '').isNotEmpty) t.orderMode, if ((t.orderSource ?? '').isNotEmpty) t.orderSource].join(' · '))),
                        DataCell(Text('${t.items.length}')),
                        DataCell(Text(formatAmount(t.total, cur))),
                        DataCell(Chip(label: Text(t.status), visualDensity: VisualDensity.compact)),
                        DataCell(Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton(
                              key: ValueKey('ticket-view-${t.id}'),
                              onPressed: () => _showItems(t, cur),
                              child: const Text('Items'),
                            ),
                            if (canRelease)
                              TextButton(
                                key: ValueKey('ticket-release-${t.id}'),
                                onPressed: () => _promptAction(t, isVoid: false),
                                child: const Text('Release'),
                              ),
                            if (canVoid)
                              TextButton(
                                key: ValueKey('ticket-void-${t.id}'),
                                onPressed: () => _promptAction(t, isVoid: true),
                                child: const Text('Void'),
                              ),
                          ],
                        )),
                      ]),
                  ],
                ),
        ),
      ),
    );
  }
}

class _TicketReasonDialog extends StatefulWidget {
  const _TicketReasonDialog({required this.auth, required this.ticket, required this.isVoid});

  final AuthService auth;
  final HeldTicket ticket;
  final bool isVoid;

  @override
  State<_TicketReasonDialog> createState() => _TicketReasonDialogState();
}

class _TicketReasonDialogState extends State<_TicketReasonDialog> {
  final TextEditingController _reasonCtrl = TextEditingController();
  String? _error;
  bool _submitting = false;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_reasonCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Please enter a reason.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      if (widget.isVoid) {
        await voidHeldTicket(widget.auth, widget.ticket.id, _reasonCtrl.text);
      } else {
        await releaseHeldTicket(widget.auth, widget.ticket.id, _reasonCtrl.text);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = apiErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(final BuildContext context) => AlertDialog(
        title: Text(widget.isVoid ? 'Void Ticket ${widget.ticket.code}' : 'Release Ticket ${widget.ticket.code}'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const ValueKey('ticket-action-reason'),
                controller: _reasonCtrl,
                decoration: InputDecoration(
                  labelText: widget.isVoid ? 'Void Reason *' : 'Release Reason *',
                  hintText: 'Enter reason…',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: _submitting ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('ticket-action-confirm'),
            onPressed: _submitting ? null : _submit,
            child: Text(_submitting ? 'Working…' : (widget.isVoid ? 'Void Ticket' : 'Release Ticket')),
          ),
        ],
      );
}
