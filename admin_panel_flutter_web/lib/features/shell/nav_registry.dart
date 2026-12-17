import 'package:flutter/material.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/access/dashboard_access.dart';
import '../../core/auth/auth_service.dart';

/// Something the side menu lists inside a section: a single [NavEntry] or a [NavGroup] of them.
sealed class NavItem {
  const NavItem();

  /// Every route this item leads to, in menu order.
  Iterable<String> get routes;
}

/// One destination. [route] is the POS route name (so a page keeps one name across the apps); [permissions] is the any-of rule of the
/// page's endpoint, copied from the POS (`DrawerPermissions.route`).
class NavEntry extends NavItem {
  const NavEntry(this.route, this.icon, this.label, this.permissions, {this.superAdminOnly = false});

  final String route;
  final IconData icon;
  final String label;
  final List<String> permissions;
  final bool superAdminOnly;

  bool visibleTo(final AdminUser? user) {
    if (superAdminOnly) return user?.isSuperAdmin ?? false;
    final bool showDeviceControls = user?.showPosDeviceControls ?? true;
    if (!showDeviceControls) {
      if (route == 'devices') return false;
      if (route == 'stores-registers' && !(user?.hasModule(ModuleKeys.selfServiceBranches) ?? false)) {
        return false;
      }
    }
    if (route == 'stores-registers') {
      final bool allowed = (showDeviceControls && (user?.hasModule(ModuleKeys.selfServiceTerminals) ?? false)) ||
          (user?.hasModule(ModuleKeys.selfServiceBranches) ?? false);
      if (!allowed) return false;
    }
    final String? module = FeatureGate.moduleForRoute(route);
    if (module != null && !(user?.hasModule(module) ?? false)) return false;
    return user?.canAny(permissions) ?? false;
  }

  @override
  Iterable<String> get routes => [route];
}

/// A collapsible group of entries (Reports, Items, ...). [id] keys its expanded state.
class NavGroup extends NavItem {
  const NavGroup(this.id, this.icon, this.label, this.entries);

  final String id;
  final IconData icon;
  final String label;
  final List<NavEntry> entries;

  @override
  Iterable<String> get routes => entries.map((e) => e.route);
}

/// A top-level section with a fixed (never collapsible) header.
class NavSection {
  const NavSection(this.id, this.label, this.items);

  final String id;
  final String label;
  final List<NavItem> items;

  Iterable<String> get routes => items.expand((i) => i.routes);
}

/// The panel's whole menu, as data - the POS's Phase H registry (`DrawerRegistry`) for the back office: the same four sections
/// (Operations, Inventory & Catalog, Reports & Finance, Administration), the same route names and permission rules, without the pages that
/// only make sense on a device (the Register, Add Table, Manage Shift, this device's register, My account & device).
///
/// The shell renders it with progressive disclosure (see [NavRegistry.visibleFor]): what the user may not open is left out, a group left
/// with one entry shows as that entry, and an empty section disappears.
class NavRegistry {
  const NavRegistry._();

  static const String home = 'home';

