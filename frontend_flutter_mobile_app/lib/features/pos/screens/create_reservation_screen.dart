import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../models/table_models.dart';
import '../providers/reservation_provider.dart';
import 'reservation_table_picker_screen.dart';

/// "New Reservation" form — staff fill this in while on the phone with a
/// customer. Submits straight to the backend, which validates table
/// availability server-side (see ReservationService.java); any conflict
/// comes back as a plain error message shown inline, no client-side
/// conflict logic here (per "backend is the source of truth").
class CreateReservationScreen extends ConsumerStatefulWidget {
  const CreateReservationScreen({super.key});

  @override
  ConsumerState<CreateReservationScreen> createState() =>
      _CreateReservationScreenState();
}

class _CreateReservationScreenState
    extends ConsumerState<CreateReservationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtl = TextEditingController();
  final _phoneCtl = TextEditingController();
  final _notesCtl = TextEditingController();
  final _guestsCtl = TextEditingController(text: '2');

  DateTime? _date;
  TimeOfDay? _time;
  RestaurantTable? _selectedTable;
  bool _submitting = false;
  String? _error;

  Future<void> _pickTable() async {
    final table = await Navigator.of(context).push<RestaurantTable>(
      MaterialPageRoute(builder: (_) => const ReservationTablePickerScreen()),
    );
    if (table != null) setState(() => _selectedTable = table);
  }

  @override
  void dispose() {
    _nameCtl.dispose();
    _phoneCtl.dispose();
    _notesCtl.dispose();
    _guestsCtl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: DateTime(now.year + 1),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time ?? TimeOfDay.now(),
    );
    if (picked != null) setState(() => _time = picked);
  }

  String _formatDate(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  String _formatTime(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  Future<void> _submit() async {
    final l10n = context.l10n;
    if (!_formKey.currentState!.validate()) return;
    if (_date == null || _time == null || _selectedTable == null) {
      setState(() => _error = l10n.reservationFormIncomplete);
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref
          .read(reservationProvider.notifier)
          .create(
            tableId: _selectedTable!.id,
            customerName: _nameCtl.text.trim(),
            customerPhone: _phoneCtl.text.trim(),
            reservationDate: _formatDate(_date!),
            reservationTime: _formatTime(_time!),
            guestCount: int.parse(_guestsCtl.text.trim()),
            notes: _notesCtl.text.trim().isEmpty ? null : _notesCtl.text.trim(),
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      // Backend conflict/validation errors (e.g. "This table is no longer
      // available for the selected time.") surface here verbatim.
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.reservationNew)),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(PosTheme.spacingLg),
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: PosTheme.spacingMd),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: PosTheme.errorRed),
                  ),
                ),
              TextFormField(
                controller: _nameCtl,
                decoration: InputDecoration(
                  labelText: l10n.reservationCustomerName,
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? l10n.commonRequired
                    : null,
              ),
              const SizedBox(height: PosTheme.spacingMd),
              TextFormField(
                controller: _phoneCtl,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: l10n.reservationPhone),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? l10n.commonRequired
                    : null,
              ),
              const SizedBox(height: PosTheme.spacingMd),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_today, size: 18),
                      label: Text(
                        _date == null
                            ? l10n.reservationDate
                            : _formatDate(_date!),
                      ),
                    ),
                  ),
                  const SizedBox(width: PosTheme.spacingSm),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickTime,
                      icon: const Icon(Icons.access_time, size: 18),
                      label: Text(
                        _time == null
                            ? l10n.reservationTime
                            : _time!.format(context),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: PosTheme.spacingMd),
              TextFormField(
                controller: _guestsCtl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: l10n.reservationGuests),
                validator: (v) {
                  final n = int.tryParse(v ?? '');
                  return (n == null || n <= 0) ? l10n.commonRequired : null;
                },
              ),
              const SizedBox(height: PosTheme.spacingMd),
              FormField<RestaurantTable>(
                validator: (_) =>
                    _selectedTable == null ? l10n.commonRequired : null,
                builder: (field) => InkWell(
                  onTap: () async {
                    await _pickTable();
                    field.didChange(_selectedTable);
                  },
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: l10n.reservationTable,
                      errorText: field.errorText,
                      suffixIcon: const Icon(Icons.chevron_right),
                    ),
                    child: Text(
                      _selectedTable == null
                          ? ''
                          : '${_selectedTable!.displayName} (${_selectedTable!.capacity})',
                    ),
                  ),
                ),
              ),
              const SizedBox(height: PosTheme.spacingMd),
              TextFormField(
                controller: _notesCtl,
                maxLines: 3,
                decoration: InputDecoration(labelText: l10n.reservationNotes),
              ),
              const SizedBox(height: PosTheme.spacingXl),
              ElevatedButton(
                onPressed: _submitting ? null : _submit,
                child: _submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(l10n.reservationCreate),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
