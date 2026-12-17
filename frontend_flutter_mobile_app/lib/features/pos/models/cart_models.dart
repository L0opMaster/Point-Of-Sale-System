import 'dart:convert';

import 'product_models.dart';
import 'table_models.dart';

/// A single modifier option selected for a [CartItem] at checkout.
///
/// The `toJson`/`fromJson` field names (`groupId,groupName,optionId,
/// optionName,priceDelta`) are the exact contract the backend parses
/// `SaleLine.modifierData` against — do not rename them.
class SelectedModifier {
  const SelectedModifier({
    required this.groupId,
    required this.groupName,
    required this.optionId,
    required this.optionName,
    required this.priceDelta,
  });

  final int groupId;
  final String groupName;
  final int optionId;
  final String optionName;
  final double priceDelta;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'groupId': groupId,
    'groupName': groupName,
    'optionId': optionId,
    'optionName': optionName,
    'priceDelta': priceDelta,
  };

  factory SelectedModifier.fromJson(Map<String, dynamic> json) =>
      SelectedModifier(
        groupId: (json['groupId'] as num?)?.toInt() ?? 0,
        groupName: json['groupName'] as String? ?? '',
        optionId: (json['optionId'] as num?)?.toInt() ?? 0,
        optionName: json['optionName'] as String? ?? '',
        priceDelta: (json['priceDelta'] as num?)?.toDouble() ?? 0,
      );
}

/// Discount type for cart
enum DiscountType { fixed, percent }

/// Modes for orders in the POS.
enum OrderMode {
  /// Dine in order.
  dineIn,

  /// Takeaway order.
  takeaway,

  /// Delivery order.
  delivery,
}

extension OrderModeExtension on OrderMode {
  String get label {
    switch (this) {
      case OrderMode.dineIn:
        return 'Dine In';
      case OrderMode.takeaway:
        return 'Takeaway';
      case OrderMode.delivery:
        return 'Delivery';
    }
  }

  /// The wire value the backend stores on a Sale (`orderMode`) — see
  /// `SaleService.createSale`'s `orderMode` field.
  String get backendValue {
    switch (this) {
      case OrderMode.dineIn:
        return 'DINE_IN';
      case OrderMode.takeaway:
        return 'TAKEAWAY';
      case OrderMode.delivery:
        return 'DELIVERY';
    }
  }
}

/// Parses a backend order-mode string (`DINE_IN` / `TAKEAWAY` / `DELIVERY`,
/// case-insensitive) back into an [OrderMode].
///
/// Returns null for null/empty/unrecognized input on purpose: a receipt for
/// a sale created before `orderMode` existed (or by a path that never set
/// it) must omit its order-type row rather than silently claiming the order
/// was Dine In.
OrderMode? orderModeFromBackend(String? raw) {
  switch (raw?.trim().toUpperCase()) {
    case 'DINE_IN':
    case 'DINEIN':
      return OrderMode.dineIn;
    case 'TAKEAWAY':
    case 'TAKE_AWAY':
      return OrderMode.takeaway;
    case 'DELIVERY':
      return OrderMode.delivery;
    default:
      return null;
  }
}

/// Order status for held orders.
enum OrderStatus { open, closed, pending }

/// Model for a held order in the cart.
class HeldOrder {
  /// Default constructor for HeldOrder.
  HeldOrder({
    required this.id,
    required this.status,
    this.cartItems,
    this.table,
    this.orderMode,
    this.createdAt,
    this.waitingNumber,
    this.orderSource,
    this.invoiceDiscount,
    this.discountReason,
    this.acceptanceStatus,
    this.customerId,
    this.serverSubtotal,
    this.serverTaxAmount,
    this.serverTotal,
    this.voidNeedsApproval = false,
    this.localOnly = false,
  });

  /// True when deleting this ticket needs VOID_SALE or a manager's approval and a reason: the server says so when it was sent to the
  /// kitchen or has a payment.
  final bool voidNeedsApproval;

  /// True when this held draft lives only in on-device SQLite (`id < 0`).
  final bool localOnly;

