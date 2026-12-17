import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/models/auth_models.dart';
import '../../../core/utils/customers_access.dart';
import '../../../core/utils/dashboard_access.dart';
import '../../../core/utils/dining_access.dart';
import '../../../core/utils/financial_access.dart';
import '../../../core/utils/hr_access.dart';
import '../../../core/utils/permissions.dart';
import '../../../core/utils/pos_access.dart';
import '../../../core/utils/reports_access.dart';
import '../../../core/utils/settings_access.dart';
import '../../../core/utils/shift_access.dart';
import '../../../core/utils/user_access.dart';

/// Which permission(s) open which drawer entry. A user sees an entry when they hold AT LEAST ONE of its permissions; a menu
/// (group) is shown when at least one of its entries is. No role name is used anywhere: a role whose permissions were edited
/// gets exactly the menus those permissions give. The server still checks every request.
class DrawerPermissions {
  const DrawerPermissions._();

  /// route (as in the drawer, without the slash) -> any-of permissions.
  static const Map<String, List<String>> route = <String, List<String>>{
    // 0 Dashboard (the landing page of managers and owners): any of its tiles' views, see DashboardAccess
    'home': DashboardAccess.home,
    // 1-2 Register, Held Tickets (3 levels, like Inventory: a screen opens with its _VIEW, see PosAccess)
    'pos': PosAccess.register,
    // Held Tickets is part of the "Dining & Tickets" menu (see below): its own _VIEW, and the Register's permission
    'open-tickets': DiningAccess.tickets,
    // 3 Inventory Management (3 levels: this menu shows when ANY screen below does; a screen opens with its _VIEW; its sensitive actions are
    // separate permissions, see InventoryAccess).
    'inventory': ['INV_STOCK_LEVELS_VIEW'],
    'purchase-orders': ['INV_PURCHASES_VIEW'],
    'transfer-orders': ['INV_TRANSFERS_VIEW'],
    'stock-adjustments': ['INV_ADJUSTMENTS_VIEW'],
    'inventory-counts': ['INV_COUNTS_VIEW'],
    'productions': ['INV_PRODUCTION_VIEW'],
    'suppliers': ['INV_SUPPLIERS_VIEW'],
    'inventory-history': ['INV_HISTORY_VIEW'],
    // the server's valuation guard: INV_VALUATION_VIEW or REPORTS_PROFIT_VIEW (REPORTS_INVENTORY_VIEW with COST_VIEW also opens it, but a
    // drawer entry is an any-of list, so that pair is not offered here)
    'inventory-valuation': ['INV_VALUATION_VIEW', 'REPORTS_PROFIT_VIEW'],
    'daily-purchases': ['INV_DAILY_PURCHASE_VIEW'],
    'inventory-summary': ['INV_SUMMARY_VIEW'],
    // 4 Receipts
    // the view-all / reprint-any rights open the screen too (an accountant holds no till permission)
    'receipts': PosAccess.receipts,
    'order-audit-log': PosAccess.orderAudit,
    // 5 Reports (3 levels: the Reports Hub shows when ANY category view is held; an entry opens with its category's _VIEW, see ReportsAccess).
    // The profit and cost reports need REPORTS_PROFIT_VIEW.
    'reports': ReportsAccess.hub,
    'report-sales-summary': ReportsAccess.sales,
    'report-sales-by-item': ReportsAccess.sales,
    'report-sales-by-category': ReportsAccess.sales,
    'report-sales-by-employee': ReportsAccess.staff,
    'report-sales-by-payment-type': ReportsAccess.sales,
    'report-receipts': ReportsAccess.sales,
    'report-sales-by-modifier': ReportsAccess.sales,
    'report-discounts': ReportsAccess.staff,
    'report-taxes': ReportsAccess.taxes,
    'report-income': ReportsAccess.finance,
    // the owner's end of day (GET /api/owner/eod, POST /api/owner/eod/run): top management with the owner-report permission
    'owner-eod': ['OWNER_REPORT_VIEW'],
    // reached through the Reports hub only (each with the category the hub shows it under)
    'report-daily': ReportsAccess.daily,
    'report-top-products': ReportsAccess.sales,
    'report-monthly': ReportsAccess.sales,
    'report-stock-movements': ReportsAccess.inventory,
    'report-profit-loss': ReportsAccess.profit,
    'report-cogs': ReportsAccess.profit,
    'report-purchase-cost': ReportsAccess.profit,
    // 5b Finance (3 levels: this menu shows when ANY entry does; Expenses and Other Income open with their own _VIEW, see FinancialAccess).
    // They used to sit under Reports.
    'expenses': FinancialAccess.expensesView,
    'other-income': FinancialAccess.incomeView,
    // 6 Items / Catalog (3 levels, like Inventory: the menu shows when ANY entry below does; a screen opens with its _VIEW; its sensitive
    // actions are separate permissions, see CatalogAccess). "Add Item" is a shortcut to the item form, so it is opened by the CREATE action,
    // not by a view.
    'items': ['CATALOG_ITEMS_VIEW'],
    'add-item': ['CATALOG_ITEMS_CREATE'],
    'categories': ['CATALOG_CATEGORIES_VIEW'],
    'modifiers': ['CATALOG_MODIFIERS_VIEW'],
    // the modifier form, opened from the Modifiers list
    'create-modifier': ['CATALOG_MODIFIERS_CREATE'],
    // unit writes need CATALOG_UNITS_CREATE / _EDIT
    'units': ['CATALOG_UNITS_VIEW'],
    'discounts': ['CATALOG_DISCOUNTS_VIEW'],
    // 7 Employees & Identity (3 levels: this menu shows when ANY entry does; the Employee List, User Accounts and Roles open with their own _VIEW and the
    // Permission Catalog with its own right, see HrAccess / UserAccess)
    'employeelist': HrAccess.employeesView,
    'useraccount': UserAccess.usersView,
    'accessRole': UserAccess.rolesView,
    'permission': UserAccess.catalogView,
    // 8 Customers
    // (3 levels: this menu shows when ANY entry does; the list opens with its _VIEW, Add Customer with the CREATE action, and the sensitive
    // actions are separate permissions, see CustomersAccess)
    'customers': CustomersAccess.list,
    'add-customer': CustomersAccess.create,
    // the rewards catalogue, opened from Settings
    'rewards': CustomersAccess.rewards,
    // 9-10 Dining & Tickets (3 levels, like Inventory: this menu shows when ANY entry does - Held Tickets above included; a screen opens with its
    // _VIEW; its sensitive actions are separate permissions, see DiningAccess). "Add Table" and "Needs a store" are shortcuts opened by the
    // EDIT / ASSIGN_STORE action, not by a view.
    'tables': DiningAccess.tables,
    'add-table': DiningAccess.addTable,
    // tickets, tables and reservations nobody has placed in a store yet (owners and managers)
    'needs-store': DiningAccess.needsStore,
    'reservations': DiningAccess.reservations,
    // 11 Shifts & Cash (3 levels, like Inventory: this menu shows when ANY entry does; a screen opens with its _VIEW; its sensitive actions are
    // separate permissions, see ShiftAccess). The X and Z reports used to be reachable only through the (unlinked) Reports hub.
    'shifts': ShiftAccess.current,
    'shift-history': ShiftAccess.history,
    'report-x': ShiftAccess.xReport,
    'report-z': ShiftAccess.zReport,
    // this device's register, and the stores and registers list (also reachable from Settings)
    'register-device': ShiftAccess.registers,
    'stores-registers': ShiftAccess.registers,
    // the connected devices (names, status, terminate): the same view right as the registers; renaming and terminating need their own
    'devices': ShiftAccess.registers,
    // 12 Settings (3 levels: the menu opens with ANY category _VIEW; the hub then shows each category by its own _VIEW, and a field or button
    // needs its action permission - see SettingsAccess)
    'settings': SettingsAccess.menu,
    // company and per-store settings (limits, receipt header, alert hours ...)
    'store-settings': SettingsAccess.storeValues,
    // POS settings, opened from Settings (the hub shows it with the POS category's view or manage right)
    'pos-settings': <String>[SettingsAccess.posView, SettingsAccess.posManage],
  };

