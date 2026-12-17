import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/session_provider.dart';
import '../../core/widgets/data_view.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../shell/nav_registry.dart';
import '../shell/nav_state.dart';
import 'inventory_api.dart';

/// Cross-Store Transfers (INV_TRANSFERS_VIEW), ported from the POS's `TransferOrdersScreen` as a wide table: number, from, to, state, lines
/// and dates, with Complete (the stock moves) and Cancel on an open transfer - each its own right (INV_TRANSFERS_COMPLETE / _CANCEL).
/// Store scope: the transfers touching the store picked in the App Bar (as sender or receiver), every transfer on "All
/// stores", a branch manager's own store's.
class TransfersScreen extends ConsumerStatefulWidget {
  const TransfersScreen({super.key});

  @override
  ConsumerState<TransfersScreen> createState() => _TransfersScreenState();
}

class _TransfersScreenState extends ConsumerState<TransfersScreen> {
  bool _openOnly = false;

  Future<void> _transition(final TransferOrder t, final String action) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (c) => HeaderedAlertDialog(
        title: Text(action == 'complete' ? 'Complete ${t.number ?? 'the transfer'}?' : 'Cancel ${t.number ?? 'the transfer'}?'),
        content: Text(action == 'complete'
            ? 'The stock of ${t.lines.length} line${t.lines.length == 1 ? '' : 's'} leaves ${t.fromStoreName ?? 'the source'} and arrives at ${t.toStoreName ?? 'the destination'}.'
            : 'Nothing moves; the transfer stays in the list as cancelled.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Back')),
          FilledButton(key: ValueKey('transfer-$action-confirm'), onPressed: () => Navigator.of(c).pop(true), child: Text(action == 'complete' ? 'Complete' : 'Cancel transfer')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await transitionTransfer(ref.read(authServiceProvider), t.id, action);
      messenger.showSnackBar(SnackBar(content: Text('${t.number ?? 'Transfer'} ${action == 'complete' ? 'completed' : 'cancelled'}')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
    }
    ref.invalidate(transfersProvider);
  }

  @override
  Widget build(final BuildContext context) {
    final me = ref.watch(currentUserProvider);
    final bool canComplete = InventoryAccess.can(me, 'INV_TRANSFERS_COMPLETE');
    final bool canCancel = InventoryAccess.can(me, 'INV_TRANSFERS_CANCEL');
    final AsyncValue<List<TransferOrder>> transfers = ref.watch(transfersProvider);
    final filters = <Widget>[
      FilterChip(key: const ValueKey('transfers-open-only'), label: const Text('Open only'), selected: _openOnly, onSelected: (v) => setState(() => _openOnly = v)),
    ];
    final actions = [
      if (InventoryAccess.can(me, 'INV_TRANSFERS_CREATE'))
        FilledButton.icon(key: const ValueKey('transfer-new'), onPressed: () => openForm(ref, NavRegistry.transferForm), icon: const Icon(Icons.swap_horiz), label: const Text('New transfer')),
      IconButton(key: const ValueKey('transfers-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(transfersProvider), icon: const Icon(Icons.refresh)),
    ];
    return transfers.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        actions: actions,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the transfers', body: apiErrorText(e), onRetry: () => ref.invalidate(transfersProvider)),
      ),
      data: (all) {
        final visible = [for (final t in all) if (!_openOnly || t.isOpen) t];
        if (visible.isEmpty) {
          return DataView(filters: filters, actions: actions, child: const DataViewMessage(key: ValueKey('transfers-empty'), icon: Icons.swap_horiz, title: 'No transfers'));
        }
        String day(DateTime? d) => d == null ? '—' : isoDate(d);
        return DataView(
          filters: filters,
          actions: actions,
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: DataTable(
              key: const ValueKey('transfers-table'),
              columns: const [
                DataColumn(label: Text('Transfer')),
                DataColumn(label: Text('From')),
                DataColumn(label: Text('To')),
                DataColumn(label: Text('State')),
                DataColumn(label: Text('Lines'), numeric: true),
                DataColumn(label: Text('Created')),
                DataColumn(label: Text('Completed')),
                DataColumn(label: Text('')),
              ],
              rows: [
                for (final t in visible)
                  DataRow(cells: [
                    DataCell(Text(t.number ?? '#${t.id}', style: const TextStyle(fontWeight: FontWeight.w600))),
                    DataCell(Text(t.fromStoreName ?? '#${t.fromStoreId}')),
                    DataCell(Text(t.toStoreName ?? '#${t.toStoreId}')),
                    DataCell(Chip(visualDensity: VisualDensity.compact, label: Text(t.status, style: const TextStyle(fontSize: 12)))),
                    DataCell(Tooltip(message: [for (final l in t.lines) '${l.productName ?? '#${l.productId}'} × ${l.quantity}'].join('\n'), child: Text('${t.lines.length}'))),
                    DataCell(Text(day(t.createdAt))),
                    DataCell(Text(day(t.completedAt))),
                    DataCell(Wrap(spacing: 4, children: [
                      if (t.isOpen && canComplete)
                        TextButton(key: ValueKey('transfer-complete-${t.id}'), onPressed: () => _transition(t, 'complete'), child: const Text('Complete')),
                      if (t.isOpen && canCancel)
                        TextButton(key: ValueKey('transfer-cancel-${t.id}'), onPressed: () => _transition(t, 'cancel'), child: const Text('Cancel')),
                    ])),
                  ]),
              ],
            ),
          ),
        );
      },
    );
  }
}
