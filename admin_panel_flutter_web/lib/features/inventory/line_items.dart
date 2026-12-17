import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/currency.dart';
import '../catalog/catalog_api.dart';

/// One line being written: a product with its quantity and (for a purchase) unit cost.
class LineDraft {
  LineDraft(this.product, {double quantity = 1, double? unitCost})
    : quantity = TextEditingController(text: _n(quantity)),
      unitCost = TextEditingController(text: (unitCost ?? product.cost).toStringAsFixed(2));

  final Product product;
  final TextEditingController quantity;
  final TextEditingController unitCost;

  double get qty => double.tryParse(quantity.text.trim()) ?? 0;
  double get cost => double.tryParse(unitCost.text.trim()) ?? 0;

  void dispose() {
    quantity.dispose();
    unitCost.dispose();
  }

  static String _n(final double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';
}

/// The lines of a purchase order or a transfer, laid out for the desktop: a product search on top (name, SKU or barcode) and a table of the
/// lines - quantity, and with [withCost] the unit cost and line total, with the order total under it. [only] narrows the products offered
/// (purchasable ones for a purchase, stock-tracked ones for a transfer); a product already on a line is not offered again.
class LineItemsEditor extends ConsumerWidget {
  const LineItemsEditor({super.key, required this.lines, required this.onChanged, this.withCost = false, this.only});

  final List<LineDraft> lines;
  final VoidCallback onChanged;
  final bool withCost;
  final bool Function(Product)? only;

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final List<Product> products = ref.watch(productsProvider(const ProductQuery())).valueOrNull ?? const [];
    final Set<int> taken = {for (final l in lines) l.product.id};
    final List<Product> offered = [
      for (final p in products)
        if (p.active && (only?.call(p) ?? true) && !taken.contains(p.id)) p,
    ];
    final String currency = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    final double total = lines.fold(0, (sum, l) => sum + l.qty * l.cost);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Autocomplete<Product>(
          key: ValueKey('line-picker-${lines.length}'),
          displayStringForOption: (p) => '${p.nameEn} · ${p.sku}',
          optionsBuilder: (value) {
            final String q = value.text.trim().toLowerCase();
            if (q.isEmpty) return const Iterable<Product>.empty();
            return offered
                .where((p) => p.nameEn.toLowerCase().contains(q) || p.sku.toLowerCase().contains(q) || p.barcode.contains(q))
                .take(20);
          },
          onSelected: (p) {
            lines.add(LineDraft(p));
            onChanged();
          },
          fieldViewBuilder: (context, controller, focus, onSubmit) => TextField(
            key: const ValueKey('line-picker-field'),
            controller: controller,
            focusNode: focus,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.add_shopping_cart),
              hintText: 'Add a product: type its name, SKU or barcode',
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (lines.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No lines yet.',
              key: const ValueKey('lines-empty'),
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          )
        else
          // as wide as the pane allows; a narrow window scrolls the table sideways instead of clipping it
          LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: constraints.maxWidth),
                child: DataTable(
                  key: const ValueKey('lines-table'),
                  columnSpacing: 24,
                  horizontalMargin: 12,
                  columns: [
                    const DataColumn(label: Text('Product')),
                    const DataColumn(label: Text('SKU')),
                    const DataColumn(label: Text('Quantity'), numeric: true),
                    if (withCost) const DataColumn(label: Text('Unit cost'), numeric: true),
                    if (withCost) const DataColumn(label: Text('Line total'), numeric: true),
                    const DataColumn(label: Text('')),
                  ],
                  rows: [
                    for (final l in lines)
                      DataRow(
                        cells: [
                          DataCell(Text(l.product.nameEn)),
                          DataCell(Text(l.product.sku)),
                          DataCell(
                            SizedBox(
                              width: 110,
                              child: TextField(
                                key: ValueKey('line-qty-${l.product.id}'),
                                controller: l.quantity,
                                textAlign: TextAlign.end,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: InputDecoration(isDense: true, suffixText: l.product.stockUnitCode),
                                onChanged: (_) => onChanged(),
                              ),
                            ),
                          ),
                          if (withCost)
                            DataCell(
                              SizedBox(
                                width: 120,
                                child: TextField(
                                  key: ValueKey('line-cost-${l.product.id}'),
                                  controller: l.unitCost,
                                  textAlign: TextAlign.end,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: const InputDecoration(isDense: true),
                                  onChanged: (_) => onChanged(),
                                ),
                              ),
                            ),
                          if (withCost) DataCell(Text(formatAmount(l.qty * l.cost, currency))),
                          DataCell(
                            IconButton(
                              key: ValueKey('line-remove-${l.product.id}'),
                              tooltip: 'Remove',
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () {
                                lines.remove(l);
                                l.dispose();
                                onChanged();
                              },
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        if (withCost && lines.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12, right: 16),
            child: Text(
              'Subtotal ${formatAmount(total, currency)}',
              key: const ValueKey('lines-total'),
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
      ],
    );
  }
}

/// The problem with [lines] before a save, or null: at least one line, every quantity above zero (and a cost not below zero).
String? lineProblem(final List<LineDraft> lines, {bool withCost = false}) {
  if (lines.isEmpty) return 'Add at least one line.';
  for (final l in lines) {
    if (l.qty <= 0) return '${l.product.nameEn}: the quantity must be above zero.';
    if (withCost && l.cost < 0) return '${l.product.nameEn}: the unit cost cannot be negative.';
  }
  return null;
}
