import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/currency_provider.dart';
import '../../../core/utils/tax_calculator.dart';
import '../models/waiter_cart_item.dart';
import '../models/waiter_product.dart';

/// The waiter's in-progress cart for whichever table is currently being
/// ordered for. One cart at a time — submitting (or leaving the flow)
/// clears it; going through Table Selection again for the same or a
/// different table starts a fresh cart, which is how this app supports
/// placing more than one order for the same table (each submission is
/// its own backend `Sale`, see `WaiterOrderService`/the backend's
/// `WaiterOrderService`) rather than trying to merge them client-side.
class WaiterCartNotifier extends StateNotifier<List<WaiterCartItem>> {
  WaiterCartNotifier() : super(const []);

  int _nextLineId = 0;

  /// Merges [item] into an existing line with the same
  /// [WaiterCartItem.selectionKey] (same product, same modifier
  /// combination, same note) by summing quantities, rather than always
  /// appending a new line — same convention as `frontend-flutter-pos`'s
  /// `CartNotifier._mergeIntoLines`.
  List<WaiterCartItem> _mergeIntoLines(
    final List<WaiterCartItem> items,
    final WaiterCartItem item,
  ) {
    final idx = items.indexWhere(
        (final existing) => existing.selectionKey == item.selectionKey);
    if (idx < 0) {
      return [...items, item];
    }
    final merged =
        items[idx].copyWith(quantity: items[idx].quantity + item.quantity);
    final updated = [...items];
    updated[idx] = merged;
    return updated;
  }

  /// Maximum units of [product] currently permitted (null when untracked).
  static int? stockLimitFor(final WaiterProduct product) {
    if (!product.trackInventory) return null;
    if (product.outOfStock) return 0;
    final available = product.availableSaleQty;
    if (available == null) return null;
    return available.floor().clamp(0, 999999);
  }

  /// Total quantity of [productId] across all lines in the cart.
  int qtyForProduct(final int productId) => state
      .where((final item) => item.product.id == productId)
      .fold<int>(0, (final sum, final item) => sum + item.quantity);

  int? _remainingAllowance(final WaiterProduct product) {
    final cap = stockLimitFor(product);
    if (cap == null) return null;
    final current = qtyForProduct(product.id);
    return (cap - current).clamp(0, cap);
  }

  /// Adds [item] to the cart (clamped to available stock if tracked), merging
  /// into an existing line with the same [WaiterCartItem.selectionKey].
  /// Returns `true` when added in full, or `false` if blocked/clamped at the
  /// stock limit.
  bool addItem(final WaiterCartItem item) {
    final remaining = _remainingAllowance(item.product);
    if (remaining != null && remaining <= 0) {
      return false;
    }
    final int allowedQty =
        remaining != null && item.quantity > remaining ? remaining : item.quantity;
    final bool addedFull = allowedQty == item.quantity;
    state = _mergeIntoLines(state, item.copyWith(quantity: allowedQty));
    return addedFull;
  }

  void removeItem(final String lineId) {
    state = state.where((final item) => item.lineId != lineId).toList();
  }

  /// Updates [lineId] quantity (clamped to remaining tracked stock).
  /// Returns `false` if the requested increase exceeded stock.
  bool updateQuantity(final String lineId, final int quantity) {
    if (quantity <= 0) {
      removeItem(lineId);
      return true;
    }
    final idx = state.indexWhere((final item) => item.lineId == lineId);
    if (idx < 0) return true;
    final target = state[idx];
    final cap = stockLimitFor(target.product);
    int nextQty = quantity;
    bool full = true;
    if (cap != null) {
      final otherLinesQty = qtyForProduct(target.product.id) - target.quantity;
      final maxForLine = (cap - otherLinesQty).clamp(0, cap);
      if (nextQty > maxForLine) {
        nextQty = maxForLine;
        full = false;
      }
      if (nextQty <= 0) {
        removeItem(lineId);
        return false;
      }
    }
    state = [
      for (final item in state)
        if (item.lineId == lineId)
          item.copyWith(quantity: nextQty)
        else
          item,
    ];
    return full;
  }

