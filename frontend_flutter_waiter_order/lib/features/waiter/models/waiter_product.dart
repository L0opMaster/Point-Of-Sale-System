/// One option within a [WaiterModifierGroup] — e.g. "No Ice" within "Ice
/// Level". See `QrPublicDtos.ModifierOptionResponse` on the backend (the
/// staff `/api/products` response nests the same shape).
class WaiterModifierOption {
  const WaiterModifierOption({
    required this.id,
    required this.nameEn,
    required this.nameKm,
    required this.priceDelta,
  });

  factory WaiterModifierOption.fromJson(final Map<String, dynamic> json) =>
      WaiterModifierOption(
        id: (json['id'] as num).toInt(),
        nameEn: json['nameEn'] as String? ?? '',
        nameKm: json['nameKm'] as String?,
        priceDelta: (json['priceDelta'] as num?)?.toDouble() ?? 0,
      );

  final int id;
  final String nameEn;
  final String? nameKm;
  final double priceDelta;
}

/// A modifier group on a product — e.g. "Ice Level" (required, single-
/// select) or "Extras" (optional, multi-select). Selection rules are
/// enforced server-side too (see `QrOrderService#resolveModifiers`,
/// reused for waiter orders) — this is just what the UI needs to build a
/// valid selection before submitting.
class WaiterModifierGroup {
  const WaiterModifierGroup({
    required this.id,
    required this.nameEn,
    required this.nameKm,
    required this.required,
    required this.multiSelect,
    required this.options,
  });

  factory WaiterModifierGroup.fromJson(final Map<String, dynamic> json) =>
      WaiterModifierGroup(
        id: (json['id'] as num).toInt(),
        nameEn: json['nameEn'] as String? ?? '',
        nameKm: json['nameKm'] as String?,
        required: json['required'] as bool? ?? false,
        multiSelect: json['multiSelect'] as bool? ?? false,
        options: (json['options'] as List<dynamic>? ?? const [])
            .map((final o) =>
                WaiterModifierOption.fromJson(o as Map<String, dynamic>))
            .toList(),
      );

  final int id;
  final String nameEn;
  final String? nameKm;
  final bool required;
  final bool multiSelect;
  final List<WaiterModifierOption> options;
}

/// A sellable product, as returned by `GET /api/products` — see
/// `ProductController`/`ProductDtos.ProductResponse` on the backend. Only
/// the fields product selection needs; the full response carries far more
/// (stock/cost/purchasing fields irrelevant here).
class WaiterProduct {
  const WaiterProduct({
    required this.id,
    required this.nameEn,
    required this.nameKm,
    required this.price,
    required this.categoryId,
    required this.categoryNameEn,
    required this.categoryNameKm,
    required this.modifierGroups,
    this.imageUrl,
    this.effectiveTaxRate = 0,
    this.trackInventory = false,
    this.availableSaleQty,
    this.outOfStock = false,
  });

  factory WaiterProduct.fromJson(final Map<String, dynamic> json) {
    final trackInventory = json['trackInventory'] as bool? ?? false;
    final availableSaleQty = (json['availableSaleQty'] as num?)?.toDouble();
    final outOfStock = json['outOfStock'] as bool? ??
        (trackInventory && (availableSaleQty ?? 0) <= 0);
    return WaiterProduct(
      id: (json['id'] as num).toInt(),
      nameEn: json['nameEn'] as String? ?? '',
      nameKm: json['nameKm'] as String?,
      price: (json['price'] as num?)?.toDouble() ?? 0,
      categoryId: (json['categoryId'] as num?)?.toInt(),
      categoryNameEn: json['categoryNameEn'] as String?,
      categoryNameKm: json['categoryNameKm'] as String?,
      modifierGroups: (json['modifierGroups'] as List<dynamic>? ?? const [])
          .map((final g) =>
              WaiterModifierGroup.fromJson(g as Map<String, dynamic>))
          .toList(),
      imageUrl: json['imageUrl'] as String?,
      effectiveTaxRate: (json['effectiveTaxRate'] as num?)?.toDouble() ?? 0,
      trackInventory: trackInventory,
      availableSaleQty: availableSaleQty,
      outOfStock: outOfStock,
    );
  }

  final int id;
  final String nameEn;
  final String? nameKm;
  final double price;
  final int? categoryId;
  final String? categoryNameEn;
  final String? categoryNameKm;
  final List<WaiterModifierGroup> modifierGroups;

  /// Absolute URL — see `ProductDtos.ProductResponse#imageUrl` on the
  /// backend, same field POS/mobile's product grids already render. Null
  /// or empty means no photo uploaded for this product.
  final String? imageUrl;

  /// Fraction (0.08 = 8%) actually charged on this product right now — 0 when
  /// it isn't taxable or the shop's Global Tax switch is off (the backend
  /// works that out per product, see `ProductDtos.ProductResponse
  /// #effectiveTaxRate`). Different products carry different rates; the cart
  /// previews tax from each line's own, and the backend prices the order.
  final double effectiveTaxRate;
  final bool trackInventory;
  final double? availableSaleQty;
  final bool outOfStock;

  bool get isOutOfStock =>
      outOfStock || (trackInventory && (availableSaleQty ?? 0) <= 0);
}
