import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/widgets/dialog_header.dart';

/// "Needs a store": the open tickets, tables and reservations nobody has placed in a store yet, for owners and managers. A manager
/// chooses a store for each. An unassigned open ticket is never voided automatically; once it is older than the configured number of
/// hours (`alertHours` from the server) it is highlighted so it is noticed.
class NeedsStoreScreen extends ConsumerStatefulWidget {
  const NeedsStoreScreen({super.key});

  @override
  ConsumerState<NeedsStoreScreen> createState() => _NeedsStoreScreenState();
}

class _NeedsStoreScreenState extends ConsumerState<NeedsStoreScreen> {
  Map<String, dynamic>? _data;
  List<Map<String, dynamic>> _stores = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(apiServiceProvider);
      final data = await api.get<Map<String, dynamic>>('/api/pos/needs-store');
      if (!mounted) return;
      setState(() {
        _data = data;
        _stores = ((data['stores'] as List<dynamic>?) ?? const <dynamic>[]).whereType<Map<String, dynamic>>().toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  List<Map<String, dynamic>> _rows(String key) =>
      ((_data?[key] as List<dynamic>?) ?? const <dynamic>[]).whereType<Map<String, dynamic>>().toList();

  Future<void> _assign(String kind, int id) async {
    final storeId = await showDialog<int>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        clipBehavior: Clip.antiAlias,
        titlePadding: EdgeInsets.zero,
        title: DialogHeader(title: dialogContext.l10n.needsStoreChoose, onClose: () => Navigator.of(dialogContext).pop()),
        children: [
          for (final s in _stores)
            SimpleDialogOption(
              key: ValueKey('needs-store-pick-${s['id']}'),
              onPressed: () => Navigator.of(dialogContext).pop((s['id'] as num).toInt()),
              child: Text('${s['name']}'),
            ),
        ],
      ),
    );
    if (storeId == null || !mounted) return;
    try {
      await ref.read(apiServiceProvider).post<dynamic>('/api/pos/needs-store/$kind/$id/store', data: {'storeId': storeId});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l10n.needsStoreAssigned)));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: PosTheme.errorRed));
    }
  }

  Widget _section(String title, List<Widget> children) {
    if (children.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
        ),
        ...children,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tickets = _rows('tickets');
    final tables = _rows('tables');
    final reservations = _rows('reservations');
    final empty = tickets.isEmpty && tables.isEmpty && reservations.isEmpty;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.needsStoreTitle)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(l10n.needsStoreLoadFailed),
                    const SizedBox(height: 8),
                    OutlinedButton(onPressed: _load, child: Text(l10n.commonRetry)),
                  ]),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(l10n.needsStoreIntro, style: const TextStyle(color: Colors.black54)),
                      ),
                      if (empty)
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Center(child: Text(l10n.needsStoreEmpty, key: const ValueKey('needs-store-empty'))),
                        ),
                      _section(l10n.needsStoreTickets, [
                        for (final t in tickets)
                          ListTile(
                            key: ValueKey('needs-store-ticket-${t['id']}'),
                            tileColor: t['overdue'] == true ? Colors.red.withValues(alpha: 0.08) : null,
                            leading: Icon(t['overdue'] == true ? Icons.warning_amber_rounded : Icons.receipt_long_outlined,
                                color: t['overdue'] == true ? PosTheme.errorRed : null),
                            title: Text('#${t['id']}  ${t['displayName'] ?? t['tableNumber'] ?? ''}'.trim()),
                            subtitle: t['overdue'] == true
                                ? Text(l10n.needsStoreOverdueHours((t['ageHours'] as num?)?.toInt() ?? 0),
                                    style: const TextStyle(color: PosTheme.errorRed))
                                : Text('${t['status'] ?? ''}'),
                            trailing: TextButton(
                              onPressed: () => _assign('tickets', (t['id'] as num).toInt()),
                              child: Text(l10n.needsStoreAssign),
                            ),
                          ),
                      ]),
                      _section(l10n.needsStoreTables, [
                        for (final t in tables)
                          ListTile(
                            key: ValueKey('needs-store-table-${t['id']}'),
                            leading: const Icon(Icons.table_restaurant_outlined),
                            title: Text('${t['displayName'] ?? t['tableNumber']}'),
                            subtitle: Text('${t['tableNumber']}'),
                            trailing: TextButton(
                              onPressed: () => _assign('tables', (t['id'] as num).toInt()),
                              child: Text(l10n.needsStoreAssign),
                            ),
                          ),
                      ]),
                      _section(l10n.needsStoreReservations, [
                        for (final r in reservations)
                          ListTile(
                            key: ValueKey('needs-store-reservation-${r['id']}'),
                            leading: const Icon(Icons.event_seat_outlined),
                            title: Text('${r['customerName']}'),
                            subtitle: Text('${r['reservationDate']} ${r['reservationTime']}  ·  ${r['tableNumber'] ?? ''}'),
                            trailing: TextButton(
                              onPressed: () => _assign('reservations', (r['id'] as num).toInt()),
                              child: Text(l10n.needsStoreAssign),
                            ),
                          ),
                      ]),
                    ],
                  ),
                ),
    );
  }
}
