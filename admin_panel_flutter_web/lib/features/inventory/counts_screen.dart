import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/widgets/data_view.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import 'inventory_api.dart';
import 'inventory_scope.dart';

/// Stock Counts (INV_COUNTS_VIEW), ported from the POS's `InventoryCountsScreen` as a desktop count sheet: a store's count for a day - what
/// the system expected, what was counted, the variance and the line's state.
///
/// A count belongs to ONE store (inventory_scope.dart): top management count the store picked in the App Bar (on "All stores" the page asks
/// for one); a branch manager counts their own store. Starting a count, entering a counted quantity and posting the counted lines each need
/// their own right (INV_COUNTS_START / _ENTER / _POST); posting turns the variances into stock adjustments.
class CountsScreen extends ConsumerStatefulWidget {
  const CountsScreen({super.key});

  @override
  ConsumerState<CountsScreen> createState() => _CountsScreenState();
}

class _CountsScreenState extends ConsumerState<CountsScreen> {
  DateTime _day = DateTime.now();
  bool _busy = false;

  String get _date => isoDate(_day);

  Future<void> _run(final Future<void> Function(AuthService auth) action, final String done, final int store) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action(ref.read(authServiceProvider));
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
    } finally {
      ref.invalidate(countLinesProvider((store, _date)));
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _enter(final int store, final CountLine line) async {
    final double? counted = await showDialog<double>(context: context, builder: (_) => _CountEntryDialog(line: line));
    if (counted == null || counted < 0 || line.snapshotId == null) return;
    await _run((auth) => recordCount(auth, storeId: store, date: _date, snapshotId: line.snapshotId!, counted: counted), 'Count saved', store);
  }

  Future<void> _post(final int store, final int lines) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (c) => HeaderedAlertDialog(
        title: const Text('Post the count?'),
        content: Text('$lines counted line${lines == 1 ? '' : 's'} become stock adjustments: the stock is set to what was counted.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancel')),
          FilledButton(key: const ValueKey('count-post-confirm'), onPressed: () => Navigator.of(c).pop(true), child: const Text('Post')),
        ],
      ),
    );
    if (ok == true) await _run((auth) => postCount(auth, store, _date), 'Count posted', store);
  }

  @override
  Widget build(final BuildContext context) {
    final AdminUser? me = ref.watch(currentUserProvider);
    final int? store = ref.watch(inventoryStoreIdProvider);
    final filters = <Widget>[
      const InventoryStoreBar(),
      OutlinedButton.icon(
        key: const ValueKey('count-day'),
        onPressed: () async {
          final DateTime? picked = await showDatePicker(context: context, initialDate: _day, firstDate: DateTime(2020), lastDate: DateTime.now());
          if (picked != null && mounted) setState(() => _day = picked);
        },
        icon: const Icon(Icons.calendar_today_outlined, size: 18),
        label: Text('Day: $_date'),
      ),
    ];
    if (store == null) {
      return DataView(filters: filters, child: const DataViewMessage(key: ValueKey('count-needs-store'), icon: Icons.store_outlined, title: 'Pick a store to count'));
    }
    final AsyncValue<List<CountLine>> lines = ref.watch(countLinesProvider((store, _date)));
    return lines.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the count', body: apiErrorText(e), onRetry: () => ref.invalidate(countLinesProvider((store, _date)))),
      ),
      data: (all) {
        final int counted = all.where((l) => l.isCounted && !l.isPosted).length;
        final double net = all.where((l) => l.variance != null && !l.isPosted).fold(0, (s, l) => s + l.variance!);
        final actions = <Widget>[
          if (all.isEmpty && me?.can('INV_COUNTS_START') == true)
            FilledButton.icon(
              key: const ValueKey('count-start'),
              onPressed: _busy ? null : () => _run((auth) => startCount(auth, store, _date), 'Count started', store),
              icon: const Icon(Icons.playlist_add_check),
              label: const Text('Start count'),
            ),
          if (counted > 0 && me?.can('INV_COUNTS_POST') == true)
            FilledButton.icon(
              key: const ValueKey('count-post'),
              onPressed: _busy ? null : () => _post(store, counted),
              icon: const Icon(Icons.done_all),
              label: Text('Post $counted counted'),
            ),
          IconButton(key: const ValueKey('count-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(countLinesProvider((store, _date))), icon: const Icon(Icons.refresh)),
        ];
        if (all.isEmpty) {
          return DataView(
            filters: filters,
            actions: actions,
            child: const DataViewMessage(key: ValueKey('count-empty'), icon: Icons.playlist_add_check, title: 'No count for this day', body: 'Start one to take a snapshot of the expected stock.'),
          );
        }
        final bool canEnter = me?.can('INV_COUNTS_ENTER') == true;
        String q(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
        return DataView(
          filters: filters,
          actions: actions,
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  '${all.length} lines · ${all.where((l) => l.isCounted).length} counted · ${all.where((l) => l.isPosted).length} posted · net variance to post ${q(net)}',
                  key: const ValueKey('count-summary'),
                ),
              ),
              DataTable(
                key: const ValueKey('count-table'),
                columns: [
                  const DataColumn(label: Text('Product')),
                  const DataColumn(label: Text('Expected'), numeric: true),
                  const DataColumn(label: Text('Counted'), numeric: true),
                  const DataColumn(label: Text('Variance'), numeric: true),
                  const DataColumn(label: Text('State')),
                  const DataColumn(label: Text('Counted by')),
                  if (canEnter) const DataColumn(label: Text('')),
                ],
                rows: [
                  for (final l in all)
                    DataRow(cells: [
                      DataCell(Text(l.productName)),
                      DataCell(Text(q(l.expected))),
                      DataCell(Text(l.counted == null ? '—' : q(l.counted!))),
                      DataCell(Text(
                        l.variance == null ? '—' : '${l.variance! > 0 ? '+' : ''}${q(l.variance!)}',
                        style: TextStyle(color: (l.variance ?? 0) < 0 ? Theme.of(context).colorScheme.error : null),
                      )),
                      DataCell(Text(l.isPosted ? 'Posted' : (l.isCounted ? 'Counted' : 'Not counted'))),
                      DataCell(Text(l.countedBy ?? '—')),
                      if (canEnter)
                        DataCell(l.isPosted
                            ? const SizedBox.shrink()
                            : TextButton(key: ValueKey('count-enter-${l.productId}'), onPressed: _busy ? null : () => _enter(store, l), child: Text(l.isCounted ? 'Change' : 'Enter count'))),
                    ]),
                ],
              ),
            ]),
          ),
        );
      },
    );
  }
}

/// The counted quantity of one line; pops it. The dialog owns its text field (it outlives the pop while it animates out).
class _CountEntryDialog extends StatefulWidget {
  const _CountEntryDialog({required this.line});

  final CountLine line;

  @override
  State<_CountEntryDialog> createState() => _CountEntryDialogState();
}

class _CountEntryDialogState extends State<_CountEntryDialog> {
  late final TextEditingController _c = TextEditingController(text: widget.line.counted == null ? '' : '${widget.line.counted}');

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) => HeaderedAlertDialog(
        key: const ValueKey('count-entry-dialog'),
        title: Text('Count · ${widget.line.productName}'),
        content: SizedBox(
          width: 360,
          child: TextField(
            key: const ValueKey('count-entry-field'),
            controller: _c,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Counted quantity', helperText: 'Expected ${widget.line.expected}', border: const OutlineInputBorder()),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(key: const ValueKey('count-entry-save'), onPressed: () => Navigator.of(context).pop(double.tryParse(_c.text.trim())), child: const Text('Save')),
        ],
      );
}
