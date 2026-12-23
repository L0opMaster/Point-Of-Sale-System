import 'modifier_models.dart';

/// Matches backend CategoryResponse DTO.
class Category {
  final int id;
  final String nameEn;
  final String nameKm;
  final int? parentId;
  final bool active;

  Category({
    required this.id,
    required this.nameEn,
    required this.nameKm,
    this.parentId,
    required this.active,
  });

  factory Category.fromJson(Map<String, dynamic> json) => Category(
        id: (json['id'] as num).toInt(),
        nameEn: json['nameEn'] as String,
        nameKm: json['nameKm'] as String,
        parentId: json['parentId'] == null ? null : (json['parentId'] as num).toInt(),
        active: json['active'] as bool,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'nameEn': nameEn,
        'nameKm': nameKm,
        'parentId': parentId,
        'active': active,
      };
}

/// Matches backend ProductResponse DTO.
/// Documentation comment.
class Product {
  /// Modifier groups applicable to this product (e.g. Size, Toppings).
  /// Parsed from the `modifierGroups` field the backend `ProductResponse`
  /// includes. Reuses [ModifierGroupResponse]/[ModifierOptionResponse] from
  /// `modifier_models.dart` since the JSON shape matches (management CRUD
  /// screens already use those classes).
  final List<ModifierGroupResponse> modifierGroups;

  /// Documentation comment.
  final int id;
  /// Documentation comment.
  final String sku;
  final String barcode;
  final String nameEn;
  final String nameKm;
  final String? imageUrl;
  final String? description;
  final double cost;
  final bool costUnset;
  final double price;

  /// This product's own tax rate, as a fraction (0.08 = 8%). Every product
  /// carries its own rate now — there is no more store-wide fallback.
  final double taxRate;

  /// This product's own Taxable switch. OFF keeps [taxRate] on file but the
  /// product is never taxed.
  final bool taxEnabled;

  final double? _effectiveTaxRate;

  /// The rate actually charged for this product — 0 when the Global Tax
  /// switch or [taxEnabled] is off, otherwise [taxRate]. The backend sends
  /// this ready-made (`effectiveTaxRate`) so no app needs the global switch
  /// itself; without it (an older backend, hand-built test data) it falls back
  /// to the product's own settings. Every on-screen tax preview uses this and
  /// nothing else — never [taxRate] directly.
  double get effectiveTaxRate => _effectiveTaxRate ?? (taxEnabled ? taxRate : 0);
  final double? resolvedPrice;
  final bool active;
  final bool sellable;
  final bool purchasable;
  final bool trackInventory;
  final String productType;
  final double lowStockThreshold;
  final int categoryId;
  final String? categoryNameEn;
  final String? categoryNameKm;
  final int? parentProductId;
  final String? parentProductNameEn;
  final String? variantLabel;
  final double stock;

  /// Create only: the store the opening stock goes to (sent as `storeId`). Null = let the server use the caller's own store.
  final int? openingStockStoreId;
  final double? availableSaleQty;
  final bool outOfStock;
  final bool lowStock;
  final int? saleUnitId;
  final String? saleUnitCode;
  final int? purchaseUnitId;
  final String? purchaseUnitCode;
  final int? stockUnitId;
  final String? stockUnitCode;

  /// Whether quantities of this product's stock / sale unit may carry a fraction (backend `stockUnitAllowsFraction` /
  /// `saleUnitAllowsFraction`). Older servers do not send them: true, so nothing is blocked client-side.
  final bool stockUnitAllowsFraction;
  final bool saleUnitAllowsFraction;

  Product({
    required this.id,
    required this.sku,
    required this.barcode,
    required this.nameEn,
    required this.nameKm,
    this.imageUrl,
    this.description,
    required this.cost,
    this.costUnset = false,
    required this.price,
    required this.taxRate,
    this.taxEnabled = true,
    double? effectiveTaxRate,
    this.resolvedPrice,
    required this.active,
    this.sellable = true,
    this.purchasable = false,
    this.trackInventory = false,
    this.productType = 'SALE_ITEM',
    this.lowStockThreshold = 5,
    required this.categoryId,
    this.categoryNameEn,
    this.categoryNameKm,
    this.parentProductId,
    this.parentProductNameEn,
    this.variantLabel,
    this.stock = 0,
    this.openingStockStoreId,
    this.availableSaleQty,
    this.outOfStock = false,
    this.lowStock = false,
    this.saleUnitId,
    this.saleUnitCode,
    this.purchaseUnitId,
    this.purchaseUnitCode,
    this.stockUnitId,
    this.stockUnitCode,
    this.stockUnitAllowsFraction = true,
    this.saleUnitAllowsFraction = true,
    this.modifierGroups = const [],
  }) : _effectiveTaxRate = effectiveTaxRate;

