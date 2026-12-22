import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';
import '../../core/widgets/form_page.dart';
import '../../core/widgets/period_picker.dart' show isoDate;
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../inventory/inventory_scope.dart' show InventoryStoreBar, inventoryStoreIdProvider;
import '../shell/nav_state.dart';
import 'finance_api.dart';

/// Add / Edit an expense or other income, ported from the POS's `FinanceEntryDialog` as a desktop form: what it was (date, category,
/// description - and the payer for income -, amount) and a note on the left; where it belongs and how it was paid on the right.
///
/// The store obeys the store rule: Top Management pick any store or "Company-wide" (starting on the App Bar's store); a branch manager's
/// row goes to their own store (a locked field). Saved APPROVED (drafts are disabled on the server).
class FinanceFormScreen extends ConsumerStatefulWidget {
  const FinanceFormScreen({super.key, required this.target});

  final FinanceFormTarget target;

  @override
  ConsumerState<FinanceFormScreen> createState() => _FinanceFormScreenState();
}

/// The store field's "Company-wide" choice.
const int _companyWide = -1;

class _FinanceFormScreenState extends ConsumerState<FinanceFormScreen> {
  FinanceKind get _kind => widget.target.kind;
  FinanceEntry? get _entry => widget.target.entry;

  late final TextEditingController _date = TextEditingController(text: _entry?.date ?? isoDate(DateTime.now()));
  late final TextEditingController _description = TextEditingController(text: _entry?.description ?? '');
  late final TextEditingController _payer = TextEditingController(text: _entry?.payerName ?? '');
  late final TextEditingController _amount = TextEditingController(text: _entry == null ? '' : '${_entry!.amount}');
  late final TextEditingController _reference = TextEditingController(text: _entry?.reference ?? '');
  late final TextEditingController _note = TextEditingController(text: _entry?.note ?? '');
  late int? _category = _entry?.categoryId;
  late String _method = _entry?.paymentMethod ?? 'CASH';

  /// Top Management's store choice: a store id, [_companyWide], or null (not picked: the App Bar's store when there is one).
  late int? _store = _entry == null ? null : (_entry!.companyWide ? _companyWide : _entry!.storeId);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_date, _description, _payer, _amount, _reference, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  void _back() => ref.read(currentRouteProvider.notifier).state = _kind.route;