  static const List<NavSection> sections = [
    NavSection('operations', 'Operations', [
      NavEntry(home, Icons.space_dashboard_rounded, 'Dashboard', DashboardAccess.home),
      NavGroup('dining', Icons.table_restaurant_rounded, 'Dining & Tickets', [
        NavEntry('open-tickets', Icons.history_rounded, 'Held Tickets', DashboardAccess.heldTickets),
        NavEntry('tables', Icons.list_alt_rounded, 'Table List', ['DINING_TABLES_VIEW']),
        NavEntry('reservations', Icons.event_seat_rounded, 'Reservations', ['DINING_RESERVATIONS_VIEW', 'RESERVATION_VIEW']),
      ]),
      NavGroup('receipts', Icons.receipt_long_rounded, 'Receipts', [
        NavEntry('receipts', Icons.receipt_long_rounded, 'Receipts',
            ['POS_RECEIPTS_VIEW', 'POS_RECEIPTS_VIEW_ALL', 'POS_RECEIPTS_REPRINT_ANY']),
        NavEntry('order-audit-log', Icons.fact_check_outlined, 'Order Audit Log', ['POS_ORDER_AUDIT_VIEW', 'ORDER_AUDIT_VIEW']),
      ]),
      NavGroup('customers', Icons.people_outline_rounded, 'Customers', [
        NavEntry('customers', Icons.list_alt_rounded, 'Customer List', ['CUSTOMERS_LIST_VIEW']),
        NavEntry('add-customer', Icons.person_add_alt_1_rounded, 'Add Customer', ['CUSTOMERS_LIST_CREATE']),
        // the rewards catalogue (the POS opens it from Settings)
        NavEntry('rewards', Icons.card_giftcard_rounded, 'Rewards', ['CUSTOMERS_REWARDS_VIEW']),
      ]),
      NavGroup('shifts', Icons.schedule_rounded, 'Shifts & Cash', [
        NavEntry('shift-history', Icons.history_rounded, 'Shift History', DashboardAccess.shifts),
        NavEntry('report-x', Icons.receipt_long_rounded, 'X Report', ['SHIFTS_XREPORT_VIEW']),
        NavEntry('report-z', Icons.lock_clock_rounded, 'Z Report', ['SHIFTS_ZREPORT_VIEW']),
        NavEntry('stores-registers', Icons.store_outlined, 'Stores & Registers',
            ['SHIFTS_REGISTERS_VIEW', 'SHIFTS_REGISTERS_MANAGE', 'STORE_MANAGE']),
        NavEntry('devices', Icons.phonelink_setup_outlined, 'Devices',
            ['SHIFTS_REGISTERS_VIEW', 'SHIFTS_REGISTERS_MANAGE', 'SHIFTS_REGISTERS_BIND_DEVICE']),
      ]),
    ]),
    NavSection('inventory-catalog', 'Inventory & Catalog', [
      NavGroup('inventory-management', Icons.inventory_2_rounded, 'Inventory Management', [
        NavEntry('inventory', Icons.search_rounded, 'Stock Lookup', ['INV_STOCK_LEVELS_VIEW']),
        NavEntry('purchase-orders', Icons.shopping_cart_outlined, 'Purchase Orders', ['INV_PURCHASES_VIEW']),
        NavEntry('transfer-orders', Icons.swap_horiz_rounded, 'Transfer Orders', ['INV_TRANSFERS_VIEW']),
        NavEntry('stock-adjustments', Icons.tune_rounded, 'Stock Adjustments', ['INV_ADJUSTMENTS_VIEW']),
        NavEntry('inventory-counts', Icons.playlist_add_check_rounded, 'Inventory Counts', ['INV_COUNTS_VIEW']),
        NavEntry('productions', Icons.precision_manufacturing_outlined, 'Productions', ['INV_PRODUCTION_VIEW']),
        // the shared read: the server's GET /api/suppliers also opens with INV_PURCHASES_VIEW (whoever buys may look a supplier up)
        NavEntry('suppliers', Icons.local_shipping_outlined, 'Suppliers', ['INV_SUPPLIERS_VIEW', 'INV_PURCHASES_VIEW']),
        NavEntry('inventory-history', Icons.history_rounded, 'Inventory History', ['INV_HISTORY_VIEW']),
        NavEntry('inventory-valuation', Icons.attach_money_rounded, 'Inventory Valuation', ['INV_VALUATION_VIEW', 'REPORTS_PROFIT_VIEW']),
        NavEntry('daily-purchases', Icons.shopping_basket_outlined, 'Daily Purchases', ['INV_DAILY_PURCHASE_VIEW']),
        NavEntry('inventory-summary', Icons.insights_outlined, 'Inventory Summary', ['INV_SUMMARY_VIEW']),
      ]),
      NavGroup('items', Icons.sell_rounded, 'Items', [
        NavEntry('items', Icons.list_alt_rounded, 'Item List', ['CATALOG_ITEMS_VIEW']),
        NavEntry('add-item', Icons.add_box_outlined, 'Add Item', ['CATALOG_ITEMS_CREATE']),
        NavEntry('categories', Icons.category_outlined, 'Categories', ['CATALOG_CATEGORIES_VIEW']),
        NavEntry('modifiers', Icons.tune_rounded, 'Modifiers', ['CATALOG_MODIFIERS_VIEW']),
        NavEntry('units', Icons.straighten_rounded, 'Units', ['CATALOG_UNITS_VIEW']),
        NavEntry('discounts', Icons.percent_rounded, 'Discounts', ['CATALOG_DISCOUNTS_VIEW']),
      ]),
    ]),
    NavSection('reports-finance', 'Reports & Finance', [
      // the hub lists every report the user may open; the entries below are shortcuts to the main ones
      NavGroup('reports', Icons.trending_up_rounded, 'Reports', [
        NavEntry('reports', Icons.dashboard_customize_rounded, 'Reports Hub', _reportsHub),
        NavEntry('report-sales-summary', Icons.date_range_rounded, 'Sales Summary', DashboardAccess.sales),
        NavEntry('report-sales-by-item', Icons.inventory_rounded, 'Sales by Item', DashboardAccess.sales),
        NavEntry('report-sales-by-category', Icons.category_rounded, 'Sales by Category', DashboardAccess.sales),
        NavEntry('report-sales-by-employee', Icons.person_rounded, 'Sales by Cashier', ['REPORTS_STAFF_VIEW']),
        NavEntry('report-sales-by-payment-type', Icons.payment_rounded, 'Sales by Payment Type', DashboardAccess.sales),
        NavEntry('report-sales-by-modifier', Icons.tune_rounded, 'Sales by Modifier', DashboardAccess.sales),
        NavEntry('report-discounts', Icons.discount_rounded, 'Discounts', ['REPORTS_STAFF_VIEW']),
        NavEntry('report-taxes', Icons.request_quote_rounded, 'Taxes', ['REPORTS_TAXES_VIEW']),
        NavEntry('report-profit-loss', Icons.trending_up_rounded, 'Profit & Loss', ['REPORTS_PROFIT_VIEW']),
        NavEntry('report-income', Icons.point_of_sale_rounded, 'Income', ['REPORTS_FINANCE_VIEW']),
        NavEntry('report-cogs', Icons.inventory_2_outlined, 'Cost of goods sold', ['REPORTS_PROFIT_VIEW']),
        NavEntry('report-purchase-cost', Icons.local_shipping_outlined, 'Purchase Cost', ['REPORTS_PROFIT_VIEW']),
        NavEntry('owner-eod', Icons.event_available_outlined, 'Owner end of day', ['OWNER_REPORT_VIEW']),
      ]),
      NavGroup('finance', Icons.account_balance_wallet_outlined, 'Finance', [
        NavEntry('expenses', Icons.receipt_long_outlined, 'Expenses', DashboardAccess.expenses),
        NavEntry('other-income', Icons.savings_outlined, 'Other income', DashboardAccess.income),
      ]),
    ]),
    NavSection('administration', 'Administration', [
      NavEntry('employeelist', Icons.badge_outlined, 'Employees', ['HR_EMPLOYEES_VIEW']),
      NavGroup('access-control', Icons.admin_panel_settings_outlined, 'Access Control', [
        NavEntry('useraccount', Icons.account_box, 'User Account', ['USERS_VIEW']),
        NavEntry('accessRole', Icons.accessibility_new, 'Role', ['ROLES_VIEW']),
        NavEntry('permission', Icons.paste_rounded, 'Permission', ['ROLES_CATALOG_VIEW']),
        NavEntry('audit-logs', Icons.fact_check_outlined, 'Activity Audit Log', ['AUDIT_LOGS_VIEW']),
      ]),
      NavEntry('settings', Icons.settings_outlined, 'Company Settings', _settingsViews),
      NavEntry('store-settings', Icons.storefront_outlined, 'Store Settings', ['SETTINGS_STORE_VIEW', 'SETTINGS_STORE_MANAGE']),
      NavEntry('platform-modules', Icons.extension_outlined, 'Platform Modules', const [], superAdminOnly: true),
      NavEntry('platform-audit-logs', Icons.security_outlined, 'Platform Audit Log', const [], superAdminOnly: true),
    ]),
  ];

