import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/store_context_provider.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/tax_calculator.dart';
import '../models/cart_models.dart';
import '../models/loyalty_models.dart';
import '../models/product_models.dart';
import '../services/cart_service.dart';
import 'held_ticket_provider.dart';
import 'product_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/cart_models.dart';
import '../services/waiting_number_service.dart';

final Provider<WaitingNumberService> waitingNumberServiceProvider =
    Provider<WaitingNumberService>(
  (Ref ref) => WaitingNumberService(),
);

final FutureProvider<List<WaitingTicket>> waitingTicketsProvider =
    FutureProvider<List<WaitingTicket>>(
  (Ref ref) async {
    final WaitingNumberService service =
        ref.watch(waitingNumberServiceProvider);

    return service.getWaitingTickets();
  },
);

/// State for the shopping cart.
class CartState {
  Map<String, dynamic> toJson() => {
        'items': items.map((e) => e.toJson()).toList(),
        'discount': discount,
        'discountType': discountType.index,
        'discountReason': discountReason,
        'loyalty': loyalty,
        // 'loading': loading,
        'orderMode': orderMode.index,
        'customerId': customerId,
        'redeemedRewardId': redeemedRewardId,
        'redeemedRewardPointsCost': redeemedRewardPointsCost,
        'redeemedRewardNameEn': redeemedRewardNameEn,
        'redeemedRewardNameKm': redeemedRewardNameKm,
        'tableId': tableId,
        'waitingNumber': waitingNumber,
        'heldTicketId': heldTicketId,
        'taxInclusive': taxInclusive,
      };

  static CartState fromJson(Map<String, dynamic> json) {
    final itemsRaw = (json['items'] as List<dynamic>?)
            ?.map((e) => CartItem.fromJson(e as Map<String, dynamic>))
            .toList() ??
        [];
    return CartState(
      items: itemsRaw,
      discount: (json['discount'] as num?)?.toDouble() ?? 0,
      discountType: DiscountType.values[json['discountType'] ?? 0],
      discountReason: json['discountReason'] as String?,
      loyalty: (json['loyalty'] as num?)?.toDouble() ?? 0,
      // loading: json['loading'] as bool? ?? false,
      loading: false,
      orderMode: OrderMode.values[json['orderMode'] ?? 0],
      customerId: json['customerId'] as int?,
      redeemedRewardId: json['redeemedRewardId'] as int?,
      redeemedRewardPointsCost:
          (json['redeemedRewardPointsCost'] as num?)?.toInt() ?? 0,
      redeemedRewardNameEn: json['redeemedRewardNameEn'] as String?,
      redeemedRewardNameKm: json['redeemedRewardNameKm'] as String?,
      tableId: json['tableId'] as int?,
      waitingNumber: (json['waitingNumber'] as num?)?.toInt(),
      heldTicketId: (json['heldTicketId'] as num?)?.toInt(),
      taxInclusive: json['taxInclusive'] as bool? ?? false,
    );
  }

  CartState({
    required this.items,
    this.discount = 0,
    this.discountType = DiscountType.fixed,
    this.discountReason,
    this.loyalty = 0,
    this.loading = false,
    this.orderMode = OrderMode.dineIn,
    this.customerId,
    this.redeemedRewardId,
    this.redeemedRewardPointsCost = 0,
    this.redeemedRewardNameEn,
    this.redeemedRewardNameKm,
    this.tableId,
    this.waitingNumber,
    this.heldTicketId,
    this.taxInclusive = false,
    this.hasRestoredOnce = false,
  });

  factory CartState.initial({OrderMode orderMode = OrderMode.dineIn}) =>
      CartState(items: <CartItem>[], orderMode: orderMode);

  final List<CartItem> items;
  final double discount;
  final DiscountType discountType;

  /// Human-readable label for [discount] — e.g. a named catalog Discount's
  /// `nameEn`, set by [CartNotifier.applyDiscount] when picked via
  /// `showDiscountCatalogPickerDialog`. Null for a manually-typed amount or
  /// a quick-preset chip. Sent to the backend alongside `invoiceDiscount` so
  /// the SaleDiscount audit row (and reports) can show which discount was
  /// actually used, not just a number.
  final String? discountReason;
  final double loyalty;
  final bool loading;
  final OrderMode orderMode;
  final int? customerId;

  /// The reward currently redeemed on this cart, if any — its currency
  /// value lives in [loyalty] (reusing the pre-existing, previously-unused
  /// cash-discount field the totals/CartFooter already subtract), while
  /// this id is what gets sent to the backend and [redeemedRewardPointsCost]
  /// is what [clearReward] hands back to the customer's displayed balance.
  final int? redeemedRewardId;
  final int redeemedRewardPointsCost;

  /// The redeemed reward's own bilingual name — mirrors [CartItem] already
  /// carrying `nameEn`/`nameKm` for its product. Exists purely so the
  /// customer display (a separate app with no backend access of its own,
  /// no `rewardsProvider` to resolve an id against) can show what reward
  /// was applied without a lookup — see `customer_display_provider.dart`
  /// #broadcastCartState.
  final String? redeemedRewardNameEn;
  final String? redeemedRewardNameKm;
  final int? tableId;

  /// Customer queue number, from 1 to 100.
  final int? waitingNumber;

  /// Backend id of the held ticket this cart was resumed from, if any.
  /// Set by [CartNotifier.restoreItems] and used by the Hold button to
  /// update that same ticket in place instead of creating a new one.
  final int? heldTicketId;

  /// Whether [CartNotifier.restoreCart] has completed at least once this
  /// session — `false` only during the brief window right after app
  /// startup while it's still reading SharedPreferences. Lets
  /// `cart_panel.dart` tell that startup window apart from a genuine
  /// "adding the first item" mutation: both set [loading] true with
  /// [items] still empty, but only the latter should show
  final bool taxInclusive;

