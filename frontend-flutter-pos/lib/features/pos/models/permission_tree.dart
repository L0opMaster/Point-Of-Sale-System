import 'package:flutter/material.dart';

import '../../../core/utils/permissions.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Who a group of permissions is usually for - the "Recommended for ..." line under a group.
enum PermissionAudience { cashiers, managers, accountants, owners }

typedef Label = String Function(AppLocalizations l10n);

/// One permission as a row of the tree: named after the drawer entry it mainly opens, with the other entries it also opens listed.
class PermissionNode {
  const PermissionNode(this.permission, this.title, {this.opens = const <Label>[], this.actions = const <PermissionNode>[]});

  /// The permission, without any `PERM_` prefix.
  final String permission;
  final Label title;

  /// Other drawer entries / screens this same permission opens (shown as "Opens: ...").
  final List<Label> opens;

  /// Level 3: the sensitive actions of this screen, shown indented under it. Ticking one also ticks this screen (an action is useless
  /// without the screen it lives on); clearing the screen clears them.
  final List<PermissionNode> actions;
}

/// A group of the tree: one drawer menu (or top-level entry), in the drawer's own order and with the drawer's own title.
class PermissionGroupNode {
  const PermissionGroupNode(this.id, this.icon, this.title, this.audience, this.children);

  final String id;
  final IconData icon;
  final Label title;
  final List<PermissionAudience> audience;
  final List<PermissionNode> children;
}

/// The permissions laid out exactly like the app's navigation: the drawer menus in the drawer's order, then Settings. A permission
/// appears ONCE, under the menu it mainly serves; the other screens it opens are listed on its row. Titles are the drawer's and the
/// Settings categories' own strings. Settings is three levels like Inventory: each category's `_VIEW`, with its sensitive actions nested.
class PermissionTree {
  const PermissionTree._();

  /// Legacy permission rows nothing checks any more (no endpoint or screen uses them): never offered.
  static const Set<String> hidden = <String>{
    'ADMIN', 'OWNER', 'REPORT_VIEW',
    // the step-1 inventory names (V188): superseded by the _VIEW / action permissions (V189 copied their grants), no guard lists them
    'INV_STOCK_LEVELS', 'INV_PURCHASES', 'INV_TRANSFERS', 'INV_ADJUSTMENTS', 'INV_COUNTS', 'INV_PRODUCTION', 'INV_SUPPLIERS',
    'INV_HISTORY', 'INV_VALUATION', 'INV_DAILY_PURCHASE', 'INV_SUMMARY',
    // the broad permissions the RBAC purge removed from every guard (the granular ones replaced them): granting one does nothing any more
    'POS_SALE', 'PAYMENT_PROCESS', 'INVENTORY_MANAGE', 'PURCHASE_MANAGE', 'RESERVATION_MANAGE', 'TABLE_MANAGE', 'DINING_SESSION_MANAGE',
    'KITCHEN_OPERATE', 'SHIFT_MANAGE', 'SETTINGS_MANAGE', 'CUSTOMER_VIEW', 'CUSTOMER_MANAGE', 'CUSTOMER_CREDIT_MANAGE', 'LOYALTY_MANAGE',
    'REPORTS_VIEW', 'EXPENSE_VIEW', 'EXPENSE_MANAGE', 'EMPLOYEE_VIEW', 'EMPLOYEE_MANAGE', 'USERS_MANAGE', 'ROLE_MANAGE',
    // retired by the backend (V205 backfilled their granular parity, V206 deleted the rows): an older backend may still list them
    'PRODUCT_MANAGE', 'SUPPLIER_MANAGE', 'MODIFIER_MANAGE', 'TRANSFER_MANAGE', 'DISCOUNT_MANAGE', 'CATEGORY_MANAGE', 'INVENTORY_ADJUST',
  };

  // `CATALOG_ITEMS_SEED` (loads sample data and can reset the catalog) is deliberately not a row of the Items menu: it is never ticked by a
  // menu checkbox and shows under "Other permissions" with its own warning text.

  /// The till action names the approval flow still uses (void, refund, discount, price override) and the order-audit name. They are no longer a
  /// row of the POS & Sales menu: they are listed under "Other permissions".
  static const Set<String> legacyPos = <String>{
    'VOID_SALE',
    'POS_REFUND',
    'DISCOUNT_APPLY',
    'DISCOUNT_OVER_LIMIT',
    'PRICE_OVERRIDE',
    'ORDER_AUDIT_VIEW',
  };

