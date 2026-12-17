import 'modifier_group.dart';

/// Mirrors `QrPublicDtos.ProductResponse`.
class Product {
  const Product({
    required this.id,
    required this.categoryId,
    required this.nameEn,
    required this.nameKm,
    required this.description,
    required this.imageUrl,
    required this.price,
    required this.modifierGroups,
    required this.trackInventory,
    required this.availableSaleQty,
    required this.outOfStock,
    required this.lowStock,
    this.effectiveTaxRate = 0,
  });

  factory Product.fromJson(Map<String, dynamic> json) => Product(
    id: (json['id'] as num).toInt(),
    categoryId: (json['categoryId'] as num?)?.toInt(),
    nameEn: json['nameEn'] as String? ?? '',
    nameKm: json['nameKm'] as String? ?? '',
    description: json['description'] as String?,
    imageUrl: json['imageUrl'] as String?,
    price: (json['price'] as num?)?.toDouble() ?? 0.0,
    modifierGroups:
        (json['modifierGroups'] as List<dynamic>? ?? const <dynamic>[])
            .map(
              (dynamic e) => ModifierGroup.fromJson(e as Map<String, dynamic>),
            )
            .toList(),
    trackInventory: json['trackInventory'] as bool? ?? false,
    availableSaleQty: (json['availableSaleQty'] as num?)?.toDouble(),
    outOfStock: json['outOfStock'] as bool? ?? false,
    lowStock: json['lowStock'] as bool? ?? false,
    effectiveTaxRate: (json['effectiveTaxRate'] as num?)?.toDouble() ?? 0,
  );

  final int id;
  final int? categoryId;
  final String nameEn;
  final String nameKm;
  final String? description;
  final String? imageUrl;
  final double price;
  final List<ModifierGroup> modifierGroups;

  /// Whether this product's stock is tracked at all — untracked products
  /// are never out of stock, matching the backend's own
  /// `outOfStock = trackInventory && availableSaleQty <= 0` rule.
  final bool trackInventory;

  /// Null for untracked products; otherwise the same available-to-sell
  /// quantity the POS product grid shows, as of the last menu fetch (the
  /// cart provider subtracts locally-cart-held quantity on top of this so
  /// the UI stays live between fetches — see `_stockCapIfExceeded`).
  final double? availableSaleQty;
  final bool outOfStock;
  final bool lowStock;

  /// Fraction (0.08 = 8%) actually charged on this product right now — 0 when
  /// it isn't taxable or the shop's Global Tax switch is off. The backend works
  /// that out; the menu only previews the order's tax from it.
  final double effectiveTaxRate;

  bool get hasModifiers => modifierGroups.isNotEmpty;

  bool get hasRequiredModifiers => modifierGroups.any((g) => g.required);

  String nameFor({required bool isKhmer}) =>
      isKhmer && nameKm.isNotEmpty ? nameKm : nameEn;
}