  static const List<String> _reportsHub = [
    'REPORTS_SALES_VIEW', 'REPORTS_STAFF_VIEW', 'REPORTS_DAILY_VIEW', 'REPORTS_TAXES_VIEW', //
    'REPORTS_INVENTORY_VIEW', 'REPORTS_FINANCE_VIEW', 'REPORTS_PROFIT_VIEW',
  ];

  /// Routes still served only on the POS app (all back-office routes are now ported).
  static const Set<String> unportedRoutes = {};

  /// Whether [route] has a live web page (false = POS-only placeholder).
  static bool isPorted(final String route) => !unportedRoutes.contains(route);

  /// What the web's Company Settings page shows (POS Settings - printers, layout - are device-local and stay on the POS).
  static const List<String> _settingsViews = [
    'SETTINGS_GENERAL_VIEW', 'SETTINGS_GENERAL_MANAGE', 'SETTINGS_COMPANY_VIEW', 'SETTINGS_COMPANY_MANAGE', 'SETTINGS_TAX_VIEW', //
    'SETTINGS_TAX_MANAGE', 'SETTINGS_CURRENCIES_VIEW', 'SETTINGS_CURRENCIES_MANAGE', 'SETTINGS_COMPANY_DEFAULTS_MANAGE',
  ];

  /// Pages reached through the Reports Hub only (the POS lists them in `DrawerPermissions.route` but not in its drawer): never in the menu,
  /// each with the category the hub shows it under. The menu highlights the hub while one of them is open.
  static const List<NavEntry> hubPages = [
    NavEntry('report-receipts', Icons.receipt_long_rounded, 'Detailed Sales', DashboardAccess.sales),
    NavEntry('report-daily', Icons.summarize_rounded, 'Daily Report', ['REPORTS_DAILY_VIEW']),
    NavEntry('report-top-products', Icons.star_rounded, 'Top Products', DashboardAccess.sales),
    NavEntry('report-monthly', Icons.calendar_month_rounded, 'Monthly Sales', DashboardAccess.sales),
    NavEntry('report-stock-movements', Icons.swap_vert_rounded, 'Stock Movements', DashboardAccess.inventory),
  ];

