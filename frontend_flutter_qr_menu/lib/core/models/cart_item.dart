import 'product.dart';
import 'selected_modifier.dart';

/// A single line in the customer's local draft cart. `lineId` is a
/// client-only identifier (uuid) used to target quantity changes/removal —
/// it is never sent to the backend.
class CartItem {
  const CartItem({
    required this.lineId,
    required this.product,
    required this.quantity,
    required this.modifiers,
    this.note,
  });

  final String lineId;
  final Product product;
  final int quantity;
  final List<SelectedModifier> modifiers;
  final String? note;

  double get unitPrice =>
      product.price +
      modifiers.fold<double>(0, (sum, m) => sum + m.option.priceDelta);

  double get lineTotal => unitPrice * quantity;

  /// A stable key identifying "the same order" of a product (same product +
  /// same selected options) — used to merge repeat adds into one line
  /// instead of creating duplicate lines.
  String get selectionKey {
    final ids = modifiers.map((m) => '${m.groupId}:${m.option.id}').toList()
      ..sort();
    return '${product.id}|${ids.join(',')}|${note ?? ''}';
  }

  CartItem copyWith({int? quantity, Product? product}) => CartItem(
    lineId: lineId,
    product: product ?? this.product,
    quantity: quantity ?? this.quantity,
    modifiers: modifiers,
    note: note,
  );

  Map<String, dynamic> toOrderItemJson() => <String, dynamic>{
    'productId': product.id,
    'quantity': quantity,
    'note': note,
    'modifierSelections': modifiers.map((m) => m.toOrderJson()).toList(),
  };

  Map<String, dynamic> toStorageJson() => <String, dynamic>{
    'lineId': lineId,
    'productId': product.id,
    'nameEn': product.nameEn,
    'nameKm': product.nameKm,
    'description': product.description,
    'imageUrl': product.imageUrl,
    'price': product.price,
    'categoryId': product.categoryId,
    'trackInventory': product.trackInventory,
    'availableSaleQty': product.availableSaleQty,
    'outOfStock': product.outOfStock,
    'lowStock': product.lowStock,
    'effectiveTaxRate': product.effectiveTaxRate,
    'quantity': quantity,
    'note': note,
    'modifiers': modifiers.map((m) => m.toStorageJson()).toList(),
  };

  factory CartItem.fromStorageJson(Map<String, dynamic> json) => CartItem(
    lineId: json['lineId'] as String,
    product: Product(
      id: (json['productId'] as num).toInt(),
      categoryId: (json['categoryId'] as num?)?.toInt(),
      nameEn: json['nameEn'] as String? ?? '',
      nameKm: json['nameKm'] as String? ?? '',
      description: json['description'] as String?,
      imageUrl: json['imageUrl'] as String?,
      price: (json['price'] as num?)?.toDouble() ?? 0.0,
      modifierGroups: const [],
      trackInventory: json['trackInventory'] as bool? ?? false,
      availableSaleQty: (json['availableSaleQty'] as num?)?.toDouble(),
      outOfStock: json['outOfStock'] as bool? ?? false,
      lowStock: json['lowStock'] as bool? ?? false,
      effectiveTaxRate: (json['effectiveTaxRate'] as num?)?.toDouble() ?? 0,
    ),
    quantity: (json['quantity'] as num).toInt(),
    note: json['note'] as String?,
    modifiers: (json['modifiers'] as List<dynamic>? ?? const <dynamic>[])
        .map(
          (dynamic e) =>
              SelectedModifier.fromStorageJson(e as Map<String, dynamic>),
        )
        .toList(),
  );
}
