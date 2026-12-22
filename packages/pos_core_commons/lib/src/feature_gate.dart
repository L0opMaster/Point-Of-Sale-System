/// Vendor-controlled licensed feature module keys (mirrors backend `FeatureModuleService`).
class ModuleKeys {
  const ModuleKeys._();

  static const String inventory = 'INVENTORY';
  static const String purchasing = 'PURCHASING';
  static const String finance = 'FINANCE';
  static const String customersLoyalty = 'CUSTOMERS_LOYALTY';
  static const String hrEmployees = 'HR_EMPLOYEES';
  static const String kitchenDisplay = 'KITCHEN_DISPLAY';
  static const String diningWaiter = 'DINING_WAITER';
  static const String qrMenu = 'QR_MENU';
  static const String selfServiceTerminals = 'SELF_SERVICE_TERMINALS';
  static const String selfServiceBranches = 'SELF_SERVICE_BRANCHES';
  static const String auditLogs = 'AUDIT_LOGS';

  static const List<String> all = <String>[
    inventory,
    purchasing,
    finance,
    customersLoyalty,
    hrEmployees,
    kitchenDisplay,
    diningWaiter,
    qrMenu,
    selfServiceTerminals,
    selfServiceBranches,
    auditLogs,
  ];
}

/// Zero-execution client feature-module gate shared across Admin Web, POS Desktop,
/// Mobile App, Waiter App, and Kitchen Display.
///
/// When `SUPER_ADMIN` switches a module OFF, [isEnabled] returns `false` so UI screens,
/// providers, timers, and WebSocket listeners never mount or execute code for that module.
class FeatureGate {
  const FeatureGate._();

  /// Returns `true` when [moduleKey] is active for the current session.
  ///
  /// - `SUPER_ADMIN` always bypasses module switches so the vendor can inspect/maintain everything.
  /// - When [enabledModules] is `null` (an older backend that doesn't send `enabledModules`),
  ///   defaults to `true` for graceful backwards compatibility.
  static bool isEnabled(
    final Iterable<String>? enabledModules,
    final String? moduleKey, {
    final bool isSuperAdmin = false,
  }) {
    if (moduleKey == null || moduleKey.isEmpty) return true;
    if (isSuperAdmin) return true;
    if (enabledModules == null) return true;
    final target = moduleKey.toUpperCase();
    for (final m in enabledModules) {
      if (m.toUpperCase() == target) return true;
    }
    return false;
  }

  /// Returns `true` if ANY of [moduleKeys] is enabled.
  static bool isAnyEnabled(
    final Iterable<String>? enabledModules,
    final Iterable<String> moduleKeys, {
    final bool isSuperAdmin = false,
  }) {
    for (final k in moduleKeys) {
      if (isEnabled(enabledModules, k, isSuperAdmin: isSuperAdmin)) return true;
    }
    return false;
  }

  /// Canonical route -> owning module key map across Admin Web, POS Desktop, and Mobile App.
  /// Returns `null` for Always-ON Core POS / Settings / Access Control routes.
  static String? moduleForRoute(final String route) {
    switch (route) {
      // Inventory
      case 'inventory':
      case 'transfer-orders':
      case 'transfer-form':
      case 'stock-adjustments':
      case 'adjustment-form':
      case 'inventory-counts':
      case 'productions':
      case 'production-form':
      case 'inventory-history':
      case 'inventory-valuation':
      case 'inventory-summary':
      case 'report-stock-movements':
        return ModuleKeys.inventory;
      // Purchasing
      case 'purchase-orders':
      case 'purchase-order-form':
      case 'suppliers':
      case 'daily-purchases':
      case 'report-purchase-cost':
        return ModuleKeys.purchasing;
      // Finance
      case 'expenses':
      case 'expense-form':
      case 'other-income':
      case 'income-form':
      case 'report-profit-loss':
      case 'report-income':
      case 'report-cogs':
      case 'owner-eod':
        return ModuleKeys.finance;
      // Customers & Loyalty
      case 'customers':
      case 'add-customer':
      case 'customer-form':
      case 'rewards':
      case 'recurring-invoices':
        return ModuleKeys.customersLoyalty;
      // HR & Employees (decoupled from User Account / Role / Permission)
      case 'employeelist':
      case 'employee-form':
      case 'payroll':
      case 'payroll-runs':
      case 'departments':
      case 'positions':
      case 'employee-expenses':
      case 'employee-advances':
        return ModuleKeys.hrEmployees;
      // Dining & Waiter
      case 'open-tickets':
      case 'tables':
      case 'add-table':
      case 'needs-store':
      case 'reservations':
        return ModuleKeys.diningWaiter;
      // Kitchen Display
      case 'kitchen':
      case 'kitchen-display':
        return ModuleKeys.kitchenDisplay;
      // QR Menu
      case 'qr-menu':
      case 'qr-settings':
        return ModuleKeys.qrMenu;
      // Self-Service Branches (note: Admin Web's combined 'stores-registers' route
      // requires SELF_SERVICE_TERMINALS || SELF_SERVICE_BRANCHES, checked via
      // FeatureGate.isAnyEnabled in NavRegistry rather than a single-module route)
      case 'stores-branches':
        return ModuleKeys.selfServiceBranches;
      // Self-Service Terminal / Device Management
      case 'register-device':
      case 'devices':
        return ModuleKeys.selfServiceTerminals;
      // Activity & Security Audit Logs (vendor-controlled)
      case 'audit-logs':
        return ModuleKeys.auditLogs;
      default:
        return null;
    }
  }
}
