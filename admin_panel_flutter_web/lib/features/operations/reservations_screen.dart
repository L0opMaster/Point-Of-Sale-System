import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';
import '../../core/widgets/data_view.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../reports/report_widgets.dart';
import 'dining_operations_api.dart';

/// Dining reservations management: list, filter, create, and transition reservation lifecycle statuses.
class ReservationsScreen extends ConsumerStatefulWidget {
  const ReservationsScreen({super.key});

  @override
  ConsumerState<ReservationsScreen> createState() => _ReservationsScreenState();
}

class _ReservationsScreenState extends ConsumerState<ReservationsScreen> {
  final TextEditingController _search = TextEditingController();
  String _searchText = '';
  String? _scope = 'TODAY';
  String? _status;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  ReservationsQuery get _query => (status: _status, scope: _scope, search: _searchText);

  void _refresh() => ref.invalidate(reservationsProvider(_query));

  Future<void> _openCreateDialog() async {
    final storeSel = ref.read(storeSelectionProvider);
    final bool? saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ReservationFormDialog(
        auth: ref.read(authServiceProvider),
        storeId: storeSel.allStores ? null : storeSel.storeId,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Reservation created.')));
    }
  }

  Future<void> _runAction(final DiningReservation r, final String action, final String label) async {
    try {
      await reservationAction(ref.read(authServiceProvider), r.id, action);
      if (!mounted) return;
      _refresh();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Reservation #${r.id} marked $label.')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    }
  }

  @override
  Widget build(final BuildContext context) {
    final AdminUser? user = ref.watch(currentUserProvider);
    final bool canCreate = user?.can('DINING_RESERVATIONS_CREATE') ?? false;
    final bool canArrive = user?.can('DINING_RESERVATIONS_ARRIVE') ?? false;
    final bool canCancel = user?.can('DINING_RESERVATIONS_CANCEL') ?? false;

    final AsyncValue<List<DiningReservation>> async = ref.watch(reservationsProvider(_query));
    return DataView(
      filters: [
        SegmentedButton<String?>(
          segments: const [
            ButtonSegment(value: 'TODAY', label: Text('Today')),
            ButtonSegment(value: 'UPCOMING', label: Text('Upcoming')),
            ButtonSegment(value: null, label: Text('All')),
          ],
          selected: {_scope},
          onSelectionChanged: (s) => setState(() => _scope = s.first),
        ),
        DropdownButton<String?>(
          value: _status,
          hint: const Text('All statuses'),
          items: const [
            DropdownMenuItem(value: null, child: Text('All statuses')),
            DropdownMenuItem(value: 'CONFIRMED', child: Text('Confirmed')),
            DropdownMenuItem(value: 'ARRIVED', child: Text('Arrived')),
            DropdownMenuItem(value: 'SEATED', child: Text('Seated')),
            DropdownMenuItem(value: 'COMPLETED', child: Text('Completed')),
            DropdownMenuItem(value: 'CANCELLED', child: Text('Cancelled')),
            DropdownMenuItem(value: 'NO_SHOW', child: Text('No Show')),
          ],
          onChanged: (v) => setState(() => _status = v),
        ),
        SizedBox(
          width: 200,
          child: TextField(
            controller: _search,
            decoration: const InputDecoration(
              hintText: 'Search customer/phone…',
              isDense: true,
              prefixIcon: Icon(Icons.search, size: 18),
            ),
            onSubmitted: (v) => setState(() => _searchText = v),
          ),
        ),
        Chip(avatar: const Icon(Icons.store_outlined, size: 18), label: Text(reportScopeLabel(ref))),
      ],
      actions: [
        if (canCreate)
          FilledButton.icon(
            key: const ValueKey('res-add-button'),
            onPressed: _openCreateDialog,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('New Reservation'),
          ),
        IconButton(tooltip: 'Refresh', onPressed: _refresh, icon: const Icon(Icons.refresh)),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(
          icon: Icons.cloud_off_outlined,
          title: 'Could not load reservations',
          body: apiErrorText(e),
          onRetry: _refresh,
        ),
        data: (rows) => ReportCard(
          title: 'Reservations (${rows.length})',
          child: rows.isEmpty
              ? const ReportEmpty('No reservations match the current filters.')
              : DataTable(
                  key: const ValueKey('reservations-data-table'),
                  columns: const [
                    DataColumn(label: Text('Date & Time')),
                    DataColumn(label: Text('Customer')),
                    DataColumn(label: Text('Table')),
                    DataColumn(label: Text('Guests'), numeric: true),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Actions')),
                  ],
                  rows: [
                    for (final r in rows)
                      DataRow(cells: [
                        DataCell(Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('${r.reservationDate} ${r.reservationTime}'),
                            if (r.late) ...[
                              const SizedBox(width: 6),
                              Chip(
                                label: const Text('LATE'),
                                visualDensity: VisualDensity.compact,
                                backgroundColor: Theme.of(context).colorScheme.errorContainer,
                              ),
                            ],
                          ],
                        )),
                        DataCell(Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(r.customerName, style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text(r.customerPhone, style: Theme.of(context).textTheme.bodySmall),
                          ],
                        )),
                        DataCell(Text(r.tableNumber ?? (r.tableId != null ? '#${r.tableId}' : '—'))),
                        DataCell(Text('${r.guestCount}')),
                        DataCell(Chip(label: Text(r.status), visualDensity: VisualDensity.compact)),
                        DataCell(Wrap(
                          spacing: 4,
                          children: [
                            if (canArrive && r.status == 'CONFIRMED')
                              TextButton(
                                key: ValueKey('res-arrive-${r.id}'),
                                onPressed: () => _runAction(r, 'arrive', 'Arrived'),
                                child: const Text('Arrive'),
                              ),
                            if (canArrive && r.status == 'ARRIVED')
                              TextButton(
                                key: ValueKey('res-seat-${r.id}'),
                                onPressed: () => _runAction(r, 'seat', 'Seated'),
                                child: const Text('Seat'),
                              ),
                            if (canArrive && r.status == 'SEATED')
                              TextButton(
                                key: ValueKey('res-complete-${r.id}'),
                                onPressed: () => _runAction(r, 'complete', 'Completed'),
                                child: const Text('Complete'),
                              ),
                            if (canCancel && r.status == 'CONFIRMED') ...[
                              TextButton(
                                key: ValueKey('res-cancel-${r.id}'),
                                onPressed: () => _runAction(r, 'cancel', 'Cancelled'),
                                child: const Text('Cancel'),
                              ),
                              TextButton(
                                key: ValueKey('res-noshow-${r.id}'),
                                onPressed: () => _runAction(r, 'no-show', 'No Show'),
                                child: const Text('No Show'),
                              ),
                            ],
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

class _ReservationFormDialog extends StatefulWidget {
  const _ReservationFormDialog({required this.auth, this.storeId});

  final AuthService auth;
  final int? storeId;

  @override
  State<_ReservationFormDialog> createState() => _ReservationFormDialogState();
}

class _ReservationFormDialogState extends State<_ReservationFormDialog> {
  final TextEditingController _tableIdCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  late final TextEditingController _dateCtrl;
  final TextEditingController _timeCtrl = TextEditingController(text: '19:00');
  final TextEditingController _guestsCtrl = TextEditingController(text: '2');
  final TextEditingController _notesCtrl = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _dateCtrl = TextEditingController(
      text: '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
    );
  }

  @override
  void dispose() {
    _tableIdCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _dateCtrl.dispose();
    _timeCtrl.dispose();
    _guestsCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final int? tableId = int.tryParse(_tableIdCtrl.text.trim());
    final int? guests = int.tryParse(_guestsCtrl.text.trim());
    if (tableId == null ||
        _nameCtrl.text.trim().isEmpty ||
        _phoneCtrl.text.trim().isEmpty ||
        _dateCtrl.text.trim().isEmpty ||
        _timeCtrl.text.trim().isEmpty ||
        guests == null ||
        guests <= 0) {
      setState(() => _error = 'Fill in all required fields with valid values.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await createReservation(
        widget.auth,
        tableId: tableId,
        customerName: _nameCtrl.text,
        customerPhone: _phoneCtrl.text,
        reservationDate: _dateCtrl.text,
        reservationTime: _timeCtrl.text,
        guestCount: guests,
        notes: _notesCtrl.text,
        storeId: widget.storeId,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = apiErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(final BuildContext context) => AlertDialog(
        title: const Text('New Reservation'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  key: const ValueKey('res-table-id-field'),
                  controller: _tableIdCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Table ID *'),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('res-customer-name-field'),
                  controller: _nameCtrl,
                  decoration: const InputDecoration(labelText: 'Customer Name *'),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('res-customer-phone-field'),
                  controller: _phoneCtrl,
                  decoration: const InputDecoration(labelText: 'Customer Phone *'),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('res-date-field'),
                        controller: _dateCtrl,
                        decoration: const InputDecoration(labelText: 'Date (yyyy-MM-dd) *'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('res-time-field'),
                        controller: _timeCtrl,
                        decoration: const InputDecoration(labelText: 'Time (HH:mm) *'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('res-guests-field'),
                  controller: _guestsCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Guests *'),
                ),
                const SizedBox(height: 12),
                TextField(controller: _notesCtrl, decoration: const InputDecoration(labelText: 'Notes'), maxLines: 2),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: _saving ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('res-save-button'),
            onPressed: _saving ? null : _submit,
            child: Text(_saving ? 'Creating…' : 'Create'),
          ),
        ],
      );
}