  Future<void> _pickDate() async {
    final DateTime initial = DateTime.tryParse(_date.text) ?? DateTime.now();
    final DateTime? d = await showDatePicker(context: context, initialDate: initial, firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 366)));
    if (d != null && mounted) setState(() => _date.text = isoDate(d));
  }

  int? _chosenStore() => ref.read(canSwitchStoreProvider) ? (_store ?? ref.read(inventoryStoreIdProvider)) : ref.read(inventoryStoreIdProvider);

  Future<void> _save() async {
    final double? amount = double.tryParse(_amount.text.trim());
    final int? store = _chosenStore();
    final String? problem = DateTime.tryParse(_date.text.trim()) == null
        ? 'Enter the date as yyyy-mm-dd.'
        : _category == null
            ? 'Choose a category.'
            : _description.text.trim().isEmpty
                ? 'Describe what it was.'
                : (amount == null || amount <= 0)
                    ? 'The amount must be above zero.'
                    : (store == null && ref.read(canSwitchStoreProvider))
                        ? 'Choose a store, or Company-wide.'
                        : null;
    if (problem != null) return setState(() => _error = problem);
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    String? text(final TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    try {
      await saveFinanceEntry(ref.read(authServiceProvider), _kind, _entry?.id, {
        _kind.dateField: _date.text.trim(),
        'categoryId': _category,
        'description': _description.text.trim(),
        if (_kind == FinanceKind.income) 'payerName': text(_payer),
        'amount': amount,
        'paymentMethod': _method,
        'reference': text(_reference),
        'note': text(_note),
        // a branch manager's store is null until known: nothing is sent and the server takes their only store
        if (store == _companyWide) 'companyWide': true else 'storeId': ?store,
      });
      ref.invalidate(financeEntriesProvider);
      messenger.showSnackBar(SnackBar(content: Text('${_kind.noun} ${_entry == null ? 'added' : 'saved'}')));
      if (mounted) _back();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save: ${apiErrorText(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(final BuildContext context) {
    final bool king = ref.watch(canSwitchStoreProvider);
    final List<StoreRef> stores = ref.watch(myStoresProvider).valueOrNull ?? const [];
    final AsyncValue<List<FinanceCategory>> categoriesAsync = ref.watch(financeCategoriesProvider(_kind));
    final List<FinanceCategory> categories = [
      for (final c in categoriesAsync.valueOrNull ?? const <FinanceCategory>[])
        if (c.active || c.id == _category) c,
    ];
    final bool canSave = !categoriesAsync.isLoading;
    final int? storeValue = _store ?? ref.watch(inventoryStoreIdProvider);
    InputDecoration deco(final String label) => InputDecoration(labelText: label, border: const OutlineInputBorder());
    return FormPage(
      title: _entry == null ? 'New ${_kind.noun.toLowerCase()}' : 'Edit ${_entry!.number ?? _kind.noun.toLowerCase()}',
      backLabel: _kind.title,
      onBack: _back,
      onSave: canSave ? _save : null,
      saving: _saving,
      error: _error,
      main: [
        FormSection(
          title: 'Details',
          icon: Icons.receipt_long_outlined,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FieldGrid(children: [
              TextField(
                key: const ValueKey('finance-date'),
                controller: _date,
                decoration: deco('Date *').copyWith(suffixIcon: IconButton(tooltip: 'Pick a date', icon: const Icon(Icons.calendar_month), onPressed: _pickDate)),
              ),
              DropdownButtonFormField<int>(
                key: ValueKey('finance-form-category-${categories.length}'),
                initialValue: categories.any((c) => c.id == _category) ? _category : null,
                isExpanded: true,
                hint: const Text('Choose a category'),
                decoration: deco('Category *'),
                items: [for (final c in categories) DropdownMenuItem(value: c.id, child: Text(c.nameEn))],
                onChanged: (v) => setState(() => _category = v),
              ),
              if (_kind == FinanceKind.income) TextField(key: const ValueKey('finance-payer'), controller: _payer, decoration: deco('Payer')),
              TextField(
                key: const ValueKey('finance-amount'),
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: deco('Amount *'),
              ),
            ]),
            const SizedBox(height: 16),
            TextField(key: const ValueKey('finance-description'), controller: _description, decoration: deco('Description *')),
            const SizedBox(height: 16),
            TextField(key: const ValueKey('finance-note'), controller: _note, minLines: 2, maxLines: 4, decoration: deco('Note')),
          ]),
        ),
      ],
      side: [
        FormSection(
          title: 'Store',
          icon: Icons.store_outlined,
          child: king
              ? DropdownButtonFormField<int>(
                  key: ValueKey('finance-store-${stores.length}'),
                  initialValue: storeValue == _companyWide || stores.any((s) => s.id == storeValue) ? storeValue : null,
                  isExpanded: true,
                  hint: const Text('Choose a store'),
                  decoration: deco('Belongs to *'),
                  items: [
                    const DropdownMenuItem(value: _companyWide, child: Text('Company-wide (no single store)')),
                    for (final s in stores) DropdownMenuItem(value: s.id, child: Text(s.name)),
                  ],
                  onChanged: (v) => setState(() => _store = v),
                )
              : InputDecorator(
                  key: const ValueKey('finance-store-locked'),
                  decoration: const InputDecoration(labelText: 'Store', border: OutlineInputBorder(), prefixIcon: Icon(Icons.lock_outline, size: 18)),
                  child: const InventoryStoreBar(),
                ),
        ),
        FormSection(
          title: 'Payment',
          icon: Icons.payments_outlined,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DropdownButtonFormField<String>(
              key: const ValueKey('finance-method'),
              initialValue: financePaymentMethods.contains(_method) ? _method : 'OTHER',
              isExpanded: true,
              decoration: deco('Paid by'),
              items: [for (final m in financePaymentMethods) DropdownMenuItem(value: m, child: Text(m.replaceAll('_', ' ')))],
              onChanged: (v) => setState(() => _method = v ?? 'CASH'),
            ),
            const SizedBox(height: 16),
            TextField(key: const ValueKey('finance-reference'), controller: _reference, decoration: deco('Reference (receipt, transfer no.)')),
          ]),
        ),
      ],
    );
  }
}
