import 'package:flutter/material.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

// GENERATED FROM the POS (frontend-flutter-pos/lib/features/pos/models/permission_tree.dart) with its English labels (app_en.arb)
// resolved, so the web panel offers exactly the same tree. Change the POS tree first, then port the change here. One addition is the
// panel's own so far: ROLES_CREATE (V204) under Role.

/// Who a group of permissions is usually for - the "Recommended for ..." line under a group.
enum PermissionAudience { cashiers, managers, accountants, owners }

/// One permission as a row of the tree: named after the menu entry it mainly opens, with the other entries it also opens listed.
class PermissionNode {
  const PermissionNode(this.permission, this.title, {this.opens = const <String>[], this.actions = const <PermissionNode>[]});

  /// The permission, without any `PERM_` prefix.
  final String permission;
  final String title;

  /// Other menu entries / screens this same permission opens (shown as "Opens: ...").
  final List<String> opens;

  /// Level 3: the sensitive actions of this screen, shown under it. Ticking one also ticks this screen (an action is useless without the
  /// screen it lives on); clearing the screen clears them.
  final List<PermissionNode> actions;
}

/// A group of the tree: one menu (or top-level entry), in the POS drawer's order and with its title.
class PermissionGroupNode {
  const PermissionGroupNode(this.id, this.icon, this.title, this.audience, this.children);

  final String id;
  final IconData icon;
  final String title;
  final List<PermissionAudience> audience;
  final List<PermissionNode> children;
}

