import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/widgets/form_page.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../inventory/inventory_scope.dart';
import '../shell/nav_state.dart';
import 'catalog_api.dart';

const Map<String, String> _productTypes = {
  'SALE_ITEM': 'Sale Item',
  'STOCK_ITEM': 'Stock Item',
  'SERVICE': 'Service',
  'INGREDIENT': 'Ingredient',
  'CONVERSION_ONLY': 'Conversion Only',
};

/// Add / Edit Item, ported from the POS's `ProductFormScreen` as a desktop form: basic information (names, codes, category, type,
/// description) and the modifier groups on the left; pricing, units, inventory and status on the right.
///
/// * INITIAL STOCK is offered on a NEW item only to someone who may write stock - INV_ADJUSTMENTS_STOCK_IN: the server ignores the stock and its store for anyone else (`ProductController#mayWriteOpeningStock`). It goes to
///   the page's ONE store (inventory_scope.dart); editing an item shows its stock read-only (stock changes through adjustments).
/// * The cost of an existing item is shown, not edited: receipts own it (the server ignores it on a save).
class ProductFormScreen extends ConsumerStatefulWidget {
  const ProductFormScreen({super.key, this.product});

  final Product? product;

  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  late final TextEditingController _nameEn, _nameKm, _sku, _barcode, _price, _cost, _tax, _stock, _low, _image, _description;
  late bool _active, _sellable, _purchasable, _track, _taxEnabled;
  late int _categoryId;
  late String _type;
  int? _saleUnit, _purchaseUnit, _stockUnit;
  late Set<int> _groups;
  late double _currentCost;
  late bool _costUnset;
  bool _saving = false;
  String? _error;

  Product? get _editing => widget.product;
  bool get _isEdit => _editing != null;