  factory Product.fromJson(Map<String, dynamic> json) => Product(
        id: (json['id'] as num).toInt(),
        sku: json['sku'] as String? ?? '',
        barcode: json['barcode'] as String? ?? '',
        nameEn: json['nameEn'] as String? ?? '',
        nameKm: json['nameKm'] as String? ?? '',
        imageUrl: json['imageUrl'] as String?,
        description: json['description'] as String?,
        cost: (json['cost'] as num?)?.toDouble() ?? 0,
        costUnset: json['cost'] == null,
        price: (json['price'] as num?)?.toDouble() ?? 0,
        taxRate: (json['taxRate'] as num?)?.toDouble() ?? 0,
        // Older backends only sent a rate, where 0 meant "not taxed".
        taxEnabled: json['taxEnabled'] as bool? ??
            ((json['taxRate'] as num?)?.toDouble() ?? 0) > 0,
        effectiveTaxRate: (json['effectiveTaxRate'] as num?)?.toDouble(),
        resolvedPrice: (json['resolvedPrice'] as num?)?.toDouble(),
        active: json['active'] as bool? ?? true,
        sellable: json['sellable'] as bool? ?? true,
        purchasable: json['purchasable'] as bool? ?? false,
        trackInventory: json['trackInventory'] as bool? ?? false,
        productType: json['productType'] as String? ?? 'SALE_ITEM',
        lowStockThreshold:
            (json['lowStockThreshold'] as num?)?.toDouble() ?? 5,
        categoryId: (json['categoryId'] as num?)?.toInt() ?? 0,
        categoryNameEn: json['categoryNameEn'] as String?,
        categoryNameKm: json['categoryNameKm'] as String?,
        parentProductId:
            (json['parentProductId'] as num?)?.toInt(),
        parentProductNameEn: json['parentProductNameEn'] as String?,
        variantLabel: json['variantLabel'] as String?,
        stock: (json['stock'] as num?)?.toDouble() ?? 0,
        availableSaleQty: (json['availableSaleQty'] as num?)?.toDouble(),
        outOfStock: json['outOfStock'] as bool? ?? false,
        lowStock: json['lowStock'] as bool? ?? false,
        saleUnitId: (json['saleUnitId'] as num?)?.toInt(),
        saleUnitCode: json['saleUnitCode'] as String?,
        purchaseUnitId: (json['purchaseUnitId'] as num?)?.toInt(),
        purchaseUnitCode: json['purchaseUnitCode'] as String?,
        stockUnitId: (json['stockUnitId'] as num?)?.toInt(),
        stockUnitCode: json['stockUnitCode'] as String?,
        stockUnitAllowsFraction: json['stockUnitAllowsFraction'] as bool? ?? true,
        saleUnitAllowsFraction: json['saleUnitAllowsFraction'] as bool? ?? true,
        modifierGroups: json['modifierGroups'] is List
            ? (json['modifierGroups'] as List<dynamic>)
                .whereType<Map>()
                .map((e) =>
                    ModifierGroupResponse.fromJson(Map<String, dynamic>.from(e)))
                .toList()
            : const [],
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'sku': sku,
        'barcode': barcode,
        'nameEn': nameEn,
        'nameKm': nameKm,
        if (imageUrl != null) 'imageUrl': imageUrl,
        if (description != null) 'description': description,
        'cost': costUnset ? null : cost,
        'price': price,
        'taxRate': taxRate,
        'taxEnabled': taxEnabled,
        'effectiveTaxRate': effectiveTaxRate,
        'active': active,
        'sellable': sellable,
        'purchasable': purchasable,
        'trackInventory': trackInventory,
        'productType': productType,
        'lowStockThreshold': lowStockThreshold,
        'categoryId': categoryId,
        if (variantLabel != null) 'variantLabel': variantLabel,
        // Backend only acts on this for a brand-new product with
        // trackInventory on (ProductService.create); ignored on update. Was
        // previously never sent at all, so "Initial Stock" entered on the
        // create form silently did nothing — every new product started at
        // zero stock regardless of what was typed here.
        'initialStock': stock,
        if (openingStockStoreId != null) 'storeId': openingStockStoreId,
        if (parentProductId != null) 'parentProductId': parentProductId,
        if (saleUnitId != null) 'saleUnitId': saleUnitId,
        if (purchaseUnitId != null) 'purchaseUnitId': purchaseUnitId,
        if (stockUnitId != null) 'stockUnitId': stockUnitId,
      };

  /// Full local snapshot used when persisting carts and held tickets, retaining
  /// display units, modifier groups, and stock quantities omitted by [toJson].
  Map<String, dynamic> toCacheJson() => {
        ...toJson(),
        'stock': stock,
        if (availableSaleQty != null) 'availableSaleQty': availableSaleQty,
        if (resolvedPrice != null) 'resolvedPrice': resolvedPrice,
        'outOfStock': outOfStock,
        'lowStock': lowStock,
        if (categoryNameEn != null) 'categoryNameEn': categoryNameEn,
        if (categoryNameKm != null) 'categoryNameKm': categoryNameKm,
        if (parentProductNameEn != null)
          'parentProductNameEn': parentProductNameEn,
        if (saleUnitCode != null) 'saleUnitCode': saleUnitCode,
        if (purchaseUnitCode != null) 'purchaseUnitCode': purchaseUnitCode,
        if (stockUnitCode != null) 'stockUnitCode': stockUnitCode,
        'stockUnitAllowsFraction': stockUnitAllowsFraction,
        'saleUnitAllowsFraction': saleUnitAllowsFraction,
        if (modifierGroups.isNotEmpty)
          'modifierGroups': modifierGroups.map((g) => g.toJson()).toList(),
      };

