import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../config/app_config.dart';
import '../models/cart_item.dart';
import '../models/product.dart';
import '../models/selected_modifier.dart';
import '../utils/tax_calculator.dart';
import 'table_session_provider.dart';

class CartState {
  const CartState({
    this.items = const <CartItem>[],
    this.taxInclusive = false,
  });

  final List<CartItem> items;
  final bool taxInclusive;

  int get itemCount => items.fold(0, (sum, item) => sum + item.quantity);

  double get subtotal => items.fold(0.0, (sum, item) => sum + item.lineTotal);

  /// Tax on the order, line by line at each product's own effective rate —
  /// never one rate across the whole order. A preview of what the backend will
  /// charge (see `TaxCalculator`); the confirmation shows the backend's total.
  double get taxAmount {
    final result = TaxCalculator.compute(
      [
        for (final item in items)
          TaxLine(
            netMinor: (item.lineTotal * 100).round(),
            rate: item.product.effectiveTaxRate,
          ),
      ],
      inclusive: taxInclusive,
    );
    return result.taxMinor / 100;
  }

  /// [subtotal] when prices are tax-inclusive, or [subtotal] plus [taxAmount]
  /// when tax-exclusive.
  double get total => taxInclusive ? subtotal : subtotal + taxAmount;

  bool get isEmpty => items.isEmpty;
}

/// Result of a cart mutation that can be blocked by a stock cap — mirrors
/// the same shape the staff POS apps use for this (`CartMutationResult` in
/// their `cart_provider.dart`). [stockCapAvailableQty] is set when the
/// block is a stock cap, for building an "Only N available" message.
class CartMutationResult {
  const CartMutationResult.ok() : ok = true, stockCapAvailableQty = null;

  const CartMutationResult.blocked(this.stockCapAvailableQty) : ok = false;

  final bool ok;
  final int? stockCapAvailableQty;
}

final cartProvider = StateNotifierProvider<CartNotifier, CartState>((ref) {
  final notifier = CartNotifier();
  ref.listen<bool>(
    tableSessionProvider.select((s) => s.info?.taxInclusive ?? false),
    (_, inclusive) => notifier.syncTaxInclusive(inclusive),
    fireImmediately: true,
  );
  return notifier;
});

/// Local draft cart — the backend is only ever told about it at Confirm
/// time. Persisted to SharedPreferences per table token (via [bindTable])
/// so a phone browser refresh/reopen on the same table doesn't lose it.
class CartNotifier extends StateNotifier<CartState> {
  CartNotifier() : super(const CartState());

  static const _uuid = Uuid();
  String? _boundToken;

