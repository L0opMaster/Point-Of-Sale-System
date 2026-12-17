// Items, categories, units and modifiers: the endpoints the POS's Catalog screens use, ported for the web panel.
//
//   GET  /api/products?q=&categoryId=&storeId=&page=&size=   the item list; its stock is ONE store's (the store sent, else the caller's
//                                                             own; an all-stores caller who names none sees every store added up)
//   POST /api/products, PUT /api/products/{id}, DELETE /api/products/{id}, GET /api/products/generate-sku|generate-barcode
//   GET  /api/categories, POST, PUT /api/categories/{id}
//   GET  /api/units?active=true
//   GET  /api/modifiers/groups, POST, PUT, DELETE /api/modifiers/groups/{id}; POST /api/modifiers/groups/{id}/options;
//   PUT, DELETE /api/modifiers/options/{id}; GET|PUT /api/modifiers/groups/{id}/products
//
// The server checks every right again; the panel only decides what it offers.
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../inventory/inventory_scope.dart';

Dio _client(final Ref ref) => ref.watch(authServiceProvider).client;

/// The sensitive Items / Catalog buttons (level 3 of the Catalog permissions, the POS's `CatalogAccess`): each action's own permission - and,
/// for assigning a modifier group (part of saving an item), the item permissions the server's guard also accepts.
class CatalogAccess {
  const CatalogAccess._();

  static const Map<String, List<String>> _accepted = {
    'CATALOG_MODIFIERS_ASSIGN': ['CATALOG_ITEMS_EDIT', 'CATALOG_ITEMS_CREATE'],
  };

  static bool can(final AdminUser? u, final String action) => u?.canAny([action, ...?_accepted[action]]) ?? false;

  /// May the user put OPENING STOCK on a new item? It is a stock movement: the same people who may post a stock-in or a manual adjustment
  /// (INV_ADJUSTMENTS_STOCK_IN). Without it the server ignores the stock and its store (`ProductController#mayWriteOpeningStock`), so the
  /// form does not offer them.
  static bool canWriteOpeningStock(final AdminUser? u) => u?.can('INV_ADJUSTMENTS_STOCK_IN') ?? false;

  /// Seeing an item's cost (the server's COST_VIEW, or the profit view).
  static bool canSeeCost(final AdminUser? u) => u?.canAny(const ['COST_VIEW', 'REPORTS_PROFIT_VIEW']) ?? false;
}