  /// The unique identifier of the held order.
  final int id;

  /// The status of the held order.
  final String status;

  /// The list of items in the cart.
  final List<CartItem>? cartItems;

  /// The table associated with the order.
  final RestaurantTable? table;

  /// How this ticket is served (Dine In / Takeaway / Delivery), read from
  /// the backend ticket's `orderMode`. Null for a ticket the backend never
  /// tagged, in which case the pre-payment bill falls back to the table
  /// presence (a table means dine-in) rather than guessing. Printed as the
  /// bill's "Order Type" row — see `ReceiptViewModel.orderMode`.
  final OrderMode? orderMode;

  /// Sequentail waiting/ queue number given to customer
  final int? waitingNumber;

  /// Cart-level discount, already resolved to an absolute amount — see
  /// `Sale.invoiceDiscount`'s doc comment (backend). Restoring this ticket
  /// into the cart applies it as a fixed-amount discount (see
  /// `HeldTicketNotifier.restoreTicket`), same as how it's redisplayed
  /// after a regular sale is paid — the original percent entry (if any) is
  /// resolved to this amount once persisted and isn't remembered as a
  /// percent past that point.
  final double? invoiceDiscount;

  /// Human-readable label for [invoiceDiscount] — e.g. a named catalog
  /// Discount's `nameEn` — read back from the sale's SaleDiscount audit row.
  /// Null for a manually-typed amount.
  final String? discountReason;

  /// ISO-8601 timestamp when the ticket was created/held.
  final String? createdAt;

  /// Who created this ticket — `"POS"` (a cashier, the default/normal
  /// case), `"CUSTOMER"` (a customer via the table QR ordering flow), or
  /// `"WAITER"` (staff via the waiter-order app). Used purely for display
  /// (the "QR ORDER" badge in `open_ticket_page.dart`/
  /// `held_tickets_dialog.dart`) — never affects totals/calculation logic.
  final String? orderSource;

  /// Staff review of a customer/waiter-submitted order — `"SUBMITTED"`,
  /// `"ACCEPTED"`, `"REJECTED"`, or null for a ticket never submitted
  /// through that flow (e.g. a normal cashier-entered ticket). Orthogonal
  /// to [status] — a rejected ticket's `status` stays whatever it already
  /// was (typically `"HOLD"`), so this is the only field that tells a
  /// rejected held ticket apart in `held_tickets_dialog.dart`'s badge.
  final String? acceptanceStatus;

  /// Whether this ticket was declined by a cashier after a customer/waiter
  /// submitted it — see [acceptanceStatus].
  bool get isRejected => acceptanceStatus == 'REJECTED';

  /// The customer already attached to this ticket's underlying Sale, if
  /// any — mirrors the backend's `HeldTicketDtos.HeldTicketResponse.customerId`.
  /// Carried into the cart when resuming this ticket (see
  /// `HeldTicketNotifier.restoreTicket`) so re-holding it doesn't silently
  /// clear the customer (`HeldTicketService#upsert` treats an absent
  /// customerId as "no customer" and clears whatever was there).
  final int? customerId;

  /// The ticket's priced breakdown as the backend computed and stored it —
  /// `subtotal - invoiceDiscount + taxAmount = total`. Null for a ticket built
  /// locally; see `heldOrderTotals` (which prefers these over re-deriving tax
  /// on the client).
  final double? serverSubtotal;
  final double? serverTaxAmount;
  final double? serverTotal;