  /// True once [CartNotifier.restoreCart] has completed its initial read from
  /// always-available "Open Held Tickets" button) must stay visible and
  /// tappable immediately, not hidden behind a skeleton for content that
  /// isn't actually arriving.
  final bool hasRestoredOnce;

  CartState copyWith({
    List<CartItem>? items,
    double? discount,
    DiscountType? discountType,
    String? discountReason,
    bool clearDiscountReason = false,
    double? loyalty,
    bool? loading,
    OrderMode? orderMode,
    int? customerId,
    int? redeemedRewardId,
    int? redeemedRewardPointsCost,
    String? redeemedRewardNameEn,
    String? redeemedRewardNameKm,
    bool clearReward = false,
    int? tableId,
    int? waitingNumber,
    bool clearWaitingNumber = false,
    bool clearCustomer = false,
    bool clearTable = false,
    int? heldTicketId,
    bool clearHeldTicketId = false,
    bool? taxInclusive,
    bool? hasRestoredOnce,
  }) {
    return CartState(
      items: items ?? this.items,
      discount: discount ?? this.discount,
      discountType: discountType ?? this.discountType,
      discountReason:
          clearDiscountReason ? null : discountReason ?? this.discountReason,
      loyalty: (clearReward || clearCustomer) ? 0 : loyalty ?? this.loyalty,
      loading: loading ?? this.loading,
      orderMode: orderMode ?? this.orderMode,
      customerId: clearCustomer ? null : customerId ?? this.customerId,
      // Clearing the customer also clears any redeemed reward — a reward
      // can never legally have no customer attached (SaleService requires
      // one), so an orphaned redeemedRewardId here would just fail at the
      // next save.
      redeemedRewardId: (clearReward || clearCustomer)
          ? null
          : redeemedRewardId ?? this.redeemedRewardId,
      redeemedRewardPointsCost: (clearReward || clearCustomer)
          ? 0
          : redeemedRewardPointsCost ?? this.redeemedRewardPointsCost,
      // NOT `redeemedRewardNameEn ?? this.redeemedRewardNameEn`: these two
      // are nullable, and a real reward can genuinely have no Khmer name —
      // `??` couldn't tell "not passed, keep the old one" apart from
      // "explicitly passed as null", so switching from a reward WITH a
      // Khmer name to one withOUT kept the stale one. `applyReward` always
      // passes `redeemedRewardId` together with both names in the same
      // call, so its presence here is what signals "take these names
      // as-is, including null" rather than "no reward-related change,
      // preserve whatever's already on the cart".
      redeemedRewardNameEn: (clearReward || clearCustomer)
          ? null
          : redeemedRewardId != null
              ? redeemedRewardNameEn
              : this.redeemedRewardNameEn,
      redeemedRewardNameKm: (clearReward || clearCustomer)
          ? null
          : redeemedRewardId != null
              ? redeemedRewardNameKm
              : this.redeemedRewardNameKm,
      tableId: clearTable ? null : tableId ?? this.tableId,
      waitingNumber:
          clearWaitingNumber ? null : waitingNumber ?? this.waitingNumber,
      hasRestoredOnce: hasRestoredOnce ?? this.hasRestoredOnce,
      heldTicketId:
          clearHeldTicketId ? null : heldTicketId ?? this.heldTicketId,
      taxInclusive: taxInclusive ?? this.taxInclusive,
    );
  }

  /// Cart subtotal in integer minor units (avoids float accumulation).
  int get _subtotalMinor => items.fold<int>(
        0,
        (int sum, CartItem item) =>
            sum + Money.lineTotalMinor(item.unitPrice, item.qty),
      );

  /// Per-item discount amount in minor units.
  int get _itemDiscountsMinor => items.fold<int>(
        0,
        (int sum, CartItem item) =>
            sum + Money.toMinor((item.discountAmount ?? 0) * item.qty),
      );

  /// Cart-level discount in integer minor units, never more than the net subtotal after item discounts.
  int get _discountMinor {
    final int subtotalAfterItemDiscounts =
        (_subtotalMinor - _itemDiscountsMinor).clamp(0, _subtotalMinor);
    final int raw = discountType == DiscountType.fixed
        ? Money.toMinor(discount)
        : Money.percentOfMinor(_subtotalMinor, discount);
    return raw.clamp(0, subtotalAfterItemDiscounts);
  }

  /// Subtotal after per-item discounts.
  double get total => Money.toMajor(_subtotalMinor - _itemDiscountsMinor);

  double get discountAmount => Money.toMajor(_discountMinor);

  /// A line's total in minor units after its own per-item discount — what a
  /// cart-level discount and the tax are then worked out from.
  int _itemNetMinor(CartItem item) =>
      Money.lineTotalMinor(item.unitPrice, item.qty) -
      Money.toMinor((item.discountAmount ?? 0) * item.qty);

  /// Everything taken off before tax: the cart-level discount and any redeemed
  /// loyalty reward. A reward comes off the price like a discount does, so the
  /// customer is taxed on what is left — 100 with tax 10% and a 20 reward is
  /// 80 taxable, tax 8, total 88.
  int get _discountBeforeTaxMinor => _discountMinor + Money.toMinor(loyalty);

  /// Tax per line, at each product's own effective rate (already 0 when the
  /// Global Tax switch or the item's own switch is off), summed — never one
  /// flat rate across the cart. Same calculation as the backend's
  /// `TaxCalculator`, so the on-screen total during checkout is what gets
  /// charged.
  double get taxAmount {
    final result = TaxCalculator.compute(
      [
        for (final item in items)
          TaxLine(
            netMinor: _itemNetMinor(item),
            rate: item.product.effectiveTaxRate,
          ),
      ],
      discountMinor: _discountBeforeTaxMinor,
      inclusive: taxInclusive,
    );
    return Money.toMajor(result.taxMinor);
  }