  /// The older dining permissions some guards still list next to the `DINING_*` ones. They are no longer a row of the Dining & Tickets menu: they
  /// are listed under "Other permissions".
  static const Set<String> legacyDining = <String>{
    'RESERVATION_VIEW',
    'DINING_SESSION_VIEW',
    'HELD_TICKET_RELEASE',
  };

  /// The per-event shift names the server still accepts next to the `SHIFTS_*` ones. They are no longer a row of the Shifts & Cash menu: they are
  /// listed under "Other permissions".
  static const Set<String> legacyShifts = <String>{
    'SHIFT_OPEN',
    'SHIFT_CLOSE',
    'CASH_EVENT',
  };

  /// The Settings permission that is not a row of the Settings menu: no menu or screen checkbox ticks it, so it is listed under "Other
  /// permissions". `SETTINGS_MAINTENANCE_RUN` (the settings maintenance jobs: migrate legacy holds, generate recurring invoices now) is
  /// OWNER-only by default and has no screen here.
  static const Set<String> legacySettings = <String>{
    'SETTINGS_MAINTENANCE_RUN',
  };

  /// The report permissions that are not rows of a menu: `COST_VIEW` (it lets a user see item cost, and with `REPORTS_INVENTORY_VIEW` opens the
  /// stock valuation) and `INV_SUMMARY_VIEW` (the inventory summary and the stock-movement reports). They are listed under "Other permissions".
  static const Set<String> legacyReports = <String>{
    'COST_VIEW',
    'INV_SUMMARY_VIEW',
  };

  /// `EXPENSE_APPROVE`, the expense approval action's own name. It is not a row of a menu: it is listed under "Other permissions".
  static const Set<String> legacyFinance = <String>{
    'EXPENSE_APPROVE',
  };

