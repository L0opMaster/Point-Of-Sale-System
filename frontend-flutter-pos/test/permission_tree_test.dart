// The permissions tree must follow the app's real navigation: whatever the drawer needs a permission for is in the tree, once, under the
// menu that carries the drawer's own title.
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/utils/catalog_access.dart';
import 'package:frontend_flutter_pos/core/utils/customers_access.dart';
import 'package:frontend_flutter_pos/core/utils/dining_access.dart';
import 'package:frontend_flutter_pos/core/utils/financial_access.dart';
import 'package:frontend_flutter_pos/core/utils/hr_access.dart';
import 'package:frontend_flutter_pos/core/utils/user_access.dart';
import 'package:frontend_flutter_pos/core/utils/inventory_access.dart';
import 'package:frontend_flutter_pos/core/utils/permissions.dart';
import 'package:frontend_flutter_pos/core/utils/pos_access.dart';
import 'package:frontend_flutter_pos/core/utils/reports_access.dart';
import 'package:frontend_flutter_pos/core/utils/settings_access.dart';
import 'package:frontend_flutter_pos/features/pos/models/permission_tree.dart';
import 'package:frontend_flutter_pos/features/pos/screens/drawer_permissions.dart';
import 'package:frontend_flutter_pos/features/pos/screens/drawer_registry.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_km.dart';

final _en = AppLocalizationsEn();

/// The 11 Inventory Management screens: _VIEW permission, drawer route, drawer title, and the sensitive actions nested under the screen.
final List<(String, String, String Function(AppLocalizations), List<(String, String Function(AppLocalizations))>)> _inventoryScreens = [
  ('INV_STOCK_LEVELS_VIEW', 'inventory', (l) => l.posDrawerStockLookup, []),
  ('INV_PURCHASES_VIEW', 'purchase-orders', (l) => l.posDrawerPurchaseOrders, [
    ('INV_PURCHASES_CREATE', (l) => l.permInvPurchasesCreate),
    ('INV_PURCHASES_APPROVE', (l) => l.permInvPurchasesApprove),
    ('INV_PURCHASES_CANCEL', (l) => l.permInvPurchasesCancel),
    ('INV_PURCHASES_RECEIVE', (l) => l.permInvPurchasesReceive),
    ('INV_PURCHASES_RETURN', (l) => l.permInvPurchasesReturn),
  ]),
  ('INV_TRANSFERS_VIEW', 'transfer-orders', (l) => l.posDrawerTransferOrders, [
    ('INV_TRANSFERS_CREATE', (l) => l.permInvTransfersCreate),
    ('INV_TRANSFERS_COMPLETE', (l) => l.permInvTransfersComplete),
    ('INV_TRANSFERS_CANCEL', (l) => l.permInvTransfersCancel),
  ]),
  ('INV_ADJUSTMENTS_VIEW', 'stock-adjustments', (l) => l.posDrawerStockAdjustments, [
    ('INV_ADJUSTMENTS_CREATE', (l) => l.permInvAdjustmentsCreate),
    ('INV_ADJUSTMENTS_STOCK_IN', (l) => l.permInvAdjustmentsStockIn),
    ('INV_ADJUSTMENTS_CONVERT', (l) => l.permInvAdjustmentsConvert),
  ]),
  ('INV_COUNTS_VIEW', 'inventory-counts', (l) => l.posDrawerInventoryCounts, [
    ('INV_COUNTS_START', (l) => l.permInvCountsStart),
    ('INV_COUNTS_ENTER', (l) => l.permInvCountsEnter),
    ('INV_COUNTS_POST', (l) => l.permInvCountsPost),
  ]),
  ('INV_PRODUCTION_VIEW', 'productions', (l) => l.posDrawerProductions, [
    ('INV_PRODUCTION_RECIPE_MANAGE', (l) => l.permInvProductionRecipeManage),
    ('INV_PRODUCTION_CREATE', (l) => l.permInvProductionCreate),
    ('INV_PRODUCTION_START', (l) => l.permInvProductionStart),
    ('INV_PRODUCTION_COMPLETE', (l) => l.permInvProductionComplete),
    ('INV_PRODUCTION_CANCEL', (l) => l.permInvProductionCancel),
  ]),
  ('INV_SUPPLIERS_VIEW', 'suppliers', (l) => l.posDrawerSuppliers, [
    ('INV_SUPPLIERS_MANAGE', (l) => l.permInvSuppliersManage),
    ('INV_SUPPLIERS_DELETE', (l) => l.permInvSuppliersDelete),
  ]),
  ('INV_HISTORY_VIEW', 'inventory-history', (l) => l.posDrawerInventoryHistory, []),
  ('INV_VALUATION_VIEW', 'inventory-valuation', (l) => l.posDrawerInventoryValuation, []),
  ('INV_DAILY_PURCHASE_VIEW', 'daily-purchases', (l) => l.posDrawerDailyPurchases, [
    ('INV_DAILY_PURCHASE_MANAGE', (l) => l.permInvDailyPurchaseManage),
    ('INV_DAILY_PURCHASE_DELETE', (l) => l.permInvDailyPurchaseDelete),
  ]),
];

/// The Items / Catalog screens: _VIEW permission, drawer route, drawer title, and the sensitive actions nested under the screen.
final List<(String, String?, String Function(AppLocalizations), List<(String, String Function(AppLocalizations))>)> _catalogScreens = [
  ('CATALOG_ITEMS_VIEW', 'items', (l) => l.posDrawerItemList, [
    ('CATALOG_ITEMS_CREATE', (l) => l.permCatalogItemsCreate),
    ('CATALOG_ITEMS_EDIT', (l) => l.permCatalogItemsEdit),
    ('CATALOG_ITEMS_COST_ADJUST', (l) => l.permCatalogItemsCostAdjust),
    ('CATALOG_ITEMS_DELETE', (l) => l.permCatalogItemsDelete),
  ]),
  ('CATALOG_CATEGORIES_VIEW', 'categories', (l) => l.navCategories, [
    ('CATALOG_CATEGORIES_CREATE', (l) => l.permCatalogCategoriesCreate),
    ('CATALOG_CATEGORIES_EDIT', (l) => l.permCatalogCategoriesEdit),
  ]),
  ('CATALOG_MODIFIERS_VIEW', 'modifiers', (l) => l.posDrawerModifiers, [
    ('CATALOG_MODIFIERS_CREATE', (l) => l.permCatalogModifiersCreate),
    ('CATALOG_MODIFIERS_EDIT', (l) => l.permCatalogModifiersEdit),
    ('CATALOG_MODIFIERS_DELETE', (l) => l.permCatalogModifiersDelete),
    ('CATALOG_MODIFIERS_ASSIGN', (l) => l.permCatalogModifiersAssign),
  ]),
  ('CATALOG_UNITS_VIEW', 'units', (l) => l.posDrawerUnits, [
    ('CATALOG_UNITS_CREATE', (l) => l.permCatalogUnitsCreate),
    ('CATALOG_UNITS_EDIT', (l) => l.permCatalogUnitsEdit),
  ]),
  ('CATALOG_DISCOUNTS_VIEW', 'discounts', (l) => l.posDrawerDiscounts, [
    ('CATALOG_DISCOUNTS_CREATE', (l) => l.permCatalogDiscountsCreate),
    ('CATALOG_DISCOUNTS_EDIT', (l) => l.permCatalogDiscountsEdit),
    ('CATALOG_DISCOUNTS_DELETE', (l) => l.permCatalogDiscountsDelete),
  ]),
  // no drawer entry yet
  ('CATALOG_PRICE_LISTS_VIEW', null, (l) => l.permCatalogPriceLists, [
    ('CATALOG_PRICE_LISTS_MANAGE', (l) => l.permCatalogPriceListsManage),
  ]),
];

/// POS & Sales: the three screens (Register, Receipts, Order Audit), their drawer routes, titles and the actions nested under them.
final List<(String, String, String Function(AppLocalizations), List<(String, String Function(AppLocalizations))>)> _posScreens = [
  ('POS_REGISTER_VIEW', 'pos', (l) => l.posDrawerRegister, [
    ('POS_REGISTER_SELL', (l) => l.permPosRegisterSell),
    ('POS_REGISTER_PAY', (l) => l.permPosRegisterPay),
    ('POS_REGISTER_PAY_LATER', (l) => l.permPosRegisterPayLater),
    ('POS_REGISTER_DISCOUNT', (l) => l.permPosRegisterDiscount),
    ('POS_REGISTER_DISCOUNT_OVER_LIMIT', (l) => l.permPosRegisterDiscountOverLimit),
    ('POS_REGISTER_PRICE_OVERRIDE', (l) => l.permPosRegisterPriceOverride),
  ]),
  ('POS_RECEIPTS_VIEW', 'receipts', (l) => l.navReceipts, [
    ('POS_RECEIPTS_VIEW_ALL', (l) => l.permPosReceiptsViewAll),
    ('POS_RECEIPTS_REPRINT_ANY', (l) => l.permPosReceiptsReprintAny),
    ('POS_RECEIPTS_REFUND', (l) => l.permPosReceiptsRefund),
    ('POS_RECEIPTS_REFUND_APPROVE', (l) => l.permPosReceiptsRefundApprove),
    ('POS_RECEIPTS_VOID', (l) => l.permPosReceiptsVoid),
    ('POS_RECEIPTS_RESTORE', (l) => l.permPosReceiptsRestore),
  ]),
  ('POS_ORDER_AUDIT_VIEW', 'order-audit-log', (l) => l.posDrawerOrderAuditLog, []),
];

/// The broad permissions the backend retired (V205 backfilled their granular parity, V206 deleted the rows): no client code may name them.
const List<String> _retired = [
  'PRODUCT_MANAGE', 'CATEGORY_MANAGE', 'MODIFIER_MANAGE', 'DISCOUNT_MANAGE', 'INVENTORY_ADJUST', 'TRANSFER_MANAGE', 'SUPPLIER_MANAGE',
];

