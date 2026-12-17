import '../models/auth_models.dart';
import 'permissions.dart';

/// May this user press a sensitive Items / Catalog button? (level 3 of the Items permissions)
///
/// Each action has its own permission (`CATALOG_<SCREEN>_<ACTION>`) - exactly like the server's guards. The server decides every request; this
/// only decides what is offered.
class CatalogAccess {
  const CatalogAccess._();

  static const String itemsCreate = 'CATALOG_ITEMS_CREATE';
  static const String itemsEdit = 'CATALOG_ITEMS_EDIT';
  static const String itemsCostAdjust = 'CATALOG_ITEMS_COST_ADJUST';
  static const String itemsDelete = 'CATALOG_ITEMS_DELETE';
  static const String categoriesCreate = 'CATALOG_CATEGORIES_CREATE';
  static const String categoriesEdit = 'CATALOG_CATEGORIES_EDIT';
  static const String modifiersCreate = 'CATALOG_MODIFIERS_CREATE';
  static const String modifiersEdit = 'CATALOG_MODIFIERS_EDIT';
  static const String modifiersDelete = 'CATALOG_MODIFIERS_DELETE';
  static const String modifiersAssign = 'CATALOG_MODIFIERS_ASSIGN';
  static const String unitsCreate = 'CATALOG_UNITS_CREATE';
  static const String unitsEdit = 'CATALOG_UNITS_EDIT';
  static const String discountsCreate = 'CATALOG_DISCOUNTS_CREATE';
  static const String discountsEdit = 'CATALOG_DISCOUNTS_EDIT';
  static const String discountsDelete = 'CATALOG_DISCOUNTS_DELETE';
  static const String priceListsManage = 'CATALOG_PRICE_LISTS_MANAGE';

  /// action -> the OTHER permissions the backend accepts for the same endpoint: where the server lets a neighbouring catalog action in
  /// (assigning a modifier group is part of saving an item, so the item permissions open it too).
  static const Map<String, List<String>> alsoAccepted = <String, List<String>>{
    modifiersAssign: [itemsEdit, itemsCreate],
  };

  /// True when [user] holds [action] or a permission the server also accepts for it.
  static bool can(final User? user, final String action) =>
      Permissions.hasAny(user, <String>[action, ...?alsoAccepted[action]]);

  /// May the user put OPENING STOCK on a new item? Opening stock is a stock movement: the same people who may post a stock-in or a manual
  /// (`INV_ADJUSTMENTS_STOCK_IN`). Without it the server ignores the stock and the store of a new item, so the form does not offer them
  /// (mirrors `ProductController#mayWriteOpeningStock`).
  static bool canWriteOpeningStock(final User? user) => Permissions.hasAny(user, const <String>['INV_ADJUSTMENTS_STOCK_IN']);
}