  @override
  void initState() {
    super.initState();
    final Product? p = _editing;
    String n(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
    _nameEn = TextEditingController(text: p?.nameEn ?? '');
    _nameKm = TextEditingController(text: p?.nameKm ?? '');
    _sku = TextEditingController(text: p?.sku ?? '');
    _barcode = TextEditingController(text: p?.barcode ?? '');
    _price = TextEditingController(text: p == null ? '' : p.price.toStringAsFixed(2));
    _cost = TextEditingController(text: p == null || p.costUnset ? '' : p.cost.toStringAsFixed(2));
    _currentCost = p?.cost ?? 0;
    _costUnset = p?.costUnset ?? false;
    _tax = TextEditingController(text: p == null ? '' : n(p.taxRate * 100));
    _stock = TextEditingController(text: p == null ? '0' : n(p.stock));
    _low = TextEditingController(text: n(p?.lowStockThreshold ?? 5));
    _image = TextEditingController(text: p?.imageUrl ?? '');
    _description = TextEditingController(text: p?.description ?? '');
    _active = p?.active ?? true;
    _sellable = p?.sellable ?? true;
    _purchasable = p?.purchasable ?? false;
    _track = p?.trackInventory ?? false;
    _taxEnabled = p?.taxEnabled ?? false;
    _categoryId = p?.categoryId ?? 0;
    _type = _productTypes.containsKey(p?.productType) ? p!.productType : 'SALE_ITEM';
    _saleUnit = p?.saleUnitId;
    _purchaseUnit = p?.purchaseUnitId;
    _stockUnit = p?.stockUnitId;
    _groups = {...?p?.modifierGroupIds};
  }

  @override
  void dispose() {
    for (final c in [_nameEn, _nameKm, _sku, _barcode, _price, _cost, _tax, _stock, _low, _image, _description]) {
      c.dispose();
    }
    super.dispose();
  }

  void _back() => ref.read(currentRouteProvider.notifier).state = 'items';

  /// Opening stock is offered on a new item to someone who may write stock (see the class comment).
  bool _offersOpeningStock(final AdminUser? me) => !_isEdit && CatalogAccess.canWriteOpeningStock(me);

  Future<void> _generate(final String kind, final TextEditingController into) async {
    try {
      final String code = await generateCode(ref.read(authServiceProvider), kind);
      if (mounted) setState(() => into.text = code);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not generate a $kind: ${apiErrorText(e)}');
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_categoryId <= 0) {
      setState(() => _error = 'Choose a category.');
      return;
    }
    final AdminUser? me = ref.read(currentUserProvider);
    final bool opening = _offersOpeningStock(me) && _track;
    final double stock = opening ? (double.tryParse(_stock.text.trim()) ?? 0) : 0;
    final int? store = opening ? ref.read(inventoryStoreIdProvider) : null;
    // opening stock belongs to one store: never a guessed one
    if (opening && stock > 0 && store == null) {
      setState(() => _error = 'The opening stock needs a store: pick one in the bar above (or your store) first.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final AuthService auth = ref.read(authServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    String text(final TextEditingController c) => c.text.trim();
    try {
      final Product saved = await saveProduct(
        auth,
        _editing?.id,
        productBody(
          sku: text(_sku),
          barcode: text(_barcode),
          nameEn: text(_nameEn),
          nameKm: text(_nameKm),
          description: text(_description).isEmpty ? null : text(_description),
          imageUrl: text(_image).isEmpty ? null : text(_image),
          price: double.tryParse(text(_price)) ?? 0,
          // editing never changes the cost (the server ignores it): send the one on record
          cost: _isEdit ? (_costUnset ? null : _currentCost) : (text(_cost).isEmpty ? null : double.tryParse(text(_cost))),
          taxRatePercent: double.tryParse(text(_tax)) ?? 0,
          taxEnabled: _taxEnabled,
          active: _active,
          sellable: _sellable,
          purchasable: _purchasable,
          trackInventory: _track,
          productType: _type,
          lowStockThreshold: double.tryParse(text(_low)) ?? 5,
          categoryId: _categoryId,
          initialStock: stock,
          openingStoreId: store,
          saleUnitId: _saleUnit,
          purchaseUnitId: _purchaseUnit,
          stockUnitId: _stockUnit,
          // no UI for variants here: carry the item's own values through unchanged
          parentProductId: _editing?.parentProductId,
          variantLabel: _editing?.variantLabel,
        ),
      );
      String done = _isEdit ? 'Item ${saved.nameEn} updated' : 'Item ${saved.nameEn} created';
      final Set<int> before = _editing?.modifierGroupIds ?? const {};
      if (before.length != _groups.length || !before.containsAll(_groups)) {
        try {
          await syncProductModifierGroups(auth, saved.id, before, _groups);
        } catch (e) {
          // the item is saved already: a modifier failure is reported, not rolled back
          done = '$done, but its modifier groups could not be saved: ${apiErrorText(e)}';
        }
      }
      ref.invalidate(productsProvider);
      messenger.showSnackBar(SnackBar(content: Text(done)));
      if (mounted) _back();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save: ${apiErrorText(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _required(final String? v) => (v == null || v.trim().isEmpty) ? 'Required' : null;
  String? _number(final String? v) => double.tryParse((v ?? '').trim()) == null ? 'A number' : null;
  String? _optionalNonNegativeNumber(final String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return null;
    final parsed = double.tryParse(t);
    if (parsed == null || parsed < 0) return 'Enter a number >= 0';
    return null;
  }

  Future<void> _adjustCost() async {
    if (_editing == null) return;
    final ({double cost, String reason})? result = await showDialog<({double cost, String reason})>(
      context: context,
      builder: (ctx) => _AdjustCostDialog(currentCost: _currentCost, costUnset: _costUnset),
    );
    if (result == null || !mounted) return;
    try {
      final updated = await adjustProductCost(
        ref.read(authServiceProvider),
        _editing!.id,
        result.cost,
        result.reason,
      );
      ref.invalidate(productsProvider);
      if (!mounted) return;
      setState(() {
        _currentCost = updated.cost;
        _costUnset = updated.costUnset;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Updated cost for ${updated.nameEn} to ${updated.cost.toStringAsFixed(2)}.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not adjust cost: ${apiErrorText(e)}');
    }
  }

  @override
  Widget build(final BuildContext context) {
    final AdminUser? me = ref.watch(currentUserProvider);
    final bool canSave = CatalogAccess.can(me, _isEdit ? 'CATALOG_ITEMS_EDIT' : 'CATALOG_ITEMS_CREATE');
    final List<Category> categories = [
      for (final c in ref.watch(categoriesProvider).valueOrNull ?? const <Category>[])
        if (c.active || c.id == _categoryId) c,
    ];
    final List<Unit> units = ref.watch(unitsProvider).valueOrNull ?? const [];
    final List<ModifierGroup> groups = ref.watch(modifierGroupsProvider).valueOrNull ?? const [];
    final bool opening = _offersOpeningStock(me);
    return Form(
      key: _form,
      child: FormPage(
        title: _isEdit ? 'Edit item · ${_editing!.nameEn}' : 'New item',
        backLabel: 'Items',
        onBack: _back,
        onSave: canSave ? _save : null,
        saving: _saving,
        error: _error,
        main: [
          FormSection(
            title: 'Basic information',
            icon: Icons.sell_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FieldGrid(children: [
                  _field('product-name-en', _nameEn, 'Name (English) *', validator: _required),
                  _field('product-name-km', _nameKm, 'Name (Khmer) *', validator: _required),
                  _field('product-sku', _sku, 'SKU *', validator: _required,
                      suffix: IconButton(key: const ValueKey('product-generate-sku'), tooltip: 'Generate', icon: const Icon(Icons.auto_awesome, size: 18), onPressed: () => _generate('sku', _sku))),
                  _field('product-barcode', _barcode, 'Barcode *', validator: _required,
                      suffix: IconButton(key: const ValueKey('product-generate-barcode'), tooltip: 'Generate', icon: const Icon(Icons.auto_awesome, size: 18), onPressed: () => _generate('barcode', _barcode))),
                  DropdownButtonFormField<int>(
                    key: ValueKey('product-category-${categories.length}'),
                    initialValue: categories.any((c) => c.id == _categoryId) ? _categoryId : null,
                    isExpanded: true,
                    hint: const Text('Choose a category'),
                    decoration: const InputDecoration(labelText: 'Category *', border: OutlineInputBorder()),
                    items: [for (final c in categories) DropdownMenuItem(value: c.id, child: Text(c.nameEn, overflow: TextOverflow.ellipsis))],
                    onChanged: (v) => setState(() => _categoryId = v ?? 0),
                  ),
                  DropdownButtonFormField<String>(
                    key: const ValueKey('product-type'),
                    initialValue: _type,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Item type', border: OutlineInputBorder()),
                    items: [for (final e in _productTypes.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                    onChanged: (v) => setState(() => _type = v ?? _type),
                  ),
                ]),
                const SizedBox(height: 16),
                TextFormField(
                  key: const ValueKey('product-description'),
                  controller: _description,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(labelText: 'Description', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 16),
                _field('product-image', _image, 'Image URL'),
              ],
            ),
          ),
          if (groups.isNotEmpty && CatalogAccess.can(me, 'CATALOG_MODIFIERS_ASSIGN'))
            FormSection(
              title: 'Modifier groups',
              icon: Icons.tune,
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  for (final g in groups)
                    FilterChip(
                      key: ValueKey('product-group-${g.id}'),
                      label: Text('${g.nameEn} (${g.options.length})'),
                      selected: _groups.contains(g.id),
                      onSelected: (v) => setState(() => v ? _groups.add(g.id) : _groups.remove(g.id)),
                    ),
                ],
              ),
            ),
        ],
        side: [
          FormSection(
            title: 'Pricing',
            icon: Icons.payments_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FieldGrid(children: [
                  _field('product-price', _price, 'Price *', validator: _number, numeric: true),
                  if (_isEdit)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InputDecorator(
                          key: const ValueKey('product-cost-readonly'),
                          decoration: const InputDecoration(
                            labelText: 'Cost',
                            border: OutlineInputBorder(),
                            helperText: 'Set by goods receipts',
                            prefixIcon: Icon(Icons.lock_outline, size: 18),
                          ),
                          child: Text(_costUnset ? 'Not set' : _currentCost.toStringAsFixed(2)),
                        ),
                        if (CatalogAccess.canAdjustCost(me))
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              key: const ValueKey('product-adjust-cost'),
                              onPressed: _adjustCost,
                              icon: const Icon(Icons.tune, size: 18),
                              label: const Text('Adjust cost'),
                            ),
                          ),
                      ],
                    )
                  else
                    _field('product-cost', _cost, 'Cost (optional)', validator: _optionalNonNegativeNumber, numeric: true),
                ]),
                const SizedBox(height: 8),
                SwitchListTile(
                  key: const ValueKey('product-taxable'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Taxable'),
                  subtitle: const Text('Within the shop\'s global tax switch'),
                  value: _taxEnabled,
                  onChanged: (v) => setState(() => _taxEnabled = v),
                ),
                if (_taxEnabled) _field('product-tax', _tax, 'Tax rate (%)', numeric: true),
              ],
            ),
          ),
          FormSection(
            title: 'Units',
            icon: Icons.straighten,
            child: FieldGrid(columns: 3, children: [
              _unit('product-sale-unit', 'Sale unit', _saleUnit, units, (v) => _saleUnit = v),
              if (me?.hasModule(ModuleKeys.purchasing) ?? true)
                _unit('product-purchase-unit', 'Purchase unit', _purchaseUnit, units, (v) => _purchaseUnit = v),
              if (me?.hasModule(ModuleKeys.inventory) ?? true)
                _unit('product-stock-unit', 'Stock unit', _stockUnit, units, (v) => _stockUnit = v),
            ]),
          ),
          if (me?.hasModule(ModuleKeys.inventory) ?? true)
          FormSection(
            title: 'Inventory',
            icon: Icons.inventory_2_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  key: const ValueKey('product-track'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Track inventory'),
                  value: _track,
                  onChanged: (v) => setState(() => _track = v),
                ),
                if (_track) ...[
                  const SizedBox(height: 8),
                  FieldGrid(children: [
                    if (_isEdit)
                      InputDecorator(
                        key: const ValueKey('product-stock-readonly'),
                        decoration: const InputDecoration(
                          labelText: 'Current stock',
                          border: OutlineInputBorder(),
                          helperText: 'Changes through stock adjustments',
                          prefixIcon: Icon(Icons.lock_outline, size: 18),
                        ),
                        child: Text(_stock.text),
                      )
                    else if (opening)
                      _field('product-initial-stock', _stock, 'Initial stock', validator: _number, numeric: true),
                    _field('product-low-stock', _low, 'Low stock alert', validator: _number, numeric: true),
                  ]),
                  if (opening) ...[const SizedBox(height: 12), const InventoryStoreBar()],
                  if (!_isEdit && !opening)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'A new item starts with no stock: putting stock in needs the stock-in permission.',
                        key: const ValueKey('product-no-opening-stock'),
                        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ),
                ],
              ],
            ),
          ),
          FormSection(
            title: 'Status',
            icon: Icons.toggle_on_outlined,
            child: Column(children: [
              SwitchListTile(key: const ValueKey('product-active'), contentPadding: EdgeInsets.zero, title: const Text('Active'), value: _active, onChanged: (v) => setState(() => _active = v)),
              SwitchListTile(key: const ValueKey('product-sellable'), contentPadding: EdgeInsets.zero, title: const Text('Sold at the register'), value: _sellable, onChanged: (v) => setState(() => _sellable = v)),
              if (me?.hasModule(ModuleKeys.purchasing) ?? true)
                SwitchListTile(key: const ValueKey('product-purchasable'), contentPadding: EdgeInsets.zero, title: const Text('Bought from suppliers'), value: _purchasable, onChanged: (v) => setState(() => _purchasable = v)),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _field(final String key, final TextEditingController c, final String label,
          {String? Function(String?)? validator, Widget? suffix, bool numeric = false}) =>
      TextFormField(
        key: ValueKey(key),
        controller: c,
        validator: validator,
        keyboardType: numeric ? const TextInputType.numberWithOptions(decimal: true) : null,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), suffixIcon: suffix),
      );

  Widget _unit(final String key, final String label, final int? value, final List<Unit> units, final void Function(int?) set) =>
      DropdownButtonFormField<int?>(
        key: ValueKey('$key-${units.length}'),
        initialValue: units.any((u) => u.id == value) ? value : null,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        items: [
          const DropdownMenuItem<int?>(value: null, child: Text('Default (each)')),
          for (final u in units) DropdownMenuItem<int?>(value: u.id, child: Text(u.code.isEmpty ? u.name : '${u.code} · ${u.name}', overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (v) => setState(() => set(v)),
      );
}

class _AdjustCostDialog extends StatefulWidget {
  const _AdjustCostDialog({required this.currentCost, required this.costUnset});

  final double currentCost;
  final bool costUnset;

  @override
  State<_AdjustCostDialog> createState() => _AdjustCostDialogState();
}

class _AdjustCostDialogState extends State<_AdjustCostDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _costCtl;
  late final TextEditingController _reasonCtl;

  @override
  void initState() {
    super.initState();
    _costCtl = TextEditingController(
      text: widget.costUnset ? '' : widget.currentCost.toStringAsFixed(2),
    );
    _reasonCtl = TextEditingController();
  }

  @override
  void dispose() {
    _costCtl.dispose();
    _reasonCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) => AlertDialog(
        title: const Text('Adjust cost'),
        content: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Current cost: ${widget.costUnset ? 'Not set' : widget.currentCost.toStringAsFixed(2)}'),
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('adjust-cost-input'),
                controller: _costCtl,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'New cost *', border: OutlineInputBorder()),
                validator: (v) {
                  final t = (v ?? '').trim();
                  if (t.isEmpty) return 'Required';
                  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(t)) return 'Enter a non-negative amount';
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('adjust-cost-reason'),
                controller: _reasonCtl,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'Reason *',
                  hintText: 'e.g. Initial supplier cost',
                  border: OutlineInputBorder(),
                ),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Required' : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('adjust-cost-confirm'),
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              Navigator.of(context).pop((cost: double.parse(_costCtl.text.trim()), reason: _reasonCtl.text.trim()));
            },
            child: const Text('Save'),
          ),
        ],
      );
}