double _d(final Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
int? _i(final Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

// ── Products ───────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class Product {
  const Product({
    required this.id,
    required this.sku,
    required this.nameEn,
    this.barcode = '',
    this.nameKm = '',
    this.description,
    this.imageUrl,
    this.price = 0,
    this.cost = 0,
    this.taxRate = 0,
    this.taxEnabled = false,
    this.active = true,
    this.sellable = true,
    this.purchasable = false,
    this.trackInventory = false,
    this.productType = 'SALE_ITEM',
    this.lowStockThreshold = 5,
    this.categoryId = 0,
    this.categoryName,
    this.stock = 0,
    this.lowStock = false,
    this.stockUnitCode,
    this.saleUnitId,
    this.purchaseUnitId,
    this.stockUnitId,
    this.parentProductId,
    this.variantLabel,
    this.modifierGroupIds = const {},
  });

  factory Product.fromJson(final Map<String, dynamic> j) => Product(
        id: _i(j['id']) ?? 0,
        sku: j['sku'] as String? ?? '',
        barcode: j['barcode'] as String? ?? '',
        nameEn: j['nameEn'] as String? ?? '',
        nameKm: j['nameKm'] as String? ?? '',
        description: j['description'] as String?,
        imageUrl: j['imageUrl'] as String?,
        price: _d(j['price']),
        cost: _d(j['cost']),
        taxRate: _d(j['taxRate']),
        taxEnabled: j['taxEnabled'] == true,
        active: j['active'] as bool? ?? true,
        sellable: j['sellable'] as bool? ?? true,
        purchasable: j['purchasable'] == true,
        trackInventory: j['trackInventory'] == true,
        productType: j['productType'] as String? ?? 'SALE_ITEM',
        lowStockThreshold: j['lowStockThreshold'] == null ? 5 : _d(j['lowStockThreshold']),
        categoryId: _i(j['categoryId']) ?? 0,
        categoryName: j['categoryNameEn'] as String?,
        stock: _d(j['stock']),
        lowStock: j['lowStock'] == true,
        stockUnitCode: j['stockUnitCode'] as String?,
        saleUnitId: _i(j['saleUnitId']),
        purchaseUnitId: _i(j['purchaseUnitId']),
        stockUnitId: _i(j['stockUnitId']),
        parentProductId: _i(j['parentProductId']),
        variantLabel: j['variantLabel'] as String?,
        modifierGroupIds: {
          for (final g in (j['modifierGroups'] as List<dynamic>?) ?? const [])
            if (g is Map && _i(g['id']) != null) _i(g['id'])!,
        },
      );

  final int id;
  final String sku;
  final String barcode;
  final String nameEn;
  final String nameKm;
  final String? description;
  final String? imageUrl;
  final double price;
  final double cost;

  /// A fraction (0.08), shown as a percentage.
  final double taxRate;
  final bool taxEnabled;
  final bool active;
  final bool sellable;
  final bool purchasable;
  final bool trackInventory;
  final String productType;
  final double lowStockThreshold;
  final int categoryId;
  final String? categoryName;

  /// The stock of the store the list was read for (see the file comment).
  final double stock;
  final bool lowStock;
  final String? stockUnitCode;
  final int? saleUnitId;
  final int? purchaseUnitId;
  final int? stockUnitId;
  final int? parentProductId;
  final String? variantLabel;
  final Set<int> modifierGroupIds;
}

/// The search of the item list: the text and the category (null = every category); the store comes from [inventoryReadScopeProvider].
class ProductQuery {
  const ProductQuery({this.search = '', this.categoryId});

  final String search;
  final int? categoryId;

  @override
  bool operator ==(Object other) => other is ProductQuery && other.search == search && other.categoryId == categoryId;

  @override
  int get hashCode => Object.hash(search, categoryId);
}

/// Every item matching [query], page after page (the server pages by 200 at most). The stock column follows the panel's store: the store
/// picked in the App Bar, every store added up on "All stores", a branch manager's own store.
final productsProvider = FutureProvider.autoDispose.family<List<Product>, ProductQuery>((ref, query) async {
  final InventoryReadScope scope = ref.watch(inventoryReadScopeProvider);
  final Dio client = _client(ref);
  final response = await client.get<Map<String, dynamic>>('/api/products', queryParameters: {
    if (query.search.isNotEmpty) 'q': query.search,
    'categoryId': ?query.categoryId,
    ...scope.query(allStoresFlag: false),
    'page': 0,
    'size': 200,
  });
  final Map<String, dynamic> body = response.data ?? const {};
  return [
    for (final p in (body['content'] as List<dynamic>?) ?? const [])
      Product.fromJson(p as Map<String, dynamic>),
  ];
});

/// Query for true server-side paginated item fetches (`GET /api/products?page=&size=&q=...`).
class PagedProductQuery {
  const PagedProductQuery({this.search = '', this.categoryId, this.active, this.page = 0, this.size = 25});

  final String search;
  final int? categoryId;
  final bool? active;
  final int page;
  final int size;

  @override
  bool operator ==(final Object other) =>
      other is PagedProductQuery &&
      other.search == search &&
      other.categoryId == categoryId &&
      other.active == active &&
      other.page == page &&
      other.size == size;

  @override
  int get hashCode => Object.hash(search, categoryId, active, page, size);
}

final pagedProductsProvider = FutureProvider.autoDispose.family<PagedResult<Product>, PagedProductQuery>((ref, query) async {
  final InventoryReadScope scope = ref.watch(inventoryReadScopeProvider);
  final Dio client = _client(ref);
  final response = await client.get<dynamic>('/api/products', queryParameters: {
    if (query.search.isNotEmpty) 'q': query.search,
    if (query.categoryId != null) 'categoryId': query.categoryId,
    if (query.active != null) 'active': query.active,
    ...scope.query(allStoresFlag: false),
    'page': query.page,
    'size': query.size,
  });
  return PagedResult.fromDynamic<Product>(response.data, Product.fromJson, fallbackPage: query.page, fallbackSize: query.size);
});

/// The fields a product save sends (the POS's `Product.toJson`). [initialStock] / [openingStoreId] matter for a NEW tracked item only.
Map<String, dynamic> productBody({
  required String sku,
  required String barcode,
  required String nameEn,
  required String nameKm,
  String? description,
  String? imageUrl,
  required double price,
  required double cost,
  required double taxRatePercent,
  required bool taxEnabled,
  required bool active,
  required bool sellable,
  required bool purchasable,
  required bool trackInventory,
  required String productType,
  required double lowStockThreshold,
  required int categoryId,
  required double initialStock,
  int? openingStoreId,
  int? saleUnitId,
  int? purchaseUnitId,
  int? stockUnitId,
  int? parentProductId,
  String? variantLabel,
}) =>
    {
      'sku': sku,
      'barcode': barcode,
      'nameEn': nameEn,
      'nameKm': nameKm,
      'description': ?description,
      'imageUrl': ?imageUrl,
      'cost': cost,
      'price': price,
      'taxRate': taxRatePercent / 100,
      'taxEnabled': taxEnabled,
      'active': active,
      'sellable': sellable,
      'purchasable': purchasable,
      'trackInventory': trackInventory,
      'productType': productType,
      'lowStockThreshold': lowStockThreshold,
      'categoryId': categoryId,
      'initialStock': initialStock,
      'storeId': ?openingStoreId,
      'saleUnitId': ?saleUnitId,
      'purchaseUnitId': ?purchaseUnitId,
      'stockUnitId': ?stockUnitId,
      'parentProductId': ?parentProductId,
      'variantLabel': ?variantLabel,
    };

Future<Product> saveProduct(final AuthService auth, final int? id, final Map<String, dynamic> body) async {
  final response = id == null
      ? await auth.client.post<Map<String, dynamic>>('/api/products', data: body)
      : await auth.client.put<Map<String, dynamic>>('/api/products/$id', data: {...body, 'id': id});
  return Product.fromJson(response.data ?? const {});
}

Future<String> generateCode(final AuthService auth, final String kind) async {
  final response = await auth.client.get<Map<String, dynamic>>('/api/products/generate-$kind');
  return '${response.data?[kind] ?? ''}';
}

// ── Categories and units ───────────────────────────────────────────────────────────────────────────────────────────────────────────

class Category {
  const Category({required this.id, required this.nameEn, this.nameKm = '', this.parentId, this.active = true});

  factory Category.fromJson(final Map<String, dynamic> j) => Category(
        id: _i(j['id']) ?? 0,
        nameEn: j['nameEn'] as String? ?? '',
        nameKm: j['nameKm'] as String? ?? '',
        parentId: _i(j['parentId']),
        active: j['active'] as bool? ?? true,
      );

  final int id;
  final String nameEn;
  final String nameKm;
  final int? parentId;
  final bool active;
}

final categoriesProvider = FutureProvider.autoDispose<List<Category>>((ref) async {
  final response = await _client(ref).get<List<dynamic>>('/api/categories');
  return [for (final c in response.data ?? const []) Category.fromJson(c as Map<String, dynamic>)];
});

Future<void> saveCategory(final AuthService auth, final int? id, final Map<String, dynamic> body) => id == null
    ? auth.client.post<Map<String, dynamic>>('/api/categories', data: body)
    : auth.client.put<Map<String, dynamic>>('/api/categories/$id', data: body);

class Unit {
  const Unit(this.id, this.code, this.name);

  final int id;
  final String code;
  final String name;
}

/// The active units (`GET /api/units` answers a page: read as the POS does, one page of 200).
final unitsProvider = FutureProvider.autoDispose<List<Unit>>((ref) async {
  final response = await _client(ref).get<Map<String, dynamic>>('/api/units', queryParameters: {'active': true, 'page': 0, 'size': 200});
  return [
    for (final u in (response.data?['content'] as List<dynamic>?) ?? const [])
      if (u is Map) Unit(_i(u['id']) ?? 0, '${u['code'] ?? ''}', '${u['nameEn'] ?? u['name'] ?? u['code'] ?? ''}'),
  ];
});

// ── Modifiers ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

class ModifierOption {
  const ModifierOption({required this.id, required this.nameEn, this.nameKm = '', this.priceDelta = 0, this.active = true, this.displayOrder = 0});

  factory ModifierOption.fromJson(final Map<String, dynamic> j) => ModifierOption(
        id: _i(j['id']) ?? 0,
        nameEn: '${j['nameEn'] ?? ''}',
        nameKm: '${j['nameKm'] ?? ''}',
        priceDelta: _d(j['priceDelta']),
        active: j['active'] != false,
        displayOrder: _i(j['displayOrder']) ?? 0,
      );

  final int id;
  final String nameEn;
  final String nameKm;
  final double priceDelta;
  final bool active;
  final int displayOrder;
}

class ModifierGroup {
  const ModifierGroup({
    required this.id,
    required this.nameEn,
    this.nameKm = '',
    this.required = false,
    this.multiSelect = false,
    this.active = true,
    this.displayOrder = 0,
    this.options = const [],
  });

  factory ModifierGroup.fromJson(final Map<String, dynamic> j) => ModifierGroup(
        id: _i(j['id']) ?? 0,
        nameEn: '${j['nameEn'] ?? ''}',
        nameKm: '${j['nameKm'] ?? ''}',
        required: j['required'] == true,
        multiSelect: j['multiSelect'] == true,
        active: j['active'] != false,
        displayOrder: _i(j['displayOrder']) ?? 0,
        options: [for (final o in (j['options'] as List<dynamic>?) ?? const []) ModifierOption.fromJson(o as Map<String, dynamic>)]
          ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder)),
      );

  final int id;
  final String nameEn;
  final String nameKm;
  final bool required;
  final bool multiSelect;
  final bool active;
  final int displayOrder;
  final List<ModifierOption> options;
}

final modifierGroupsProvider = FutureProvider.autoDispose<List<ModifierGroup>>((ref) async {
  final response = await _client(ref).get<List<dynamic>>('/api/modifiers/groups');
  return [for (final g in response.data ?? const []) ModifierGroup.fromJson(g as Map<String, dynamic>)]
    ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
});

/// Applies a product's modifier-group switches: `PUT .../groups/{id}/products` replaces a whole group's list, so each changed group's list
/// is read first and the product added to or removed from it (the POS's way).
Future<void> syncProductModifierGroups(final AuthService auth, final int productId, final Set<int> before, final Set<int> after) async {
  for (final int groupId in {...after.difference(before), ...before.difference(after)}) {
    final response = await auth.client.get<List<dynamic>>('/api/modifiers/groups/$groupId/products');
    final Set<int> ids = {for (final v in response.data ?? const []) ?_i(v)};
    after.contains(groupId) ? ids.add(productId) : ids.remove(productId);
    await auth.client.put<void>('/api/modifiers/groups/$groupId/products', data: ids.toList());
  }
}