  static Product sample() => Product(
        id: 1,
        sku: 'SKU001',
        barcode: 'BARCODE001',
        nameEn: 'Sample Product',
        nameKm: 'ទំនិញប្រើប្រាស់',
        price: 10.0,
        cost: 5.0,
        taxRate: 0,
        active: true,
        trackInventory: true,
        categoryId: 1,
        stock: 100,
      );

  /// Out of stock: nothing (or less than nothing) on hand.
  bool get isOutOfStockNow => stock <= 0;

  /// Low on stock: some left, but at or under THIS item's own low-stock number
  /// ([lowStockThreshold], set on the item form) — not a fixed 5 for everything.
  bool get isLowOnStock => stock > 0 && stock <= lowStockThreshold;

  Product copyWith({
    int? id,
    String? sku,
    String? barcode,
    String? nameEn,
    String? nameKm,
    String? imageUrl,
    String? description,
    double? cost,
    bool? costUnset,
    double? price,
    double? taxRate,
    bool? taxEnabled,
    double? effectiveTaxRate,
    double? resolvedPrice,
    bool? active,
    bool? sellable,
    bool? purchasable,
    bool? trackInventory,
    String? productType,
    double? lowStockThreshold,
    int? categoryId,
    String? categoryNameEn,
    String? categoryNameKm,
    int? parentProductId,
    String? parentProductNameEn,
    String? variantLabel,
    double? stock,
    double? availableSaleQty,
    bool? outOfStock,
    bool? lowStock,
    int? saleUnitId,
    String? saleUnitCode,
    int? purchaseUnitId,
    String? purchaseUnitCode,
    int? stockUnitId,
    String? stockUnitCode,
    bool? stockUnitAllowsFraction,
    bool? saleUnitAllowsFraction,
    List<ModifierGroupResponse>? modifierGroups,
  }) {
    return Product(
      id: id ?? this.id,
      sku: sku ?? this.sku,
      barcode: barcode ?? this.barcode,
      nameEn: nameEn ?? this.nameEn,
      nameKm: nameKm ?? this.nameKm,
      imageUrl: imageUrl ?? this.imageUrl,
      description: description ?? this.description,
      cost: cost ?? this.cost,
      costUnset: costUnset ?? (cost != null ? false : this.costUnset),
      price: price ?? this.price,
      taxRate: taxRate ?? this.taxRate,
      taxEnabled: taxEnabled ?? this.taxEnabled,
      // Editing the rate or the switch invalidates a server-computed effective
      // rate — fall back to deriving it from the new values.
      effectiveTaxRate: effectiveTaxRate ??
          (taxRate != null || taxEnabled != null ? null : _effectiveTaxRate),
      resolvedPrice: resolvedPrice ?? this.resolvedPrice,
      active: active ?? this.active,
      sellable: sellable ?? this.sellable,
      purchasable: purchasable ?? this.purchasable,
      trackInventory: trackInventory ?? this.trackInventory,
      productType: productType ?? this.productType,
      lowStockThreshold: lowStockThreshold ?? this.lowStockThreshold,
      categoryId: categoryId ?? this.categoryId,
      categoryNameEn: categoryNameEn ?? this.categoryNameEn,
      categoryNameKm: categoryNameKm ?? this.categoryNameKm,
      parentProductId: parentProductId ?? this.parentProductId,
      parentProductNameEn: parentProductNameEn ?? this.parentProductNameEn,
      variantLabel: variantLabel ?? this.variantLabel,
      stock: stock ?? this.stock,
      availableSaleQty: availableSaleQty ?? this.availableSaleQty,
      outOfStock: outOfStock ?? this.outOfStock,
      lowStock: lowStock ?? this.lowStock,
      saleUnitId: saleUnitId ?? this.saleUnitId,
      saleUnitCode: saleUnitCode ?? this.saleUnitCode,
      purchaseUnitId: purchaseUnitId ?? this.purchaseUnitId,
      purchaseUnitCode: purchaseUnitCode ?? this.purchaseUnitCode,
      stockUnitId: stockUnitId ?? this.stockUnitId,
      stockUnitCode: stockUnitCode ?? this.stockUnitCode,
      stockUnitAllowsFraction: stockUnitAllowsFraction ?? this.stockUnitAllowsFraction,
      saleUnitAllowsFraction: saleUnitAllowsFraction ?? this.saleUnitAllowsFraction,
      modifierGroups: modifierGroups ?? this.modifierGroups,
    );
  }
}