  /// Creates HeldOrder from JSON.
  factory HeldOrder.fromJson(Map<String, dynamic> json) {
    final dynamic rawId = json['id'];
    final int id = rawId is int ? rawId : int.tryParse(rawId.toString()) ?? 0;

    return HeldOrder(
      id: id,
      status: json['status'] as String? ?? 'open',
      cartItems: json['cart'] != null
          ? (json['cart'] as List<dynamic>)
                .map(
                  (dynamic e) => CartItem.fromJson(e as Map<String, dynamic>),
                )
                .toList()
          : null,
      table: json['table'] != null
          ? RestaurantTable.fromJson(json['table'] as Map<String, dynamic>)
          : (json['tableName'] != null
                ? RestaurantTable.sample().copyWith(
                    tableNumber: json['tableName'] as String,
                    displayName: 'Table ${json['tableName'] as String}',
                  )
                : null),
      createdAt: json['createdAt'] as String?,
      waitingNumber: json['waitingNumber'] as int?,
      orderMode: orderModeFromBackend(json['orderMode'] as String?),
      orderSource: json['orderSource'] as String?,
      invoiceDiscount: (json['invoiceDiscount'] as num?)?.toDouble(),
      discountReason: json['discountReason'] as String?,
      acceptanceStatus: json['acceptanceStatus'] as String?,
      customerId: (json['customerId'] as num?)?.toInt(),
      serverSubtotal: (json['subtotal'] as num?)?.toDouble(),
      serverTaxAmount: (json['taxAmount'] as num?)?.toDouble(),
      serverTotal: (json['total'] as num?)?.toDouble(),
      voidNeedsApproval: json['voidNeedsApproval'] as bool? ?? false,
      localOnly: (json['localOnly'] as bool? ?? false) || id < 0,
    );
  }

  /// Converts HeldOrder to JSON.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'status': status,
    if (cartItems != null)
      'cart': cartItems!.map((CartItem e) => e.toJson()).toList(),
    if (table != null) 'table': table!.toJson(),
    if (createdAt != null) 'createdAt': createdAt,
    if (waitingNumber != null) 'waitingNumber': waitingNumber,
    if (orderMode != null) 'orderMode': orderMode!.backendValue,
    if (orderSource != null) 'orderSource': orderSource,
    if (acceptanceStatus != null) 'acceptanceStatus': acceptanceStatus,
    if (customerId != null) 'customerId': customerId,
  };

  /// Whether this ticket was created by a customer via the table QR
  /// self-order flow, rather than entered by a cashier at the register.
  /// `Sale.orderSource` was renamed from `"QR_SELF_ORDER"` to `"CUSTOMER"`
  /// (see backend migration V125__rename_qr_self_order_source_to_customer)
  /// — matching that here, not the pre-rename literal.
  bool get isQrSelfOrder => orderSource == 'CUSTOMER';

  /// Creates a copy with optional updated values
  HeldOrder copyWith({
    int? id,
    String? status,
    List<CartItem>? cartItems,
    RestaurantTable? table,
    OrderMode? orderMode,
    String? createdAt,
    int? waitingNumber,
    String? orderSource,
    String? acceptanceStatus,
    double? serverSubtotal,
    double? serverTaxAmount,
    double? serverTotal,
    bool? voidNeedsApproval,
  }) {
    return HeldOrder(
      id: id ?? this.id,
      status: status ?? this.status,
      cartItems: cartItems ?? this.cartItems,
      table: table ?? this.table,
      orderMode: orderMode ?? this.orderMode,
      createdAt: createdAt ?? this.createdAt,
      waitingNumber: waitingNumber ?? this.waitingNumber,
      orderSource: orderSource ?? this.orderSource,
      acceptanceStatus: acceptanceStatus ?? this.acceptanceStatus,
      serverSubtotal: serverSubtotal ?? this.serverSubtotal,
      serverTaxAmount: serverTaxAmount ?? this.serverTaxAmount,
      serverTotal: serverTotal ?? this.serverTotal,
      voidNeedsApproval: voidNeedsApproval ?? this.voidNeedsApproval,
    );
  }

  /// Sample data for testing.
  static HeldOrder sample() =>
      HeldOrder(id: 1, status: 'open', table: RestaurantTable.sample());
}

enum WaitingTicketStatus { held, paid, ready }

extension WaitingTicketStatusExtension on WaitingTicketStatus {
  String get label {
    switch (this) {
      case WaitingTicketStatus.held:
        return 'Pay Later';
      case WaitingTicketStatus.paid:
        return 'Paid';
      case WaitingTicketStatus.ready:
        return 'Ready';
    }
  }