  /// "Customize each": one modifier-selection list per unit of [product] —
  /// e.g. `[[Sugar 50%], [Sugar 50%], [Sugar 100%]]`, clamped to remaining
  /// stock when tracked.
  bool addItemsWithPerUnitModifiers({
    required final WaiterProduct product,
    required final List<List<WaiterModifierSelection>> perUnitModifiers,
    final String? note,
  }) {
    if (perUnitModifiers.isEmpty) return true;
    final remaining = _remainingAllowance(product);
    final List<List<WaiterModifierSelection>> allowed =
        remaining != null && perUnitModifiers.length > remaining
            ? perUnitModifiers.take(remaining).toList()
            : perUnitModifiers;
    final bool addedFull = allowed.length == perUnitModifiers.length;
    if (allowed.isEmpty) return false;
    var items = state;
    for (final unitModifiers in allowed) {
      final candidate = WaiterCartItem(
        lineId: nextLineId(),
        product: product,
        quantity: 1,
        note: note,
        selections: unitModifiers,
      );
      items = _mergeIntoLines(items, candidate);
    }
    state = items;
    return addedFull;
  }

  /// Refreshes cart product snapshots (price, tax, stock) after a catalog reload
  /// and trims quantities if stock fell below what is in the cart.
  void reconcileProducts(final List<WaiterProduct> latestProducts) {
    if (state.isEmpty || latestProducts.isEmpty) return;
    final byId = <int, WaiterProduct>{
      for (final p in latestProducts) p.id: p,
    };
    final List<WaiterCartItem> next = [];
    final Map<int, int> allocated = {};
    for (final item in state) {
      final updated = byId[item.product.id] ?? item.product;
      final cap = stockLimitFor(updated);
      if (cap == null) {
        next.add(item.copyWith(product: updated));
        continue;
      }
      final used = allocated[updated.id] ?? 0;
      final allow = (cap - used).clamp(0, item.quantity);
      if (allow > 0) {
        allocated[updated.id] = used + allow;
        next.add(item.copyWith(product: updated, quantity: allow));
      }
    }
    state = next;
  }

  void clear() {
    state = const [];
  }

  /// A locally-unique id for a new cart line — see `WaiterCartItem.lineId`.
  String nextLineId() => 'line-${_nextLineId++}';
}

final StateNotifierProvider<WaiterCartNotifier, List<WaiterCartItem>>
    waiterCartProvider =
    StateNotifierProvider<WaiterCartNotifier, List<WaiterCartItem>>(
        (final Ref ref) => WaiterCartNotifier());

/// The cart's lines added up, before tax.
final Provider<double> waiterCartSubtotalProvider = Provider<double>(
  (final Ref ref) => ref
      .watch(waiterCartProvider)
      .fold<double>(0, (final sum, final item) => sum + item.lineTotal),
);

/// Tax on the cart, line by line at each product's own effective rate — never
/// one rate across the whole order. A preview of what the backend charges (see
/// `TaxCalculator`); the submitted order's total comes back from the backend.
final Provider<double> waiterCartTaxProvider = Provider<double>((final Ref ref) {
  final inclusive = ref.watch(taxInclusiveProvider);
  final result = TaxCalculator.compute(
    [
      for (final item in ref.watch(waiterCartProvider))
        TaxLine(
          netMinor: (item.lineTotal * 100).round(),
          rate: item.product.effectiveTaxRate,
        ),
    ],
    inclusive: inclusive,
  );
  return result.taxMinor / 100;
});

/// What the customer will be charged: [waiterCartSubtotalProvider] when prices
/// are tax-inclusive, or subtotal plus [waiterCartTaxProvider] when tax-exclusive.
final Provider<double> waiterCartTotalProvider = Provider<double>((
  final Ref ref,
) {
  final subtotal = ref.watch(waiterCartSubtotalProvider);
  final inclusive = ref.watch(taxInclusiveProvider);
  if (inclusive) return subtotal;
  return subtotal + ref.watch(waiterCartTaxProvider);
});

final Provider<int> waiterCartItemCountProvider = Provider<int>(
  (final Ref ref) => ref
      .watch(waiterCartProvider)
      .fold<int>(0, (final sum, final item) => sum + item.quantity),
);