  /// The forms opened from a list (never in the menu): the menu highlights the list while one is open. What a form edits is in
  /// `formTargetProvider` (null = a new one).
  static const List<NavEntry> formPages = [
    NavEntry(employeeForm, Icons.badge_outlined, 'Employee', ['HR_EMPLOYEES_CREATE', 'HR_EMPLOYEES_EDIT']),
    // a role opens read-only for whoever may view roles; saving needs ROLES_PERMISSIONS_EDIT (and the server's say on that role)
    NavEntry(roleForm, Icons.admin_panel_settings_outlined, 'Role', ['ROLES_VIEW']),
    NavEntry(roleAudit, Icons.history, 'Role audit history', ['ROLES_AUDIT_VIEW']),
    NavEntry(productForm, Icons.sell_outlined, 'Item', ['CATALOG_ITEMS_CREATE', 'CATALOG_ITEMS_EDIT']),
    NavEntry(purchaseOrderForm, Icons.shopping_cart_outlined, 'Purchase order', ['INV_PURCHASES_CREATE']),
    NavEntry(transferForm, Icons.swap_horiz_rounded, 'Transfer', ['INV_TRANSFERS_CREATE']),
    NavEntry(adjustmentForm, Icons.tune_rounded, 'Stock adjustment', ['INV_ADJUSTMENTS_CREATE']),
    NavEntry(productionForm, Icons.precision_manufacturing_outlined, 'Production order', ['INV_PRODUCTION_CREATE']),
    NavEntry(expenseForm, Icons.receipt_long_outlined, 'Expense', ['FINANCE_EXPENSES_CREATE', 'FINANCE_EXPENSES_EDIT']),
    NavEntry(incomeForm, Icons.savings_outlined, 'Other income', ['FINANCE_INCOME_CREATE', 'FINANCE_INCOME_EDIT']),
    // a customer opens read-only for whoever may list them; saving needs CUSTOMERS_LIST_CREATE / _EDIT
    NavEntry(customerForm, Icons.person_outline, 'Customer', ['CUSTOMERS_LIST_VIEW', 'CUSTOMERS_LIST_CREATE']),
  ];

