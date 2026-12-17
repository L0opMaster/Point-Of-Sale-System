import '../models/auth_models.dart';
import 'permissions.dart';

/// May this user press a sensitive Inventory button? (level 3 of the Inventory permissions)
///
/// Each action has its own permission (`INV_<SCREEN>_<ACTION>`), and only that one opens it - exactly like the server's guards. The server
/// decides every request; this only decides what is offered.
class InventoryAccess {
  const InventoryAccess._();

  static const String purchasesCreate = 'INV_PURCHASES_CREATE';
  static const String purchasesApprove = 'INV_PURCHASES_APPROVE';
  static const String purchasesCancel = 'INV_PURCHASES_CANCEL';
  static const String purchasesReceive = 'INV_PURCHASES_RECEIVE';
  static const String purchasesReturn = 'INV_PURCHASES_RETURN';
  static const String transfersCreate = 'INV_TRANSFERS_CREATE';
  static const String transfersComplete = 'INV_TRANSFERS_COMPLETE';
  static const String transfersCancel = 'INV_TRANSFERS_CANCEL';
  static const String adjustmentsCreate = 'INV_ADJUSTMENTS_CREATE';
  static const String adjustmentsStockIn = 'INV_ADJUSTMENTS_STOCK_IN';
  static const String adjustmentsConvert = 'INV_ADJUSTMENTS_CONVERT';
  static const String countsStart = 'INV_COUNTS_START';
  static const String countsEnter = 'INV_COUNTS_ENTER';
  static const String countsPost = 'INV_COUNTS_POST';
  static const String productionRecipeManage = 'INV_PRODUCTION_RECIPE_MANAGE';
  static const String productionCreate = 'INV_PRODUCTION_CREATE';
  static const String productionStart = 'INV_PRODUCTION_START';
  static const String productionComplete = 'INV_PRODUCTION_COMPLETE';
  static const String productionCancel = 'INV_PRODUCTION_CANCEL';
  static const String suppliersManage = 'INV_SUPPLIERS_MANAGE';
  static const String suppliersDelete = 'INV_SUPPLIERS_DELETE';
  static const String dailyPurchaseManage = 'INV_DAILY_PURCHASE_MANAGE';
  static const String dailyPurchaseDelete = 'INV_DAILY_PURCHASE_DELETE';

  /// True when [user] holds [action].
  static bool can(final User? user, final String action) => Permissions.hasAny(user, <String>[action]);
}
