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

  /// Adds [item] to the cart, merging into an existing line with the same
  /// [WaiterCartItem.selectionKey] (same product, same modifier
  /// combination, same note) by summing quantities instead of always
  /// starting a new line — so re-adding "Iced Latte, Sugar 50%" when the
  /// cart already has that exact combination increments the existing line
  /// rather than creating a duplicate; a *different* modifier combination
  /// still starts its own line.
  void addItem(final WaiterCartItem item) {
    state = _mergeIntoLines(state, item);
  }

  void removeItem(final String lineId) {
    state = state.where((final item) => item.lineId != lineId).toList();
  }

  void updateQuantity(final String lineId, final int quantity) {
    if (quantity <= 0) {
      removeItem(lineId);
      return;
    }
    state = [
      for (final item in state)
        if (item.lineId == lineId)
          item.copyWith(quantity: quantity)
        else
          item,
    ];
  }

  /// "Customize each": one modifier-selection list per unit of [product] —
  /// e.g. `[[Sugar 50%], [Sugar 50%], [Sugar 100%]]` for a quantity-3 add
  /// where two units share a combination and one differs. Each unit starts
  /// as its own quantity-1 candidate line, then merges (via the same
  /// [_mergeIntoLines] `addItem` uses) into any existing line — including
  /// one added earlier in this same call — that shares the same
  /// product+modifiers+note combination. So "50%, 50%, 100%" collapses
  /// into "2x Sugar 50%" + "1x Sugar 100%" instead of three separate
  /// quantity-1 lines. Mirrors `frontend-flutter-pos`'s
  /// `CartNotifier.addItemsWithPerUnitModifiers`.
  ///
  /// The plain "same modifiers for the whole quantity" default is
  /// unaffected: passing every unit the same selections here (or just
  /// using [addItem] with `quantity` set directly, as today) still
  /// produces one line with that quantity, since every unit's
  /// [WaiterCartItem.selectionKey] is identical and all of them merge into
  /// the same line.
  void addItemsWithPerUnitModifiers({
    required final WaiterProduct product,
    required final List<List<WaiterModifierSelection>> perUnitModifiers,
    final String? note,
  }) {
    if (perUnitModifiers.isEmpty) return;
    var items = state;
    for (final unitModifiers in perUnitModifiers) {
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