  static const String employeeForm = 'employee-form';
  static const String roleForm = 'role-form';
  static const String roleAudit = 'role-audit';
  static const String productForm = 'product-form';
  static const String purchaseOrderForm = 'purchase-order-form';
  static const String transferForm = 'transfer-form';
  static const String adjustmentForm = 'adjustment-form';
  static const String productionForm = 'production-form';
  static const String expenseForm = 'expense-form';
  static const String incomeForm = 'income-form';
  static const String customerForm = 'customer-form';

  /// The menu entry each page outside the menu belongs to.
  static const Map<String, String> _parentOf = {
    'report-receipts': 'reports',
    'report-daily': 'reports',
    'report-top-products': 'reports',
    'report-monthly': 'reports',
    'report-stock-movements': 'reports',
    employeeForm: 'employeelist',
    roleForm: 'accessRole',
    roleAudit: 'accessRole',
    productForm: 'items',
    purchaseOrderForm: 'purchase-orders',
    transferForm: 'transfer-orders',
    adjustmentForm: 'stock-adjustments',
    productionForm: 'productions',
    expenseForm: 'expenses',
    incomeForm: 'other-income',
    customerForm: 'customers',
  };

  /// Every route the menu can lead to, in menu order.
  static Iterable<String> get routes => sections.expand((s) => s.routes);

  /// The entry of [route] (a menu entry or a hub page), or null.
  static NavEntry? entryOf(final String route) {
    for (final NavSection s in sections) {
      for (final NavItem i in s.items) {
        for (final NavEntry e in switch (i) { NavEntry() => [i], NavGroup() => i.entries }) {
          if (e.route == route) return e;
        }
      }
    }
    for (final NavEntry e in [...hubPages, ...formPages]) {
      if (e.route == route) return e;
    }
    return null;
  }

  /// The menu entry to highlight while [route] is open: the route itself, or the list / hub a page outside the menu belongs to.
  static String? menuRouteOf(final String? route) => _parentOf[route] ?? route;

  /// The menu as [user] sees it: entries they may not open are dropped, a group left with one entry becomes that entry, an empty group
  /// or section disappears.
  static List<NavSection> visibleFor(final AdminUser? user) => [
        for (final NavSection s in sections)
          if (_visibleItems(s, user) case final items when items.isNotEmpty) NavSection(s.id, s.label, items),
      ];

  static List<NavItem> _visibleItems(final NavSection s, final AdminUser? user) => [
        for (final NavItem i in s.items)
          ...switch (i) {
            NavEntry() => [if (i.visibleTo(user)) i],
            NavGroup() => switch (i.entries.where((e) => e.visibleTo(user)).toList()) {
                [] => const <NavItem>[],
                [final only] => [only],
                final some => [NavGroup(i.id, i.icon, i.label, some)],
              },
          },
      ];

  /// The first page [user] may open: the Dashboard when they may, else the first visible entry, else null (no page at all).
  static String? landingFor(final AdminUser? user) {
    if (DashboardAccess.canOpen(user)) return home;
    for (final NavSection s in visibleFor(user)) {
      for (final String r in s.routes) {
        return r;
      }
    }
    return null;
  }
}
