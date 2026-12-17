import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/store_scoped_reads.dart';
import '../../../core/utils/financial_access.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/widgets/dialog_header.dart';
import '../models/finance_models.dart';
import '../services/finance_service.dart';

/// Add or edit one expense / other-income entry. Returns the entry to save, or
/// null if cancelled. New categories can be added without leaving the form.
Future<FinanceEntry?> showFinanceEntryDialog(
  BuildContext context, {
  required FinanceKind kind,
  FinanceEntry? existing,
  String? initialDate,
}) {
  return showDialog<FinanceEntry>(
    context: context,
    builder: (_) => _FinanceEntryDialog(
      kind: kind,
      existing: existing,
      initialDate: initialDate,
    ),
  );
}

class _FinanceEntryDialog extends ConsumerStatefulWidget {
  const _FinanceEntryDialog({
    required this.kind,
    this.existing,
    this.initialDate,
  });

  final FinanceKind kind;
  final FinanceEntry? existing;
  final String? initialDate;

  @override
  ConsumerState<_FinanceEntryDialog> createState() =>
      _FinanceEntryDialogState();
}

class _FinanceEntryDialogState extends ConsumerState<_FinanceEntryDialog> {
  final _descCtl = TextEditingController();
  final _amountCtl = TextEditingController();
  final _refCtl = TextEditingController();
  final _noteCtl = TextEditingController();
  final _payerCtl = TextEditingController();
  late DateTime _date;
  String _method = 'CASH';
  int? _categoryId;
  List<FinanceCategory> _categories = const [];
  bool _loadingCategories = true;
  // the store of the entry: a store id, or -1 = company-wide (only offered to a user with access to every store)
  static const int _companyWideChoice = -1;
  List<({int id, String name})> _stores = const [];
  int? _storeChoice;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _date = DateTime.tryParse(e?.date ?? widget.initialDate ?? '') ??
        DateTime.now();
    if (e != null) {
      _descCtl.text = e.description;
      _amountCtl.text = e.amount == e.amount.roundToDouble()
          ? e.amount.toStringAsFixed(0)
          : e.amount.toString();
      _refCtl.text = e.reference;
      _noteCtl.text = e.note;
      _payerCtl.text = e.payerName;
      final normalizedMethod = e.paymentMethod.trim().toUpperCase();
      _method = normalizedMethod.isEmpty ? 'CASH' : normalizedMethod;
      _categoryId = e.categoryId;
    }
    if (e != null) {
      _storeChoice = e.companyWide ? _companyWideChoice : e.storeId;
    }
    _loadCategories();
    _loadStores();
  }

  /// The inline "New category" button needs the section's CATEGORIES_MANAGE: adding an entry does not include it.
  bool get _canManageCategories {
    final user = ref.watch(currentUserProvider);
    return widget.kind == FinanceKind.expense
        ? FinancialAccess.canManageExpenseCategories(user)
        : FinancialAccess.canManageOtherIncomeCategories(user);
  }

  bool get _mayChooseCompanyWide => ref.read(storePolicyProvider).allStoresAccess;

  /// The stores the user may put an entry in. With one store and no company-wide right there is nothing to choose, so nothing is shown and
  /// nothing sent: the server uses the caller's own store.
  Future<void> _loadStores() async {
    try {
      final rows = await ref.read(apiServiceProvider).get<List<dynamic>>('/api/users/me/stores');
      final stores = rows
          .whereType<Map<String, dynamic>>()
          .map((m) => (id: (m['id'] as num).toInt(), name: '${m['name'] ?? m['storeName'] ?? ''}'))
          .toList();
      if (!mounted) return;
      setState(() {
        _stores = stores;
        if (_storeChoice == null && (stores.length > 1 || _mayChooseCompanyWide)) {
          final current = StoreScopedReads.currentStoreId;
          _storeChoice = stores.any((s) => s.id == current) ? current : (stores.isEmpty ? null : stores.first.id);
        }
      });
    } catch (_) {
      // no list of stores: the form simply sends none and the server uses the caller's own store
    }
  }

  bool get _showStoreChoice => _stores.length > 1 || (_mayChooseCompanyWide && _stores.isNotEmpty);

  @override
  void dispose() {
    _descCtl.dispose();
    _amountCtl.dispose();
    _refCtl.dispose();
    _noteCtl.dispose();
    _payerCtl.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    try {
      final list =
          await ref.read(financeServiceProvider).categories(widget.kind);
      if (!mounted) return;
      setState(() {
        _categories = list;
        _loadingCategories = false;
        if (_categoryId == null && list.isNotEmpty) _categoryId = list.first.id;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingCategories = false;
        _error = '$e';
      });
    }
  }

  Future<void> _addCategory() async {
    final l10n = context.l10n;
    final en = TextEditingController();
    final km = TextEditingController();
    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => HeaderedAlertDialog(
        title: Text(l10n.financeNewCategory),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: en,
              autofocus: true,
              decoration: InputDecoration(
                labelText: l10n.financeCategoryNameEn,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: km,
              decoration: InputDecoration(
                labelText: l10n.financeCategoryNameKm,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.commonSave),
          ),
        ],
      ),
    );
    final nameEn = en.text.trim();
    // Khmer is optional here: fall back to the English name rather than refuse.
    final nameKm = km.text.trim().isEmpty ? nameEn : km.text.trim();
    en.dispose();
    km.dispose();
    if (created != true || nameEn.isEmpty || !mounted) return;
    try {
      final category = await ref
          .read(financeServiceProvider)
          .createCategory(widget.kind, nameEn: nameEn, nameKm: nameKm);
      if (!mounted) return;
      setState(() {
        _categories = [..._categories, category];
        _categoryId = category.id;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked != null) setState(() => _date = picked);
  }

  String get _dateText =>
      '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';

  void _save() {
    final l10n = context.l10n;
    final amount = double.tryParse(_amountCtl.text.trim());
    String? error;
    if (_categoryId == null) {
      error = l10n.financeNoCategories;
    } else if (_descCtl.text.trim().isEmpty) {
      error = '${l10n.financeDescription}: ${l10n.financeRequired}';
    } else if (amount == null || amount < 0) {
      error = l10n.financeInvalidAmount;
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(
      FinanceEntry(
        id: widget.existing?.id,
        date: _dateText,
        categoryId: _categoryId!,
        description: _descCtl.text.trim(),
        amount: amount!,
        paymentMethod: _method,
        reference: _refCtl.text,
        note: _noteCtl.text,
        payerName: _payerCtl.text,
        storeId: _showStoreChoice && _storeChoice != null && _storeChoice != _companyWideChoice ? _storeChoice : null,
        companyWide: _showStoreChoice && _storeChoice == _companyWideChoice,
      ),
    );
  }

  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isExpense = widget.kind == FinanceKind.expense;
    final khmer = Localizations.localeOf(context).languageCode == 'km';
    return AlertDialog(
      clipBehavior: Clip.antiAlias,
      titlePadding: EdgeInsets.zero,
      title: DialogHeader(
        icon: isExpense ? Icons.receipt_long_outlined : Icons.savings_outlined,
        title: widget.existing == null
            ? (isExpense ? l10n.financeAddExpense : l10n.financeAddIncome)
            : (isExpense ? l10n.financeEditExpense : l10n.financeEditIncome),
        onClose: () => Navigator.of(context).pop(),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text('${l10n.financeDate}: $_dateText'),
              ),
              const SizedBox(height: 12),
              if (_loadingCategories)
                const LinearProgressIndicator()
              else
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        key: const ValueKey('finance-category'),
                        initialValue:
                            _categories.any((c) => c.id == _categoryId)
                                ? _categoryId
                                : null,
                        isExpanded: true,
                        decoration: _dec(l10n.financeCategory),
                        items: [
                          for (final c in _categories)
                            DropdownMenuItem(
                              value: c.id,
                              child: Text(c.name(khmer: khmer)),
                            ),
                        ],
                        onChanged: (v) => setState(() => _categoryId = v),
                      ),
                    ),
                    if (_canManageCategories)
                      IconButton(
                        key: const ValueKey('finance-new-category'),
                        tooltip: l10n.financeNewCategory,
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed: _addCategory,
                      ),
                  ],
                ),
              const SizedBox(height: 12),
              if (_showStoreChoice) ...[
                DropdownButtonFormField<int>(
                  key: const ValueKey('finance-store'),
                  initialValue: _storeChoice,
                  isExpanded: true,
                  decoration: _dec(l10n.financeStoreField),
                  items: [
                    for (final st in _stores) DropdownMenuItem<int>(value: st.id, child: Text(st.name)),
                    if (_mayChooseCompanyWide)
                      DropdownMenuItem<int>(value: _companyWideChoice, child: Text(l10n.financeCompanyWideOption)),
                  ],
                  onChanged: (v) => setState(() => _storeChoice = v),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                key: const ValueKey('finance-description'),
                controller: _descCtl,
                textCapitalization: TextCapitalization.sentences,
                decoration: _dec(l10n.financeDescription),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('finance-amount'),
                controller: _amountCtl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: _dec(l10n.financeAmount),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const ValueKey('finance-method'),
                initialValue: financePaymentMethods.contains(_method)
                    ? _method
                    : (_method.isNotEmpty ? _method : null),
                decoration: _dec(l10n.financePaymentMethod),
                items: [
                  for (final m in [
                    ...financePaymentMethods,
                    if (_method.isNotEmpty &&
                        !financePaymentMethods.contains(_method))
                      _method,
                  ])
                    DropdownMenuItem(
                      value: m,
                      child: Text(m.replaceAll('_', ' ')),
                    ),
                ],
                onChanged: (v) => setState(() => _method = v ?? 'CASH'),
              ),
              if (widget.kind.hasPayer) ...[
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('finance-payer'),
                  controller: _payerCtl,
                  decoration: _dec(l10n.financePayer),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('finance-reference'),
                controller: _refCtl,
                decoration: _dec(l10n.financeReference),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('finance-note'),
                controller: _noteCtl,
                decoration: _dec(l10n.financeNote),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: PosTheme.errorRed)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(onPressed: _save, child: Text(l10n.commonSave)),
      ],
    );
  }
}