  /// Loads any saved draft cart for [token] and starts persisting future
  /// changes under that token's key. Safe to call repeatedly (e.g. on every
  /// menu screen build) — it's a no-op once already bound to this token.
  Future<void> bindTable(String token) async {
    if (_boundToken == token) return;
    _boundToken = token;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('${AppConfig.cartKeyPrefix}$token');
    if (raw == null) {
      state = CartState(taxInclusive: state.taxInclusive);
      return;
    }
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      state = CartState(
        items: decoded
            .map(
              (dynamic e) =>
                  CartItem.fromStorageJson(e as Map<String, dynamic>),
            )
            .toList(),
        taxInclusive: state.taxInclusive,
      );
    } catch (_) {
      state = CartState(taxInclusive: state.taxInclusive);
    }
  }

  void syncTaxInclusive(bool taxInclusive) {
    if (state.taxInclusive == taxInclusive) return;
    state = CartState(items: state.items, taxInclusive: taxInclusive);
  }

  /// Refreshes persisted cart items' embedded [Product] snapshots (price,
  /// tax rate, stock/outOfStock flags) whenever fresh catalog data arrives
  /// (e.g. after a `CATALOG_UPDATED` WebSocket event).
  void reconcileProducts(List<Product> freshProducts) {
    if (state.items.isEmpty || freshProducts.isEmpty) return;
    final byId = <int, Product>{for (final p in freshProducts) p.id: p};
    bool changed = false;
    final updated = <CartItem>[];
    for (final item in state.items) {
      final fresh = byId[item.product.id];
      if (fresh != null &&
          (fresh.price != item.product.price ||
              fresh.effectiveTaxRate != item.product.effectiveTaxRate ||
              fresh.trackInventory != item.product.trackInventory ||
              fresh.availableSaleQty != item.product.availableSaleQty ||
              fresh.outOfStock != item.product.outOfStock ||
              fresh.nameEn != item.product.nameEn ||
              fresh.nameKm != item.product.nameKm)) {
        updated.add(item.copyWith(product: fresh));
        changed = true;
      } else {
        updated.add(item);
      }
    }
    if (changed) {
      state = CartState(items: updated, taxInclusive: state.taxInclusive);
      _persist();
    }
  }

  /// Sums cart quantity across every line for [productId] (a product can
  /// appear as several lines with different modifier selections),
  /// optionally excluding one line — used by [updateQuantity] so a line's
  /// own current quantity isn't double-counted against itself.
  int _cartQtyForProduct(int productId, {String? excludingLineId}) => state
      .items
      .where(
        (item) =>
            item.product.id == productId && item.lineId != excludingLineId,
      )
      .fold(0, (sum, item) => sum + item.quantity);

  /// Returns null if [product] can supply [desiredTotalQty] units across the
  /// whole cart — always true when it doesn't track inventory, matching the
  /// backend's own `outOfStock = trackInventory && availableSaleQty <= 0`
  /// rule — otherwise the number of units that ARE available (floored,
  /// clamped to >= 0), for the "Only N available" message. This is a UX
  /// guard only; the backend re-validates stock at submit time regardless.
  int? _stockCapIfExceeded(Product product, int desiredTotalQty) {
    if (!product.trackInventory) return null;
    final available = product.availableSaleQty ?? 0;
    if (desiredTotalQty <= available) return null;
    final floored = available.floor();
    return floored < 0 ? 0 : floored;
  }

  /// Merges [item] into [items] if a line with the same
  /// [CartItem.selectionKey] already exists (same product, same modifier
  /// combination, same note) — incrementing that line's `quantity` by
  /// [item.quantity] — otherwise appends [item] as a new line. Pure: returns
  /// the updated list without touching `state`, so a batch of several units
  /// (see [addItemsWithPerUnitModifiers]) can be folded in one at a time
  /// before a single `state`/persist commit.
  List<CartItem> _mergeIntoLines(List<CartItem> items, CartItem item) {
    final existingIndex = items.indexWhere(
      (i) => i.selectionKey == item.selectionKey,
    );
    if (existingIndex == -1) {
      return [...items, item];
    }
    final updated = List<CartItem>.of(items);
    final existing = updated[existingIndex];
    updated[existingIndex] = existing.copyWith(
      quantity: existing.quantity + item.quantity,
    );
    return updated;
  }

  /// Adds [quantity] of [product] with the given [modifiers] selection. If
  /// an identical line (same product + same selected options + same note)
  /// already exists, its quantity is bumped instead of adding a duplicate
  /// line.
  CartMutationResult addItem({
    required Product product,
    required int quantity,
    required List<SelectedModifier> modifiers,
    String? note,
  }) {
    final candidate = CartItem(
      lineId: _uuid.v4(),
      product: product,
      quantity: quantity,
      modifiers: modifiers,
      note: note,
    );

    // [quantity] is always an increment on top of whatever's already in the
    // cart for this product (merging into an existing line bumps it, per
    // the doc comment above) — so the total this must not exceed is the
    // product's current cart-wide quantity (across every line, including
    // the one about to be merged into) plus this increment. No exclusion
    // here, unlike updateQuantity, which instead *replaces* one line's
    // quantity and so must exclude that line's old value from the sum.
    final cap = _stockCapIfExceeded(
      product,
      _cartQtyForProduct(product.id) + quantity,
    );
    if (cap != null) {
      return CartMutationResult.blocked(cap);
    }

    state = CartState(
      items: _mergeIntoLines(state.items, candidate),
      taxInclusive: state.taxInclusive,
    );
    _persist();
    return const CartMutationResult.ok();
  }

  /// Adds [product] with a separate modifier selection per unit —
  /// "Customize each" — instead of one shared selection for the whole
  /// quantity. [perUnitModifiers] has one entry per unit being added (its
  /// length is the quantity); e.g. 3 units picked as `[Sugar 50%, Sugar
  /// 50%, Sugar 100%]` collapse into two cart lines — quantity 2 "Sugar:
  /// 50%" and quantity 1 "Sugar: 100%" — because the first two units share a
  /// [CartItem.selectionKey] and the third doesn't. A line already in the
  /// cart with a matching `selectionKey` is merged into as well, exactly
  /// like [addItem]. Mirrors `frontend-flutter-pos`'s and
  /// `frontend_flutter_waiter_order`'s `addItemsWithPerUnitModifiers`.
  CartMutationResult addItemsWithPerUnitModifiers({
    required Product product,
    required List<List<SelectedModifier>> perUnitModifiers,
    String? note,
  }) {
    if (perUnitModifiers.isEmpty) return const CartMutationResult.ok();

    final cap = _stockCapIfExceeded(
      product,
      _cartQtyForProduct(product.id) + perUnitModifiers.length,
    );
    if (cap != null) {
      return CartMutationResult.blocked(cap);
    }

    var items = state.items;
    for (final unitModifiers in perUnitModifiers) {
      final candidate = CartItem(
        lineId: _uuid.v4(),
        product: product,
        quantity: 1,
        modifiers: unitModifiers,
        note: note,
      );
      items = _mergeIntoLines(items, candidate);
    }
    state = CartState(items: items, taxInclusive: state.taxInclusive);
    _persist();
    return const CartMutationResult.ok();
  }

  CartMutationResult updateQuantity(String lineId, int quantity) {
    if (quantity <= 0) {
      removeItem(lineId);
      return const CartMutationResult.ok();
    }
    final idx = state.items.indexWhere((i) => i.lineId == lineId);
    if (idx < 0) return const CartMutationResult.ok();
    final item = state.items[idx];
    final cap = _stockCapIfExceeded(
      item.product,
      _cartQtyForProduct(item.product.id, excludingLineId: lineId) +
          quantity,
    );
    if (cap != null) {
      return CartMutationResult.blocked(cap);
    }
    state = CartState(
      items: [
        for (final item in state.items)
          if (item.lineId == lineId)
            item.copyWith(quantity: quantity)
          else
            item,
      ],
      taxInclusive: state.taxInclusive,
    );
    _persist();
    return const CartMutationResult.ok();
  }

  void removeItem(String lineId) {
    state = CartState(
      items: state.items.where((i) => i.lineId != lineId).toList(),
      taxInclusive: state.taxInclusive,
    );
    _persist();
  }

  /// Clears the local draft — call after a successful submit (the order is
  /// now the backend's responsibility) while keeping the table session
  /// intact.
  void clear() {
    state = CartState(taxInclusive: state.taxInclusive);
    _persist();
  }

  Future<void> _persist() async {
    final token = _boundToken;
    if (token == null) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = jsonEncode(state.items.map((i) => i.toStorageJson()).toList());
    await prefs.setString('${AppConfig.cartKeyPrefix}$token', raw);
  }
}
