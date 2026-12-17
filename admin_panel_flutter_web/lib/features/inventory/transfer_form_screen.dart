import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';
import '../../core/widgets/form_page.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../shell/nav_state.dart';
import 'inventory_api.dart';
import 'inventory_scope.dart';
import 'line_items.dart';

/// New Cross-Store Transfer (INV_TRANSFERS_CREATE), ported from the POS's `CreateTransferOrder` as a desktop form: the lines (stock-tracked
/// products and quantities) on the left; from, to and notes on the right.
///
/// The SOURCE store obeys the store rule: top management send from any store (it starts on the App Bar's store); a branch manager sends from
/// their own store only - a locked field (inventory_scope.dart). The destination is any other store of `GET /api/stores/destinations`. The
/// server checks both again.
class TransferFormScreen extends ConsumerStatefulWidget {
  const TransferFormScreen({super.key});

  @override
  ConsumerState<TransferFormScreen> createState() => _TransferFormScreenState();
}

class _TransferFormScreenState extends ConsumerState<TransferFormScreen> {
  final List<LineDraft> _lines = [];
  final TextEditingController _notes = TextEditingController();
  int? _from; // top management's choice; a branch manager's is their store
  int? _to;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _notes.dispose();
    super.dispose();
  }

  void _back() => ref.read(currentRouteProvider.notifier).state = 'transfer-orders';

  int? _source() => ref.read(canSwitchStoreProvider) ? (_from ?? ref.read(inventoryStoreIdProvider)) : ref.read(inventoryStoreIdProvider);

  Future<void> _save() async {
    final int? from = _source();
    final String? problem = from == null
        ? 'Choose the store the stock leaves from.'
        : (_to == null ? 'Choose the store the stock goes to.' : (_to == from ? 'The two stores must differ.' : lineProblem(_lines)));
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
      await createTransfer(ref.read(authServiceProvider), {
        'fromStoreId': from,
        'toStoreId': _to,
        if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
        'lines': [for (final l in _lines) {'productId': l.product.id, 'quantity': l.qty}],
      });
      ref.invalidate(transfersProvider);
      messenger.showSnackBar(const SnackBar(content: Text('Transfer created: complete it when the stock has arrived')));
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
    // top management send from any of their stores (every store); the destinations are the server's list for transfer creators
    final List<StoreRef> stores = ref.watch(myStoresProvider).valueOrNull ?? const [];
    final List<StoreRef> destinations = ref.watch(transferDestinationsProvider).valueOrNull ?? const [];
    final int? from = king ? (_from ?? ref.watch(inventoryStoreIdProvider)) : ref.watch(inventoryStoreIdProvider);
    return FormPage(
      title: 'New transfer',
      backLabel: 'Transfers',
      onBack: _back,
      onSave: _save,
      saveLabel: 'Create transfer',
      saving: _saving,
      error: _error,
      main: [
        FormSection(
          title: 'Lines',
          icon: Icons.list_alt,
          child: LineItemsEditor(lines: _lines, only: (p) => p.trackInventory, onChanged: () => setState(() {})),
        ),
      ],
      side: [
        FormSection(
          title: 'Route',
          icon: Icons.alt_route,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (king)
                DropdownButtonFormField<int>(
                  key: ValueKey('transfer-from-${stores.length}'),
                  initialValue: stores.any((s) => s.id == from) ? from : null,
                  isExpanded: true,
                  hint: const Text('Choose a store'),
                  decoration: const InputDecoration(labelText: 'From *', border: OutlineInputBorder()),
                  items: [for (final s in stores) DropdownMenuItem(value: s.id, child: Text(s.name))],
                  onChanged: (v) => setState(() => _from = v),
                )
              else
                InputDecorator(
                  key: const ValueKey('transfer-from-locked'),
                  decoration: const InputDecoration(labelText: 'From', border: OutlineInputBorder(), prefixIcon: Icon(Icons.lock_outline, size: 18)),
                  child: from == null ? const InventoryStoreBar() : Text(ref.watch(inventoryStoreNameProvider) ?? 'Your store'),
                ),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                key: ValueKey('transfer-to-${destinations.length}-$from'),
                initialValue: _to != from && destinations.any((s) => s.id == _to) ? _to : null,
                isExpanded: true,
                hint: const Text('Choose a store'),
                decoration: const InputDecoration(labelText: 'To *', border: OutlineInputBorder()),
                items: [for (final s in destinations) if (s.id != from) DropdownMenuItem(value: s.id, child: Text(s.name))],
                onChanged: (v) => setState(() => _to = v),
              ),
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('transfer-notes'),
                controller: _notes,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Notes', border: OutlineInputBorder()),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