  static final List<PermissionGroupNode> groups = <PermissionGroupNode>[
    // POS & Sales: the till, Receipts and Order Audit (RBAC refactor step 3). Three levels as for Inventory: this menu -> a screen's _VIEW, in the
    // drawer's order -> that screen's sensitive actions, nested. The rows after the three screens are the till permissions that were not split.
    PermissionGroupNode('pos', Icons.dashboard_rounded, (l) => l.permGroupPosSales, const [PermissionAudience.cashiers, PermissionAudience.managers], [
      PermissionNode('POS_REGISTER_VIEW', (l) => l.posDrawerRegister, opens: [(l) => l.posDrawerHeldTickets], actions: [
        PermissionNode('POS_REGISTER_SELL', (l) => l.permPosRegisterSell),
        PermissionNode('POS_REGISTER_PAY', (l) => l.permPosRegisterPay),
        PermissionNode('POS_REGISTER_PAY_LATER', (l) => l.permPosRegisterPayLater),
        PermissionNode('POS_REGISTER_DISCOUNT', (l) => l.permPosRegisterDiscount),
        PermissionNode('POS_REGISTER_DISCOUNT_OVER_LIMIT', (l) => l.permPosRegisterDiscountOverLimit),
        PermissionNode('POS_REGISTER_PRICE_OVERRIDE', (l) => l.permPosRegisterPriceOverride),
      ]),
      PermissionNode('POS_RECEIPTS_VIEW', (l) => l.navReceipts, actions: [
        PermissionNode('POS_RECEIPTS_VIEW_ALL', (l) => l.permPosReceiptsViewAll),
        PermissionNode('POS_RECEIPTS_REPRINT_ANY', (l) => l.permPosReceiptsReprintAny),
        PermissionNode('POS_RECEIPTS_REFUND', (l) => l.permPosReceiptsRefund),
        PermissionNode('POS_RECEIPTS_REFUND_APPROVE', (l) => l.permPosReceiptsRefundApprove),
        PermissionNode('POS_RECEIPTS_VOID', (l) => l.permPosReceiptsVoid),
        PermissionNode('POS_RECEIPTS_RESTORE', (l) => l.permPosReceiptsRestore),
      ]),
      PermissionNode('POS_ORDER_AUDIT_VIEW', (l) => l.posDrawerOrderAuditLog),
    ]),
    // Dining & Tickets (RBAC refactor step 4): Tables, Reservations, Held Tickets and Kitchen, three levels as for Inventory: this menu -> a screen's
    // _VIEW -> that screen's sensitive actions, nested. (Held Tickets is also an entry of the Dining & Tickets drawer menu.)
    PermissionGroupNode('dining', Icons.table_restaurant_rounded, (l) => l.navDiningTickets, const [PermissionAudience.cashiers, PermissionAudience.managers], [
      PermissionNode('DINING_TABLES_VIEW', (l) => l.navTables, actions: [
        PermissionNode('DINING_TABLES_EDIT', (l) => l.permDiningTablesEdit),
        PermissionNode('DINING_TABLES_DELETE', (l) => l.permDiningTablesDelete),
        PermissionNode('DINING_TABLES_QR', (l) => l.permDiningTablesQr),
        PermissionNode('DINING_TABLES_QR_REGENERATE', (l) => l.permDiningTablesQrRegenerate),
        PermissionNode('DINING_TABLES_ASSIGN_STORE', (l) => l.permDiningTablesAssignStore),
      ]),
      PermissionNode('DINING_RESERVATIONS_VIEW', (l) => l.navReservations, actions: [
        PermissionNode('DINING_RESERVATIONS_CREATE', (l) => l.permDiningReservationsCreate),
        PermissionNode('DINING_RESERVATIONS_ARRIVE', (l) => l.permDiningReservationsArrive),
        PermissionNode('DINING_RESERVATIONS_CANCEL', (l) => l.permDiningReservationsCancel),
      ]),
      PermissionNode('DINING_TICKETS_VIEW', (l) => l.posDrawerHeldTickets, actions: [
        PermissionNode('DINING_TICKETS_RELEASE', (l) => l.permDiningTicketsRelease),
        PermissionNode('DINING_TICKETS_VOID', (l) => l.permDiningTicketsVoid),
        PermissionNode('DINING_TICKETS_MOVE', (l) => l.permDiningTicketsMove),
        PermissionNode('DINING_TICKETS_SPLIT_MERGE', (l) => l.permDiningTicketsSplitMerge),
        PermissionNode('DINING_TICKETS_CLOSE_SESSION', (l) => l.permDiningTicketsCloseSession),
      ]),
      // no kitchen screen in the POS app (the Kitchen Display and the Waiter app are separate apps): the permissions still exist, so they can be granted here
      PermissionNode('DINING_KITCHEN_VIEW', (l) => l.permDiningKitchen, actions: [
        PermissionNode('DINING_KITCHEN_SEND', (l) => l.permDiningKitchenSend),
        PermissionNode('DINING_KITCHEN_OPERATE', (l) => l.permDiningKitchenOperate),
        PermissionNode('DINING_KITCHEN_CANCEL', (l) => l.permDiningKitchenCancel),
        PermissionNode('DINING_KITCHEN_DELIVER', (l) => l.permDiningKitchenDeliver),
      ]),
    ]),
    PermissionGroupNode('inventory', Icons.inventory_2_rounded, (l) => l.posDrawerInventoryManagement, const [PermissionAudience.managers], [
      // Three levels (RBAC refactor step 2): this menu -> a screen's _VIEW, in the drawer's order -> that screen's sensitive actions, nested.
      PermissionNode('INV_STOCK_LEVELS_VIEW', (l) => l.posDrawerStockLookup),
      PermissionNode('INV_PURCHASES_VIEW', (l) => l.posDrawerPurchaseOrders, actions: [
        PermissionNode('INV_PURCHASES_CREATE', (l) => l.permInvPurchasesCreate),
        PermissionNode('INV_PURCHASES_APPROVE', (l) => l.permInvPurchasesApprove),
        PermissionNode('INV_PURCHASES_CANCEL', (l) => l.permInvPurchasesCancel),
        PermissionNode('INV_PURCHASES_RECEIVE', (l) => l.permInvPurchasesReceive),
        PermissionNode('INV_PURCHASES_RETURN', (l) => l.permInvPurchasesReturn),
      ]),
      PermissionNode('INV_TRANSFERS_VIEW', (l) => l.posDrawerTransferOrders, actions: [
        PermissionNode('INV_TRANSFERS_CREATE', (l) => l.permInvTransfersCreate),
        PermissionNode('INV_TRANSFERS_COMPLETE', (l) => l.permInvTransfersComplete),
        PermissionNode('INV_TRANSFERS_CANCEL', (l) => l.permInvTransfersCancel),
      ]),
      PermissionNode('INV_ADJUSTMENTS_VIEW', (l) => l.posDrawerStockAdjustments, actions: [
        PermissionNode('INV_ADJUSTMENTS_CREATE', (l) => l.permInvAdjustmentsCreate),
        PermissionNode('INV_ADJUSTMENTS_STOCK_IN', (l) => l.permInvAdjustmentsStockIn),
        PermissionNode('INV_ADJUSTMENTS_CONVERT', (l) => l.permInvAdjustmentsConvert),
      ]),
      PermissionNode('INV_COUNTS_VIEW', (l) => l.posDrawerInventoryCounts, actions: [
        PermissionNode('INV_COUNTS_START', (l) => l.permInvCountsStart),
        PermissionNode('INV_COUNTS_ENTER', (l) => l.permInvCountsEnter),
        PermissionNode('INV_COUNTS_POST', (l) => l.permInvCountsPost),
      ]),
      PermissionNode('INV_PRODUCTION_VIEW', (l) => l.posDrawerProductions, actions: [
        PermissionNode('INV_PRODUCTION_RECIPE_MANAGE', (l) => l.permInvProductionRecipeManage),
        PermissionNode('INV_PRODUCTION_CREATE', (l) => l.permInvProductionCreate),
        PermissionNode('INV_PRODUCTION_START', (l) => l.permInvProductionStart),
        PermissionNode('INV_PRODUCTION_COMPLETE', (l) => l.permInvProductionComplete),
        PermissionNode('INV_PRODUCTION_CANCEL', (l) => l.permInvProductionCancel),
      ]),
      PermissionNode('INV_SUPPLIERS_VIEW', (l) => l.posDrawerSuppliers, actions: [
        PermissionNode('INV_SUPPLIERS_MANAGE', (l) => l.permInvSuppliersManage),
        PermissionNode('INV_SUPPLIERS_DELETE', (l) => l.permInvSuppliersDelete),
      ]),
      PermissionNode('INV_HISTORY_VIEW', (l) => l.posDrawerInventoryHistory),
      PermissionNode('INV_VALUATION_VIEW', (l) => l.posDrawerInventoryValuation),
      PermissionNode('INV_DAILY_PURCHASE_VIEW', (l) => l.posDrawerDailyPurchases, actions: [
        PermissionNode('INV_DAILY_PURCHASE_MANAGE', (l) => l.permInvDailyPurchaseManage),
        PermissionNode('INV_DAILY_PURCHASE_DELETE', (l) => l.permInvDailyPurchaseDelete),
      ]),
    ]),
    // Reports (RBAC refactor step 8): three levels as for Inventory: this menu -> a report category's _VIEW -> that category's export, nested.
    // 8 categories + 4 exports = 12, as V196. COST_VIEW and INV_SUMMARY_VIEW are NOT rows (see [legacyReports]). Expenses, other income and the
    // owner's end of day are not report categories: the owner's end of day keeps its own permission and stays a row here; expenses and other income
    // moved to the Finance menu below (RBAC refactor step 9).
    PermissionGroupNode('reports', Icons.trending_up_rounded, (l) => l.navReports, const [PermissionAudience.managers, PermissionAudience.accountants], [
      PermissionNode('REPORTS_DAILY_VIEW', (l) => l.permReportsDaily, actions: [
        PermissionNode('REPORTS_DAILY_EXPORT', (l) => l.permReportsExport),
      ]),
      PermissionNode('REPORTS_SALES_VIEW', (l) => l.permReportsSales, actions: [
        PermissionNode('REPORTS_SALES_EXPORT', (l) => l.permReportsExport),
      ]),
      PermissionNode('REPORTS_STAFF_VIEW', (l) => l.permReportsStaff),
      PermissionNode('REPORTS_TAXES_VIEW', (l) => l.permReportsTaxes),
      PermissionNode('REPORTS_INVENTORY_VIEW', (l) => l.permReportsInventory, actions: [
        PermissionNode('REPORTS_INVENTORY_EXPORT', (l) => l.permReportsExport),
      ]),
      PermissionNode('REPORTS_FINANCE_VIEW', (l) => l.permReportsFinance),
      PermissionNode('REPORTS_PROFIT_VIEW', (l) => l.permReportsProfit, actions: [
        PermissionNode('REPORTS_PROFIT_EXPORT', (l) => l.permReportsExport),
      ]),
      PermissionNode('REPORTS_AUDIT_VIEW', (l) => l.permReportsAudit),
      PermissionNode('OWNER_REPORT_VIEW', (l) => l.ownerEodTitle),
    ]),
    // Finance (RBAC refactor step 9): three levels as for Inventory: this menu -> a section's _VIEW -> that section's actions, nested.
    // 2 sections + 10 actions = 12, as V197. EXPENSE_APPROVE is NOT a row (see [legacyFinance]).
    PermissionGroupNode('finance', Icons.account_balance_wallet_outlined, (l) => l.navFinance, const [PermissionAudience.managers, PermissionAudience.accountants], [
      PermissionNode('FINANCE_EXPENSES_VIEW', (l) => l.financeExpensesTitle, actions: [
        PermissionNode('FINANCE_EXPENSES_CREATE', (l) => l.permFinanceExpensesCreate),
        PermissionNode('FINANCE_EXPENSES_EDIT', (l) => l.permFinanceExpensesEdit),
        PermissionNode('FINANCE_EXPENSES_DELETE', (l) => l.permFinanceExpensesDelete),
        PermissionNode('FINANCE_EXPENSES_APPROVE', (l) => l.permFinanceExpensesApprove),
        PermissionNode('FINANCE_EXPENSES_CATEGORIES_MANAGE', (l) => l.permFinanceCategoriesManage),
      ]),
      PermissionNode('FINANCE_INCOME_VIEW', (l) => l.financeOtherIncomeTitle, actions: [
        PermissionNode('FINANCE_INCOME_CREATE', (l) => l.permFinanceIncomeCreate),
        PermissionNode('FINANCE_INCOME_EDIT', (l) => l.permFinanceIncomeEdit),
        PermissionNode('FINANCE_INCOME_DELETE', (l) => l.permFinanceIncomeDelete),
        PermissionNode('FINANCE_INCOME_APPROVE', (l) => l.permFinanceIncomeApprove),
        PermissionNode('FINANCE_INCOME_CATEGORIES_MANAGE', (l) => l.permFinanceCategoriesManage),
      ]),
    ]),
    PermissionGroupNode('items', Icons.sell_rounded, (l) => l.navItems, const [PermissionAudience.managers], [
      // Three levels, as for Inventory: this menu -> a screen's _VIEW, in the drawer's order -> that screen's sensitive actions, nested.
      PermissionNode('CATALOG_ITEMS_VIEW', (l) => l.posDrawerItemList, actions: [
        PermissionNode('CATALOG_ITEMS_CREATE', (l) => l.permCatalogItemsCreate),
        PermissionNode('CATALOG_ITEMS_EDIT', (l) => l.permCatalogItemsEdit),
        PermissionNode('CATALOG_ITEMS_COST_ADJUST', (l) => l.permCatalogItemsCostAdjust),
        PermissionNode('CATALOG_ITEMS_DELETE', (l) => l.permCatalogItemsDelete),
      ]),
      PermissionNode('CATALOG_CATEGORIES_VIEW', (l) => l.navCategories, actions: [
        PermissionNode('CATALOG_CATEGORIES_CREATE', (l) => l.permCatalogCategoriesCreate),
        PermissionNode('CATALOG_CATEGORIES_EDIT', (l) => l.permCatalogCategoriesEdit),
      ]),
      PermissionNode('CATALOG_MODIFIERS_VIEW', (l) => l.posDrawerModifiers, actions: [
        PermissionNode('CATALOG_MODIFIERS_CREATE', (l) => l.permCatalogModifiersCreate),
        PermissionNode('CATALOG_MODIFIERS_EDIT', (l) => l.permCatalogModifiersEdit),
        PermissionNode('CATALOG_MODIFIERS_DELETE', (l) => l.permCatalogModifiersDelete),
        PermissionNode('CATALOG_MODIFIERS_ASSIGN', (l) => l.permCatalogModifiersAssign),
      ]),
      PermissionNode('CATALOG_UNITS_VIEW', (l) => l.posDrawerUnits, actions: [
        PermissionNode('CATALOG_UNITS_CREATE', (l) => l.permCatalogUnitsCreate),
        PermissionNode('CATALOG_UNITS_EDIT', (l) => l.permCatalogUnitsEdit),
      ]),
      PermissionNode('CATALOG_DISCOUNTS_VIEW', (l) => l.posDrawerDiscounts, actions: [
        PermissionNode('CATALOG_DISCOUNTS_CREATE', (l) => l.permCatalogDiscountsCreate),
        PermissionNode('CATALOG_DISCOUNTS_EDIT', (l) => l.permCatalogDiscountsEdit),
        PermissionNode('CATALOG_DISCOUNTS_DELETE', (l) => l.permCatalogDiscountsDelete),
      ]),
      // no drawer entry or POS screen yet (the Angular admin uses the endpoints): the permissions still exist, so they can be granted here
      PermissionNode('CATALOG_PRICE_LISTS_VIEW', (l) => l.permCatalogPriceLists, actions: [
        PermissionNode('CATALOG_PRICE_LISTS_MANAGE', (l) => l.permCatalogPriceListsManage),
      ]),
    ]),
    // Employees & Identity (RBAC refactor step 10): three levels as for Inventory: this menu -> a screen's _VIEW -> that screen's actions, nested.
    // 3 screens + 15 actions = 18, as V198.
    // The Permission Catalog is a drawer entry of its own; it is nested under Roles, as the owner asked. Payroll is not split yet and stays two rows.
    PermissionGroupNode('employees', Icons.assignment_ind, (l) => l.permGroupEmployeesIdentity, const [PermissionAudience.managers], [
      PermissionNode('HR_EMPLOYEES_VIEW', (l) => l.posDrawerEmployeesList, actions: [
        PermissionNode('HR_EMPLOYEES_SALARY_VIEW', (l) => l.permHrEmployeesSalaryView),
        PermissionNode('HR_EMPLOYEES_CREATE', (l) => l.permHrEmployeesCreate),
        PermissionNode('HR_EMPLOYEES_EDIT', (l) => l.permHrEmployeesEdit),
        PermissionNode('HR_EMPLOYEES_DELETE', (l) => l.permHrEmployeesDelete),
        PermissionNode('HR_POSITIONS_MANAGE', (l) => l.permHrPositionsManage),
        PermissionNode('HR_DEPARTMENTS_MANAGE', (l) => l.permHrDepartmentsManage),
      ]),
      PermissionNode('PAYROLL_VIEW', (l) => l.permPayrollView),
      PermissionNode('PAYROLL_MANAGE', (l) => l.permPayrollManage),
      PermissionNode('USERS_VIEW', (l) => l.posDrawerUserAccount, actions: [
        PermissionNode('USERS_CREATE', (l) => l.permUsersCreate),
        PermissionNode('USERS_STATUS_MANAGE', (l) => l.permUsersStatusManage),
        PermissionNode('USERS_UNLOCK', (l) => l.permUsersUnlock),
        PermissionNode('USERS_CREDENTIALS_MANAGE', (l) => l.permUsersCredentialsManage),
        PermissionNode('AUDIT_LOGS_VIEW', (l) => l.permAuditLogsView),
        PermissionNode('USERS_ROLE_ASSIGN', (l) => l.permUsersRoleAssign),
        PermissionNode('USERS_PERMISSIONS_MANAGE', (l) => l.permUsersPermissionsManage),
        PermissionNode('USERS_STORES_MANAGE', (l) => l.permUsersStoresManage),
      ]),
      PermissionNode('ROLES_VIEW', (l) => l.posDrawerRole, actions: [
        PermissionNode('ROLES_PERMISSIONS_EDIT', (l) => l.permRolesPermissionsEdit),
        PermissionNode('ROLES_CREATE', (l) => l.permRolesCreate),
        PermissionNode('ROLES_GRANT_ALL', (l) => l.permRolesGrantAll),
        PermissionNode('ROLES_AUDIT_VIEW', (l) => l.permRolesAuditView),
        PermissionNode('ROLES_CATALOG_VIEW', (l) => l.posDrawerPermission),
      ]),
    ]),
    // Customers & Loyalty (RBAC refactor step 7): three levels as for Inventory: this menu -> a screen's _VIEW -> that screen's sensitive actions,
    // nested. 4 screens + 10 actions = 14, as V195.
    PermissionGroupNode('customers', Icons.people_outline_rounded, (l) => l.permGroupCustomersLoyalty, const [PermissionAudience.cashiers, PermissionAudience.managers], [
      PermissionNode('CUSTOMERS_LIST_VIEW', (l) => l.posDrawerCustomerList, actions: [
        PermissionNode('CUSTOMERS_LIST_CREATE', (l) => l.posDrawerAddCustomer),
        PermissionNode('CUSTOMERS_LIST_EDIT', (l) => l.permCustomersListEdit),
        PermissionNode('CUSTOMERS_LIST_DELETE', (l) => l.permCustomersListDelete),
      ]),
      PermissionNode('CUSTOMERS_CREDIT_VIEW', (l) => l.permCustomersCreditAccounts, actions: [
        PermissionNode('CUSTOMERS_CREDIT_LIMIT_MANAGE', (l) => l.permCustomersCreditLimit),
        PermissionNode('CUSTOMERS_CREDIT_HOLD_MANAGE', (l) => l.permCustomersCreditHold),
        PermissionNode('CUSTOMERS_CREDIT_COLLECT', (l) => l.permCustomersCreditCollect),
        PermissionNode('CUSTOMERS_CREDIT_OPENING_BALANCE', (l) => l.permCustomersCreditOpeningBalance),
        PermissionNode('CUSTOMERS_CREDIT_ADJUST', (l) => l.permCustomersCreditAdjust),
      ]),
      PermissionNode('CUSTOMERS_LOYALTY_VIEW', (l) => l.permCustomersLoyaltyPoints, actions: [
        PermissionNode('CUSTOMERS_LOYALTY_ADJUST_POINTS', (l) => l.permCustomersLoyaltyAdjustPoints),
      ]),
      PermissionNode('CUSTOMERS_REWARDS_VIEW', (l) => l.rewardsManagementTitle, actions: [
        PermissionNode('CUSTOMERS_REWARDS_MANAGE', (l) => l.permCustomersRewardsManage),
      ]),
    ]),
    // Shifts & Cash (RBAC refactor step 5): three levels as for Inventory: this menu -> a screen's _VIEW -> that screen's sensitive actions, nested.
    // 6 screens + 12 actions = 18, as V193. Shift History has no action of its own (it reuses Force Close); the report actions sit under Z Report
    // but apply to the X report too.
    PermissionGroupNode('shifts', Icons.schedule_rounded, (l) => l.navShiftsCash, const [PermissionAudience.cashiers, PermissionAudience.managers], [
      PermissionNode('SHIFTS_CURRENT_VIEW', (l) => l.permShiftsCurrent, actions: [
        PermissionNode('SHIFTS_CURRENT_OPEN', (l) => l.permShiftsCurrentOpen),
        PermissionNode('SHIFTS_CURRENT_CLOSE', (l) => l.permShiftsCurrentClose),
        PermissionNode('SHIFTS_CURRENT_FORCE_CLOSE', (l) => l.permShiftsCurrentForceClose),
        PermissionNode('SHIFTS_VARIANCE_APPROVE', (l) => l.permShiftsVarianceApprove),
      ]),
      PermissionNode('SHIFTS_CASH_VIEW', (l) => l.permShiftsCash, actions: [
        PermissionNode('SHIFTS_CASH_IN', (l) => l.permShiftsCashIn),
        PermissionNode('SHIFTS_CASH_OUT', (l) => l.permShiftsCashOut),
        PermissionNode('SHIFTS_CASH_OUT_OVER_LIMIT', (l) => l.permShiftsCashOutOverLimit),
        PermissionNode('SHIFTS_CASH_OPEN_DRAWER', (l) => l.permShiftsCashOpenDrawer),
      ]),
      PermissionNode('SHIFTS_HISTORY_VIEW', (l) => l.posDrawerShiftHistory),
      PermissionNode('SHIFTS_XREPORT_VIEW', (l) => l.xReportTitle),
      PermissionNode('SHIFTS_ZREPORT_VIEW', (l) => l.zReportTitle, actions: [
        PermissionNode('SHIFTS_REPORTS_VIEW_ALL', (l) => l.permShiftsReportsViewAll),
        PermissionNode('SHIFTS_ZREPORT_DAILY_CLOSE', (l) => l.permShiftsZreportDailyClose),
      ]),
      PermissionNode('SHIFTS_REGISTERS_VIEW', (l) => l.permShiftsRegisters, actions: [
        PermissionNode('SHIFTS_REGISTERS_MANAGE', (l) => l.permShiftsRegistersManage),
        PermissionNode('SHIFTS_REGISTERS_BIND_DEVICE', (l) => l.permShiftsRegistersBindDevice),
        PermissionNode('DEVICE_SELF_REGISTER', (l) => l.permDeviceSelfRegister),
      ]),
    ]),
    // Settings (RBAC refactor step 6): three levels as for Inventory: this menu -> a category's _VIEW, in the hub's order -> that category's sensitive
    // actions, nested. 8 categories + 12 actions = 20, as V194. The maintenance permission is NOT a row (see
    // [legacySettings]): a menu checkbox must never tick them. STORE_MANAGE (stores & registers) is a different, older permission and stays a row.
    PermissionGroupNode('settings', Icons.settings_outlined, (l) => l.navSettings, const [PermissionAudience.owners, PermissionAudience.managers], [
      PermissionNode('SETTINGS_GENERAL_VIEW', (l) => l.settingsCatGeneralTitle, actions: [
        PermissionNode('SETTINGS_GENERAL_MANAGE', (l) => l.permSettingsGeneralManage),
      ]),
      PermissionNode('SETTINGS_COMPANY_VIEW', (l) => l.settingsCompanyProfile, actions: [
        PermissionNode('SETTINGS_COMPANY_MANAGE', (l) => l.permSettingsCompanyManage),
      ]),
      PermissionNode('SETTINGS_TAX_VIEW', (l) => l.settingsTax, actions: [
        PermissionNode('SETTINGS_TAX_MANAGE', (l) => l.permSettingsTaxManage),
      ]),
      PermissionNode('SETTINGS_PAYMENT_METHODS_VIEW', (l) => l.settingsPaymentMethods, actions: [
        PermissionNode('SETTINGS_PAYMENT_METHODS_MANAGE', (l) => l.permSettingsPaymentMethodsManage),
      ]),
      PermissionNode('SETTINGS_CURRENCIES_VIEW', (l) => l.settingsCurrencies, actions: [
        PermissionNode('SETTINGS_CURRENCIES_MANAGE', (l) => l.permSettingsCurrenciesManage),
        PermissionNode('SETTINGS_CURRENCIES_RATE_MANAGE', (l) => l.permSettingsCurrenciesRateManage),
      ]),
      PermissionNode('SETTINGS_PRINTERS_VIEW', (l) => l.settingsPrinters, actions: [
        PermissionNode('SETTINGS_PRINTERS_MANAGE', (l) => l.permSettingsPrintersManage),
      ]),
      PermissionNode('SETTINGS_POS_VIEW', (l) => l.settingsPosSettings, actions: [
        PermissionNode('SETTINGS_POS_MANAGE', (l) => l.permSettingsPosManage),
        PermissionNode('SETTINGS_POS_SECURITY_MANAGE', (l) => l.permSettingsPosSecurityManage),
      ]),
      PermissionNode('SETTINGS_STORE_VIEW', (l) => l.permSettingsStoreValues, actions: [
        PermissionNode('SETTINGS_STORE_MANAGE', (l) => l.permSettingsStoreManage),
        PermissionNode('SETTINGS_COMPANY_DEFAULTS_MANAGE', (l) => l.permSettingsCompanyDefaultsManage),
        PermissionNode('SETTINGS_LIMITS_MANAGE', (l) => l.permSettingsLimitsManage),
      ]),
      PermissionNode('STORE_MANAGE', (l) => l.storesRegistersTitle),
    ]),
  ];