  /// Blended effective rate across all items, display only — a cart of mixed
  /// rates has no single "the rate", so nothing should print this as "Tax (X%)".
  double get blendedTaxRate {
    final taxable = total - discountAmount - loyalty;
    if (taxable <= 0) return 0;
    return taxAmount / taxable;
  }

  /// Grand total: subtotal - cart discount + tax - loyalty
  double get finalTotal {
    final int subtotalAfterItemDiscounts = _subtotalMinor - _itemDiscountsMinor;
    final int net =
        (subtotalAfterItemDiscounts - _discountMinor - Money.toMinor(loyalty))
            .clamp(0, subtotalAfterItemDiscounts);
    final double netMajor = Money.toMajor(net);
    return taxInclusive ? netMajor : (netMajor + taxAmount);
  }
}

/// User-facing result of attempting to add a barcode to the active cart.
class BarcodeAddResult {
  const BarcodeAddResult({
    required this.added,
    required this.message,
    this.product,
  });

  final bool added;
  final String message;
  final Product? product;
}

/// Result of a cart mutation that can be blocked by a stock cap or a
/// defense-in-depth active/sellable check (mirrors [BarcodeAddResult]'s
/// success-flag-plus-detail shape). [message] is only set for the
/// active/sellable cases, reusing the same hardcoded-English convention
/// [CartNotifier.addProductByBarcode] already uses for those — the
/// stock-cap case instead carries the raw [stockCapAvailableQty] so callers
/// can build the localized "Only N available" text via
/// `context.l10n.cartOnlyStockAvailable(...)` (this class has no
/// BuildContext to localize it itself).
class CartMutationResult {
  const CartMutationResult.ok()
      : ok = true,
        message = null,
        stockCapAvailableQty = null;

  const CartMutationResult.blocked(this.message, {this.stockCapAvailableQty})
      : ok = false;

  final bool ok;
  final String? message;
  final int? stockCapAvailableQty;
}

/// Notifier responsible for loading/modifying the cart.
///
/// This class mixes two different persistence layers, so read each method's
/// comment carefully:
///   - `restoreCart` / `persistCart` (OFFLINE): a full snapshot of `state`
///     (items, discount, order mode, table, waiting number, ...) is
///     JSON-encoded into SharedPreferences under `_cartPrefsKey`
///     ('cart_state_v2'). This is a UI-level cache purely so the on-screen
///     cart survives an app restart/hot restart — it is independent of
///     whichever CartService is active.
///   - `service.getCartItems` / `saveCartItems` / `clearCart` (SWITCH
///     POINT): `service` is whatever cart_service.dart's
///     `cartServiceProvider` resolved to — ApiCartService (ONLINE) or
///     LocalCartService (OFFLINE), based on `AppConfig.useApiCartService`.
///     This is the source of truth for cart *items* specifically.
///
/// Tax is per-product (`Product.taxRate`), not synced/stored on the cart at
/// all — see `CartState.taxAmount`.
class CartNotifier extends StateNotifier<CartState> {
  static const _cartPrefsKey = 'cart_state_v2';

  String get _prefsKey =>
      _userId == null ? _cartPrefsKey : '${_cartPrefsKey}_$_userId';

  OrderMode get _defaultOrderMode =>
      _ref.read(activeStoreFeaturesProvider).barcodeFirst
          ? OrderMode.takeaway
          : OrderMode.dineIn;

  // ── OFFLINE ───────────────────────────────────────────────────────────
  // Restores the cart when the application starts.
  /// Loading is true while SharedPreferences is being checked.
  /// Loading always becomes false when the operation finishes,
  /// whether cart data exists, does not exist, or restoration fails.
  /// Used by: the constructor below, so it runs once on app startup.
  bool _hasExplicitMutation = false;