void main() {
  test('the retired permissions are hidden, no row of the tree, open no drawer entry and no Items / Inventory action', () {
    final everyRoute = <String>{for (final perms in DrawerPermissions.route.values) ...perms.map(Permissions.normalize)};
    final catalogActions = [for (final e in _catalogScreens) ...e.$4.map((a) => a.$1)];
    final inventoryActions = [for (final e in _inventoryScreens) ...e.$4.map((a) => a.$1)];
    for (final n in _retired) {
      expect(PermissionTree.placed.contains(n), isFalse, reason: n);
      expect(PermissionTree.isHidden(n), isTrue, reason: '$n is never offered, even by an older backend that still lists it');
      expect(PermissionTree.isHidden('PERM_$n'), isTrue, reason: n);
      expect(everyRoute.contains(n), isFalse, reason: n);
      final user = User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: [n, 'PERM_$n']);
      for (final r in DrawerPermissions.route.keys) {
        expect(DrawerPermissions.canOpen(user, r), isFalse, reason: '$n must not open $r');
      }
      for (final a in catalogActions) {
        expect(CatalogAccess.can(user, a), isFalse, reason: '$n must not allow $a');
      }
      for (final a in inventoryActions) {
        expect(InventoryAccess.can(user, a), isFalse, reason: '$n must not allow $a');
      }
      expect(CatalogAccess.canWriteOpeningStock(user), isFalse, reason: n);
    }
  });

  test('every permission any drawer entry needs is placed in the tree', () {
    final needed = <String>{for (final perms in DrawerPermissions.route.values) ...perms.map(Permissions.normalize)};
    final placed = PermissionTree.placed;
    // the older names the server still accepts next to the granular ones are listed under "Other", not as rows
    expect(needed.difference(placed).difference(PermissionTree.legacyPos).difference(PermissionTree.legacyDining).difference(PermissionTree.legacyShifts).difference(PermissionTree.legacySettings).difference(PermissionTree.legacyReports).difference(PermissionTree.legacyFinance), isEmpty,
        reason: 'a drawer permission the owner could never grant from the tree');
  });

  test('Inventory Management is three levels: the menu, the 10 screens in the drawer\'s order, and each screen\'s actions nested under it', () {
    final inventory = PermissionTree.groups.firstWhere((g) => g.id == 'inventory');
    expect([for (final c in inventory.children) c.permission], _inventoryScreens.map((e) => e.$1).toList());
    expect([for (final c in inventory.children) c.title(_en)], _inventoryScreens.map((e) => e.$3(_en)).toList());
    for (final e in _inventoryScreens) {
      final node = inventory.children.firstWhere((c) => c.permission == e.$1);
      expect([for (final a in node.actions) a.permission], e.$4.map((a) => a.$1).toList(), reason: e.$1);
      expect([for (final a in node.actions) a.title(_en)], e.$4.map((a) => a.$2(_en)).toList(), reason: e.$1);
      for (final a in node.actions) {
        expect(a.actions, isEmpty, reason: 'only three levels: ${a.permission}');
        expect(PermissionTree.screenOf(a.permission), e.$1, reason: a.permission);
      }
      expect(PermissionTree.actionsOf(e.$1), e.$4.map((a) => a.$1).toList(), reason: e.$1);
    }
    // 10 screens + 23 actions, each placed once, in the Inventory menu and nowhere else
    final all = [for (final e in _inventoryScreens) e.$1, for (final e in _inventoryScreens) ...e.$4.map((a) => a.$1)];
    expect(all.length, 33);
    for (final p in all) {
      expect(PermissionTree.groupOf(p)?.id, 'inventory', reason: p);
    }
    // none of the step-1 names is a row of this menu
    for (final old in ['INV_STOCK_LEVELS', 'INV_COUNTS', 'INV_PURCHASES']) {
      expect(PermissionTree.placed.contains(old), isFalse, reason: old);
    }
  });

  test('the step-1 inventory names are never offered any more (hidden)', () {
    for (final n in ['INV_STOCK_LEVELS', 'INV_PURCHASES', 'INV_TRANSFERS', 'INV_ADJUSTMENTS', 'INV_COUNTS', 'INV_PRODUCTION', 'INV_SUPPLIERS', 'INV_HISTORY', 'INV_VALUATION', 'INV_DAILY_PURCHASE', 'INV_SUMMARY']) {
      expect(PermissionTree.isHidden(n), isTrue, reason: n);
    }
  });

  test('every inventory drawer entry opens with its own _VIEW first', () {
    for (final e in _inventoryScreens) {
      expect(DrawerPermissions.route[e.$2]!.first, e.$1, reason: e.$2);
    }
    expect(DrawerPermissions.route['inventory'], ['INV_STOCK_LEVELS_VIEW']);
    expect(DrawerPermissions.route['purchase-orders'], ['INV_PURCHASES_VIEW']);
    expect(DrawerPermissions.route['transfer-orders'], ['INV_TRANSFERS_VIEW']);
    expect(DrawerPermissions.route['suppliers'], ['INV_SUPPLIERS_VIEW']);
    expect(DrawerPermissions.route['inventory-valuation'], ['INV_VALUATION_VIEW', 'REPORTS_PROFIT_VIEW']);
    // the inventory summary is a report permission now (not a row), but its drawer entry still opens with it
    expect(DrawerPermissions.route['inventory-summary'], ['INV_SUMMARY_VIEW']);
    expect(DrawerPermissions.route['stock-adjustments'], ['INV_ADJUSTMENTS_VIEW']);
  });

  test('a user holding only one screen\'s _VIEW sees that one screen of the menu, and nothing else; the menu shows when any screen does', () {
    for (final e in _inventoryScreens) {
      final user = User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: [e.$1]);
      final open = [for (final r in _inventoryScreens.map((x) => x.$2)) if (DrawerPermissions.canOpen(user, r)) r];
      expect(open, [e.$2], reason: e.$1);
    }
  });

  test('an action permission alone opens no screen: the _VIEW is what shows the entry', () {
    for (final e in _inventoryScreens) {
      for (final a in e.$4) {
        final user = User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: [a.$1]);
        expect([for (final r in _inventoryScreens.map((x) => x.$2)) if (DrawerPermissions.canOpen(user, r)) r], isEmpty, reason: a.$1);
      }
    }
  });

  group('InventoryAccess (level 3: the buttons)', () {
    User holding(List<String> p) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);

    test('an action is allowed by its own permission, with or without the PERM_ prefix', () {
      expect(InventoryAccess.can(holding(['INV_COUNTS_POST']), InventoryAccess.countsPost), isTrue);
      expect(InventoryAccess.can(holding(['PERM_INV_COUNTS_POST']), InventoryAccess.countsPost), isTrue);
    });

    test('a neighbouring action, the screen _VIEW, or nothing does not allow it', () {
      expect(InventoryAccess.can(holding(['INV_COUNTS_ENTER']), InventoryAccess.countsPost), isFalse);
      expect(InventoryAccess.can(holding(['INV_COUNTS_VIEW']), InventoryAccess.countsPost), isFalse);
      expect(InventoryAccess.can(holding(['INV_PURCHASES_CREATE']), InventoryAccess.purchasesApprove), isFalse);
      expect(InventoryAccess.can(holding([]), InventoryAccess.countsPost), isFalse);
      expect(InventoryAccess.can(null, InventoryAccess.countsPost), isFalse);
    });

    test('the purged INVENTORY_MANAGE / PURCHASE_MANAGE and the retired TRANSFER_MANAGE / SUPPLIER_MANAGE / INVENTORY_ADJUST open no button', () {
      expect(InventoryAccess.can(holding(['INVENTORY_MANAGE']), InventoryAccess.countsPost), isFalse);
      expect(InventoryAccess.can(holding(['INVENTORY_MANAGE']), InventoryAccess.productionStart), isFalse);
      expect(InventoryAccess.can(holding(['PURCHASE_MANAGE']), InventoryAccess.purchasesApprove), isFalse);
      expect(InventoryAccess.can(holding(['PURCHASE_MANAGE']), InventoryAccess.suppliersManage), isFalse);
      expect(InventoryAccess.can(holding(['PURCHASE_MANAGE', 'INVENTORY_MANAGE', 'EXPENSE_MANAGE']), InventoryAccess.dailyPurchaseManage), isFalse);
      expect(InventoryAccess.can(holding(['TRANSFER_MANAGE']), InventoryAccess.transfersComplete), isFalse);
      expect(InventoryAccess.can(holding(['SUPPLIER_MANAGE']), InventoryAccess.suppliersDelete), isFalse);
      expect(InventoryAccess.can(holding(['INVENTORY_ADJUST']), InventoryAccess.adjustmentsCreate), isFalse);
      expect(InventoryAccess.can(holding(['SETTINGS_MANAGE']), InventoryAccess.countsPost), isFalse);
    });
  });

  group('Items / Catalog is three levels too', () {
    User holding(List<String> p) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);

    test('the Items menu: 6 screens in the drawer\'s order (Price Lists last), each with its actions nested under it - 22 rows', () {
      final items = PermissionTree.groups.firstWhere((g) => g.id == 'items');
      expect([for (final c in items.children) c.permission], _catalogScreens.map((e) => e.$1).toList());
      expect([for (final c in items.children) c.title(_en)], _catalogScreens.map((e) => e.$3(_en)).toList());
      for (final e in _catalogScreens) {
        final node = items.children.firstWhere((c) => c.permission == e.$1);
        expect([for (final a in node.actions) a.permission], e.$4.map((a) => a.$1).toList(), reason: e.$1);
        expect([for (final a in node.actions) a.title(_en)], e.$4.map((a) => a.$2(_en)).toList(), reason: e.$1);
        for (final a in node.actions) {
          expect(PermissionTree.screenOf(a.permission), e.$1, reason: a.permission);
        }
        expect(PermissionTree.actionsOf(e.$1), e.$4.map((a) => a.$1).toList(), reason: e.$1);
      }
      final all = [for (final e in _catalogScreens) e.$1, for (final e in _catalogScreens) ...e.$4.map((a) => a.$1)];
      expect(all.length, 6 + 4 + 2 + 4 + 2 + 3 + 1);
      for (final p in all) {
        expect(PermissionTree.groupOf(p)?.id, 'items', reason: p);
      }
    });

    test('the sample-data permission is never a row of the menu (it shows under "Other")', () {
      expect(PermissionTree.placed.contains('CATALOG_ITEMS_SEED'), isFalse);
      expect(PermissionTree.isHidden('CATALOG_ITEMS_SEED'), isFalse);
    });

    test('every Items drawer entry opens with its own permission, and only with it', () {
      for (final e in _catalogScreens) {
        if (e.$2 == null) continue;
        expect(DrawerPermissions.route[e.$2!]!.first, e.$1, reason: e.$2);
      }
      expect(DrawerPermissions.route['items'], ['CATALOG_ITEMS_VIEW']);
      expect(DrawerPermissions.route['add-item'], ['CATALOG_ITEMS_CREATE']);
      expect(DrawerPermissions.route['categories'], ['CATALOG_CATEGORIES_VIEW']);
      expect(DrawerPermissions.route['modifiers'], ['CATALOG_MODIFIERS_VIEW']);
      expect(DrawerPermissions.route['units'], ['CATALOG_UNITS_VIEW']);
      expect(DrawerPermissions.route['discounts'], ['CATALOG_DISCOUNTS_VIEW']);
    });

    test('a user holding only one screen\'s _VIEW sees that one entry and nothing else of the Items menu', () {
      const routes = ['items', 'add-item', 'categories', 'modifiers', 'units', 'discounts'];
      for (final e in _catalogScreens) {
        if (e.$2 == null) continue;
        final open = [for (final r in routes) if (DrawerPermissions.canOpen(holding([e.$1]), r)) r];
        expect(open, [e.$2], reason: e.$1);
      }
    });

    test('Add Item is opened by the CREATE action, and an edit / delete permission alone opens no entry', () {
      expect(DrawerPermissions.canOpen(holding(['CATALOG_ITEMS_CREATE']), 'add-item'), isTrue);
      expect(DrawerPermissions.canOpen(holding(['CATALOG_ITEMS_CREATE']), 'items'), isFalse);
      for (final p in ['CATALOG_ITEMS_EDIT', 'CATALOG_ITEMS_DELETE', 'CATALOG_ITEMS_COST_ADJUST', 'CATALOG_CATEGORIES_EDIT', 'CATALOG_UNITS_EDIT', 'CATALOG_DISCOUNTS_DELETE']) {
        for (final r in ['items', 'add-item', 'categories', 'modifiers', 'units', 'discounts']) {
          expect(DrawerPermissions.canOpen(holding([p]), r), isFalse, reason: '$p must not open $r');
        }
      }
    });

    test('the parent Items menu shows when any one of its entries does (and only then)', () {
      const routes = ['items', 'add-item', 'categories', 'modifiers', 'units', 'discounts'];
      bool menuShows(User u) => routes.any((r) => DrawerPermissions.canOpen(u, r));
      for (final p in ['CATALOG_ITEMS_VIEW', 'CATALOG_ITEMS_CREATE', 'CATALOG_CATEGORIES_VIEW', 'CATALOG_MODIFIERS_VIEW', 'CATALOG_UNITS_VIEW', 'CATALOG_DISCOUNTS_VIEW']) {
        expect(menuShows(holding([p])), isTrue, reason: p);
      }
      expect(menuShows(holding(['CATALOG_PRICE_LISTS_VIEW'])), isFalse, reason: 'no drawer entry for price lists yet');
      expect(menuShows(holding(['POS_REGISTER_VIEW'])), isFalse);
      expect(menuShows(holding([])), isFalse);
    });

    test('the retired catalog permissions open no entry; SETTINGS_MANAGE no longer opens Units', () {
      for (final r in ['items', 'add-item', 'units', 'modifiers', 'categories', 'discounts']) {
        expect(DrawerPermissions.canOpen(holding(['PRODUCT_MANAGE', 'PERM_CATEGORY_MANAGE', 'MODIFIER_MANAGE', 'DISCOUNT_MANAGE']), r), isFalse, reason: r);
      }
      expect(DrawerPermissions.canOpen(holding(['SETTINGS_MANAGE']), 'units'), isFalse);
      expect(DrawerPermissions.canOpen(holding(['SETTINGS_MANAGE']), 'items'), isFalse);
    });

    test('CatalogAccess: an action is allowed by its own permission only, never by a retired one, a neighbour or a view', () {
      expect(CatalogAccess.can(holding(['CATALOG_ITEMS_EDIT']), CatalogAccess.itemsEdit), isTrue);
      expect(CatalogAccess.can(holding(['PERM_CATALOG_ITEMS_EDIT']), CatalogAccess.itemsEdit), isTrue);
      expect(CatalogAccess.can(holding(['PRODUCT_MANAGE']), CatalogAccess.itemsDelete), isFalse);
      expect(CatalogAccess.can(holding(['PERM_CATEGORY_MANAGE']), CatalogAccess.categoriesEdit), isFalse);
      expect(CatalogAccess.can(holding(['SETTINGS_MANAGE']), CatalogAccess.unitsEdit), isFalse, reason: 'unit writes need CATALOG_UNITS_EDIT now');
      expect(CatalogAccess.can(holding(['CATALOG_ITEMS_EDIT']), CatalogAccess.itemsDelete), isFalse);
      expect(CatalogAccess.can(holding(['CATALOG_ITEMS_VIEW']), CatalogAccess.itemsEdit), isFalse);
      expect(CatalogAccess.can(holding(['CATALOG_ITEMS_EDIT']), CatalogAccess.itemsCostAdjust), isFalse);
      expect(CatalogAccess.can(holding([]), CatalogAccess.itemsCreate), isFalse);
      expect(CatalogAccess.can(null, CatalogAccess.itemsCreate), isFalse);
    });

    test('CatalogAccess: assigning a modifier group is also allowed to whoever may create or edit items (the form assigns on save)', () {
      for (final p in ['CATALOG_MODIFIERS_ASSIGN', 'CATALOG_ITEMS_EDIT', 'CATALOG_ITEMS_CREATE']) {
        expect(CatalogAccess.can(holding([p]), CatalogAccess.modifiersAssign), isTrue, reason: p);
      }
      expect(CatalogAccess.can(holding(['CATALOG_MODIFIERS_VIEW']), CatalogAccess.modifiersAssign), isFalse);
      expect(CatalogAccess.can(holding(['CATALOG_ITEMS_EDIT']), CatalogAccess.modifiersEdit), isFalse, reason: 'only the assignment is shared');
    });

    test('CatalogAccess: every extra-permission entry belongs to an action of the tree', () {
      final inTree = {for (final e in _catalogScreens) ...e.$4.map((a) => a.$1)};
      expect(inTree.containsAll(CatalogAccess.alsoAccepted.keys), isTrue);
    });

    test('opening stock is offered only to someone who may write stock', () {
      expect(CatalogAccess.canWriteOpeningStock(holding(['INV_ADJUSTMENTS_STOCK_IN'])), isTrue);
      expect(CatalogAccess.canWriteOpeningStock(holding(['PERM_INVENTORY_ADJUST'])), isFalse, reason: 'retired');
      expect(CatalogAccess.canWriteOpeningStock(holding(['INVENTORY_MANAGE'])), isFalse);
      expect(CatalogAccess.canWriteOpeningStock(holding(['CATALOG_ITEMS_CREATE', 'PRODUCT_MANAGE'])), isFalse);
      expect(CatalogAccess.canWriteOpeningStock(holding(['INV_ADJUSTMENTS_CREATE', 'INV_COUNTS_POST'])), isFalse);
      expect(CatalogAccess.canWriteOpeningStock(null), isFalse);
    });
  });

  group('POS & Sales is three levels too', () {
    User holding(List<String> p) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);
    final posGroup = PermissionTree.groups.firstWhere((g) => g.id == 'pos');

    test('one menu: Register, Receipts and Order Audit, each with its actions nested (6 + 6 + 0 = 12)', () {
      expect(posGroup.title(_en), 'POS & Sales');
      expect([for (final c in posGroup.children.take(3)) c.permission], _posScreens.map((e) => e.$1).toList());
      expect([for (final c in posGroup.children.take(3)) c.title(_en)], _posScreens.map((e) => e.$3(_en)).toList());
      for (final e in _posScreens) {
        final node = posGroup.children.firstWhere((c) => c.permission == e.$1);
        expect([for (final a in node.actions) a.permission], e.$4.map((a) => a.$1).toList(), reason: e.$1);
        expect([for (final a in node.actions) a.title(_en)], e.$4.map((a) => a.$2(_en)).toList(), reason: e.$1);
        for (final a in node.actions) {
          expect(a.actions, isEmpty, reason: 'only three levels: ${a.permission}');
          expect(PermissionTree.screenOf(a.permission), e.$1, reason: a.permission);
          expect(PermissionTree.groupOf(a.permission)?.id, 'pos', reason: a.permission);
        }
        expect(PermissionTree.actionsOf(e.$1), e.$4.map((a) => a.$1).toList(), reason: e.$1);
      }
      expect([for (final c in posGroup.children.skip(3)) c.permission],
          isEmpty); // the dining rows moved to Dining & Tickets, PAYMENT_PROCESS was purged
      expect(_posScreens.fold<int>(0, (n, e) => n + e.$4.length), 12);
    });

    test('the old till permissions are no longer rows of the menu (they show under "Other"), and the new ones are never hidden', () {
      for (final old in PermissionTree.legacyPos) {
        expect(PermissionTree.placed.contains(old), isFalse, reason: old);
        expect(PermissionTree.isHidden(old), isFalse, reason: '$old stays grantable under "Other permissions"');
      }
      for (final e in _posScreens) {
        for (final p in [e.$1, ...e.$4.map((a) => a.$1)]) {
          expect(PermissionTree.isHidden(p), isFalse, reason: p);
        }
      }
    });

    test('Register, Held Tickets, Receipts and Order Audit open with the granular permission (POS_SALE opens nothing any more)', () {
      expect(DrawerPermissions.route['pos'], ['POS_REGISTER_VIEW']);
      // Held Tickets is an entry of Dining & Tickets: its own _VIEW first, the Register's permission stays accepted
      expect(DrawerPermissions.route['open-tickets'], ['DINING_TICKETS_VIEW', 'POS_REGISTER_VIEW']);
      expect(DrawerPermissions.route['receipts']!.first, 'POS_RECEIPTS_VIEW');
      expect(DrawerPermissions.route['receipts'], isNot(contains('POS_SALE')));
      expect(DrawerPermissions.route['order-audit-log'], ['POS_ORDER_AUDIT_VIEW', 'ORDER_AUDIT_VIEW']);
    });

    test('Receipts also opens for view-all and reprint-any, so an accountant is not locked out; POS_SALE and REPORTS_VIEW no longer open it', () {
      for (final p in ['POS_RECEIPTS_VIEW', 'POS_RECEIPTS_VIEW_ALL', 'POS_RECEIPTS_REPRINT_ANY', 'PERM_POS_RECEIPTS_VIEW_ALL']) {
        expect(DrawerPermissions.canOpen(holding([p]), 'receipts'), isTrue, reason: p);
      }
      for (final p in ['POS_SALE', 'REPORTS_VIEW', 'PERM_REPORTS_VIEW']) {
        expect(DrawerPermissions.canOpen(holding([p]), 'receipts'), isFalse, reason: p);
      }
      // ... but a till action alone, or another screen's view, does not
      for (final p in ['POS_RECEIPTS_REFUND', 'POS_RECEIPTS_VOID', 'POS_RECEIPTS_RESTORE', 'POS_REGISTER_VIEW', 'POS_ORDER_AUDIT_VIEW', 'VOID_SALE']) {
        expect(DrawerPermissions.canOpen(holding([p]), 'receipts'), isFalse, reason: p);
      }
      // the accountant's seeded set (V191) opens Receipts but not the Register
      final accountant = holding(['POS_RECEIPTS_VIEW_ALL', 'POS_RECEIPTS_REPRINT_ANY']);
      expect(DrawerPermissions.canOpen(accountant, 'receipts'), isTrue);
      expect(DrawerPermissions.canOpen(accountant, 'pos'), isFalse);
      expect(DrawerPermissions.canOpen(accountant, 'order-audit-log'), isFalse);
    });

    test('a user holding only one screen\'s _VIEW sees that one screen; an action alone (other than view-all / reprint-any) opens no screen', () {
      const routes = ['pos', 'open-tickets', 'receipts', 'order-audit-log'];
      List<String> open(String p) => [for (final r in routes) if (DrawerPermissions.canOpen(holding([p]), r)) r];
      expect(open('POS_REGISTER_VIEW'), ['pos', 'open-tickets'], reason: 'the Register view still opens Held Tickets');
      expect(open('POS_RECEIPTS_VIEW'), ['receipts']);
      expect(open('POS_ORDER_AUDIT_VIEW'), ['order-audit-log']);
      for (final e in _posScreens) {
        for (final a in e.$4) {
          final expected = const {'POS_RECEIPTS_VIEW_ALL', 'POS_RECEIPTS_REPRINT_ANY'}.contains(a.$1) ? ['receipts'] : <String>[];
          expect(open(a.$1), expected, reason: a.$1);
        }
      }
    });

    test('a user who only holds the old POS_SALE opens nothing; the old ORDER_AUDIT_VIEW still opens the audit log', () {
      expect(DrawerPermissions.canOpen(holding(['POS_SALE']), 'pos'), isFalse);
      expect(DrawerPermissions.canOpen(holding(['POS_SALE']), 'open-tickets'), isFalse);
      expect(DrawerPermissions.canOpen(holding(['POS_SALE']), 'receipts'), isFalse);
      expect(DrawerPermissions.canOpen(holding(['ORDER_AUDIT_VIEW']), 'order-audit-log'), isTrue);
      expect(DrawerPermissions.canOpen(holding(['POS_SALE']), 'order-audit-log'), isFalse);
    });

    test('PosAccess: Pay Later needs POS_REGISTER_PAY_LATER; POS_SALE no longer does', () {
      expect(PosAccess.canPayLater(holding(['POS_REGISTER_PAY_LATER'])), isTrue);
      expect(PosAccess.canPayLater(holding(['PERM_POS_SALE'])), isFalse);
      expect(PosAccess.canPayLater(holding(['POS_REGISTER_VIEW', 'POS_REGISTER_SELL', 'POS_REGISTER_PAY'])), isFalse);
      expect(PosAccess.canPayLater(holding(const [])), isFalse);
      expect(PosAccess.canPayLater(null), isFalse);
    });

    test('PosAccess: all-stores receipts and reprint-any need their own permission (REPORTS_VIEW no longer does)', () {
      expect(PosAccess.canViewAllStores(holding(['POS_RECEIPTS_VIEW_ALL'])), isTrue);
      expect(PosAccess.canReprintAny(holding(['POS_RECEIPTS_REPRINT_ANY'])), isTrue);
      expect(PosAccess.canViewAllStores(holding(['REPORTS_VIEW'])), isFalse);
      expect(PosAccess.canReprintAny(holding(['REPORTS_VIEW'])), isFalse);
      final cashier = holding(['POS_RECEIPTS_VIEW', 'POS_REGISTER_SELL', 'POS_RECEIPTS_REFUND']);
      expect(PosAccess.canViewAllStores(cashier), isFalse);
      expect(PosAccess.canReprintAny(cashier), isFalse);
      expect(PosAccess.canViewAllStores(holding(['POS_RECEIPTS_REPRINT_ANY'])), isFalse, reason: 'the two rights are separate');
      expect(PosAccess.canReprintAny(holding(['POS_RECEIPTS_VIEW_ALL'])), isFalse, reason: 'the two rights are separate');
    });

    test('PosAccess.canReprint: without the right only the current shift or today; with it any date', () {
      final now = DateTime(2026, 10, 24, 15, 30);
      final cashier = holding(['POS_REGISTER_SELL']);
      final accountant = holding(['POS_RECEIPTS_REPRINT_ANY']);
      final today = DateTime(2026, 10, 24, 9).toIso8601String();
      final yesterday = DateTime(2026, 10, 23, 9).toIso8601String();
      expect(PosAccess.canReprint(cashier, today, now: now), isTrue);
      expect(PosAccess.canReprint(cashier, yesterday, now: now), isFalse);
      expect(PosAccess.canReprint(cashier, yesterday, inActiveShift: true, now: now), isTrue, reason: 'a shift that runs past midnight');
      expect(PosAccess.canReprint(cashier, null, now: now), isTrue, reason: 'no date: the server lets it through too');
      expect(PosAccess.canReprint(accountant, yesterday, now: now), isTrue);
      expect(PosAccess.canReprint(holding(['POS_RECEIPTS_REPRINT_ANY']), '2020-01-01T00:00:00', now: now), isTrue);
    });

    test('PosAccess keeps the same approval pairs as the server\'s PosPermissions', () {
      expect(PosAccess.discount, ['POS_REGISTER_DISCOUNT', 'DISCOUNT_APPLY']);
      expect(PosAccess.discountOverLimit, ['POS_REGISTER_DISCOUNT_OVER_LIMIT', 'DISCOUNT_OVER_LIMIT']);
      expect(PosAccess.priceOverride, ['POS_REGISTER_PRICE_OVERRIDE', 'PRICE_OVERRIDE']);
      expect(PosAccess.voidSale, ['POS_RECEIPTS_VOID', 'VOID_SALE']);
      expect(PosAccess.restore, ['POS_RECEIPTS_RESTORE', 'VOID_SALE']);
      expect(PosAccess.refund, ['POS_RECEIPTS_REFUND', 'POS_REFUND']);
      expect(PosAccess.refundApprove, ['POS_RECEIPTS_REFUND_APPROVE', 'POS_REFUND']);
      expect(PosAccess.viewAllStores, ['POS_RECEIPTS_VIEW_ALL']);
      expect(PosAccess.reprintAny, ['POS_RECEIPTS_REPRINT_ANY']);
      expect(PosAccess.payLater, ['POS_REGISTER_PAY_LATER']);
    });
  });

  group('Dining & Tickets is three levels too', () {
    User holding(List<String> p) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);
    final dining = PermissionTree.groups.firstWhere((g) => g.id == 'dining');
    final screens = <(String, String Function(AppLocalizations), List<(String, String Function(AppLocalizations))>)>[
      ('DINING_TABLES_VIEW', (l) => l.navTables, [
        ('DINING_TABLES_EDIT', (l) => l.permDiningTablesEdit),
        ('DINING_TABLES_DELETE', (l) => l.permDiningTablesDelete),
        ('DINING_TABLES_QR', (l) => l.permDiningTablesQr),
        ('DINING_TABLES_QR_REGENERATE', (l) => l.permDiningTablesQrRegenerate),
        ('DINING_TABLES_ASSIGN_STORE', (l) => l.permDiningTablesAssignStore),
      ]),
      ('DINING_RESERVATIONS_VIEW', (l) => l.navReservations, [
        ('DINING_RESERVATIONS_CREATE', (l) => l.permDiningReservationsCreate),
        ('DINING_RESERVATIONS_ARRIVE', (l) => l.permDiningReservationsArrive),
        ('DINING_RESERVATIONS_CANCEL', (l) => l.permDiningReservationsCancel),
      ]),
      ('DINING_TICKETS_VIEW', (l) => l.posDrawerHeldTickets, [
        ('DINING_TICKETS_RELEASE', (l) => l.permDiningTicketsRelease),
        ('DINING_TICKETS_VOID', (l) => l.permDiningTicketsVoid),
        ('DINING_TICKETS_MOVE', (l) => l.permDiningTicketsMove),
        ('DINING_TICKETS_SPLIT_MERGE', (l) => l.permDiningTicketsSplitMerge),
        ('DINING_TICKETS_CLOSE_SESSION', (l) => l.permDiningTicketsCloseSession),
      ]),
      ('DINING_KITCHEN_VIEW', (l) => l.permDiningKitchen, [
        ('DINING_KITCHEN_SEND', (l) => l.permDiningKitchenSend),
        ('DINING_KITCHEN_OPERATE', (l) => l.permDiningKitchenOperate),
        ('DINING_KITCHEN_CANCEL', (l) => l.permDiningKitchenCancel),
        ('DINING_KITCHEN_DELIVER', (l) => l.permDiningKitchenDeliver),
      ]),
    ];

    test('one menu: Tables, Reservations, Held Tickets and Kitchen in that order, each with its actions nested (5 + 3 + 5 + 4 = 17)', () {
      expect(dining.title(_en), 'Dining & Tickets');
      expect([for (final c in dining.children) c.permission], screens.map((e) => e.$1).toList());
      expect([for (final c in dining.children) c.title(_en)], screens.map((e) => e.$2(_en)).toList());
      for (final e in screens) {
        final node = dining.children.firstWhere((c) => c.permission == e.$1);
        expect([for (final a in node.actions) a.permission], e.$3.map((a) => a.$1).toList(), reason: e.$1);
        expect([for (final a in node.actions) a.title(_en)], e.$3.map((a) => a.$2(_en)).toList(), reason: e.$1);
        for (final a in node.actions) {
          expect(a.actions, isEmpty, reason: 'only three levels: ${a.permission}');
          expect(PermissionTree.screenOf(a.permission), e.$1, reason: a.permission);
          expect(PermissionTree.groupOf(a.permission)?.id, 'dining', reason: a.permission);
        }
        expect(PermissionTree.actionsOf(e.$1), e.$3.map((a) => a.$1).toList(), reason: e.$1);
      }
      expect(screens.fold<int>(0, (n, e) => n + e.$3.length), 17);
    });

    test('the English names are the ones the owner reads', () {
      expect([for (final a in dining.children[0].actions) a.title(_en)], ['Edit / Status', 'Delete', 'Generate QR', 'Regenerate QR', 'Assign Store']);
      expect([for (final a in dining.children[1].actions) a.title(_en)], ['Create', 'Arrive / Seat', 'Cancel / No-show']);
      expect([for (final a in dining.children[2].actions) a.title(_en)], ['Release Stuck Ticket', 'Void', 'Move Table', 'Split / Merge', 'Close Session']);
      expect([for (final a in dining.children[3].actions) a.title(_en)], ['Send to Kitchen', 'Operate / Bump', 'Cancel', 'Mark Delivered']);
    });

    test('the old dining permissions are no longer rows (they show under "Other"), and the new ones are never hidden', () {
      expect(PermissionTree.legacyDining, {'RESERVATION_VIEW', 'DINING_SESSION_VIEW', 'HELD_TICKET_RELEASE'});
      // the purged ones are not offered at all
      for (final purged in ['RESERVATION_MANAGE', 'TABLE_MANAGE', 'DINING_SESSION_MANAGE', 'KITCHEN_OPERATE']) {
        expect(PermissionTree.isHidden(purged), isTrue, reason: purged);
      }
      for (final old in PermissionTree.legacyDining) {
        expect(PermissionTree.placed.contains(old), isFalse, reason: old);
        expect(PermissionTree.isHidden(old), isFalse, reason: '$old stays grantable under "Other permissions"');
      }
      // ... and they moved out of POS & Sales
      final pos = PermissionTree.groups.firstWhere((g) => g.id == 'pos');
      expect([for (final c in pos.children) c.permission], isNot(contains('HELD_TICKET_RELEASE')));
      expect([for (final c in pos.children) c.permission], isNot(contains('KITCHEN_OPERATE')));
      for (final e in screens) {
        for (final p in [e.$1, ...e.$3.map((a) => a.$1)]) {
          expect(PermissionTree.isHidden(p), isFalse, reason: p);
        }
      }
    });

    test('every drawer entry of the menu opens with its granular permission (plus RESERVATION_VIEW, which the server still lists)', () {
      expect(DrawerPermissions.route['tables'], ['DINING_TABLES_VIEW']);
      expect(DrawerPermissions.route['add-table'], ['DINING_TABLES_EDIT']);
      expect(DrawerPermissions.route['needs-store'], ['DINING_TABLES_ASSIGN_STORE']);
      expect(DrawerPermissions.route['reservations'], ['DINING_RESERVATIONS_VIEW', 'RESERVATION_VIEW']);
      expect(DrawerPermissions.route['open-tickets']!.first, 'DINING_TICKETS_VIEW');
    });

    test('a user holding only one _VIEW sees one entry; an action alone opens nothing', () {
      const routes = ['tables', 'add-table', 'needs-store', 'reservations', 'open-tickets'];
      List<String> open(String p) => [for (final r in routes) if (DrawerPermissions.canOpen(holding([p]), r)) r];
      expect(open('DINING_TABLES_VIEW'), ['tables']);
      expect(open('DINING_RESERVATIONS_VIEW'), ['reservations']);
      expect(open('DINING_TICKETS_VIEW'), ['open-tickets']);
      expect(open('DINING_TABLES_EDIT'), ['add-table']);
      expect(open('DINING_TABLES_ASSIGN_STORE'), ['needs-store']);
      expect(open('DINING_KITCHEN_VIEW'), isEmpty, reason: 'there is no kitchen screen in the POS app');
      for (final e in screens) {
        for (final a in e.$3) {
          if (const {'DINING_TABLES_EDIT', 'DINING_TABLES_ASSIGN_STORE'}.contains(a.$1)) continue; // these open their shortcut entry
          expect(open(a.$1), isEmpty, reason: a.$1);
        }
      }
    });

    test('the purged dining permissions open nothing; RESERVATION_VIEW still opens Reservations', () {
      expect(DrawerPermissions.canOpen(holding(['TABLE_MANAGE']), 'tables'), isFalse);
      expect(DrawerPermissions.canOpen(holding(['TABLE_MANAGE']), 'needs-store'), isFalse);
      expect(DrawerPermissions.canOpen(holding(['PRODUCT_MANAGE']), 'tables'), isFalse, reason: 'the table endpoints no longer take PRODUCT_MANAGE');
      expect(DrawerPermissions.canOpen(holding(['PRODUCT_MANAGE']), 'needs-store'), isFalse);
      expect(DrawerPermissions.canOpen(holding(['RESERVATION_MANAGE']), 'reservations'), isFalse);
      expect(DrawerPermissions.canOpen(holding(['PERM_RESERVATION_VIEW']), 'reservations'), isTrue);
    });

    test('DiningAccess: an action is allowed by its own permission or the older one the server also accepts, never by a view, a neighbour or a purged permission', () {
      // each action with the older permission(s) the backend guard still lists (none for most)
      const legacy = {
        'DINING_TABLES_EDIT': <String>[],
        'DINING_TABLES_DELETE': <String>[],
        'DINING_TABLES_QR': <String>[],
        'DINING_TABLES_QR_REGENERATE': <String>[],
        'DINING_TABLES_ASSIGN_STORE': <String>[],
        'DINING_RESERVATIONS_CREATE': <String>[],
        'DINING_RESERVATIONS_ARRIVE': <String>[],
        'DINING_RESERVATIONS_CANCEL': <String>[],
        'DINING_TICKETS_RELEASE': ['HELD_TICKET_RELEASE'],
        'DINING_TICKETS_MOVE': <String>[],
        'DINING_TICKETS_CLOSE_SESSION': <String>[],
        'DINING_KITCHEN_SEND': <String>[],
      };
      for (final e in legacy.entries) {
        expect(DiningAccess.can(holding([e.key]), e.key), isTrue, reason: e.key);
        expect(DiningAccess.can(holding(['PERM_${e.key}']), e.key), isTrue, reason: '${e.key} with the PERM_ prefix');
        for (final l in e.value) {
          expect(DiningAccess.can(holding([l]), e.key), isTrue, reason: '$l keeps ${e.key}');
        }
        expect(DiningAccess.can(holding(['DINING_TABLES_VIEW', 'DINING_RESERVATIONS_VIEW', 'DINING_TICKETS_VIEW', 'DINING_KITCHEN_VIEW']), e.key), isFalse,
            reason: 'a view never does ${e.key}');
        expect(DiningAccess.can(null, e.key), isFalse);
      }
      // the purged permissions allow nothing; a neighbouring action does not allow another
      for (final purged in ['POS_SALE', 'TABLE_MANAGE', 'PRODUCT_MANAGE', 'DINING_SESSION_MANAGE', 'RESERVATION_MANAGE', 'KITCHEN_OPERATE']) {
        for (final action in legacy.keys) {
          expect(DiningAccess.can(holding([purged]), action), isFalse, reason: '$purged must not allow $action');
        }
        expect(DiningAccess.can(holding([purged]), DiningAccess.ticketsSplitMerge), isFalse, reason: purged);
      }
      expect(DiningAccess.can(holding([DiningAccess.tablesQr]), DiningAccess.tablesQrRegenerate), isFalse);
      expect(DiningAccess.can(holding([DiningAccess.reservationsArrive]), DiningAccess.reservationsCancel), isFalse);
      expect(DiningAccess.can(holding([DiningAccess.ticketsMove]), DiningAccess.ticketsCloseSession), isFalse);
      expect(DiningAccess.can(holding([DiningAccess.ticketsMove]), DiningAccess.ticketsRelease), isFalse);
      expect(DiningAccess.canSendToKitchen(holding(['POS_SALE'])), isFalse);
      expect(DiningAccess.canSendToKitchen(holding(['DINING_KITCHEN_SEND'])), isTrue);
    });

    test('DiningAccess: every extra-permission entry belongs to an action of the tree', () {
      final inTree = {for (final e in screens) ...e.$3.map((a) => a.$1)};
      expect(inTree.containsAll(DiningAccess.alsoAccepted.keys), isTrue);
    });

    test('the Void button of a held ticket is never gated by DiningAccess (the manager-approval dialog is its way in)', () {
      expect(DiningAccess.ticketsVoid, 'DINING_TICKETS_VOID');
      expect(DiningAccess.alsoAccepted[DiningAccess.ticketsVoid], containsAll(['VOID_SALE', 'POS_RECEIPTS_VOID']));
    });

    test('the dining names exist in Khmer, and differ from the English', () {
      final km = AppLocalizationsKm();
      for (final f in <String Function(AppLocalizations)>[
        (l) => l.navDiningTickets, (l) => l.permDiningKitchen, (l) => l.permDiningTablesEdit, (l) => l.permDiningTablesDelete, (l) => l.permDiningTablesQr,
        (l) => l.permDiningTablesQrRegenerate, (l) => l.permDiningTablesAssignStore, (l) => l.permDiningReservationsCreate,
        (l) => l.permDiningReservationsArrive, (l) => l.permDiningReservationsCancel, (l) => l.permDiningTicketsRelease, (l) => l.permDiningTicketsVoid,
        (l) => l.permDiningTicketsMove, (l) => l.permDiningTicketsSplitMerge, (l) => l.permDiningTicketsCloseSession, (l) => l.permDiningKitchenSend,
        (l) => l.permDiningKitchenOperate, (l) => l.permDiningKitchenCancel, (l) => l.permDiningKitchenDeliver,
      ]) {
        expect(f(km).trim(), isNotEmpty);
        expect(f(km), isNot(f(_en)));
      }
    });
  });

  group('Shifts & Cash is three levels too', () {
    User holding(List<String> p) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);
    final shifts = PermissionTree.groups.firstWhere((g) => g.id == 'shifts');
    final screens = <(String, String Function(AppLocalizations), List<(String, String Function(AppLocalizations))>)>[
      ('SHIFTS_CURRENT_VIEW', (l) => l.permShiftsCurrent, [
        ('SHIFTS_CURRENT_OPEN', (l) => l.permShiftsCurrentOpen),
        ('SHIFTS_CURRENT_CLOSE', (l) => l.permShiftsCurrentClose),
        ('SHIFTS_CURRENT_FORCE_CLOSE', (l) => l.permShiftsCurrentForceClose),
        ('SHIFTS_VARIANCE_APPROVE', (l) => l.permShiftsVarianceApprove),
      ]),
      ('SHIFTS_CASH_VIEW', (l) => l.permShiftsCash, [
        ('SHIFTS_CASH_IN', (l) => l.permShiftsCashIn),
        ('SHIFTS_CASH_OUT', (l) => l.permShiftsCashOut),
        ('SHIFTS_CASH_OUT_OVER_LIMIT', (l) => l.permShiftsCashOutOverLimit),
        ('SHIFTS_CASH_OPEN_DRAWER', (l) => l.permShiftsCashOpenDrawer),
      ]),
      ('SHIFTS_HISTORY_VIEW', (l) => l.posDrawerShiftHistory, []),
      ('SHIFTS_XREPORT_VIEW', (l) => l.xReportTitle, []),
      ('SHIFTS_ZREPORT_VIEW', (l) => l.zReportTitle, [
        ('SHIFTS_REPORTS_VIEW_ALL', (l) => l.permShiftsReportsViewAll),
        ('SHIFTS_ZREPORT_DAILY_CLOSE', (l) => l.permShiftsZreportDailyClose),
      ]),
      ('SHIFTS_REGISTERS_VIEW', (l) => l.permShiftsRegisters, [
        ('SHIFTS_REGISTERS_MANAGE', (l) => l.permShiftsRegistersManage),
        ('SHIFTS_REGISTERS_BIND_DEVICE', (l) => l.permShiftsRegistersBindDevice),
        ('DEVICE_SELF_REGISTER', (_) => 'Register & Bind Own Device'),
      ]),
    ];

    test('one menu of 6 screens and 12 nested actions (18 rows, as V193), in this order', () {
      expect(shifts.title(_en), 'Shifts & Cash');
      expect([for (final c in shifts.children) c.permission], screens.map((e) => e.$1).toList());
      expect([for (final c in shifts.children) c.title(_en)], screens.map((e) => e.$2(_en)).toList());
      for (final e in screens) {
        final node = shifts.children.firstWhere((c) => c.permission == e.$1);
        expect([for (final a in node.actions) a.permission], e.$3.map((a) => a.$1).toList(), reason: e.$1);
        expect([for (final a in node.actions) a.title(_en)], e.$3.map((a) => a.$2(_en)).toList(), reason: e.$1);
        for (final a in node.actions) {
          expect(a.actions, isEmpty, reason: 'only three levels: ${a.permission}');
          expect(PermissionTree.screenOf(a.permission), e.$1, reason: a.permission);
          expect(PermissionTree.groupOf(a.permission)?.id, 'shifts', reason: a.permission);
        }
        expect(PermissionTree.actionsOf(e.$1), e.$3.map((a) => a.$1).toList(), reason: e.$1);
      }
      expect(screens.length, 6);
      expect(screens.fold<int>(0, (n, e) => n + 1 + e.$3.length), 19);
    });

    test('the English names are the ones the owner reads', () {
      expect([for (final c in shifts.children) c.title(_en)], ['Current Shift', 'Cash Events', 'Shift History', 'X Report', 'Z Report', 'Registers & Devices']);
      expect([for (final a in shifts.children[0].actions) a.title(_en)], ['Open Shift', 'Close Own Shift', 'Force Close Others', 'Approve Variances']);
      expect([for (final a in shifts.children[1].actions) a.title(_en)], ['Cash In / Paid In', 'Cash Out / Paid Out', 'Cash Out Over Limit', 'Open Drawer']);
      expect([for (final a in shifts.children[4].actions) a.title(_en)], ['View All Cashiers', 'Store Daily Close']);
      expect([for (final a in shifts.children[5].actions) a.title(_en)], ['Manage Registers', 'Bind Devices', 'Register & Bind Own Device']);
    });

    test('the old shift permissions are no longer rows (they show under "Other"), and the new ones are never hidden', () {
      expect(PermissionTree.legacyShifts, {'SHIFT_OPEN', 'SHIFT_CLOSE', 'CASH_EVENT'});
      expect(PermissionTree.isHidden('SHIFT_MANAGE'), isTrue, reason: 'purged');
      for (final old in PermissionTree.legacyShifts) {
        expect(PermissionTree.placed.contains(old), isFalse, reason: old);
        expect(PermissionTree.isHidden(old), isFalse, reason: '$old stays grantable under "Other permissions"');
      }
      for (final e in screens) {
        for (final p in [e.$1, ...e.$3.map((a) => a.$1)]) {
          expect(PermissionTree.isHidden(p), isFalse, reason: p);
        }
      }
    });

    test('every drawer entry opens with its granular permission (the current shift also with SHIFT_OPEN / SHIFT_CLOSE, which the server lists)', () {
      expect(DrawerPermissions.route['shifts'], ['SHIFTS_CURRENT_VIEW', 'SHIFT_OPEN', 'SHIFT_CLOSE']);
      expect(DrawerPermissions.route['shift-history'], ['SHIFTS_HISTORY_VIEW']);
      expect(DrawerPermissions.route['report-x'], ['SHIFTS_XREPORT_VIEW']);
      expect(DrawerPermissions.route['report-z'], ['SHIFTS_ZREPORT_VIEW']);
      expect(DrawerPermissions.route['register-device'], ['SHIFTS_REGISTERS_VIEW']);
      expect(DrawerPermissions.route['stores-registers'], ['SHIFTS_REGISTERS_VIEW']);
    });

    test('a user holding only one _VIEW sees its entries; an action alone opens nothing (the cash events live inside the shift screen)', () {
      const routes = ['shifts', 'shift-history', 'report-x', 'report-z', 'register-device', 'stores-registers'];
      List<String> open(String p) => [for (final r in routes) if (DrawerPermissions.canOpen(holding([p]), r)) r];
      expect(open('SHIFTS_CURRENT_VIEW'), ['shifts']);
      expect(open('SHIFTS_HISTORY_VIEW'), ['shift-history']);
      expect(open('SHIFTS_XREPORT_VIEW'), ['report-x']);
      expect(open('SHIFTS_ZREPORT_VIEW'), ['report-z']);
      expect(open('SHIFTS_REGISTERS_VIEW'), ['register-device', 'stores-registers']);
      expect(open('SHIFTS_CASH_VIEW'), isEmpty, reason: 'no screen of its own');
      for (final e in screens) {
        for (final a in e.$3) {
          expect(open(a.$1), isEmpty, reason: a.$1);
        }
      }
    });

    test('the X and Z reports open with their own view only (POS_SALE, REPORTS_VIEW and SHIFT_MANAGE no longer open them)', () {
      for (final p in ['POS_SALE', 'REPORTS_VIEW', 'PERM_SHIFT_MANAGE']) {
        expect(DrawerPermissions.canOpen(holding([p]), 'report-x'), isFalse, reason: p);
        expect(DrawerPermissions.canOpen(holding([p]), 'report-z'), isFalse, reason: p);
      }
      expect(DrawerPermissions.canOpen(holding(['SHIFTS_XREPORT_VIEW']), 'report-x'), isTrue);
      expect(DrawerPermissions.canOpen(holding(['SHIFTS_ZREPORT_VIEW']), 'report-z'), isTrue);
    });

    test('SHIFT_OPEN and SHIFT_CLOSE still open the current shift; SHIFT_MANAGE and SETTINGS_MANAGE open nothing here', () {
      expect(DrawerPermissions.canOpen(holding(['SHIFT_OPEN']), 'shifts'), isTrue);
      expect(DrawerPermissions.canOpen(holding(['SHIFT_CLOSE']), 'shifts'), isTrue);
      expect(DrawerPermissions.canOpen(holding(['SHIFT_OPEN']), 'shift-history'), isFalse);
      expect(DrawerPermissions.canOpen(holding(['SHIFT_MANAGE']), 'shift-history'), isFalse);
      expect(DrawerPermissions.canOpen(holding(['SHIFT_MANAGE']), 'shifts'), isFalse);
      expect(DrawerPermissions.canOpen(holding(['SETTINGS_MANAGE']), 'stores-registers'), isFalse);
    });

    test('the shift names exist in Khmer, and differ from the English', () {
      final km = AppLocalizationsKm();
      for (final f in <String Function(AppLocalizations)>[
        (l) => l.navShiftsCash, (l) => l.permShiftsCurrent, (l) => l.permShiftsCurrentOpen, (l) => l.permShiftsCurrentClose,
        (l) => l.permShiftsCurrentForceClose, (l) => l.permShiftsVarianceApprove, (l) => l.permShiftsCash, (l) => l.permShiftsCashIn,
        (l) => l.permShiftsCashOut, (l) => l.permShiftsCashOutOverLimit, (l) => l.permShiftsCashOpenDrawer, (l) => l.permShiftsReportsViewAll,
        (l) => l.permShiftsZreportDailyClose, (l) => l.permShiftsRegisters, (l) => l.permShiftsRegistersManage, (l) => l.permShiftsRegistersBindDevice,
      ]) {
        expect(f(km).trim(), isNotEmpty);
        expect(f(km), isNot(f(_en)));
      }
    });
  });

  test('the purged inventory permissions open nothing; the _VIEW does', () {
    User holding(String p) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: [p]);
    expect(DrawerPermissions.canOpen(holding('INVENTORY_MANAGE'), 'inventory-counts'), isFalse);
    expect(DrawerPermissions.canOpen(holding('PURCHASE_MANAGE'), 'daily-purchases'), isFalse);
    expect(DrawerPermissions.canOpen(holding('COST_VIEW'), 'inventory-valuation'), isFalse);
    expect(DrawerPermissions.canOpen(holding('REPORTS_PROFIT_VIEW'), 'inventory-valuation'), isTrue);
    expect(DrawerPermissions.canOpen(holding('PERM_INV_COUNTS_VIEW'), 'inventory-counts'), isTrue, reason: 'PERM_ prefix is the same permission');
  });

  test('a permission is placed exactly once, and the legacy rows are not placed at all', () {
    final all = [for (final g in PermissionTree.groups) for (final c in g.children) c.permission];
    expect(all.toSet().length, all.length, reason: 'duplicates: ${all.where((p) => all.where((q) => q == p).length > 1).toSet()}');
    for (final legacy in PermissionTree.hidden) {
      expect(PermissionTree.placed.contains(legacy), isFalse, reason: legacy);
    }
    for (final p in all) {
      expect(p, Permissions.normalize(p), reason: 'stored without the PERM_ prefix');
    }
  });

  test('the menus are the drawer\'s menus, in the drawer\'s order, with the drawer\'s titles', () {
    final groups = PermissionTree.groups;
    expect([for (final g in groups) g.id], ['pos', 'dining', 'inventory', 'reports', 'finance', 'items', 'employees', 'customers', 'shifts', 'settings']);
    expect([for (final g in groups) g.title(_en)], [
      _en.permGroupPosSales,
      _en.navDiningTickets,
      _en.posDrawerInventoryManagement,
      _en.navReports,
      _en.navFinance,
      _en.navItems,
      _en.permGroupEmployeesIdentity,
      _en.permGroupCustomersLoyalty,
      _en.navShiftsCash,
      _en.navSettings,
    ]);
    // ... and Khmer comes from the same keys
    final km = AppLocalizationsKm();
    expect(groups.first.title(km), km.permGroupPosSales);
    expect(groups.last.title(km), km.navSettings);
  });

  test('the drawer registry still holds these menus under these titles (guards the tree against drawer changes)', () {
    final groups = {
      for (final s in DrawerRegistry.sections)
        for (final i in s.items)
          if (i is DrawerGroup) i.id: i,
    };
    final expected = {
      'inventory-management': _en.posDrawerInventoryManagement,
      'receipts': _en.navReceipts,
      'reports': _en.navReports,
      'finance': _en.navFinance,
      'items': _en.navItems,
      'employees': _en.posDrawerEmployees,
      'customers': _en.navCustomers,
      'dining': _en.navDiningTickets,
      'shifts': _en.navShiftsCash,
    };
    for (final e in expected.entries) {
      expect(groups[e.key]?.label(_en), e.value, reason: e.key);
    }
  });

  test('every child title and "opens" label resolves to real text (English and Khmer)', () {
    final km = AppLocalizationsKm();
    for (final g in PermissionTree.groups) {
      for (final c in g.children) {
        expect(c.title(_en).trim(), isNotEmpty, reason: c.permission);
        expect(c.title(km).trim(), isNotEmpty, reason: c.permission);
        for (final o in c.opens) {
          expect(o(_en).trim(), isNotEmpty, reason: c.permission);
          expect(o(km).trim(), isNotEmpty, reason: c.permission);
        }
      }
    }
  });

  group('Reports (RBAC refactor step 8): 8 categories, each with its export nested', () {
    // category _VIEW, English title, nested export
    final List<(String, String, List<String>)> categories = [
      ('REPORTS_DAILY_VIEW', 'Daily Reports', ['REPORTS_DAILY_EXPORT']),
      ('REPORTS_SALES_VIEW', 'Sales Reports', ['REPORTS_SALES_EXPORT']),
      ('REPORTS_STAFF_VIEW', 'Staff Reports', []),
      ('REPORTS_TAXES_VIEW', 'Taxes', []),
      ('REPORTS_INVENTORY_VIEW', 'Inventory Reports', ['REPORTS_INVENTORY_EXPORT']),
      ('REPORTS_FINANCE_VIEW', 'Finance Reports', []),
      ('REPORTS_PROFIT_VIEW', 'Profit & Cost', ['REPORTS_PROFIT_EXPORT']),
      ('REPORTS_AUDIT_VIEW', 'Audit', []),
    ];
    final reports = PermissionTree.groups.firstWhere((g) => g.id == 'reports');

    test('the menu holds the 8 categories in order (each with its export nested), then the rows that are not report categories', () {
      expect(reports.title(_en), 'Reports');
      expect([for (final c in reports.children) c.permission],
          [...categories.map((e) => e.$1), 'OWNER_REPORT_VIEW']);
      for (final e in categories) {
        expect(PermissionTree.actionsOf(e.$1), e.$3, reason: e.$1);
        final node = reports.children.firstWhere((c) => c.permission == e.$1);
        expect(node.title(_en), e.$2, reason: e.$1);
        for (final a in node.actions) {
          expect(a.title(_en), 'Export', reason: a.permission);
        }
      }
    });

    test('8 views + 4 exports = the 12 permissions of V196, all placed once under Reports and never hidden', () {
      final all = <String>{for (final e in categories) ...[e.$1, ...e.$3]};
      expect(all.length, 12);
      for (final p in all) {
        expect(PermissionTree.placed.contains(p), isTrue, reason: p);
        expect(PermissionTree.isHidden(p), isFalse, reason: p);
        expect(PermissionTree.groupOf(p)!.id, 'reports', reason: p);
      }
    });

    test('every new string has a Khmer translation that differs from the English', () {
      final km = AppLocalizationsKm();
      for (final pair in [
        (km.navReportsHub, _en.navReportsHub),
        (km.permReportsDaily, _en.permReportsDaily),
        (km.permReportsSales, _en.permReportsSales),
        (km.permReportsStaff, _en.permReportsStaff),
        (km.permReportsTaxes, _en.permReportsTaxes),
        (km.permReportsInventory, _en.permReportsInventory),
        (km.permReportsFinance, _en.permReportsFinance),
        (km.permReportsProfit, _en.permReportsProfit),
        (km.permReportsAudit, _en.permReportsAudit),
        (km.permReportsExport, _en.permReportsExport),
      ]) {
        expect(pair.$1.trim(), isNotEmpty);
        expect(pair.$1, isNot(pair.$2));
      }
    });

    test('COST_VIEW and INV_SUMMARY_VIEW are no rows: they show under "Other permissions" and are never hidden; REPORTS_VIEW is purged (hidden)', () {
      expect(PermissionTree.legacyReports, {'COST_VIEW', 'INV_SUMMARY_VIEW'});
      expect(PermissionTree.isHidden('REPORTS_VIEW'), isTrue);
      for (final p in PermissionTree.legacyReports) {
        expect(PermissionTree.placed.contains(p), isFalse, reason: '$p must not be ticked by a menu checkbox');
        expect(PermissionTree.groupOf(p), isNull, reason: p);
        expect(PermissionTree.isHidden(p), isFalse, reason: '$p stays grantable under "Other permissions"');
      }
      // the owner's end of day keeps its own permission (the expense rows moved to Finance, step 9)
      expect(PermissionTree.groupOf('OWNER_REPORT_VIEW')!.id, 'reports');
    });

    test('the drawer: the Reports Hub opens with ANY category view; an export, COST_VIEW, INV_SUMMARY_VIEW or the purged REPORTS_VIEW alone does not', () {
      User holding(List<String> p) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);
      expect(DrawerPermissions.route['reports'], ReportsAccess.hub);
      for (final p in categories.map((e) => e.$1)) {
        expect(DrawerPermissions.canOpen(holding([p]), 'reports'), isTrue, reason: p);
      }
      for (final p in ['REPORTS_SALES_EXPORT', 'REPORTS_DAILY_EXPORT', 'REPORTS_INVENTORY_EXPORT', 'REPORTS_PROFIT_EXPORT', 'COST_VIEW', 'INV_SUMMARY_VIEW', 'REPORTS_VIEW']) {
        expect(DrawerPermissions.canOpen(holding([p]), 'reports'), isFalse, reason: p);
      }
    });

    test('the drawer entries follow their category; the cost reports need REPORTS_PROFIT_VIEW (REPORTS_VIEW with COST_VIEW no longer opens them)', () {
      User holding(List<String> p) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);
      bool open(List<String> p, String route) => DrawerPermissions.canOpen(holding(p), route);
      for (final r in ['report-sales-summary', 'report-sales-by-item', 'report-sales-by-category', 'report-sales-by-payment-type', 'report-receipts', 'report-sales-by-modifier']) {
        expect(open(['REPORTS_SALES_VIEW'], r), isTrue, reason: r);
        expect(open(['REPORTS_VIEW'], r), isFalse, reason: r);
        expect(open(['REPORTS_STAFF_VIEW'], r), isFalse, reason: r);
      }
      for (final r in ['report-sales-by-employee', 'report-discounts']) {
        expect(open(['REPORTS_STAFF_VIEW'], r), isTrue, reason: r);
        expect(open(['REPORTS_SALES_VIEW'], r), isFalse, reason: r);
      }
      expect(open(['REPORTS_TAXES_VIEW'], 'report-taxes'), isTrue);
      expect(open(['REPORTS_FINANCE_VIEW'], 'report-income'), isTrue);
      expect(open(['REPORTS_SALES_VIEW'], 'report-income'), isFalse);
      for (final r in ['report-profit-loss', 'report-cogs', 'report-purchase-cost']) {
        expect(open(['REPORTS_PROFIT_VIEW'], r), isTrue, reason: r);
        expect(open(['REPORTS_VIEW', 'COST_VIEW'], r), isFalse, reason: r);
        expect(open(['COST_VIEW'], r), isFalse, reason: '$r: COST_VIEW alone is refused by the server');
        expect(open(['REPORTS_VIEW'], r), isFalse, reason: r);
        expect(open(['REPORTS_FINANCE_VIEW', 'COST_VIEW'], r), isFalse, reason: r);
      }
      // the owner's end of day is untouched (expenses and other income moved to Finance, step 9)
      expect(DrawerPermissions.route['owner-eod'], ['OWNER_REPORT_VIEW']);
    });
  });

  group('Employees & Identity (RBAC refactor step 10): 3 screens, each with its actions nested', () {
    // screen _VIEW, English title, nested actions (the 15 UI-facing actions of V198)
    final List<(String, String, List<(String, String)>)> screens = [
      ('HR_EMPLOYEES_VIEW', 'Employees List', [
        ('HR_EMPLOYEES_SALARY_VIEW', 'See Salary'),
        ('HR_EMPLOYEES_CREATE', 'Add Employee'),
        ('HR_EMPLOYEES_EDIT', 'Edit Employee'),
        ('HR_EMPLOYEES_DELETE', 'Delete Employee'),
        ('HR_POSITIONS_MANAGE', 'Manage Positions'),
        ('HR_DEPARTMENTS_MANAGE', 'Manage Departments'),
      ]),
      ('USERS_VIEW', 'User Account', [
        ('USERS_CREATE', 'Add User'),
        ('USERS_STATUS_MANAGE', 'Enable / Disable User'),
        ('USERS_UNLOCK', 'Unlock Locked Accounts'),
        ('USERS_CREDENTIALS_MANAGE', 'Change User Username & Password'),
        ('AUDIT_LOGS_VIEW', 'View Activity Audit Log'),
        ('USERS_ROLE_ASSIGN', 'Assign Roles'),
        ('USERS_PERMISSIONS_MANAGE', 'Edit User Permissions'),
        ('USERS_STORES_MANAGE', 'Assign Stores'),
      ]),
      ('ROLES_VIEW', 'Role', [
        ('ROLES_PERMISSIONS_EDIT', 'Edit Role Permissions'),
        ('ROLES_CREATE', 'Create Roles'),
        ('ROLES_GRANT_ALL', 'Grant All Permissions'),
        ('ROLES_AUDIT_VIEW', 'Audit Log'),
        ('ROLES_CATALOG_VIEW', 'Permission'),
      ]),
    ];
    final employees = PermissionTree.groups.firstWhere((g) => g.id == 'employees');

    test('the menu is "Employees & Identity" and holds the 3 screens (payroll stays two plain rows between the employees and the users)', () {
      expect(employees.title(_en), 'Employees & Identity');
      expect([for (final c in employees.children) c.permission], ['HR_EMPLOYEES_VIEW', 'PAYROLL_VIEW', 'PAYROLL_MANAGE', 'USERS_VIEW', 'ROLES_VIEW']);
      for (final s in screens) {
        final node = employees.children.firstWhere((c) => c.permission == s.$1);
        expect(node.title(_en), s.$2, reason: s.$1);
        expect(PermissionTree.actionsOf(s.$1), [for (final a in s.$3) a.$1], reason: s.$1);
        expect([for (final a in node.actions) a.title(_en)], [for (final a in s.$3) a.$2], reason: s.$1);
      }
    });

    test('3 views + 19 actions = the 22 permissions (V198 + V204 ROLES_CREATE + V213 + V214 + V215 AUDIT_LOGS_VIEW), all placed once under the menu and never hidden', () {
      final all = <String>{for (final s in screens) ...[s.$1, ...s.$3.map((a) => a.$1)]};
      expect(all.length, 22);
      for (final p in all) {
        expect(PermissionTree.placed.contains(p), isTrue, reason: p);
        expect(PermissionTree.isHidden(p), isFalse, reason: p);
        expect(PermissionTree.groupOf(p)!.id, 'employees', reason: p);
      }
      for (final s in screens) {
        for (final a in s.$3) {
          expect(PermissionTree.screenOf(a.$1), s.$1, reason: '${a.$1} is nested under its screen');
        }
      }
    });

    test('EMPLOYEE_VIEW, EMPLOYEE_MANAGE, USERS_MANAGE and ROLE_MANAGE were purged: they are no rows and are never offered (hidden)', () {
      for (final p in ['EMPLOYEE_VIEW', 'EMPLOYEE_MANAGE', 'USERS_MANAGE', 'ROLE_MANAGE']) {
        expect(PermissionTree.placed.contains(p), isFalse, reason: '$p must not be ticked by a menu checkbox');
        expect(PermissionTree.groupOf(p), isNull, reason: p);
        expect(PermissionTree.isHidden(p), isTrue, reason: '$p does nothing any more');
      }
    });

    test('the drawer: each entry opens with its own view only (the purged legacy permissions open nothing); an action alone opens nothing', () {
      User holding(List<String> p) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);
      expect(DrawerPermissions.route['employeelist'], HrAccess.employeesView);
      expect(DrawerPermissions.route['useraccount'], UserAccess.usersView);
      expect(DrawerPermissions.route['accessRole'], UserAccess.rolesView);
      expect(DrawerPermissions.route['permission'], UserAccess.catalogView);
      bool open(List<String> p, String r) => DrawerPermissions.canOpen(holding(p), r);
      for (final e in {
        'employeelist': ['HR_EMPLOYEES_VIEW'],
        'useraccount': ['USERS_VIEW'],
        'accessRole': ['ROLES_VIEW'],
        'permission': ['ROLES_CATALOG_VIEW'],
      }.entries) {
        for (final p in e.value) {
          expect(open([p], e.key), isTrue, reason: '${e.key} with $p');
        }
        for (final purged in ['EMPLOYEE_VIEW', 'EMPLOYEE_MANAGE', 'USERS_MANAGE', 'ROLE_MANAGE']) {
          expect(open([purged], e.key), isFalse, reason: '${e.key} must not open with $purged');
        }
      }
      expect(open(['ROLES_VIEW'], 'permission'), isFalse, reason: 'the catalog is its own right');
      expect(open(['ROLES_CATALOG_VIEW'], 'accessRole'), isFalse);
      for (final action in screens.expand((s) => s.$3).map((a) => a.$1).where((p) => p != 'ROLES_CATALOG_VIEW')) {
        for (final r in ['employeelist', 'useraccount', 'accessRole', 'permission']) {
          expect(open([action], r), isFalse, reason: '$action must not open $r');
        }
      }
    });

    test('UserAccess: changing a role needs USERS_ROLE_ASSIGN (USERS_MANAGE with ROLE_MANAGE no longer does)', () {
      User holding(List<String> p) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);
      expect(UserAccess.canAssignRoles(holding(['USERS_ROLE_ASSIGN'])), isTrue);
      expect(UserAccess.canAssignRoles(holding(['USERS_MANAGE', 'ROLE_MANAGE'])), isFalse);
      expect(UserAccess.canAssignRoles(holding(['USERS_MANAGE'])), isFalse);
      expect(UserAccess.canAssignRoles(holding(['ROLE_MANAGE'])), isFalse);
      expect(UserAccess.canAssignRoles(holding(['ROLES_PERMISSIONS_EDIT', 'USERS_CREATE'])), isFalse);
      expect(UserAccess.canAssignStores(holding(['USERS_STORES_MANAGE'])), isTrue);
      expect(UserAccess.canAssignStores(holding(['USERS_MANAGE'])), isFalse);
      expect(UserAccess.canAssignStores(holding(['USERS_VIEW'])), isFalse);
      expect(HrAccess.canSeeSalary(holding(['HR_EMPLOYEES_VIEW'])), isFalse);
      expect(HrAccess.canSeeSalary(holding(['EMPLOYEE_VIEW'])), isFalse);
      expect(HrAccess.canManagePositions(holding(['SETTINGS_MANAGE'])), isFalse);
      expect(HrAccess.canManagePositions(holding(['USERS_MANAGE'])), isFalse);
      expect(HrAccess.canManagePositions(holding(['HR_POSITIONS_MANAGE'])), isTrue);
      expect(HrAccess.canManageDepartments(holding(['HR_POSITIONS_MANAGE'])), isFalse);
    });

    test('every new string has a Khmer translation that differs from the English', () {
      final km = AppLocalizationsKm();
      for (final pair in [
        (km.permGroupEmployeesIdentity, _en.permGroupEmployeesIdentity),
        (km.permHrEmployeesSalaryView, _en.permHrEmployeesSalaryView),
        (km.permHrEmployeesCreate, _en.permHrEmployeesCreate),
        (km.permHrEmployeesEdit, _en.permHrEmployeesEdit),
        (km.permHrEmployeesDelete, _en.permHrEmployeesDelete),
        (km.permHrPositionsManage, _en.permHrPositionsManage),
        (km.permHrDepartmentsManage, _en.permHrDepartmentsManage),
        (km.permUsersCreate, _en.permUsersCreate),
        (km.permUsersStatusManage, _en.permUsersStatusManage),
        (km.permUsersRoleAssign, _en.permUsersRoleAssign),
        (km.permUsersPermissionsManage, _en.permUsersPermissionsManage),
        (km.permUsersStoresManage, _en.permUsersStoresManage),
        (km.permRolesPermissionsEdit, _en.permRolesPermissionsEdit),
        (km.permRolesGrantAll, _en.permRolesGrantAll),
        (km.permRolesAuditView, _en.permRolesAuditView),
        (km.roleEditNeedsPermission, _en.roleEditNeedsPermission),
      ]) {
        expect(pair.$1.trim(), isNotEmpty);
        expect(pair.$1, isNot(pair.$2));
      }
    });
  });

  group('Finance (RBAC refactor step 9): 2 sections, each with its actions nested', () {
    // section _VIEW, English title, drawer route, nested actions (the 10 actions of V197)
    final List<(String, String, String, List<(String, String)>)> sections = [
      ('FINANCE_EXPENSES_VIEW', 'Expenses', 'expenses', [
        ('FINANCE_EXPENSES_CREATE', 'Add Expense'),
        ('FINANCE_EXPENSES_EDIT', 'Edit Expense'),
        ('FINANCE_EXPENSES_DELETE', 'Delete Expense'),
        ('FINANCE_EXPENSES_APPROVE', 'Approve Expense'),
        ('FINANCE_EXPENSES_CATEGORIES_MANAGE', 'Manage Categories'),
      ]),
      ('FINANCE_INCOME_VIEW', 'Other income', 'other-income', [
        ('FINANCE_INCOME_CREATE', 'Add Income'),
        ('FINANCE_INCOME_EDIT', 'Edit Income'),
        ('FINANCE_INCOME_DELETE', 'Delete Income'),
        ('FINANCE_INCOME_APPROVE', 'Approve Income'),
        ('FINANCE_INCOME_CATEGORIES_MANAGE', 'Manage Categories'),
      ]),
    ];
    final finance = PermissionTree.groups.firstWhere((g) => g.id == 'finance');

    test('the Finance menu sits right after Reports and holds the 2 sections in order, each with its 5 actions nested', () {
      final ids = [for (final g in PermissionTree.groups) g.id];
      expect(ids.indexOf('finance'), ids.indexOf('reports') + 1);
      expect(finance.title(_en), 'Finance');
      expect([for (final c in finance.children) c.permission], [for (final s in sections) s.$1]);
      for (final s in sections) {
        final node = finance.children.firstWhere((c) => c.permission == s.$1);
        expect(node.title(_en), s.$2, reason: s.$1);
        expect(PermissionTree.actionsOf(s.$1), [for (final a in s.$4) a.$1], reason: s.$1);
        expect([for (final a in node.actions) a.title(_en)], [for (final a in s.$4) a.$2], reason: s.$1);
      }
    });

    test('2 views + 10 actions = the 12 permissions of V197, all placed once under Finance and never hidden', () {
      final all = <String>{for (final s in sections) ...[s.$1, ...s.$4.map((a) => a.$1)]};
      expect(all.length, 12);
      for (final p in all) {
        expect(PermissionTree.placed.contains(p), isTrue, reason: p);
        expect(PermissionTree.isHidden(p), isFalse, reason: p);
        expect(PermissionTree.groupOf(p)!.id, 'finance', reason: p);
      }
      for (final s in sections) {
        for (final a in s.$4) {
          expect(PermissionTree.screenOf(a.$1), s.$1, reason: '${a.$1} is nested under its section');
        }
      }
    });

    test('EXPENSE_APPROVE is no row (it shows under "Other permissions" and is never hidden); the purged EXPENSE_VIEW / EXPENSE_MANAGE are hidden', () {
      expect(PermissionTree.legacyFinance, {'EXPENSE_APPROVE'});
      for (final purged in ['EXPENSE_VIEW', 'EXPENSE_MANAGE']) {
        expect(PermissionTree.isHidden(purged), isTrue, reason: purged);
      }
      for (final p in PermissionTree.legacyFinance) {
        expect(PermissionTree.placed.contains(p), isFalse, reason: '$p must not be ticked by a menu checkbox');
        expect(PermissionTree.groupOf(p), isNull, reason: p);
        expect(PermissionTree.isHidden(p), isFalse, reason: '$p stays grantable under "Other permissions"');
      }
    });

    test('the drawer routes follow the section views only (EXPENSE_VIEW, EXPENSE_MANAGE and REPORTS_VIEW open nothing)', () {
      expect(DrawerPermissions.route['expenses'], FinancialAccess.expensesView);
      expect(DrawerPermissions.route['other-income'], FinancialAccess.incomeView);
      expect(FinancialAccess.expensesView, ['FINANCE_EXPENSES_VIEW']);
      expect(FinancialAccess.incomeView, ['FINANCE_INCOME_VIEW']);
      User holding(List<String> p) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);
      for (final purged in ['EXPENSE_VIEW', 'EXPENSE_MANAGE', 'REPORTS_VIEW']) {
        expect(DrawerPermissions.canOpen(holding([purged]), 'expenses'), isFalse, reason: purged);
        expect(DrawerPermissions.canOpen(holding([purged]), 'other-income'), isFalse, reason: purged);
      }
      expect(DrawerPermissions.canOpen(holding(['FINANCE_EXPENSES_VIEW']), 'expenses'), isTrue);
      expect(DrawerPermissions.canOpen(holding(['FINANCE_EXPENSES_VIEW']), 'other-income'), isFalse);
      expect(DrawerPermissions.canOpen(holding(['FINANCE_INCOME_VIEW']), 'other-income'), isTrue);
      expect(DrawerPermissions.canOpen(holding(['FINANCE_INCOME_VIEW']), 'expenses'), isFalse);
      for (final action in sections.expand((s) => s.$4).map((a) => a.$1)) {
        expect(DrawerPermissions.canOpen(holding([action]), 'expenses'), isFalse, reason: action);
        expect(DrawerPermissions.canOpen(holding([action]), 'other-income'), isFalse, reason: action);
      }
    });

    test('every new string has a Khmer translation that differs from the English', () {
      final km = AppLocalizationsKm();
      for (final pair in [
        (km.navFinance, _en.navFinance),
        (km.permFinanceExpensesCreate, _en.permFinanceExpensesCreate),
        (km.permFinanceExpensesEdit, _en.permFinanceExpensesEdit),
        (km.permFinanceExpensesDelete, _en.permFinanceExpensesDelete),
        (km.permFinanceExpensesApprove, _en.permFinanceExpensesApprove),
        (km.permFinanceIncomeCreate, _en.permFinanceIncomeCreate),
        (km.permFinanceIncomeEdit, _en.permFinanceIncomeEdit),
        (km.permFinanceIncomeDelete, _en.permFinanceIncomeDelete),
        (km.permFinanceIncomeApprove, _en.permFinanceIncomeApprove),
        (km.permFinanceCategoriesManage, _en.permFinanceCategoriesManage),
      ]) {
        expect(pair.$1.trim(), isNotEmpty);
        expect(pair.$1, isNot(pair.$2));
      }
    });
  });

  group('Customers & Loyalty (RBAC refactor step 7): 4 screens, each with its actions nested', () {
    // screen _VIEW, English title, nested actions (the 14 UI-facing permissions of V195)
    final List<(String, String, List<(String, String)>)> screens = [
      ('CUSTOMERS_LIST_VIEW', 'Customer List', [
        ('CUSTOMERS_LIST_CREATE', 'Add Customer'),
        ('CUSTOMERS_LIST_EDIT', 'Edit Customer'),
        ('CUSTOMERS_LIST_DELETE', 'Delete Customer'),
      ]),
      ('CUSTOMERS_CREDIT_VIEW', 'Credit Accounts', [
        ('CUSTOMERS_CREDIT_LIMIT_MANAGE', 'Credit Limit'),
        ('CUSTOMERS_CREDIT_HOLD_MANAGE', 'Credit Hold'),
        ('CUSTOMERS_CREDIT_COLLECT', 'Collect Payment'),
        ('CUSTOMERS_CREDIT_OPENING_BALANCE', 'Opening Balance'),
        ('CUSTOMERS_CREDIT_ADJUST', 'Credit/Debit Notes'),
      ]),
      ('CUSTOMERS_LOYALTY_VIEW', 'Loyalty Points', [('CUSTOMERS_LOYALTY_ADJUST_POINTS', 'Adjust Points')]),
      ('CUSTOMERS_REWARDS_VIEW', 'Rewards', [('CUSTOMERS_REWARDS_MANAGE', 'Manage Rewards')]),
    ];
    final customers = PermissionTree.groups.firstWhere((g) => g.id == 'customers');

    test('the menu is called Customers & Loyalty and holds the 4 screens in order, each with its actions nested', () {
      expect(customers.title(_en), 'Customers & Loyalty');
      expect([for (final c in customers.children) c.permission], screens.map((e) => e.$1).toList());
      for (final e in screens) {
        expect(PermissionTree.actionsOf(e.$1), e.$3.map((a) => a.$1).toList(), reason: e.$1);
      }
    });

    test('4 views + 10 actions = the 14 UI-facing permissions of V195, all placed once and never hidden', () {
      final all = <String>{for (final e in screens) ...[e.$1, ...e.$3.map((a) => a.$1)]};
      expect(all.length, 14);
      expect(screens.fold<int>(0, (n, e) => n + 1 + e.$3.length), 14);
      for (final p in all) {
        expect(PermissionTree.placed.contains(p), isTrue, reason: p);
        expect(PermissionTree.isHidden(p), isFalse, reason: p);
        expect(PermissionTree.groupOf(p)!.id, 'customers', reason: p);
      }
    });

    test('the English names are the ones the owner reads', () {
      for (final e in screens) {
        final node = customers.children.firstWhere((c) => c.permission == e.$1);
        expect(node.title(_en), e.$2, reason: e.$1);
        expect([for (final a in node.actions) a.title(_en)], e.$3.map((a) => a.$2).toList(), reason: e.$1);
      }
    });

    test('every new string has a Khmer translation that differs from the English', () {
      final km = AppLocalizationsKm();
      for (final e in screens) {
        final node = customers.children.firstWhere((c) => c.permission == e.$1);
        for (final a in node.actions) {
          expect(a.title(km), isNotEmpty, reason: a.permission);
        }
      }
      for (final pair in [
        (km.permGroupCustomersLoyalty, _en.permGroupCustomersLoyalty),
        (km.permCustomersCreditAccounts, _en.permCustomersCreditAccounts),
        (km.permCustomersLoyaltyPoints, _en.permCustomersLoyaltyPoints),
        (km.permCustomersListEdit, _en.permCustomersListEdit),
        (km.permCustomersListDelete, _en.permCustomersListDelete),
        (km.permCustomersCreditLimit, _en.permCustomersCreditLimit),
        (km.permCustomersCreditHold, _en.permCustomersCreditHold),
        (km.permCustomersCreditCollect, _en.permCustomersCreditCollect),
        (km.permCustomersCreditOpeningBalance, _en.permCustomersCreditOpeningBalance),
        (km.permCustomersCreditAdjust, _en.permCustomersCreditAdjust),
        (km.permCustomersLoyaltyAdjustPoints, _en.permCustomersLoyaltyAdjustPoints),
        (km.permCustomersRewardsManage, _en.permCustomersRewardsManage),
        (km.customerManagementCreditHoldLabel, _en.customerManagementCreditHoldLabel),
        (km.customerManagementCreditHoldHint, _en.customerManagementCreditHoldHint),
      ]) {
        expect(pair.$1.trim(), isNotEmpty);
        expect(pair.$1, isNot(pair.$2));
      }
    });

    test('the four old customer permissions were purged: they are no rows and are never offered (hidden)', () {
      for (final p in ['CUSTOMER_VIEW', 'CUSTOMER_MANAGE', 'CUSTOMER_CREDIT_MANAGE', 'LOYALTY_MANAGE']) {
        expect(PermissionTree.placed.contains(p), isFalse, reason: '$p must not be ticked by a menu checkbox');
        expect(PermissionTree.groupOf(p), isNull, reason: p);
        expect(PermissionTree.isHidden(p), isTrue, reason: '$p does nothing any more');
      }
    });

    test('the drawer: Customers opens with its view, Add Customer with the create action; the old CUSTOMER_* permissions open nothing', () {
      User holding(List<String> p) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);
      expect(DrawerPermissions.route['customers'], ['CUSTOMERS_LIST_VIEW']);
      expect(DrawerPermissions.route['add-customer'], ['CUSTOMERS_LIST_CREATE']);
      expect(DrawerPermissions.canOpen(holding(['CUSTOMERS_LIST_VIEW']), 'customers'), isTrue);
      expect(DrawerPermissions.canOpen(holding(['CUSTOMERS_LIST_CREATE']), 'add-customer'), isTrue);
      for (final p in ['CUSTOMER_VIEW', 'CUSTOMER_MANAGE']) {
        expect(DrawerPermissions.canOpen(holding([p]), 'customers'), isFalse, reason: p);
        expect(DrawerPermissions.canOpen(holding([p]), 'add-customer'), isFalse, reason: p);
      }
      // another screen's view, or an action of the list alone, does not open the list
      for (final p in ['CUSTOMERS_CREDIT_VIEW', 'CUSTOMERS_LOYALTY_VIEW', 'CUSTOMERS_REWARDS_VIEW', 'CUSTOMERS_LIST_EDIT', 'CUSTOMER_CREDIT_MANAGE', 'LOYALTY_MANAGE']) {
        expect(DrawerPermissions.canOpen(holding([p]), 'customers'), isFalse, reason: p);
      }
      for (final p in ['CUSTOMERS_LIST_VIEW', 'CUSTOMERS_LIST_EDIT']) {
        expect(DrawerPermissions.canOpen(holding([p]), 'add-customer'), isFalse, reason: p);
      }
    });

    test('the Rewards card of Settings and the rewards screen: the rewards view only', () {
      expect(CustomersAccess.rewards, ['CUSTOMERS_REWARDS_VIEW']);
      expect(CustomersAccess.manageRewards, ['CUSTOMERS_REWARDS_MANAGE']);
      expect(CustomersAccess.collect, ['CUSTOMERS_CREDIT_COLLECT']);
    });
  });

  group('Settings (RBAC refactor step 6): 8 categories, each with its actions nested', () {
    // category _VIEW, hub category it opens, English title, nested actions (the 20 UI-facing permissions of V194)
    final List<(String, String Function(AppLocalizations), List<(String, String)>)> screens = [
      ('SETTINGS_GENERAL_VIEW', (l) => l.settingsCatGeneralTitle, [('SETTINGS_GENERAL_MANAGE', 'Change General Settings')]),
      ('SETTINGS_COMPANY_VIEW', (l) => l.settingsCompanyProfile, [('SETTINGS_COMPANY_MANAGE', 'Edit Company Profile')]),
      ('SETTINGS_TAX_VIEW', (l) => l.settingsTax, [('SETTINGS_TAX_MANAGE', 'Change Tax Settings')]),
      ('SETTINGS_PAYMENT_METHODS_VIEW', (l) => l.settingsPaymentMethods, [('SETTINGS_PAYMENT_METHODS_MANAGE', 'Manage Payment Methods')]),
      ('SETTINGS_CURRENCIES_VIEW', (l) => l.settingsCurrencies, [
        ('SETTINGS_CURRENCIES_MANAGE', 'Manage Currencies'),
        ('SETTINGS_CURRENCIES_RATE_MANAGE', 'Change Exchange Rates'),
      ]),
      ('SETTINGS_PRINTERS_VIEW', (l) => l.settingsPrinters, [('SETTINGS_PRINTERS_MANAGE', 'Change Printer Settings')]),
      ('SETTINGS_POS_VIEW', (l) => l.settingsPosSettings, [
        ('SETTINGS_POS_MANAGE', 'Change POS Settings'),
        ('SETTINGS_POS_SECURITY_MANAGE', 'PIN, Discount Reason & Presets'),
      ]),
      ('SETTINGS_STORE_VIEW', (l) => l.permSettingsStoreValues, [
        ('SETTINGS_STORE_MANAGE', 'Edit Store Values'),
        ('SETTINGS_COMPANY_DEFAULTS_MANAGE', 'Edit Company Defaults'),
        ('SETTINGS_LIMITS_MANAGE', 'Change Approval Limits'),
      ]),
    ];
    final settings = PermissionTree.groups.firstWhere((g) => g.id == 'settings');

    test('the menu holds the 8 category views in the hub\'s order, then the older store-admin permission', () {
      expect([for (final c in settings.children) c.permission], [...screens.map((e) => e.$1), 'STORE_MANAGE']);
      for (final e in screens) {
        expect(PermissionTree.actionsOf(e.$1), e.$3.map((a) => a.$1).toList(), reason: e.$1);
      }
    });

    test('8 views + 12 actions = the 20 UI-facing permissions of V194', () {
      final all = <String>{for (final e in screens) ...[e.$1, ...e.$3.map((a) => a.$1)]};
      expect(all.length, 20);
      expect(screens.fold<int>(0, (n, e) => n + 1 + e.$3.length), 20);
      for (final p in all) {
        expect(PermissionTree.placed.contains(p), isTrue, reason: p);
        expect(PermissionTree.isHidden(p), isFalse, reason: p);
        expect(PermissionTree.groupOf(p)!.id, 'settings', reason: p);
      }
    });

    test('the English names are the ones the owner reads', () {
      for (final e in screens) {
        final node = settings.children.firstWhere((c) => c.permission == e.$1);
        expect(node.title(_en), e.$2(_en), reason: e.$1);
        expect([for (final a in node.actions) a.title(_en)], e.$3.map((a) => a.$2).toList(), reason: e.$1);
      }
      expect(settings.children.firstWhere((c) => c.permission == 'SETTINGS_STORE_VIEW').title(_en), 'Store Values & Limits');
    });

    test('every Settings string has a Khmer translation that differs from the English', () {
      final km = AppLocalizationsKm();
      for (final e in screens) {
        final node = settings.children.firstWhere((c) => c.permission == e.$1);
        for (final a in node.actions) {
          expect(a.title(km), isNotEmpty, reason: a.permission);
          expect(a.title(km), isNot(a.title(_en)), reason: a.permission);
        }
      }
      expect(km.permSettingsStoreValues, isNot(_en.permSettingsStoreValues));
      expect(km.settingsNoPermissionToChange, isNot(_en.settingsNoPermissionToChange));
    });

    test('SETTINGS_MAINTENANCE_RUN is not a row: it stays under "Other permissions" and is never hidden; the purged SETTINGS_MANAGE is hidden', () {
      expect(PermissionTree.legacySettings, {'SETTINGS_MAINTENANCE_RUN'});
      expect(PermissionTree.isHidden('SETTINGS_MANAGE'), isTrue, reason: 'purged');
      for (final p in PermissionTree.legacySettings) {
        expect(PermissionTree.placed.contains(p), isFalse, reason: '$p must not be ticked by a menu checkbox');
        expect(PermissionTree.groupOf(p), isNull, reason: p);
        expect(PermissionTree.isHidden(p), isFalse, reason: '$p stays grantable under "Other permissions"');
      }
    });

    test('the drawer: the Settings menu opens with ANY category view, and the store values entry with the store permissions', () {
      User holding(List<String> p) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);
      expect(DrawerPermissions.route['settings'], SettingsAccess.views);
      expect(DrawerPermissions.route['store-settings'], ['SETTINGS_STORE_VIEW', 'SETTINGS_STORE_MANAGE']);
      for (final view in SettingsAccess.views) {
        expect(DrawerPermissions.canOpen(holding([view]), 'settings'), isTrue, reason: view);
      }
      expect(DrawerPermissions.canOpen(holding(['SETTINGS_MANAGE']), 'settings'), isFalse, reason: 'purged');
      expect(DrawerPermissions.canOpen(holding(['PERM_SETTINGS_TAX_VIEW']), 'settings'), isTrue);
      // an action alone, the maintenance permission, or an unrelated one opens nothing
      for (final p in ['SETTINGS_TAX_MANAGE', 'SETTINGS_LIMITS_MANAGE', 'SETTINGS_MAINTENANCE_RUN', 'LOYALTY_MANAGE', 'STORE_MANAGE']) {
        expect(DrawerPermissions.canOpen(holding([p]), 'settings'), isFalse, reason: p);
      }
      expect(DrawerPermissions.canOpen(holding(['SETTINGS_STORE_VIEW']), 'store-settings'), isTrue);
      expect(DrawerPermissions.canOpen(holding(['SETTINGS_TAX_VIEW']), 'store-settings'), isFalse);
    });

    test('SettingsAccess: the granular permission only (SETTINGS_MANAGE is purged), never a neighbour or a view for an action', () {
      User holding(List<String> p) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: p);
      expect(SettingsAccess.canChangePosSecurity(holding(['SETTINGS_POS_SECURITY_MANAGE'])), isTrue);
      expect(SettingsAccess.canChangePosSecurity(holding(['SETTINGS_MANAGE'])), isFalse);
      expect(SettingsAccess.canChangePosSecurity(holding(['SETTINGS_POS_MANAGE'])), isFalse);
      expect(SettingsAccess.canChangePosSecurity(holding(['SETTINGS_POS_VIEW'])), isFalse);
      expect(SettingsAccess.canChangeLoyalty(holding(['CUSTOMERS_REWARDS_MANAGE'])), isTrue);
      expect(SettingsAccess.canChangeLoyalty(holding(['LOYALTY_MANAGE'])), isFalse);
      expect(SettingsAccess.canChangeLoyalty(holding(['SETTINGS_POS_MANAGE'])), isFalse);
      expect(SettingsAccess.canChangeLimits(holding(['SETTINGS_LIMITS_MANAGE'])), isTrue);
      expect(SettingsAccess.canChangeLimits(holding(['SETTINGS_STORE_MANAGE'])), isFalse);
      expect(SettingsAccess.canChangeExchangeRate(holding(['SETTINGS_CURRENCIES_RATE_MANAGE'])), isTrue);
      expect(SettingsAccess.canChangeExchangeRate(holding(['SETTINGS_CURRENCIES_MANAGE'])), isFalse);
      expect(SettingsAccess.canChangeExchangeRate(holding(['SETTINGS_MANAGE'])), isFalse);
      // maintenance is not a view
      expect(SettingsAccess.canOpenMenu(holding(['SETTINGS_MAINTENANCE_RUN'])), isFalse);
      // a category is offered with its view or its manage
      expect(SettingsAccess.canViewTax(holding(['SETTINGS_TAX_VIEW'])), isTrue);
      expect(SettingsAccess.canViewTax(holding(['SETTINGS_TAX_MANAGE'])), isTrue);
      expect(SettingsAccess.canViewTax(holding(['SETTINGS_MANAGE'])), isFalse);
      expect(SettingsAccess.canViewTax(holding(['SETTINGS_PRINTERS_VIEW'])), isFalse);
    });

    test('top management is a permission AND the all-stores flag: no role name is consulted', () {
      User holding(List<String> p, [List<String> roles = const ['X']]) => User(id: 1, email: 'u@k', fullName: 'U', roles: roles, permissions: p);
      bool king(User u, bool all) => SettingsAccess.isTopManagement(u, allStoresAccess: all);
      expect(king(holding(['SETTINGS_COMPANY_DEFAULTS_MANAGE']), true), isTrue);
      expect(king(holding(['SETTINGS_MANAGE']), true), isFalse, reason: 'SETTINGS_MANAGE is purged');
      expect(king(holding(['SETTINGS_TAX_MANAGE']), true), isTrue, reason: 'the endpoint\'s own permission, as the server accepts it');
      expect(king(holding(['SETTINGS_TAX_MANAGE']), false), isFalse, reason: 'every store is required');
      expect(king(holding(['SETTINGS_TAX_VIEW', 'SETTINGS_POS_MANAGE', 'SETTINGS_LIMITS_MANAGE']), true), isFalse, reason: 'no permission that writes company data');
      expect(king(holding(const [], ['OWNER']), true), isFalse, reason: 'a role name grants nothing');
      expect(king(holding(const [], ['SYSTEM_ADMIN']), true), isFalse);
      expect(SettingsAccess.isTopManagement(null, allStoresAccess: true), isFalse);
    });
  });

  test('the recommendation line names its audiences', () {
    expect(PermissionTree.recommendation(_en, const [PermissionAudience.cashiers]), 'Recommended for Cashiers');
    expect(PermissionTree.recommendation(_en, const [PermissionAudience.managers, PermissionAudience.accountants]), 'Recommended for Managers, Accountants');
  });
}