  /// Every permission the tree places (screens AND their nested actions), normalized.
  static Set<String> get placed => <String>{for (final g in groups) for (final c in g.children) ...[c.permission, for (final a in c.actions) a.permission]};

  /// Where [permission] sits, or null (it is in the "Other permissions" group).
  static PermissionGroupNode? groupOf(final String permission) {
    final String n = Permissions.normalize(permission);
    for (final g in groups) {
      if (g.children.any((c) => c.permission == n || c.actions.any((a) => a.permission == n))) return g;
    }
    return null;
  }

  /// The screen permission an action sits under, or null when [permission] is not a nested action.
  static String? screenOf(final String permission) {
    final String n = Permissions.normalize(permission);
    for (final g in groups) {
      for (final c in g.children) {
        if (c.actions.any((a) => a.permission == n)) return c.permission;
      }
    }
    return null;
  }

  /// The nested action permissions of the screen [permission] (empty for an action or a screen without any).
  static List<String> actionsOf(final String permission) {
    final String n = Permissions.normalize(permission);
    for (final g in groups) {
      for (final c in g.children) {
        if (c.permission == n) return <String>[for (final a in c.actions) a.permission];
      }
    }
    return const <String>[];
  }

  static bool isHidden(final String permission) => hidden.contains(Permissions.normalize(permission));

  /// "Recommended for Cashiers" / "Recommended for Managers, Accountants".
  static String recommendation(final AppLocalizations l10n, final List<PermissionAudience> audience) {
    String name(final PermissionAudience a) => switch (a) {
          PermissionAudience.cashiers => l10n.permRoleCashiers,
          PermissionAudience.managers => l10n.permRoleManagers,
          PermissionAudience.accountants => l10n.permRoleAccountants,
          PermissionAudience.owners => l10n.permRoleOwners,
        };
    return l10n.permRecommendedFor(audience.map(name).join(', '));
  }
}