/// The permissions laid out like the apps' navigation: the menus in the drawer's order, then Settings. A permission appears ONCE, under
/// the menu it mainly serves; the other screens it opens are listed on its row. A permission the tree does not place belongs to "Other
/// permissions"; the legacy rows nothing checks any more ([hidden]) are never offered.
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
  static const Set<String> legacyDining = <String>{'RESERVATION_VIEW', 'DINING_SESSION_VIEW', 'HELD_TICKET_RELEASE'};

  /// The per-event shift names the server still accepts next to the `SHIFTS_*` ones. They are no longer a row of the Shifts & Cash menu: they are
  /// listed under "Other permissions".
  static const Set<String> legacyShifts = <String>{'SHIFT_OPEN', 'SHIFT_CLOSE', 'CASH_EVENT'};

  /// The Settings permission that is not a row of the Settings menu: no menu or screen checkbox ticks it, so it is listed under "Other
  /// permissions". `SETTINGS_MAINTENANCE_RUN` (the settings maintenance jobs: migrate legacy holds, generate recurring invoices now) is
  /// OWNER-only by default and has no screen here.
  static const Set<String> legacySettings = <String>{'SETTINGS_MAINTENANCE_RUN'};

  /// The report permissions that are not rows of a menu: `COST_VIEW` (it lets a user see item cost, and with `REPORTS_INVENTORY_VIEW` opens the
  /// stock valuation) and `INV_SUMMARY_VIEW` (the inventory summary and the stock-movement reports). They are listed under "Other permissions".
  static const Set<String> legacyReports = <String>{'COST_VIEW', 'INV_SUMMARY_VIEW'};

  /// `EXPENSE_APPROVE`, the expense approval action's own name. It is not a row of a menu: it is listed under "Other permissions".
  static const Set<String> legacyFinance = <String>{'EXPENSE_APPROVE'};

  static final List<PermissionGroupNode> groups = <PermissionGroupNode>[
    // POS & Sales: the till, Receipts and Order Audit (RBAC refactor step 3). Three levels as for Inventory: this menu -> a screen's _VIEW, in the
    // drawer's order -> that screen's sensitive actions, nested. The rows after the three screens are the till permissions that were not split.
    PermissionGroupNode(
      'pos',
      Icons.dashboard_rounded,
      'POS & Sales',
      const [PermissionAudience.cashiers, PermissionAudience.managers],
      [
        PermissionNode(
          'POS_REGISTER_VIEW',
          'Register',
          opens: ['Held Tickets'],
          actions: [
            PermissionNode('POS_REGISTER_SELL', 'Sell'),
            PermissionNode('POS_REGISTER_PAY', 'Pay'),
            PermissionNode('POS_REGISTER_PAY_LATER', 'Pay Later'),
            PermissionNode('POS_REGISTER_DISCOUNT', 'Discount'),
            PermissionNode('POS_REGISTER_DISCOUNT_OVER_LIMIT', 'Discount Over Limit'),
            PermissionNode('POS_REGISTER_PRICE_OVERRIDE', 'Price Override'),
          ],
        ),
        PermissionNode(
          'POS_RECEIPTS_VIEW',
          'Receipts',
          actions: [
            PermissionNode('POS_RECEIPTS_VIEW_ALL', 'View All Stores'),
            PermissionNode('POS_RECEIPTS_REPRINT_ANY', 'Reprint Any Date'),
            PermissionNode('POS_RECEIPTS_REFUND', 'Refund'),
            PermissionNode('POS_RECEIPTS_REFUND_APPROVE', 'Refund Approver'),
            PermissionNode('POS_RECEIPTS_VOID', 'Void'),
            PermissionNode('POS_RECEIPTS_RESTORE', 'Restore'),
          ],
        ),
        PermissionNode('POS_ORDER_AUDIT_VIEW', 'Order Audit Log'),
      ],
    ),
    // Dining & Tickets (RBAC refactor step 4): Tables, Reservations, Held Tickets and Kitchen, three levels as for Inventory: this menu -> a screen's
    // _VIEW -> that screen's sensitive actions, nested. (Held Tickets is also an entry of the Dining & Tickets drawer menu.)
    PermissionGroupNode(
      'dining',
      Icons.table_restaurant_rounded,
      'Dining & Tickets',
      const [PermissionAudience.cashiers, PermissionAudience.managers],
      [
        PermissionNode(
          'DINING_TABLES_VIEW',
          'Tables',
          actions: [
            PermissionNode('DINING_TABLES_EDIT', 'Edit / Status'),
            PermissionNode('DINING_TABLES_DELETE', 'Delete'),
            PermissionNode('DINING_TABLES_QR', 'Generate QR'),
            PermissionNode('DINING_TABLES_QR_REGENERATE', 'Regenerate QR'),
            PermissionNode('DINING_TABLES_ASSIGN_STORE', 'Assign Store'),
          ],
        ),
        PermissionNode(
          'DINING_RESERVATIONS_VIEW',
          'Reservations',
          actions: [
            PermissionNode('DINING_RESERVATIONS_CREATE', 'Create'),
            PermissionNode('DINING_RESERVATIONS_ARRIVE', 'Arrive / Seat'),
            PermissionNode('DINING_RESERVATIONS_CANCEL', 'Cancel / No-show'),
          ],
        ),
        PermissionNode(
          'DINING_TICKETS_VIEW',
          'Held Tickets',
          actions: [
            PermissionNode('DINING_TICKETS_RELEASE', 'Release Stuck Ticket'),
            PermissionNode('DINING_TICKETS_VOID', 'Void'),
            PermissionNode('DINING_TICKETS_MOVE', 'Move Table'),
            PermissionNode('DINING_TICKETS_SPLIT_MERGE', 'Split / Merge'),
            PermissionNode('DINING_TICKETS_CLOSE_SESSION', 'Close Session'),
          ],
        ),
        // no kitchen screen in the POS app (the Kitchen Display and the Waiter app are separate apps): the permissions still exist, so they can be granted here
        PermissionNode(
          'DINING_KITCHEN_VIEW',
          'Kitchen',
          actions: [
            PermissionNode('DINING_KITCHEN_SEND', 'Send to Kitchen'),
            PermissionNode('DINING_KITCHEN_OPERATE', 'Operate / Bump'),
            PermissionNode('DINING_KITCHEN_CANCEL', 'Cancel'),
            PermissionNode('DINING_KITCHEN_DELIVER', 'Mark Delivered'),
          ],
        ),
      ],
    ),
    PermissionGroupNode(
      'inventory',
      Icons.inventory_2_rounded,
      'Inventory Management',
      const [PermissionAudience.managers],
      [
        // Three levels (RBAC refactor step 2): this menu -> a screen's _VIEW, in the drawer's order -> that screen's sensitive actions, nested.
        PermissionNode('INV_STOCK_LEVELS_VIEW', 'Stock Lookup'),
        PermissionNode(
          'INV_PURCHASES_VIEW',
          'Purchase Orders',
          actions: [
            PermissionNode('INV_PURCHASES_CREATE', 'Create and edit purchase orders (submit, send, close)'),
            PermissionNode('INV_PURCHASES_APPROVE', 'Approve purchase orders'),
            PermissionNode('INV_PURCHASES_CANCEL', 'Cancel purchase orders'),
            PermissionNode('INV_PURCHASES_RECEIVE', 'Receive goods'),
            PermissionNode('INV_PURCHASES_RETURN', 'Return goods to a supplier'),
          ],
        ),
        PermissionNode(
          'INV_TRANSFERS_VIEW',
          'Transfer Orders',
          actions: [
            PermissionNode('INV_TRANSFERS_CREATE', 'Create transfers'),
            PermissionNode('INV_TRANSFERS_COMPLETE', 'Complete transfers'),
            PermissionNode('INV_TRANSFERS_CANCEL', 'Cancel transfers'),
          ],
        ),
        PermissionNode(
          'INV_ADJUSTMENTS_VIEW',
          'Stock Adjustments',
          actions: [
            PermissionNode('INV_ADJUSTMENTS_CREATE', 'Create adjustments'),
            PermissionNode('INV_ADJUSTMENTS_STOCK_IN', 'Add stock directly (stock-in)'),
            PermissionNode('INV_ADJUSTMENTS_CONVERT', 'Convert products'),
          ],
        ),
        PermissionNode(
          'INV_COUNTS_VIEW',
          'Inventory Counts',
          actions: [
            PermissionNode('INV_COUNTS_START', 'Start a count'),
            PermissionNode('INV_COUNTS_ENTER', 'Enter counted quantities'),
            PermissionNode('INV_COUNTS_POST', 'Post a count'),
          ],
        ),
        PermissionNode(
          'INV_PRODUCTION_VIEW',
          'Productions',
          actions: [
            PermissionNode('INV_PRODUCTION_RECIPE_MANAGE', 'Manage recipes'),
            PermissionNode('INV_PRODUCTION_CREATE', 'Create production orders'),
            PermissionNode('INV_PRODUCTION_START', 'Start production orders'),
            PermissionNode('INV_PRODUCTION_COMPLETE', 'Complete production orders'),
            PermissionNode('INV_PRODUCTION_CANCEL', 'Cancel production orders'),
          ],
        ),
        PermissionNode(
          'INV_SUPPLIERS_VIEW',
          'Suppliers',
          actions: [
            PermissionNode('INV_SUPPLIERS_MANAGE', 'Add and edit suppliers'),
            PermissionNode('INV_SUPPLIERS_DELETE', 'Delete suppliers'),
          ],
        ),
        PermissionNode('INV_HISTORY_VIEW', 'Inventory History'),
        PermissionNode('INV_VALUATION_VIEW', 'Inventory Valuation'),
        PermissionNode(
          'INV_DAILY_PURCHASE_VIEW',
          'Daily Purchases',
          actions: [
            PermissionNode('INV_DAILY_PURCHASE_MANAGE', 'Add and edit daily purchases'),
            PermissionNode('INV_DAILY_PURCHASE_DELETE', 'Delete daily purchases'),
          ],
        ),
      ],
    ),
    // Reports (RBAC refactor step 8): three levels as for Inventory: this menu -> a report category's _VIEW -> that category's export, nested.
    // 8 categories + 4 exports = 12, as V196. COST_VIEW and INV_SUMMARY_VIEW are NOT rows (see [legacyReports]). Expenses, other income and the
    // owner's end of day are not report categories: the owner's end of day keeps its own permission and stays a row here; expenses and other income
    // moved to the Finance menu below (RBAC refactor step 9).
    PermissionGroupNode(
      'reports',
      Icons.trending_up_rounded,
      'Reports',
      const [PermissionAudience.managers, PermissionAudience.accountants],
      [
        PermissionNode('REPORTS_DAILY_VIEW', 'Daily Reports', actions: [PermissionNode('REPORTS_DAILY_EXPORT', 'Export')]),
        PermissionNode('REPORTS_SALES_VIEW', 'Sales Reports', actions: [PermissionNode('REPORTS_SALES_EXPORT', 'Export')]),
        PermissionNode('REPORTS_STAFF_VIEW', 'Staff Reports'),
        PermissionNode('REPORTS_TAXES_VIEW', 'Taxes'),
        PermissionNode('REPORTS_INVENTORY_VIEW', 'Inventory Reports', actions: [PermissionNode('REPORTS_INVENTORY_EXPORT', 'Export')]),
        PermissionNode('REPORTS_FINANCE_VIEW', 'Finance Reports'),
        PermissionNode('REPORTS_PROFIT_VIEW', 'Profit & Cost', actions: [PermissionNode('REPORTS_PROFIT_EXPORT', 'Export')]),
        PermissionNode('REPORTS_AUDIT_VIEW', 'Audit'),
        PermissionNode('OWNER_REPORT_VIEW', 'Owner end of day'),
      ],
    ),
    // Finance (RBAC refactor step 9): three levels as for Inventory: this menu -> a section's _VIEW -> that section's actions, nested.
    // 2 sections + 10 actions = 12, as V197. EXPENSE_APPROVE is NOT a row (see [legacyFinance]).
    PermissionGroupNode(
      'finance',
      Icons.account_balance_wallet_outlined,
      'Finance',
      const [PermissionAudience.managers, PermissionAudience.accountants],
      [
        PermissionNode(
          'FINANCE_EXPENSES_VIEW',
          'Expenses',
          actions: [
            PermissionNode('FINANCE_EXPENSES_CREATE', 'Add Expense'),
            PermissionNode('FINANCE_EXPENSES_EDIT', 'Edit Expense'),
            PermissionNode('FINANCE_EXPENSES_DELETE', 'Delete Expense'),
            PermissionNode('FINANCE_EXPENSES_APPROVE', 'Approve Expense'),
            PermissionNode('FINANCE_EXPENSES_CATEGORIES_MANAGE', 'Manage Categories'),
          ],
        ),
        PermissionNode(
          'FINANCE_INCOME_VIEW',
          'Other income',
          actions: [
            PermissionNode('FINANCE_INCOME_CREATE', 'Add Income'),
            PermissionNode('FINANCE_INCOME_EDIT', 'Edit Income'),
            PermissionNode('FINANCE_INCOME_DELETE', 'Delete Income'),
            PermissionNode('FINANCE_INCOME_APPROVE', 'Approve Income'),
            PermissionNode('FINANCE_INCOME_CATEGORIES_MANAGE', 'Manage Categories'),
          ],
        ),
      ],
    ),
    PermissionGroupNode(
      'items',
      Icons.sell_rounded,
      'Items',
      const [PermissionAudience.managers],
      [
        // Three levels, as for Inventory: this menu -> a screen's _VIEW, in the drawer's order -> that screen's sensitive actions, nested.
        PermissionNode(
          'CATALOG_ITEMS_VIEW',
          'Item List',
          actions: [
            PermissionNode('CATALOG_ITEMS_CREATE', 'Add Item'),
            PermissionNode('CATALOG_ITEMS_EDIT', 'Edit Item'),
            PermissionNode('CATALOG_ITEMS_COST_ADJUST', 'Adjust Cost'),
            PermissionNode('CATALOG_ITEMS_DELETE', 'Delete Item'),
          ],
        ),
        PermissionNode(
          'CATALOG_CATEGORIES_VIEW',
          'Categories',
          actions: [
            PermissionNode('CATALOG_CATEGORIES_CREATE', 'Add Category'),
            PermissionNode('CATALOG_CATEGORIES_EDIT', 'Edit Category'),
          ],
        ),
        PermissionNode(
          'CATALOG_MODIFIERS_VIEW',
          'Modifiers',
          actions: [
            PermissionNode('CATALOG_MODIFIERS_CREATE', 'Add Modifier'),
            PermissionNode('CATALOG_MODIFIERS_EDIT', 'Edit Modifier'),
            PermissionNode('CATALOG_MODIFIERS_DELETE', 'Delete Modifier'),
            PermissionNode('CATALOG_MODIFIERS_ASSIGN', 'Assign Modifiers to Items'),
          ],
        ),
        PermissionNode(
          'CATALOG_UNITS_VIEW',
          'Units',
          actions: [
            PermissionNode('CATALOG_UNITS_CREATE', 'Add Unit'),
            PermissionNode('CATALOG_UNITS_EDIT', 'Edit Unit (and switch on / off)'),
          ],
        ),
        PermissionNode(
          'CATALOG_DISCOUNTS_VIEW',
          'Discounts',
          actions: [
            PermissionNode('CATALOG_DISCOUNTS_CREATE', 'Add Discount'),
            PermissionNode('CATALOG_DISCOUNTS_EDIT', 'Edit Discount'),
            PermissionNode('CATALOG_DISCOUNTS_DELETE', 'Delete Discount'),
          ],
        ),
        // no drawer entry or POS screen yet (the Angular admin uses the endpoints): the permissions still exist, so they can be granted here
        PermissionNode(
          'CATALOG_PRICE_LISTS_VIEW',
          'Price Lists',
          actions: [PermissionNode('CATALOG_PRICE_LISTS_MANAGE', 'Manage Price Lists')],
        ),
      ],
    ),
    // Employees & Identity (RBAC refactor step 10): three levels as for Inventory: this menu -> a screen's _VIEW -> that screen's actions, nested.
    // 3 screens + 15 actions = 18, as V198.
    // The Permission Catalog is a drawer entry of its own; it is nested under Roles, as the owner asked. Payroll is not split yet and stays two rows.
    PermissionGroupNode(
      'employees',
      Icons.assignment_ind,
      'Employees & Identity',
      const [PermissionAudience.managers],
      [
        PermissionNode(
          'HR_EMPLOYEES_VIEW',
          'Employees List',
          actions: [
            PermissionNode('HR_EMPLOYEES_SALARY_VIEW', 'See Salary'),
            PermissionNode('HR_EMPLOYEES_CREATE', 'Add Employee'),
            PermissionNode('HR_EMPLOYEES_EDIT', 'Edit Employee'),
            PermissionNode('HR_EMPLOYEES_DELETE', 'Delete Employee'),
            PermissionNode('HR_POSITIONS_MANAGE', 'Manage Positions'),
            PermissionNode('HR_DEPARTMENTS_MANAGE', 'Manage Departments'),
          ],
        ),
        PermissionNode('PAYROLL_VIEW', 'See payroll'),
        PermissionNode('PAYROLL_MANAGE', 'Create, approve and pay payroll runs'),
        PermissionNode(
          'USERS_VIEW',
          'User Account',
          actions: [
            PermissionNode('USERS_CREATE', 'Add User'),
            PermissionNode('USERS_STATUS_MANAGE', 'Enable / Disable User'),
            PermissionNode('USERS_UNLOCK', 'Unlock Locked Accounts'),
            PermissionNode('USERS_CREDENTIALS_MANAGE', 'Change User Username & Password'),
            PermissionNode('AUDIT_LOGS_VIEW', 'View Activity Audit Log'),
            PermissionNode('USERS_ROLE_ASSIGN', 'Assign Roles'),
            PermissionNode('USERS_PERMISSIONS_MANAGE', 'Edit User Permissions'),
            PermissionNode('USERS_STORES_MANAGE', 'Assign Stores'),
          ],
        ),
        PermissionNode(
          'ROLES_VIEW',
          'Role',
          actions: [
            PermissionNode('ROLES_PERMISSIONS_EDIT', 'Edit Role Permissions'),
            PermissionNode('ROLES_CREATE', 'Create Roles'),
            PermissionNode('ROLES_GRANT_ALL', 'Grant All Permissions'),
            PermissionNode('ROLES_AUDIT_VIEW', 'Audit Log'),
            PermissionNode('ROLES_CATALOG_VIEW', 'Permission'),
          ],
        ),
      ],
    ),
    // Customers & Loyalty (RBAC refactor step 7): three levels as for Inventory: this menu -> a screen's _VIEW -> that screen's sensitive actions,
    // nested. 4 screens + 10 actions = 14, as V195.
    PermissionGroupNode(
      'customers',
      Icons.people_outline_rounded,
      'Customers & Loyalty',
      const [PermissionAudience.cashiers, PermissionAudience.managers],
      [
        PermissionNode(
          'CUSTOMERS_LIST_VIEW',
          'Customer List',
          actions: [
            PermissionNode('CUSTOMERS_LIST_CREATE', 'Add Customer'),
            PermissionNode('CUSTOMERS_LIST_EDIT', 'Edit Customer'),
            PermissionNode('CUSTOMERS_LIST_DELETE', 'Delete Customer'),
          ],
        ),
        PermissionNode(
          'CUSTOMERS_CREDIT_VIEW',
          'Credit Accounts',
          actions: [
            PermissionNode('CUSTOMERS_CREDIT_LIMIT_MANAGE', 'Credit Limit'),
            PermissionNode('CUSTOMERS_CREDIT_HOLD_MANAGE', 'Credit Hold'),
            PermissionNode('CUSTOMERS_CREDIT_COLLECT', 'Collect Payment'),
            PermissionNode('CUSTOMERS_CREDIT_OPENING_BALANCE', 'Opening Balance'),
            PermissionNode('CUSTOMERS_CREDIT_ADJUST', 'Credit/Debit Notes'),
          ],
        ),
        PermissionNode(
          'CUSTOMERS_LOYALTY_VIEW',
          'Loyalty Points',
          actions: [PermissionNode('CUSTOMERS_LOYALTY_ADJUST_POINTS', 'Adjust Points')],
        ),
        PermissionNode('CUSTOMERS_REWARDS_VIEW', 'Rewards', actions: [PermissionNode('CUSTOMERS_REWARDS_MANAGE', 'Manage Rewards')]),
      ],
    ),
    // Shifts & Cash (RBAC refactor step 5): three levels as for Inventory: this menu -> a screen's _VIEW -> that screen's sensitive actions, nested.
    // 6 screens + 12 actions = 18, as V193. Shift History has no action of its own (it reuses Force Close); the report actions sit under Z Report
    // but apply to the X report too.
    PermissionGroupNode(
      'shifts',
      Icons.schedule_rounded,
      'Shifts & Cash',
      const [PermissionAudience.cashiers, PermissionAudience.managers],
      [
        PermissionNode(
          'SHIFTS_CURRENT_VIEW',
          'Current Shift',
          actions: [
            PermissionNode('SHIFTS_CURRENT_OPEN', 'Open Shift'),
            PermissionNode('SHIFTS_CURRENT_CLOSE', 'Close Own Shift'),
            PermissionNode('SHIFTS_CURRENT_FORCE_CLOSE', 'Force Close Others'),
            PermissionNode('SHIFTS_VARIANCE_APPROVE', 'Approve Variances'),
          ],
        ),
        PermissionNode(
          'SHIFTS_CASH_VIEW',
          'Cash Events',
          actions: [
            PermissionNode('SHIFTS_CASH_IN', 'Cash In / Paid In'),
            PermissionNode('SHIFTS_CASH_OUT', 'Cash Out / Paid Out'),
            PermissionNode('SHIFTS_CASH_OUT_OVER_LIMIT', 'Cash Out Over Limit'),
            PermissionNode('SHIFTS_CASH_OPEN_DRAWER', 'Open Drawer'),
          ],
        ),
        PermissionNode('SHIFTS_HISTORY_VIEW', 'Shift History'),
        PermissionNode('SHIFTS_XREPORT_VIEW', 'X Report'),
        PermissionNode(
          'SHIFTS_ZREPORT_VIEW',
          'Z Report',
          actions: [
            PermissionNode('SHIFTS_REPORTS_VIEW_ALL', 'View All Cashiers'),
            PermissionNode('SHIFTS_ZREPORT_DAILY_CLOSE', 'Store Daily Close'),
          ],
        ),
        PermissionNode(
          'SHIFTS_REGISTERS_VIEW',
          'Registers & Devices',
          actions: [
            PermissionNode('SHIFTS_REGISTERS_MANAGE', 'Manage Registers'),
            PermissionNode('SHIFTS_REGISTERS_BIND_DEVICE', 'Bind Devices'),
            PermissionNode('DEVICE_SELF_REGISTER', 'Register & Bind Own Device'),
          ],
        ),
      ],
    ),
    // Settings (RBAC refactor step 6): three levels as for Inventory: this menu -> a category's _VIEW, in the hub's order -> that category's sensitive
    // actions, nested. 8 categories + 12 actions = 20, as V194. The maintenance permission is NOT a row (see
    // [legacySettings]): a menu checkbox must never tick them. STORE_MANAGE (stores & registers) is a different, older permission and stays a row.
    PermissionGroupNode(
      'settings',
      Icons.settings_outlined,
      'Settings',
      const [PermissionAudience.owners, PermissionAudience.managers],
      [
        PermissionNode('SETTINGS_GENERAL_VIEW', 'General', actions: [PermissionNode('SETTINGS_GENERAL_MANAGE', 'Change General Settings')]),
        PermissionNode(
          'SETTINGS_COMPANY_VIEW',
          'Company Profile',
          actions: [PermissionNode('SETTINGS_COMPANY_MANAGE', 'Edit Company Profile')],
        ),
        PermissionNode('SETTINGS_TAX_VIEW', 'Tax', actions: [PermissionNode('SETTINGS_TAX_MANAGE', 'Change Tax Settings')]),
        PermissionNode(
          'SETTINGS_PAYMENT_METHODS_VIEW',
          'Payment Methods',
          actions: [PermissionNode('SETTINGS_PAYMENT_METHODS_MANAGE', 'Manage Payment Methods')],
        ),
        PermissionNode(
          'SETTINGS_CURRENCIES_VIEW',
          'Currencies',
          actions: [
            PermissionNode('SETTINGS_CURRENCIES_MANAGE', 'Manage Currencies'),
            PermissionNode('SETTINGS_CURRENCIES_RATE_MANAGE', 'Change Exchange Rates'),
          ],
        ),
        PermissionNode(
          'SETTINGS_PRINTERS_VIEW',
          'Printers',
          actions: [PermissionNode('SETTINGS_PRINTERS_MANAGE', 'Change Printer Settings')],
        ),
        PermissionNode(
          'SETTINGS_POS_VIEW',
          'POS Settings',
          actions: [
            PermissionNode('SETTINGS_POS_MANAGE', 'Change POS Settings'),
            PermissionNode('SETTINGS_POS_SECURITY_MANAGE', 'PIN, Discount Reason & Presets'),
          ],
        ),
        PermissionNode(
          'SETTINGS_STORE_VIEW',
          'Store Values & Limits',
          actions: [
            PermissionNode('SETTINGS_STORE_MANAGE', 'Edit Store Values'),
            PermissionNode('SETTINGS_COMPANY_DEFAULTS_MANAGE', 'Edit Company Defaults'),
            PermissionNode('SETTINGS_LIMITS_MANAGE', 'Change Approval Limits'),
          ],
        ),
        PermissionNode('STORE_MANAGE', 'Stores & Registers'),
      ],
    ),
  ];

  /// Every permission the tree places (screens AND their nested actions).
  static Set<String> get placed => <String>{
    for (final g in groups)
      for (final c in g.children) ...[c.permission, for (final a in c.actions) a.permission],
  };

  /// The screen permission an action sits under, or null when [permission] is not a nested action.
  static String? screenOf(final String permission) {
    final String n = PermissionNames.normalize(permission);
    for (final g in groups) {
      for (final c in g.children) {
        if (c.actions.any((a) => a.permission == n)) return c.permission;
      }
    }
    return null;
  }

  /// The nested action permissions of the screen [permission] (empty for an action or a screen without any).
  static List<String> actionsOf(final String permission) {
    final String n = PermissionNames.normalize(permission);
    for (final g in groups) {
      for (final c in g.children) {
        if (c.permission == n) return <String>[for (final a in c.actions) a.permission];
      }
    }
    return const <String>[];
  }

  static bool isHidden(final String permission) => hidden.contains(PermissionNames.normalize(permission));

  /// "Recommended for Cashiers" / "Recommended for Managers, Accountants".
  static String recommendation(final List<PermissionAudience> audience) {
    String name(final PermissionAudience a) => switch (a) {
      PermissionAudience.cashiers => 'Cashiers',
      PermissionAudience.managers => 'Managers',
      PermissionAudience.accountants => 'Accountants',
      PermissionAudience.owners => 'Owners',
    };
    return 'Recommended for ${audience.map(name).join(', ')}';
  }
}
