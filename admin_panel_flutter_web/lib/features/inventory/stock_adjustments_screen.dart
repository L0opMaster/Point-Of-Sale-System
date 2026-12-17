import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/form_page.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../shell/nav_registry.dart';
import '../shell/nav_state.dart';
import 'inventory_api.dart';
import 'inventory_insights_api.dart';
import 'inventory_scope.dart';
import 'line_items.dart';
import 'movements_table.dart';

/// Stock Adjustments (INV_ADJUSTMENTS_VIEW), ported from the POS's `StockAdjustmentsScreen`: the stock changes
/// people posted by hand (ADJUSTMENT, STOCK_IN), newest first, scoped like every inventory read. "New adjustment" (INV_ADJUSTMENTS_CREATE)
/// opens [StockAdjustmentFormScreen].
class StockAdjustmentsScreen extends ConsumerStatefulWidget {
  const StockAdjustmentsScreen({super.key});

  @override
  ConsumerState<StockAdjustmentsScreen> createState() => _StockAdjustmentsScreenState();
}

class _StockAdjustmentsScreenState extends ConsumerState<StockAdjustmentsScreen> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<List<StockMovement>> movements = ref.watch(movementsProvider);
    final InventoryReadScope scope = ref.watch(inventoryReadScopeProvider);
    final filters = <Widget>[
      SizedBox(
        width: 320,
        child: TextField(
          key: const ValueKey('adjustments-search'),
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), prefixIcon: Icon(Icons.search), hintText: 'Product or reason...'),
        ),
      ),
    ];
    final actions = [
      if (canAdjustStock(ref.watch(currentUserProvider)))
        FilledButton.icon(
          key: const ValueKey('adjustment-new'),
          onPressed: () => openForm(ref, NavRegistry.adjustmentForm),
          icon: const Icon(Icons.tune),
          label: const Text('New adjustment'),
        ),
      IconButton(key: const ValueKey('adjustments-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(movementsProvider), icon: const Icon(Icons.refresh)),
    ];
    return movements.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        actions: actions,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the adjustments', body: apiErrorText(e), onRetry: () => ref.invalidate(movementsProvider)),
      ),
      data: (all) {
        final manual = [for (final m in all) if (manualMovementTypes.contains(m.type)) m];
        final String needle = _search.text.trim().toLowerCase();
        final visible = [
          for (final m in manual)
            if (needle.isEmpty || m.productName.toLowerCase().contains(needle) || (m.reason ?? '').toLowerCase().contains(needle)) m,
        ];
        if (visible.isEmpty) {
          return DataView(filters: filters, actions: actions, child: DataViewMessage(key: const ValueKey('adjustments-empty'), icon: Icons.tune, title: manual.isEmpty ? 'No adjustment yet' : 'No adjustment matches'));
        }
        return DataView(filters: filters, actions: actions, child: MovementsTable(rows: visible, total: manual.length, storeColumn: scope.allStores, noun: 'adjustments'));
      },
    );
  }
}

/// New Stock Adjustment, as a desktop form: the products and quantities on the left; the store, whether stock is added or removed, the
/// reason and a note on the right. Each line is posted as its own adjustment (`POST /api/inventory/stocks/adjust`, a signed change); a line
/// the server refuses (stock below zero, a fraction of a whole-number unit) stops the run and says which lines were already posted.
///
/// The store obeys the store rule (inventory_scope.dart): top management adjust the store picked in the App Bar (on "All stores" they are
/// asked to pick one); a branch manager adjusts their own store only.
class StockAdjustmentFormScreen extends ConsumerStatefulWidget {
  const StockAdjustmentFormScreen({super.key});

  @override
  ConsumerState<StockAdjustmentFormScreen> createState() => _StockAdjustmentFormScreenState();
}

class _StockAdjustmentFormScreenState extends ConsumerState<StockAdjustmentFormScreen> {
  final List<LineDraft> _lines = [];
  final TextEditingController _note = TextEditingController();
  bool _add = true;
  String _reason = adjustmentReasons.first;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _note.dispose();
    super.dispose();
  }

  void _back() => ref.read(currentRouteProvider.notifier).state = 'stock-adjustments';

  Future<void> _save() async {
    final int? store = ref.read(inventoryStoreIdProvider);
    final String? problem = store == null ? 'Choose the store to adjust first.' : lineProblem(_lines);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final AuthService auth = ref.read(authServiceProvider);
    final String reason = _note.text.trim().isEmpty ? _reason : '$_reason: ${_note.text.trim()}';
    final List<String> posted = [];
    final messenger = ScaffoldMessenger.of(context);
    try {
      for (final LineDraft l in [..._lines]) {
        await postAdjustment(auth, storeId: store!, productId: l.product.id, delta: _add ? l.qty : -l.qty, reason: reason);
        posted.add(l.product.nameEn);
        _lines.remove(l);
        l.dispose();
      }
      ref.invalidate(movementsProvider);
      ref.invalidate(stockRowsProvider);
      messenger.showSnackBar(SnackBar(content: Text('${posted.length} adjustment${posted.length == 1 ? '' : 's'} posted')));
      if (mounted) _back();
    } catch (e) {
      ref.invalidate(movementsProvider);
      ref.invalidate(stockRowsProvider);
      if (mounted) {
        setState(() => _error = [
              'Could not post ${_lines.isEmpty ? 'the adjustment' : _lines.first.product.nameEn}: ${apiErrorText(e)}',
              if (posted.isNotEmpty) 'Already posted (removed from the form): ${posted.join(', ')}.',
            ].join(' '));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(final BuildContext context) {
    final bool king = ref.watch(canSwitchStoreProvider);
    return FormPage(
      title: 'New stock adjustment',
      backLabel: 'Stock Adjustments',
      onBack: _back,
      onSave: _save,
      saveLabel: 'Post adjustment',
      saving: _saving,
      error: _error,
      main: [
        FormSection(
          title: 'Products',
          icon: Icons.list_alt,
          child: LineItemsEditor(lines: _lines, only: (p) => p.trackInventory, onChanged: () => setState(() {})),
        ),
      ],
      side: [
        FormSection(
          title: 'Adjustment',
          icon: Icons.tune,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (king) const InventoryStoreBar() else InputDecorator(
                key: const ValueKey('adjustment-store-locked'),
                decoration: const InputDecoration(labelText: 'Store', border: OutlineInputBorder(), prefixIcon: Icon(Icons.lock_outline, size: 18)),
                child: const InventoryStoreBar(),
              ),
              const SizedBox(height: 16),
              SegmentedButton<bool>(
                key: const ValueKey('adjustment-direction'),
                segments: const [
                  ButtonSegment(value: true, label: Text('Add to stock'), icon: Icon(Icons.add)),
                  ButtonSegment(value: false, label: Text('Remove from stock'), icon: Icon(Icons.remove)),
                ],
                selected: {_add},
                onSelectionChanged: (s) => setState(() => _add = s.first),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                key: const ValueKey('adjustment-reason'),
                initialValue: _reason,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Reason', border: OutlineInputBorder()),
                items: [for (final r in adjustmentReasons) DropdownMenuItem(value: r, child: Text(r))],
                onChanged: (v) => setState(() => _reason = v ?? _reason),
              ),
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('adjustment-note'),
                controller: _note,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Note', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              Text(
                _add ? 'Each quantity is ADDED to the store\'s stock.' : 'Each quantity is TAKEN from the store\'s stock; it cannot go below zero.',
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
