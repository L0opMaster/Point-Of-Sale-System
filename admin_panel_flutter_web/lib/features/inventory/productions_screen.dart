import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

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
import 'production_api.dart';

String _q(final double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

/// Productions (INV_PRODUCTION_VIEW), ported from the POS's `ProductionsScreen`: two tabs - the production orders as a wide table with the
/// actions each status and right allow (start takes the components out of stock, complete puts the output in, cancel returns what was
/// taken), and the recipes (read-only here: recipes are still edited on the POS). Orders are scoped like every inventory read; "New
/// production" (INV_PRODUCTION_CREATE) opens [ProductionFormScreen].
class ProductionsScreen extends ConsumerStatefulWidget {
  const ProductionsScreen({super.key});

  @override
  ConsumerState<ProductionsScreen> createState() => _ProductionsScreenState();
}

class _ProductionsScreenState extends ConsumerState<ProductionsScreen> {
  String? _status;

  Future<void> _run(final ProductionOrder o, final String action) async {
    final AuthService auth = ref.read(authServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    final String label = o.number ?? '#${o.id}';
    try {
      switch (action) {
        case 'start':
          await startProduction(auth, o.id);
        case 'complete':
          final (double, double, String)? r = await showDialog<(double, double, String)>(context: context, builder: (_) => _CompleteDialog(order: o));
          if (r == null) return;
          await completeProduction(auth, o.id, produced: r.$1, waste: r.$2, notes: r.$3);
        case 'cancel':
          final String? reason = await showDialog<String>(context: context, builder: (_) => _CancelDialog(order: o));
          if (reason == null) return;
          await cancelProduction(auth, o.id, reason: reason);
      }
      messenger.showSnackBar(SnackBar(content: Text('$label: $action done')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorText(e))));
    }
    ref.invalidate(productionOrdersProvider);
    ref.invalidate(stockRowsProvider);
    ref.invalidate(movementsProvider);
  }

  @override
  Widget build(final BuildContext context) => DefaultTabController(
        length: 2,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const TabBar(
              key: ValueKey('production-tabs'),
              tabAlignment: TabAlignment.start,
              isScrollable: true,
              tabs: [Tab(text: 'Production orders'), Tab(text: 'Recipes')],
            ),
            Expanded(child: TabBarView(children: [_orders(), const _RecipesTab()])),
          ],
        ),
      );

  Widget _orders() {
    final AdminUser? me = ref.watch(currentUserProvider);
    final AsyncValue<List<ProductionOrder>> orders = ref.watch(productionOrdersProvider);
    final InventoryReadScope scope = ref.watch(inventoryReadScopeProvider);
    final filters = <Widget>[
      SizedBox(
        width: 220,
        child: DropdownButtonFormField<String>(
          key: const ValueKey('production-status'),
          initialValue: _status ?? '',
          isExpanded: true,
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), prefixIcon: Icon(Icons.filter_list, size: 18)),
          items: [
            const DropdownMenuItem(value: '', child: Text('Every status')),
            for (final s in ['DRAFT', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED']) DropdownMenuItem(value: s, child: Text(s.replaceAll('_', ' '))),
          ],
          onChanged: (v) => setState(() => _status = (v == null || v.isEmpty) ? null : v),
        ),
      ),
    ];
    final actions = [
      if (me?.can('INV_PRODUCTION_CREATE') == true)
        FilledButton.icon(
          key: const ValueKey('production-new'),
          onPressed: () => openForm(ref, NavRegistry.productionForm),
          icon: const Icon(Icons.precision_manufacturing_outlined),
          label: const Text('New production'),
        ),
      IconButton(key: const ValueKey('production-refresh'), tooltip: 'Refresh', onPressed: () => ref.invalidate(productionOrdersProvider), icon: const Icon(Icons.refresh)),
    ];
    return orders.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        actions: actions,
        child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the production orders', body: apiErrorText(e), onRetry: () => ref.invalidate(productionOrdersProvider)),
      ),
      data: (all) {
        final visible = [for (final o in all) if (_status == null || o.status == _status) o];
        if (visible.isEmpty) {
          return DataView(filters: filters, actions: actions, child: DataViewMessage(key: const ValueKey('production-empty'), icon: Icons.precision_manufacturing_outlined, title: all.isEmpty ? 'No production order yet' : 'No order matches'));
        }
        return DataView(
          filters: filters,
          actions: actions,
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                key: const ValueKey('production-table'),
                columns: [
                  const DataColumn(label: Text('Order')),
                  const DataColumn(label: Text('Recipe')),
                  if (scope.allStores) const DataColumn(label: Text('Store')),
                  const DataColumn(label: Text('Status')),
                  const DataColumn(label: Text('Planned'), numeric: true),
                  const DataColumn(label: Text('Produced'), numeric: true),
                  const DataColumn(label: Text('Waste'), numeric: true),
                  const DataColumn(label: Text('Yield'), numeric: true),
                  const DataColumn(label: Text('')),
                ],
                rows: [
                  for (final o in visible)
                    DataRow(cells: [
                      DataCell(Text(o.number ?? '#${o.id}', style: const TextStyle(fontWeight: FontWeight.w600))),
                      DataCell(Text(o.recipeName)),
                      if (scope.allStores) DataCell(Text(o.storeName ?? '—')),
                      DataCell(Chip(visualDensity: VisualDensity.compact, label: Text(o.status.replaceAll('_', ' '), style: const TextStyle(fontSize: 12)))),
                      DataCell(Text(_q(o.planned))),
                      DataCell(Text(o.produced == null ? '—' : _q(o.produced!))),
                      DataCell(Text(o.waste == null ? '—' : _q(o.waste!))),
                      DataCell(Text(o.yieldPercent == null ? '—' : '${o.yieldPercent!.toStringAsFixed(1)}%')),
                      DataCell(Wrap(spacing: 4, children: [
                        for (final a in productionActions[o.status] ?? const <String>[])
                          if (canRunProduction(me, a))
                            TextButton(key: ValueKey('production-$a-${o.id}'), onPressed: () => _run(o, a), child: Text('${a[0].toUpperCase()}${a.substring(1)}')),
                      ])),
                    ]),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RecipesTab extends ConsumerWidget {
  const _RecipesTab();

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final AsyncValue<List<Recipe>> recipes = ref.watch(recipesProvider);
    return recipes.when(
      loading: () => const DataView(filters: [], child: Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(filters: const [], child: DataViewMessage(icon: Icons.cloud_off_outlined, title: 'Could not load the recipes', body: apiErrorText(e), onRetry: () => ref.invalidate(recipesProvider))),
      data: (all) => DataView(
        filters: const [Text('Recipes are edited on the POS; here they are listed with what one batch takes.')],
        child: all.isEmpty
            ? const DataViewMessage(icon: Icons.menu_book_outlined, title: 'No recipe yet')
            : Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: DataTable(
                  key: const ValueKey('recipes-table'),
                  columns: const [
                    DataColumn(label: Text('Recipe')),
                    DataColumn(label: Text('Makes')),
                    DataColumn(label: Text('Components')),
                    DataColumn(label: Text('Status')),
                  ],
                  rows: [
                    for (final r in all)
                      DataRow(cells: [
                        DataCell(Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                        DataCell(Text('${_q(r.outputQuantity)} × ${r.outputProductName}')),
                        DataCell(Text(r.lines.map((l) => '${_q(l.quantity)}${l.unit == null ? '' : ' ${l.unit}'} ${l.productName}').join(', '))),
                        DataCell(Text(r.active ? 'Active' : 'Inactive')),
                      ]),
                  ],
                ),
              ),
      ),
    );
  }
}

class _CompleteDialog extends StatefulWidget {
  const _CompleteDialog({required this.order});

  final ProductionOrder order;

  @override
  State<_CompleteDialog> createState() => _CompleteDialogState();
}

class _CompleteDialogState extends State<_CompleteDialog> {
  late final TextEditingController _produced = TextEditingController(text: _q(widget.order.planned));
  final TextEditingController _waste = TextEditingController(text: '0');
  final TextEditingController _notes = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _produced.dispose();
    _waste.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _ok() {
    final double? produced = double.tryParse(_produced.text.trim());
    final double? waste = double.tryParse(_waste.text.trim().isEmpty ? '0' : _waste.text.trim());
    if (produced == null || produced < 0 || waste == null || waste < 0) {
      setState(() => _error = 'Enter the produced and wasted quantities (zero or more).');
      return;
    }
    Navigator.of(context).pop((produced, waste, _notes.text));
  }

  @override
  Widget build(final BuildContext context) => HeaderedAlertDialog(
        key: const ValueKey('production-complete-dialog'),
        title: Text('Complete ${widget.order.number ?? '#${widget.order.id}'}'),
        content: SizedBox(
          width: 520,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FieldGrid(children: [
              TextField(key: const ValueKey('production-produced'), controller: _produced, decoration: InputDecoration(labelText: 'Produced (planned ${_q(widget.order.planned)})', border: const OutlineInputBorder())),
              TextField(key: const ValueKey('production-waste'), controller: _waste, decoration: const InputDecoration(labelText: 'Waste', border: OutlineInputBorder())),
            ]),
            const SizedBox(height: 16),
            TextField(controller: _notes, decoration: const InputDecoration(labelText: 'Notes', border: OutlineInputBorder())),
            if (_error != null) ...[const SizedBox(height: 12), Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(key: const ValueKey('production-complete-confirm'), onPressed: _ok, child: const Text('Complete: put the output into stock')),
        ],
      );
}

class _CancelDialog extends StatefulWidget {
  const _CancelDialog({required this.order});

  final ProductionOrder order;

  @override
  State<_CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends State<_CancelDialog> {
  final TextEditingController _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) => HeaderedAlertDialog(
        title: Text('Cancel ${widget.order.number ?? '#${widget.order.id}'}?'),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.order.status == 'IN_PROGRESS'
                ? 'The components already taken out of stock are put back.'
                : 'Nothing has left stock yet.'),
            const SizedBox(height: 12),
            TextField(key: const ValueKey('production-cancel-reason'), controller: _reason, decoration: const InputDecoration(labelText: 'Reason', border: OutlineInputBorder())),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Keep it')),
          FilledButton(key: const ValueKey('production-cancel-confirm'), onPressed: () => Navigator.of(context).pop(_reason.text), child: const Text('Cancel order')),
        ],
      );
}

/// New Production Order, as a desktop form: the recipe, how much to make and a note on the left; the store and the component check (are
/// the components in that store's stock for this quantity?) on the right. It saves a DRAFT order; nothing leaves stock until it is started.
///
/// The store obeys the store rule (inventory_scope.dart): the App Bar's store for top management (asked to pick one on "All stores"), a
/// branch manager's own.
class ProductionFormScreen extends ConsumerStatefulWidget {
  const ProductionFormScreen({super.key});

  @override
  ConsumerState<ProductionFormScreen> createState() => _ProductionFormScreenState();
}

class _ProductionFormScreenState extends ConsumerState<ProductionFormScreen> {
  int? _recipe;
  final TextEditingController _planned = TextEditingController(text: '1');
  final TextEditingController _notes = TextEditingController();
  (bool, List<ComponentAvailability>)? _check;
  bool _checking = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _planned.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _back() => ref.read(currentRouteProvider.notifier).state = 'productions';

  String? _problem(final int? store) {
    if (store == null) return 'Choose the store that produces first.';
    if (_recipe == null) return 'Choose a recipe.';
    final double? q = double.tryParse(_planned.text.trim());
    if (q == null || q <= 0) return 'The quantity to make must be above zero.';
    return null;
  }

  Future<void> _runCheck() async {
    final int? store = ref.read(inventoryStoreIdProvider);
    final String? problem = _problem(store);
    if (problem != null) return setState(() => _error = problem);
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final r = await checkAvailability(ref.read(authServiceProvider), recipeId: _recipe!, storeId: store!, quantity: double.parse(_planned.text.trim()));
      if (mounted) setState(() => _check = r);
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorText(e));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _save() async {
    final int? store = ref.read(inventoryStoreIdProvider);
    final String? problem = _problem(store);
    if (problem != null) return setState(() => _error = problem);
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await createProductionOrder(ref.read(authServiceProvider), recipeId: _recipe!, storeId: store!, planned: double.parse(_planned.text.trim()), notes: _notes.text);
      ref.invalidate(productionOrdersProvider);
      messenger.showSnackBar(const SnackBar(content: Text('Production order created: start it to take the components out of stock')));
      if (mounted) _back();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save: ${apiErrorText(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(final BuildContext context) {
    final List<Recipe> recipes = [for (final r in ref.watch(recipesProvider).valueOrNull ?? const <Recipe>[]) if (r.active) r];
    final Recipe? picked = recipes.where((r) => r.id == _recipe).firstOrNull;
    final bool king = ref.watch(canSwitchStoreProvider);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return FormPage(
      title: 'New production order',
      backLabel: 'Productions',
      onBack: _back,
      onSave: _save,
      saveLabel: 'Create order',
      saving: _saving,
      error: _error,
      main: [
        FormSection(
          title: 'What to make',
          icon: Icons.menu_book_outlined,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FieldGrid(children: [
              DropdownButtonFormField<int>(
                key: ValueKey('production-recipe-${recipes.length}'),
                initialValue: picked?.id,
                isExpanded: true,
                hint: const Text('Choose a recipe'),
                decoration: const InputDecoration(labelText: 'Recipe *', border: OutlineInputBorder()),
                items: [for (final r in recipes) DropdownMenuItem(value: r.id, child: Text(r.name))],
                onChanged: (v) => setState(() {
                  _recipe = v;
                  _check = null;
                }),
              ),
              TextField(
                key: const ValueKey('production-planned'),
                controller: _planned,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() => _check = null),
                decoration: InputDecoration(labelText: 'Quantity to make *', border: const OutlineInputBorder(), suffixText: picked?.outputProductName),
              ),
            ]),
            if (picked != null) ...[
              const SizedBox(height: 16),
              Text('One batch: ${_q(picked.outputQuantity)} × ${picked.outputProductName}, from', style: TextStyle(color: scheme.onSurfaceVariant)),
              const SizedBox(height: 4),
              for (final l in picked.lines) Text('• ${_q(l.quantity)}${l.unit == null ? '' : ' ${l.unit}'} ${l.productName}'),
            ],
            const SizedBox(height: 16),
            TextField(key: const ValueKey('production-notes'), controller: _notes, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'Notes', border: OutlineInputBorder())),
          ]),
        ),
      ],
      side: [
        FormSection(
          title: 'Store and components',
          icon: Icons.store_outlined,
          trailing: OutlinedButton.icon(
            key: const ValueKey('production-check'),
            onPressed: _checking ? null : _runCheck,
            icon: _checking ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.fact_check_outlined),
            label: const Text('Check stock'),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (king) const InventoryStoreBar() else InputDecorator(
              key: const ValueKey('production-store-locked'),
              decoration: const InputDecoration(labelText: 'Store', border: OutlineInputBorder(), prefixIcon: Icon(Icons.lock_outline, size: 18)),
              child: const InventoryStoreBar(),
            ),
            const SizedBox(height: 16),
            if (_check == null)
              Text('Check stock shows whether the store has every component for this quantity.', style: TextStyle(color: scheme.onSurfaceVariant))
            else ...[
              Text(
                _check!.$1 ? 'Every component is in stock.' : 'Some components are short: the order can be saved, but starting it will fail.',
                key: const ValueKey('production-check-result'),
                style: TextStyle(color: _check!.$1 ? Colors.green.shade700 : scheme.error, fontWeight: FontWeight.w600),
              ),
              DataTable(
                columnSpacing: 16,
                horizontalMargin: 0,
                columns: const [
                  DataColumn(label: Text('Component')),
                  DataColumn(label: Text('Needed'), numeric: true),
                  DataColumn(label: Text('On hand'), numeric: true),
                ],
                rows: [
                  for (final c in _check!.$2)
                    DataRow(cells: [
                      DataCell(Text(c.productName)),
                      DataCell(Text('${_q(c.required)}${c.unit == null ? '' : ' ${c.unit}'}')),
                      DataCell(Text(_q(c.onHand), style: TextStyle(color: c.sufficient ? null : scheme.error))),
                    ]),
                ],
              ),
            ],
          ]),
        ),
      ],
    );
  }
}