  static WaitingTicketStatus fromString(String? value) {
    switch (value) {
      case 'paid':
        return WaitingTicketStatus.paid;
      case 'ready':
        return WaitingTicketStatus.ready;
      case 'held':
      default:
        return WaitingTicketStatus.held;
    }
  }
}

/// A local queue ticket because the backend currently has no waiting numbers.
class WaitingTicket {
  const WaitingTicket({
    required this.id,
    required this.waitingNumber,
    required this.items,
    required this.orderMode,
    required this.status,
    required this.total,
    required this.createdAt,
    this.orderId,
  });

  /// Local unique ticket ID.
  final String id;

  /// Backend held/sale order ID when available.
  final int? orderId;

  /// Queue number from 1 to 100.
  final int waitingNumber;

  final List<CartItem> items;
  final OrderMode orderMode;
  final WaitingTicketStatus status;
  final double total;
  final String createdAt;

  WaitingTicket copyWith({
    String? id,
    int? orderId,
    int? waitingNumber,
    List<CartItem>? items,
    OrderMode? orderMode,
    WaitingTicketStatus? status,
    double? total,
    String? createdAt,
  }) {
    return WaitingTicket(
      id: id ?? this.id,
      orderId: orderId ?? this.orderId,
      waitingNumber: waitingNumber ?? this.waitingNumber,
      items: items ?? this.items,
      orderMode: orderMode ?? this.orderMode,
      status: status ?? this.status,
      total: total ?? this.total,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  factory WaitingTicket.fromJson(Map<String, dynamic> json) {
    final dynamic rawOrderId = json['orderId'];

    return WaitingTicket(
      id: json['id']?.toString() ?? '',
      orderId: rawOrderId == null
          ? null
          : rawOrderId is int
          ? rawOrderId
          : int.tryParse(rawOrderId.toString()),
      waitingNumber:
          (json['waitingNumber'] as num?)?.toInt() ??
          int.tryParse(json['waitingNumber']?.toString() ?? '') ??
          0,
      items: (json['items'] as List<dynamic>? ?? <dynamic>[])
          .map(
            (dynamic item) => CartItem.fromJson(item as Map<String, dynamic>),
          )
          .toList(),
      orderMode:
          OrderMode.values[(json['orderMode'] as num?)?.toInt() ??
              OrderMode.dineIn.index],
      status: WaitingTicketStatusExtension.fromString(
        json['status']?.toString(),
      ),
      total: (json['total'] as num?)?.toDouble() ?? 0,
      createdAt:
          json['createdAt']?.toString() ?? DateTime.now().toIso8601String(),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      if (orderId != null) 'orderId': orderId,
      'waitingNumber': waitingNumber,
      'items': items.map((CartItem item) => item.toJson()).toList(),
      'orderMode': orderMode.index,
      'status': status.name,
      'total': total,
      'createdAt': createdAt,
    };
  }
}

/// Model for an item in the cart.
class CartItem {
  /// Default constructor for CartItem.
  CartItem({
    required this.id,
    required this.product,
    required this.qty,
    required this.addedAt,
    this.note,
    this.discountAmount,
    this.selectedModifiers = const [],
    this.roundId,
  });

  /// The unique identifier of the cart item.
  final String id;

  /// The product in the cart.
  final Product product;

  /// The quantity of the product.
  final int qty;

  /// The timestamp when the item was added to the cart.
  final int addedAt;

  /// The note for the cart item.
  final String? note;

  /// Per-unit discount amount for this item.
  final double? discountAmount;

  /// Modifier options selected for this item (e.g. Size: Large).
  final List<SelectedModifier> selectedModifiers;

  /// Which QR self-order submission this item came from, if any — see
  /// backend `SaleLine.roundId`. Null for items added directly by a
  /// cashier. Used purely to group a table's bill by order round.
  final String? roundId;

  /// Sum of every selected modifier option's price delta (e.g. "Large +$0.50").
  double get modifierPriceDelta =>
      selectedModifiers.fold(0.0, (sum, m) => sum + m.priceDelta);

  /// Per-unit price including modifier surcharges — what the backend charges
  /// per unit once it adds the same `selectedModifiers` deltas on its side
  /// (see `SaleService.modifierPriceDelta`), so this must stay in sync with it.
  double get unitPrice => product.price + modifierPriceDelta;

  /// Line total for this cart item ([unitPrice] × [qty]), before any
  /// per-line discount.
  double get lineTotal => unitPrice * qty;

  /// Human-readable modifier summary, grouped by group name, e.g.
  /// `"Size: Large, Toppings: Cheese, Bacon"`.
  String get modifierSummaryText {
    if (selectedModifiers.isEmpty) return '';
    final Map<String, List<String>> byGroup = <String, List<String>>{};
    final List<String> order = [];
    for (final m in selectedModifiers) {
      if (!byGroup.containsKey(m.groupName)) {
        byGroup[m.groupName] = [];
        order.add(m.groupName);
      }
      byGroup[m.groupName]!.add(m.optionName);
    }
    return order
        .map((groupName) => '$groupName: ${byGroup[groupName]!.join(', ')}')
        .join(', ');
  }

  /// JSON-encoded modifier data matching the backend contract
  /// (`SaleLineRequest.modifierData`) — a JSON array of
  /// `{groupId,groupName,optionId,optionName,priceDelta}`.
  String get modifierDataJson =>
      jsonEncode(selectedModifiers.map((m) => m.toJson()).toList());

  /// Identity key for merging cart lines: two [CartItem]s with the same
  /// [selectionKey] represent the exact same purchase (same product, same
  /// modifier combination, same note, same per-unit discount) and can be
  /// safely combined into one line with a summed [qty] instead of staying
  /// as separate lines. Same concept as
  /// `frontend_flutter_qr_menu`'s `CartItem.selectionKey`, adapted to this
  /// app's field names (`selectedModifiers`/`groupId`/`optionId` here vs.
  /// `modifiers`/`groupId`/`option.id` there) and extended with
  /// [discountAmount] — a per-unit discount is a real price difference, so
  /// two lines that only differ by discount must never silently merge into
  /// one with just one of the two discounts surviving.
  ///
  /// Used by `CartNotifier._mergeIntoLines` (see cart_provider.dart) to
  /// decide whether adding a unit joins an existing line or starts a new
  /// one — in particular, this is what lets "Ice Latte × 2, Sugar 50% for
  /// both" stay one line while "Ice Latte, cup 1 Sugar 50% / cup 2 Sugar
  /// 100%" becomes two.
  String get selectionKey {
    final ids =
        selectedModifiers.map((m) => '${m.groupId}:${m.optionId}').toList()
          ..sort();
    return '${product.id}|${ids.join(',')}|${note ?? ''}|${discountAmount ?? ''}';
  }

  /// Creates a copy of the cart item with the given fields updated.
  CartItem copyWith({
    String? id,
    Product? product,
    int? qty,
    int? addedAt,
    String? note,
    double? discountAmount,
    List<SelectedModifier>? selectedModifiers,
    String? roundId,
  }) {
    return CartItem(
      id: id ?? this.id,
      product: product ?? this.product,
      qty: qty ?? this.qty,
      addedAt: addedAt ?? this.addedAt,
      note: note ?? this.note,
      discountAmount: discountAmount ?? this.discountAmount,
      selectedModifiers: selectedModifiers ?? this.selectedModifiers,
      roundId: roundId ?? this.roundId,
    );
  }

  /// Creates CartItem from JSON.
  ///
  /// The API returns a flattened structure (`productId`, `unitPrice`, etc.)
  /// while the local in-memory cart stores a nested `product` object. This
  /// factory handles both shapes so the same model can be used in tests and
  /// once the network integration is wired up.
  factory CartItem.fromJson(final Map<String, dynamic> json) {
    if (json.containsKey('product')) {
      // existing local shape
      return CartItem(
        id: json['id'] as String,
        product: Product.fromJson(json['product'] as Map<String, dynamic>),
        qty: json['qty'] as int,
        addedAt: json['addedAt'] as int,
        note: json['note'] as String?,
        discountAmount: (json['discountAmount'] as num?)?.toDouble(),
        selectedModifiers: json['selectedModifiers'] is List
            ? (json['selectedModifiers'] as List<dynamic>)
                  .whereType<Map>()
                  .map(
                    (e) =>
                        SelectedModifier.fromJson(Map<String, dynamic>.from(e)),
                  )
                  .toList()
            : const [],
        roundId: json['roundId'] as String?,
      );
    }

    // backend/API shape
    final double price = (json['unitPrice'] as num?)?.toDouble() ?? 0;
    final Product product = Product(
      id: (json['productId'] as num?)?.toInt() ?? 0,
      sku: json['productSku'] as String? ?? '',
      barcode: '',
      nameEn: json['productNameEn'] as String? ?? '',
      nameKm: json['productNameKm'] as String? ?? '',
      price: price,
      cost: 0,
      // Matches the backend's SaleLineResponse.taxRate (flattened API shape
      // for this branch — the nested-product branch above already carries
      // this via Product.fromJson).
      taxRate: (json['taxRate'] as num?)?.toDouble() ?? 0,
      // The line's frozen tax: `taxRate` here is the rate that was actually
      // applied to it (0 if Global Tax or the item's own switch was off), so
      // it IS the effective rate — not the product's current setting.
      taxEnabled:
          json['taxEnabled'] as bool? ??
          ((json['taxRate'] as num?)?.toDouble() ?? 0) > 0,
      effectiveTaxRate: (json['taxRate'] as num?)?.toDouble() ?? 0,
      stock: 0,
      active: true,
      trackInventory: false,
      imageUrl: null,
      categoryId: 0,
    );
    return CartItem(
      id: json['id'].toString(),
      product: product,
      qty: json['quantity'] as int,
      addedAt: DateTime.now().millisecondsSinceEpoch,
      note: json['note'] as String?,
      discountAmount: (json['discountAmount'] as num?)?.toDouble(),
      roundId: json['roundId'] as String?,
    );
  }

  /// Converts CartItem to JSON.
  ///
  /// The default implementation produces the local shape, but when
  /// sending data to the API we only need `productId` and `quantity`.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'product': product.toCacheJson(),
    'qty': qty,
    'addedAt': addedAt,
    if (note != null) 'note': note,
    if (discountAmount != null) 'discountAmount': discountAmount,
    if (selectedModifiers.isNotEmpty)
      'selectedModifiers': selectedModifiers.map((m) => m.toJson()).toList(),
    if (roundId != null) 'roundId': roundId,
  };

  /// The shape the held-ticket endpoint reads: the local shape plus `discount`, this line's discount as a TOTAL for the line.
  /// [discountAmount] stays too (it is per unit and what the local copy and older servers use); the server prefers `discount`.
  Map<String, dynamic> toHeldTicketJson() {
    final Map<String, dynamic> json = toJson();
    final double perUnit = discountAmount ?? 0;
    if (perUnit > 0) {
      json['discount'] = ((perUnit * qty) * 100).round() / 100;
    }
    return json;
  }

  /// Minimal representation suitable for API requests.
  Map<String, dynamic> toApiJson() => <String, dynamic>{
    'productId': product.id,
    'quantity': qty,
    if (note != null) 'note': note,
    if (discountAmount != null && discountAmount! > 0)
      'lineDiscount': discountAmount,
  };

  /// Sample data for testing.
  factory CartItem.sample() => CartItem(
    id: 'item1',
    product: Product(
      id: 1,
      sku: 'SKU1',
      barcode: 'BARCODE1',
      nameEn: 'Sample Product',
      nameKm: 'សំពាធ',
      price: 10,
      cost: 5,
      taxRate: 0,
      stock: 100,
      active: true,
      trackInventory: true,
      imageUrl: null,
      categoryId: 1,
    ),
    qty: 2,
    addedAt: DateTime.now().millisecondsSinceEpoch,
    note: null,
  );
}
