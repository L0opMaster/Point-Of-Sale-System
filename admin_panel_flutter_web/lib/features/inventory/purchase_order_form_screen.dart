import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/session_provider.dart';
import '../../core/widgets/form_page.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../shell/nav_state.dart';
import 'inventory_api.dart';
import 'inventory_scope.dart';
import 'line_items.dart';

/// New Purchase Order (INV_PURCHASES_CREATE), ported from the POS's `CreatePurchaseOrder` as a desktop form: the lines (purchasable products,
/// quantity, unit cost) on the left; the supplier, the store, the expected arrival, the tax rate and notes on the right. The server decides
/// the new order's first status (SUBMITTED today) and the message says which; approving and the rest happen on the list.
///
/// * The supplier list is the shared read (INV_PURCHASES_VIEW opens it), so whoever may create an order can pick its supplier.
/// * The order belongs to ONE store (inventory_scope.dart): the store picked in the App Bar for top management, their own for a branch manager.
class PurchaseOrderFormScreen extends ConsumerStatefulWidget {
  const PurchaseOrderFormScreen({super.key});

  @override
  ConsumerState<PurchaseOrderFormScreen> createState() => _PurchaseOrderFormScreenState();
}

class _PurchaseOrderFormScreenState extends ConsumerState<PurchaseOrderFormScreen> {
  final List<LineDraft> _lines = [];
  final TextEditingController _notes = TextEditingController();
  final TextEditingController _tax = TextEditingController(text: '0');
  int? _supplier;
  DateTime? _expected;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _notes.dispose();
    _tax.dispose();
    super.dispose();
  }

  void _back() => ref.read(currentRouteProvider.notifier).state = 'purchase-orders';

  Future<void> _save() async {
    final int? store = ref.read(inventoryStoreIdProvider);
    final String? problem = _supplier == null
        ? 'Choose a supplier.'
        : (store == null ? 'A purchase order belongs to one store: pick it first.' : lineProblem(_lines, withCost: true));
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      final PurchaseOrder created = await createPurchaseOrder(ref.read(authServiceProvider), {
        'supplierId': _supplier,
        'storeId': store,
        if (_expected != null) 'expectedArrival': isoDate(_expected!),
        'taxRate': (double.tryParse(_tax.text.trim()) ?? 0) / 100,
        if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
        'lines': [for (final l in _lines) {'productId': l.product.id, 'quantity': l.qty, 'unitCost': l.cost}],
      });
      ref.invalidate(purchaseOrdersProvider);
      messenger.showSnackBar(SnackBar(content: Text('Purchase order ${created.reference ?? '#${created.id}'} saved (${created.status})')));
      if (mounted) _back();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save: ${apiErrorText(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(final BuildContext context) {
    final List<Supplier> suppliers = [for (final s in ref.watch(suppliersProvider).valueOrNull ?? const <Supplier>[]) if (s.active) s];
    final bool canSave = ref.watch(currentUserProvider)?.can('INV_PURCHASES_CREATE') ?? false;
    return FormPage(
      title: 'New purchase order',
      backLabel: 'Purchase orders',
      onBack: _back,
      onSave: canSave ? _save : null,
      saveLabel: 'Save order',
      saving: _saving,
      error: _error,
      main: [
        FormSection(
          title: 'Lines',
          icon: Icons.list_alt,
          child: LineItemsEditor(lines: _lines, withCost: true, only: (p) => p.purchasable, onChanged: () => setState(() {})),
        ),
      ],
      side: [
        FormSection(
          title: 'Order',
          icon: Icons.receipt_long_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<int>(
                key: ValueKey('po-supplier-${suppliers.length}'),
                initialValue: suppliers.any((s) => s.id == _supplier) ? _supplier : null,
                isExpanded: true,
                hint: const Text('Choose a supplier'),
                decoration: const InputDecoration(labelText: 'Supplier *', border: OutlineInputBorder()),
                items: [for (final s in suppliers) DropdownMenuItem(value: s.id, child: Text(s.name, overflow: TextOverflow.ellipsis))],
                onChanged: (v) => setState(() => _supplier = v),
              ),
              const SizedBox(height: 16),
              const InventoryStoreBar(),
              const SizedBox(height: 16),
              FieldGrid(children: [
                InkWell(
                  key: const ValueKey('po-expected'),
                  onTap: () async {
                    final DateTime now = DateTime.now();
                    final DateTime? picked = await showDatePicker(context: context, initialDate: _expected ?? now, firstDate: now, lastDate: DateTime(now.year + 2));
                    if (picked != null && mounted) setState(() => _expected = picked);
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: 'Expected arrival', border: OutlineInputBorder(), suffixIcon: Icon(Icons.calendar_today_outlined, size: 18)),
                    child: Text(_expected == null ? 'Not set' : isoDate(_expected!)),
                  ),
                ),
                TextField(
                  key: const ValueKey('po-tax'),
                  controller: _tax,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Tax rate (%)', border: OutlineInputBorder()),
                ),
              ]),
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('po-notes'),
                controller: _notes,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Notes for the supplier', border: OutlineInputBorder()),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