  /// Entries every signed-in user sees: "My account & device" (their own account and password, language and appearance, this
  /// device's printer). Company, store, limits, roles and modules stay behind the Settings permissions (a category `_VIEW`).
  /// "No access" is where a page the user may not open sends them, so it can never itself be refused.
  static const Set<String> everyone = <String>{'my-account', 'no-access'};

  /// May [user] open the drawer entry [routeName]? An entry not listed here is hidden (a new page must be mapped on purpose).
  static bool canOpen(
    final User? user,
    final String routeName, {
    final bool showPosDeviceControls = true,
  }) {
    if (everyone.contains(routeName)) return user != null;
    if (!showPosDeviceControls) {
      if (routeName == 'register-device' || routeName == 'devices') return false;
      if (routeName == 'stores-registers' && !(user?.hasModule(ModuleKeys.selfServiceBranches) ?? false)) {
        return false;
      }
    }
    if (routeName == 'stores-registers') {
      final bool allowed = (user?.hasModule(ModuleKeys.selfServiceTerminals) ?? false) ||
          (user?.hasModule(ModuleKeys.selfServiceBranches) ?? false);
      if (!allowed) return false;
    }
    final String? module = FeatureGate.moduleForRoute(routeName);
    if (module != null && !(user?.hasModule(module) ?? false)) return false;
    final List<String>? needed = route[routeName];
    if (needed == null) return false;
    return Permissions.hasAny(user, needed);
  }
}
