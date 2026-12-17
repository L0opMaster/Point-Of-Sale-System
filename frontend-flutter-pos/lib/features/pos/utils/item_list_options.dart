import '../../../core/providers/language_provider.dart';
import '../../../core/utils/bilingual.dart';
import '../models/product_models.dart';

/// Which items the Items screen lists: every item, only the active ones, or
/// only the inactive ones.
enum ItemStatusFilter {
  all,
  active,
  inactive;

  List<Product> apply(List<Product> products) => switch (this) {
        ItemStatusFilter.all => products,
        ItemStatusFilter.active => products.where((p) => p.active).toList(),
        ItemStatusFilter.inactive => products.where((p) => !p.active).toList(),
      };
}

/// The Items screen's sort: three independent switches — price, stock, name —
/// that can be on in any combination (`011` = stock and name on, price off).
///
/// Priority is fixed by position: price first, then stock, then name. A
/// switch only decides the order of items the ones before it left tied, so
/// with all three on the list is by price, items at the same price by stock,
/// and items still tied by name. Directions are fixed too: price low to high,
/// stock low to high, name A to Z.
///
/// Stock: only items that track inventory have a stock count. Those come
/// first, lowest stock first; items that don't use stock go after them (with
/// whatever the later switches decide among them), never mixed in as "0".
///
/// Sorting only re-orders. Items that tie on every switch that is on keep
/// their current relative order, and with every switch off ([none]) the list
/// is left exactly as it is.
class ItemSort {
  final bool price;
  final bool stock;
  final bool name;

  const ItemSort({
    required this.price,
    required this.stock,
    required this.name,
  });

  /// All three on ("All") — the sort the Items screen opens with.
  static const ItemSort all = ItemSort(price: true, stock: true, name: true);

  /// All three off — the list stays in its current order.
  static const ItemSort none = ItemSort(price: false, stock: false, name: false);

  bool get isAll => price && stock && name;
  bool get isNone => !price && !stock && !name;

  ItemSort copyWith({bool? price, bool? stock, bool? name}) => ItemSort(
        price: price ?? this.price,
        stock: stock ?? this.stock,
        name: name ?? this.name,
      );

  /// Tapping the "All" chip: turns everything on, or — when everything is
  /// already on — everything off.
  ItemSort toggleAll() => isAll ? none : all;

  @override
  bool operator ==(Object other) =>
      other is ItemSort &&
      other.price == price &&
      other.stock == stock &&
      other.name == name;

  @override
  int get hashCode => Object.hash(price, stock, name);

  @override
  String toString() =>
      'ItemSort(${price ? 1 : 0}${stock ? 1 : 0}${name ? 1 : 0})';

  /// [products] re-ordered by the switches that are on. Returns [products]
  /// itself, untouched, when none are.
  List<Product> apply(List<Product> products, AppLanguage language) {
    if (isNone) return products;

    // Dart's List.sort isn't stable, so remember each item's current
    // position and use it as the final tie-break.
    final indexed = [
      for (var i = 0; i < products.length; i++) (index: i, product: products[i]),
    ];
    String nameOf(Product p) => p.localizedName(language).trim().toLowerCase();

    indexed.sort((a, b) {
      final x = a.product;
      final y = b.product;
      if (price) {
        final c = x.price.compareTo(y.price);
        if (c != 0) return c;
      }
      if (stock) {
        if (x.trackInventory != y.trackInventory) {
          return x.trackInventory ? -1 : 1;
        }
        if (x.trackInventory) {
          final c = x.stock.compareTo(y.stock);
          if (c != 0) return c;
        }
      }
      if (name) {
        final c = nameOf(x).compareTo(nameOf(y));
        if (c != 0) return c;
      }
      return a.index.compareTo(b.index);
    });

    return [for (final e in indexed) e.product];
  }
}