  Future<void> restoreCart() async {
    state = state.copyWith(loading: true);

    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      if (!mounted || _hasExplicitMutation) return;

      final String? jsonString = prefs.getString(_prefsKey);
      final bool resolvedTaxInclusive = prefs.getBool('cached_tax_inclusive') ?? false;

      // No saved cart.
      if (jsonString == null || jsonString.isEmpty) {
        state = CartState.initial(orderMode: _defaultOrderMode).copyWith(
          loading: true,
          taxInclusive: resolvedTaxInclusive,
        );
        return;
      }

      final Map<String, dynamic> decoded =
          json.decode(jsonString) as Map<String, dynamic>;

      final CartState restored = CartState.fromJson(decoded);
      final bool allowDineIn =
          !_ref.read(activeStoreFeaturesProvider).barcodeFirst;

      // Keep loading true until finally executes.
      // Remove an old waiting number when the restored cart is empty.
      state = restored.copyWith(
        loading: true,
        orderMode: !allowDineIn && restored.orderMode == OrderMode.dineIn
            ? OrderMode.takeaway
            : restored.orderMode,
        clearWaitingNumber: restored.items.isEmpty,
        taxInclusive: resolvedTaxInclusive,
      );
    } catch (error, stackTrace) {
      debugPrint('Cart restore failed: $error');
      debugPrintStack(stackTrace: stackTrace);

      if (mounted && !_hasExplicitMutation) {
        state = CartState.initial(orderMode: _defaultOrderMode).copyWith(
          loading: true,
        );
      }
    } finally {
      // This always executes, including after return or error.
      if (mounted) {
        state = state.copyWith(
          loading: false,
          hasRestoredOnce: true,
        );
      }
    }
  }

  // ── OFFLINE ───────────────────────────────────────────────────────────
  /// Saves cart to shared preferences (key `_cartPrefsKey`). Called after
  /// almost every cart mutation below (addItem, removeItem, increment/
  /// decrement, discounts, order mode, table, tax rate, ...) so the on-screen
  /// cart snapshot in SharedPreferences always matches `state`.
  Future<void> persistCart() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, json.encode(state.toJson()));
    } catch (e) {
      debugPrint('Cart persist skipped: $e');
    }
  }

  /// Best-effort sync to the remote/local `service` (the SWITCH POINT).
  /// Failures here are logged only — they must never prevent or roll back
  /// the on-disk `persistCart()` snapshot, which is the actual source of
  /// truth `restoreCart()` reads on refresh. Without this separation, any
  /// hiccup talking to `service` (e.g. the ApiCartService network round
  /// trip) would silently stop new items from ever being restored, or
  /// leave stale items frozen in the snapshot forever.
  Future<void> _syncService(
      Future<void> Function() action, String label) async {
    try {
      await action();
    } catch (e) {
      debugPrint('Cart $label (remote) failed: $e');
    }
  }

  /// Default constructor for CartNotifier.
  CartNotifier(
    this.service,
    this.waitingNumberService,
    this._ref, {
    int? userId,
  })  : _userId = userId,
        super(CartState.initial(
          orderMode: _ref.read(activeStoreFeaturesProvider).barcodeFirst
              ? OrderMode.takeaway
              : OrderMode.dineIn,
        ).copyWith(loading: true)) {
    restoreCart();
  }

  /// The cart service.
  final CartService service;
  final WaitingNumberService waitingNumberService;
  final Ref _ref;
  final int? _userId;

  // ── SWITCH POINT (via `service`) ──────────────────────────────────────
  /// Loads the cart from the service. `service` was injected by
  /// `cartProvider` below from `cartServiceProvider`
  /// (features/pos/services/cart_service.dart), which is itself the actual
  /// online/offline switch (`AppConfig.useApiCartService`). This method
  /// doesn't know or care which side it's talking to.
  Future<void> loadCart() async {
    try {
      final List<CartItem> list = await service.getCartItems();
      state = state.copyWith(items: list);
    } catch (e) {
      debugPrint('Cart load failed: $e');
      state = state.copyWith(loading: false);
    }
  }

  Future<int> ensureWaitingNumber() async {
    // if (state.items.isEmpty) {
    //   throw StateError(
    //     'Cannot create waiting number for an empty cart.',
    //   );
    // }

    if (state.waitingNumber != null) {
      return state.waitingNumber!;
    }

    final int number = await waitingNumberService.issueNumber();

    state = state.copyWith(waitingNumber: number);

    await persistCart();

    return number;
  }

  /// Loads a full set of items into the cart in one shot, e.g. when
  /// resuming a held ticket. Unlike calling [addItem] in a loop, this does
  /// NOT auto-issue a new waiting number per item — pass the ticket's
  /// original [waitingNumber] (looked up via
  /// `WaitingNumberService.getNumberForOrder`) so the resumed order keeps
  /// showing the same number instead of climbing to a new one. Pass null
  /// only for tickets held before waiting-number binding existed, in which
  /// case the next [ensureWaitingNumber] call will issue a fresh one.
  ///
  /// [heldTicketId], when set, records which backend ticket this cart came
  /// from so the Hold button can update that same ticket in place instead
  /// of creating a new one.
  Future<void> restoreItems({
    required List<CartItem> items,
    int? waitingNumber,
    int? heldTicketId,
    int? tableId,
    int? customerId,
    double? discount,
    DiscountType? discountType,
    String? discountReason,
    OrderMode? orderMode,
  }) async {
    _hasExplicitMutation = true;
    state = state.copyWith(loading: true);
    try {
      state = CartState.initial().copyWith(
        items: items,
        waitingNumber: waitingNumber,
        heldTicketId: heldTicketId,
        tableId: tableId,
        customerId: customerId,
        discount: discount,
        discountType: discountType,
        discountReason: discountReason,
        clearDiscountReason: discountReason == null,
        // Restores the ticket's own order type (Dine In / Takeaway /
        // Delivery) onto the working cart. Without this, resuming a
        // takeaway ticket left the cart on its default Dine In, and the
        // next hold would write that back over the ticket's real order type
        // — silently turning a takeaway order into a dine-in one.
        orderMode: orderMode,
        taxInclusive: state.taxInclusive,
      );
      await persistCart();
      await _syncService(() => service.saveCartItems(items), 'restore');
    } catch (e) {
      debugPrint('Cart restore failed: $e');
    } finally {
      state = state.copyWith(loading: false);
    }
  }

  /// Sums cart qty across every line for [productId] — a product can appear
  /// as several lines with different modifier selections — optionally
  /// excluding one line (used by [setItemQuantity] so a line's own current
  /// qty isn't double-counted against itself when computing its new total).
  int _cartQtyForProduct(int productId, {String? excludingLineId}) => state
      .items
      .where(
          (item) => item.product.id == productId && item.id != excludingLineId)
      .fold(0, (int sum, item) => sum + item.qty);

  /// Returns null if [product] can supply [desiredTotalQty] units across the
  /// whole cart — always true when it doesn't track inventory, matching the
  /// backend's own `outOfStock = trackInventory && availableSaleQty <= 0`
  /// formula — otherwise the number of units that ARE available (floored,
  /// clamped to >= 0 in case the backend snapshot is already oversold), for
  /// the "Only N available" message.
  int? _stockCapIfExceeded(Product product, int desiredTotalQty) {
    if (!product.trackInventory) return null;
    final double available = product.availableSaleQty ?? product.stock;
    if (desiredTotalQty <= available) return null;
    final int floored = available.floor();
    return floored < 0 ? 0 : floored;
  }

  /// Adds a new item to cart from a product. If the product is already in the
  /// cart, it increments the quantity (Loyverse-style direct tap). Never
  /// prompts for modifiers itself — if the product has any, the cashier
  /// picks them afterward via the "Modifier" button on the cart line.
  Future<CartMutationResult> addItemFromProduct(Product product) async {
    // Find existing item by product id (not string id which is ephemeral)
    final existingIdx =
        state.items.indexWhere((item) => item.product.id == product.id);

    if (existingIdx >= 0) {
      // Already in cart — increment quantity
      final existing = state.items[existingIdx];
      return incrementItem(existing.id);
    }

    // New line — defense-in-depth: the product grid doesn't itself filter
    // inactive/unsellable/out-of-stock products, so mirror the same checks
    // addProductByBarcode already applies before this path existed.
    if (!product.active) {
      return CartMutationResult.blocked('${product.nameEn} is inactive');
    }
    if (!product.sellable) {
      return CartMutationResult.blocked('${product.nameEn} is not sellable');
    }
    final int? cap = _stockCapIfExceeded(product, 1);
    if (cap != null) {
      return CartMutationResult.blocked(
        '${product.nameEn} is out of stock',
        stockCapAvailableQty: cap,
      );
    }

    // New item — generate unique id and add
    final newItem = CartItem(
      id: '${DateTime.now().microsecondsSinceEpoch}_${product.id}',
      product: product,
      qty: 1,
      addedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await addItem(newItem);
    return const CartMutationResult.ok();
  }

  /// Finds a product by barcode and adds it through the same local-cart path
  /// used when a cashier taps a product tile.
  Future<BarcodeAddResult> addProductByBarcode(String barcode) async {
    final String normalizedBarcode = barcode.trim();
    if (normalizedBarcode.isEmpty) {
      return const BarcodeAddResult(
        added: false,
        message: 'Enter or scan a barcode',
      );
    }

    try {
      Product? product;
      final String comparableBarcode = normalizedBarcode.toLowerCase();

      // Use an already-loaded product first for faster scanning. The visible
      // catalog may be filtered, so use normal product search as a fallback.
      for (final Product candidate in _ref.read(productsProvider).products) {
        if (candidate.barcode.trim().toLowerCase() == comparableBarcode) {
          product = candidate;
          break;
        }
      }

      product ??= await _ref
          .read(productsProvider.notifier)
          .findByBarcode(normalizedBarcode);

      if (product == null) {
        return BarcodeAddResult(
          added: false,
          message: 'No product found for barcode $normalizedBarcode',
        );
      }

      if (!product.active) {
        return BarcodeAddResult(
          added: false,
          message: '${product.nameEn} is inactive',
          product: product,
        );
      }

      if (!product.sellable) {
        return BarcodeAddResult(
          added: false,
          message: '${product.nameEn} is not sellable',
          product: product,
        );
      }

      if (product.outOfStock) {
        return BarcodeAddResult(
          added: false,
          message: '${product.nameEn} is out of stock',
          product: product,
        );
      }

      // This is the same path used by a normal product click. It adds a new
      // local-cart line or increases the quantity of an existing line.
      final CartMutationResult mutation = await addItemFromProduct(product);
      if (!mutation.ok) {
        return BarcodeAddResult(
          added: false,
          message: mutation.message ?? '${product.nameEn} is out of stock',
          product: product,
        );
      }

      return BarcodeAddResult(
        added: true,
        message: '${product.nameEn} added to cart',
        product: product,
      );
    } catch (error, stackTrace) {
      debugPrint('Barcode lookup failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      return BarcodeAddResult(
        added: false,
        message: 'Could not look up barcode $normalizedBarcode',
      );
    }
  }

  /// Merges [item] into [items] if a line with the same
  /// [CartItem.selectionKey] already exists (same product, same modifier
  /// combination, same note, same discount) — incrementing that line's
  /// `qty` by [item.qty] — otherwise appends [item] as a new line. Pure:
  /// returns the updated list without touching `state`, so a batch of
  /// several units (see [addItemsWithPerUnitModifiers]) can be folded in
  /// one at a time before a single `state`/persist/sync commit, the same
  /// way `frontend_flutter_qr_menu`'s cart provider merges by
  /// `selectionKey` on every add.
  List<CartItem> _mergeIntoLines(List<CartItem> items, CartItem item) {
    final idx = items
        .indexWhere((existing) => existing.selectionKey == item.selectionKey);
    if (idx < 0) {
      return <CartItem>[...items, item];
    }
    final merged = items[idx].copyWith(qty: items[idx].qty + item.qty);
    final updated = <CartItem>[...items];
    updated[idx] = merged;
    return updated;
  }

  // ── SWITCH POINT (via `service`) + OFFLINE (via `persistCart`) ────────
  /// Adds an item and assigns a waiting number to the cart.
  ///
  /// Merges into an existing line with the same [CartItem.selectionKey]
  /// (same product, same modifier combination, same note, same discount)
  /// by summing quantities, rather than always appending a new line — so
  /// re-adding "Iced Latte, Sugar 50%" through the modifier sheet when the
  /// cart already has that exact combination increments the existing line
  /// instead of creating a duplicate; adding it with a *different*
  /// modifier combination still starts its own line, since the keys don't
  /// match. See [CartItem.selectionKey]'s doc comment.
  ///
  /// The waiting number is created only once for the whole cart,
  /// not once for every product. Note the persistence order at the end:
  /// `persistCart()` (the OFFLINE UI-state snapshot `restoreCart()` reads on
  /// refresh) always runs first, and `service.saveCartItems` (the SWITCH
  /// POINT — ONLINE or OFFLINE CartService) is synced afterwards via
  /// `_syncService`, which swallows its own failures. This ordering matters:
  /// if the remote sync ran first and failed, the on-refresh snapshot would
  /// never see the change. The remaining mutators below (removeItem,
  /// incrementItem, decrementItem, setItemQuantity, setItemNote,
  /// setItemDiscount, clear, applyDiscount/clearDiscount, setOrderMode,
  /// setTaxRate, setCustomer, setTable) follow this same pattern: mutate
  /// `state`, persist locally, then best-effort sync `service.*`.
  Future<void> addItem(final CartItem item) async {
    state = state.copyWith(loading: true);

    try {
      int? waitingNumber = state.waitingNumber;

      // Assign a waiting number when the first product is added. A
      // failure here (e.g. a transient network hiccup) must never take
      // the item down with it — this used to sit in the same try block as
      // the state update below, so `issueNumber()` throwing skipped that
      // update entirely and silently dropped the item from the cart, while
      // `addItemFromProduct`/callers still reported success (see
      // `CartMutationResult.ok()`). The waiting number simply stays unset
      // and gets assigned whenever it next succeeds (`ensureWaitingNumber`
      // at checkout/hold time, or the next `addItem` call).
      if (waitingNumber == null) {
        try {
          waitingNumber = await waitingNumberService.issueNumber();
        } catch (e) {
          debugPrint('Waiting number issue failed: $e');
        }
      }

      state = state.copyWith(
        items: _mergeIntoLines(state.items, item),
        waitingNumber: waitingNumber,
      );

      await persistCart();
      await _syncService(() => service.saveCartItems(state.items), 'add');
    } catch (e) {
      debugPrint('Cart add failed: $e');
    } finally {
      state = state.copyWith(loading: false);
    }
  }

  /// Adds [product] with a separate modifier selection per unit — "Customize
  /// each" — instead of one shared selection for the whole quantity.
  /// [perUnitModifiers] has one entry per unit being added (its length is
  /// the quantity); e.g. 3 units picked as `[Sugar 50%, Sugar 50%, Sugar
  /// 100%]` collapse into two cart lines — qty 2 "Sugar: 50%" and qty 1
  /// "Sugar: 100%" — because the first two units share a
  /// [CartItem.selectionKey] and the third doesn't. A line already in the
  /// cart with a matching `selectionKey` is merged into as well, exactly
  /// like [addItem].
  ///
  /// This is the cart/model layer only for the "Customize each" flow — no
  /// UI calls this yet (see `ProductModifierSheet`, which still only ever
  /// builds one shared-modifier [CartItem] via [addItem]/`addItemFromProduct`;
  /// wiring a per-unit selection UI into this method is a follow-up task).
  ///
  /// The plain "same modifiers for the whole quantity" default is
  /// unaffected: passing every unit the same selections here (or just
  /// using [addItem] with `qty` set directly, as today) still produces one
  /// line with that quantity, since every unit's [CartItem.selectionKey]
  /// is identical and all of them merge into the same line.
  Future<void> addItemsWithPerUnitModifiers({
    required Product product,
    required List<List<SelectedModifier>> perUnitModifiers,
    String? note,
  }) async {
    if (perUnitModifiers.isEmpty) return;

    state = state.copyWith(loading: true);
    try {
      int? waitingNumber = state.waitingNumber;
      // See addItem's matching comment: a waiting-number failure must
      // never take these items down with it.
      if (waitingNumber == null) {
        try {
          waitingNumber = await waitingNumberService.issueNumber();
        } catch (e) {
          debugPrint('Waiting number issue failed: $e');
        }
      }

      var items = state.items;
      final baseId = DateTime.now().microsecondsSinceEpoch;
      var unitIndex = 0;
      for (final unitModifiers in perUnitModifiers) {
        final candidate = CartItem(
          id: '${baseId}_${product.id}_${unitIndex++}',
          product: product,
          qty: 1,
          addedAt: DateTime.now().millisecondsSinceEpoch,
          note: note,
          selectedModifiers: unitModifiers,
        );
        items = _mergeIntoLines(items, candidate);
      }

      state = state.copyWith(items: items, waitingNumber: waitingNumber);
      await persistCart();
      await _syncService(
          () => service.saveCartItems(state.items), 'add per-unit modifiers');
    } catch (e) {
      debugPrint('Cart add (per-unit modifiers) failed: $e');
    } finally {
      state = state.copyWith(loading: false);
    }
  }

  /// Removes an item from the cart. Also the common funnel [decrementItem]/
  /// [setItemQuantity] fall through to once a line's quantity reaches zero,
  /// so this is the one place that needs to notice when the LAST line of a
  /// resumed ticket's cart is removed.
  Future<void> removeItem(final String id) async {
    state = state.copyWith(loading: true);
    try {
      state = state.copyWith(
          items: state.items.where((element) => element.id != id).toList());
      await persistCart();
      await _syncService(() => service.saveCartItems(state.items), 'remove');
      if (state.items.isEmpty && state.heldTicketId != null) {
        // Deleting every line of a resumed ticket one-by-one (unlike
        // hitting "Clear") never used to touch the ticket at all, leaving
        // it stuck `in_progress` forever — invisible in the Held Tickets
        // list and unreachable from anywhere in the app (see
        // HeldTicketNotifier's doc comment on that status). Put it back on
        // hold with its now-empty line list instead, same as "Clear"
        // already does. cancelResume() resets state via its own clear()
        // call, so the `finally` below is then a harmless no-op on top of
        // that already-reset state.
        await _ref.read(heldTicketProvider.notifier).cancelResume();
      }
    } catch (e) {
      debugPrint('Cart remove failed: $e');
    } finally {
      state = state.copyWith(loading: false);
    }
  }

  /// increment quantity of an existing item (or add if not present)
  Future<CartMutationResult> incrementItem(final String id) async {
    final int idx = state.items.indexWhere((final CartItem i) => i.id == id);
    if (idx < 0) {
      return const CartMutationResult.ok();
    }

    final CartItem item = state.items[idx];
    final int? cap = _stockCapIfExceeded(
      item.product,
      _cartQtyForProduct(item.product.id) + 1,
    );
    if (cap != null) {
      return CartMutationResult.blocked(
        '${item.product.nameEn} is out of stock',
        stockCapAvailableQty: cap,
      );
    }

    state = state.copyWith(loading: true);
    try {
      final CartItem updated = item.copyWith(qty: item.qty + 1);
      final List<CartItem> list = <CartItem>[...state.items];
      list[idx] = updated;
      state = state.copyWith(items: list);
      await persistCart();
      await _syncService(() => service.saveCartItems(state.items), 'increment');
    } catch (e) {
      debugPrint('Cart increment failed: $e');
    } finally {
      state = state.copyWith(loading: false);
    }
    return const CartMutationResult.ok();
  }

  /// decrement quantity, removing item if it reaches zero
  Future<void> decrementItem(final String id) async {
    state = state.copyWith(loading: true);
    try {
      final int idx = state.items.indexWhere((final CartItem i) => i.id == id);
      if (idx >= 0) {
        final CartItem item = state.items[idx];
        if (item.qty <= 1) {
          await removeItem(id);
        } else {
          final CartItem updated = item.copyWith(qty: item.qty - 1);
          final List<CartItem> list = <CartItem>[...state.items];
          list[idx] = updated;
          state = state.copyWith(items: list);
          await persistCart();
          await _syncService(
              () => service.saveCartItems(state.items), 'decrement');
        }
      }
    } catch (e) {
      debugPrint('Cart decrement failed: $e');
    } finally {
      state = state.copyWith(loading: false);
    }
  }

  /// Set a specific quantity for an existing item (removes item if qty <= 0).
  Future<CartMutationResult> setItemQuantity(
    final String id,
    final int qty,
  ) async {
    state = state.copyWith(loading: true);
    try {
      final int idx = state.items.indexWhere((final CartItem i) => i.id == id);
      if (idx < 0) {
        return const CartMutationResult.ok();
      }
      if (qty <= 0) {
        await removeItem(id);
        return const CartMutationResult.ok();
      }
      final CartItem item = state.items[idx];
      final int? cap = _stockCapIfExceeded(
        item.product,
        _cartQtyForProduct(item.product.id, excludingLineId: id) + qty,
      );
      if (cap != null) {
        return CartMutationResult.blocked(
          '${item.product.nameEn} is out of stock',
          stockCapAvailableQty: cap,
        );
      }
      final CartItem updated = item.copyWith(qty: qty);
      final List<CartItem> list = <CartItem>[...state.items];
      list[idx] = updated;
      state = state.copyWith(items: list);
      await persistCart();
      await _syncService(
          () => service.saveCartItems(state.items), 'quantity update');
    } catch (e) {
      debugPrint('Cart quantity update failed: $e');
    } finally {
      state = state.copyWith(loading: false);
    }
    return const CartMutationResult.ok();
  }

  /// Update the modifier selections attached to a cart item (e.g. choosing
  /// a Sugar Level for an Ice Latte already in the cart). Also updates the
  /// quantity/note if they were changed in the same edit sheet.
  Future<void> setItemModifiers(
    final String id, {
    required List<SelectedModifier> selectedModifiers,
    int? qty,
    String? note,
  }) async {
    state = state.copyWith(loading: true);
    try {
      final int idx = state.items.indexWhere((final CartItem i) => i.id == id);
      if (idx < 0) {
        return;
      }
      final CartItem item = state.items[idx];
      final int nextQty = qty ?? item.qty;
      if (nextQty <= 0) {
        await removeItem(id);
        return;
      }
      final int? cap = _stockCapIfExceeded(
        item.product,
        _cartQtyForProduct(item.product.id, excludingLineId: id) + nextQty,
      );
      if (cap != null) {
        return;
      }
      final CartItem updated = item.copyWith(
        qty: nextQty,
        note: note,
        selectedModifiers: selectedModifiers,
      );
      final List<CartItem> list = <CartItem>[...state.items];
      final int mergeIdx = list.indexWhere(
        (final CartItem other) =>
            other.id != id && other.selectionKey == updated.selectionKey,
      );
      if (mergeIdx >= 0) {
        final CartItem existing = list[mergeIdx];
        list[mergeIdx] = existing.copyWith(qty: existing.qty + updated.qty);
        list.removeAt(idx);
      } else {
        list[idx] = updated;
      }
      state = state.copyWith(items: list);
      await persistCart();
      await _syncService(
          () => service.saveCartItems(state.items), 'modifier update');
    } catch (e) {
      debugPrint('Cart modifier update failed: $e');
    } finally {
      state = state.copyWith(loading: false);
    }
  }

  /// Update the note attached to a cart item.
  Future<void> setItemNote(final String id, final String? note) async {
    state = state.copyWith(loading: true);
    try {
      final int idx = state.items.indexWhere((final CartItem i) => i.id == id);
      if (idx < 0) {
        return;
      }
      final CartItem item = state.items[idx];
      final CartItem updated = item.copyWith(note: note);
      final List<CartItem> list = <CartItem>[...state.items];
      list[idx] = updated;
      state = state.copyWith(items: list);
      await persistCart();
      await _syncService(
          () => service.saveCartItems(state.items), 'note update');
    } catch (e) {
      debugPrint('Cart note update failed: $e');
    } finally {
      state = state.copyWith(loading: false);
    }
  }

  /// Clears the cart.
  Future<void> clear({
    bool releaseWaitingNumber = true,
  }) async {
    final int? waitingNumber = state.waitingNumber;

    state = state.copyWith(loading: true);

    if (releaseWaitingNumber && waitingNumber != null) {
      try {
        await waitingNumberService.releaseNumber(waitingNumber);
      } catch (e) {
        debugPrint('Cart clear (release waiting number) failed: $e');
      }
    }

    // Reset local state and the on-disk snapshot unconditionally, so a
    // failure below (e.g. a network blip clearing the remote cart) can
    // never leave the SharedPreferences snapshot stuck with stale items
    // that `restoreCart()` would bring back on the next refresh.
    state = CartState.initial(orderMode: _defaultOrderMode).copyWith(
      taxInclusive: state.taxInclusive,
    );
    await persistCart();
    await _syncService(() => service.clearCart(), 'clear');
    state = state.copyWith(loading: false);
  }

  /// Apply a discount (amount or percent). [reason] is the picked catalog
  /// Discount's `nameEn` when applied via `showDiscountCatalogPickerDialog`
  /// — null for a manually-typed amount or a quick-preset chip.
  void applyDiscount(final double amount,
      {DiscountType type = DiscountType.fixed, String? reason}) {
    state = state.copyWith(
      discount: amount,
      discountType: type,
      discountReason: reason,
      clearDiscountReason: reason == null,
    );
    persistCart();
  }

  /// Remove any discount.
  void clearDiscount() {
    state = state.copyWith(
      discount: 0,
      discountType: DiscountType.fixed,
      clearDiscountReason: true,
    );
    persistCart();
  }

  /// Set the order mode (Dine-in / Takeaway / Delivery).
  void setOrderMode(OrderMode mode) {
    state = state.copyWith(orderMode: mode);
    persistCart();
  }

  /// Synchronizes store tax-inclusive setting after bootstrap refresh.
  void syncTaxInclusive(bool taxInclusive) {
    if (state.taxInclusive == taxInclusive) return;
    state = state.copyWith(taxInclusive: taxInclusive);
    persistCart();
  }

  /// Apply loyalty deduction.
  void applyLoyalty(final double amount) {
    state = state.copyWith(loyalty: amount);
  }

  /// Remove any loyalty deduction.
  void clearLoyalty() => state = state.copyWith(loyalty: 0);

  /// Set per-item discount amount (applied per unit).
  Future<void> setItemDiscount(String id, double amount) async {
    state = state.copyWith(loading: true);
    try {
      final idx = state.items.indexWhere((i) => i.id == id);
      if (idx < 0) return;
      final item = state.items[idx];
      final adjusted = amount.clamp(0.0, item.product.price);
      final updated = item.copyWith(discountAmount: adjusted);
      final list = [...state.items];
      list[idx] = updated;
      state = state.copyWith(items: list);
      await persistCart();
      await _syncService(
          () => service.saveCartItems(state.items), 'item discount');
    } catch (e) {
      debugPrint('Cart item discount failed: $e');
    } finally {
      state = state.copyWith(loading: false);
    }
  }

  /// Set the customer for this cart.
  void setCustomer(int customerId) {
    state = state.copyWith(customerId: customerId);
    persistCart();
  }

  /// Redeems [reward] on this cart — [discountAmount] (already resolved
  /// against this cart's subtotal for a PERCENT reward, see
  /// RewardPickerDialog) lands in the pre-existing [CartState.loyalty]
  /// field so the totals/CartFooter math that already subtracts it just
  /// works; [reward]'s id/points cost are tracked separately so checkout
  /// can send `redeemedRewardId` and the receipt can show what was spent.
  void applyReward(Reward reward, double discountAmount) {
    state = state.copyWith(
      redeemedRewardId: reward.id,
      redeemedRewardPointsCost: reward.pointsCost,
      redeemedRewardNameEn: reward.nameEn,
      redeemedRewardNameKm: reward.nameKm,
      loyalty: discountAmount,
    );
    persistCart();
  }

  /// Clears any redeemed reward (and its cash value) without touching the customer.
  void clearReward() {
    state = state.copyWith(clearReward: true);
    persistCart();
  }

  /// Reverts the cart to a walk-in (no customer) sale.
  void clearCustomer() {
    state = state.copyWith(clearCustomer: true);
    persistCart();
  }

  /// Set the table for dine-in orders. Optional — counter-service shops
  /// never call this and the cart just stays table-less.
  void setTable(int tableId) {
    state = state.copyWith(tableId: tableId);
    persistCart();
  }

  /// Detaches the table from this cart (e.g. counter-service order, or the
  /// cashier picked "No Table" in the table picker).
  void clearTable() {
    state = state.copyWith(clearTable: true);
    persistCart();
  }
}

// ══ SWITCH POINT (assembly) ═══════════════════════════════════════════
/// Provider for the cart notifier. Reads `cartServiceProvider` (the actual
/// ONLINE/OFFLINE switch, defined in cart_service.dart) and injects the
/// resolved CartService into CartNotifier — this is where the switch
/// point's output gets wired into the rest of the cart UI.
final StateNotifierProvider<CartNotifier, CartState> cartProvider =
    StateNotifierProvider<CartNotifier, CartState>(
        (final StateNotifierProviderRef<CartNotifier, CartState> ref) {
  // Recreate & isolate the cart per signed-in user so fast shift handoffs
  // (Cashier A logs out -> Cashier B logs in) never leak unpaid items/customer/table.
  final int? userId = ref.watch(sessionUserIdProvider);
  final CartService service = ref.read(cartServiceProvider);
  final WaitingNumberService waitingNumberService =
      ref.read(waitingNumberServiceProvider);

  return CartNotifier(
    service,
    waitingNumberService,
    ref,
    userId: userId,
  );
});
