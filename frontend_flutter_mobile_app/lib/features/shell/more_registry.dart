import 'package:flutter/material.dart';

import '../../l10n/generated/app_localizations.dart';
import '../finance/models/finance_models.dart';
import '../finance/screens/finance_entries_screen.dart';
import '../inventory/screens/daily_purchases_screen.dart';
import '../inventory/screens/inventory_counts_screen.dart';
import '../inventory/screens/inventory_history_screen.dart';
import '../inventory/screens/inventory_hub_screen.dart';
import '../inventory/screens/inventory_summary_screen.dart';
import '../inventory/screens/inventory_valuation_screen.dart';
import '../inventory/screens/productions_screen.dart';
import '../inventory/screens/purchase_orders_screen.dart';
import '../inventory/screens/stock_adjustments_screen.dart';
import '../inventory/screens/suppliers_screen.dart';
import '../inventory/screens/transfer_orders_screen.dart';
import '../pos/screens/category_management_screen.dart';
import '../pos/screens/customer_management_screen.dart';
import '../pos/screens/discount_management_screen.dart';
import '../pos/screens/employee_management_screen.dart';
import '../pos/screens/item_management_screen.dart';
import '../pos/screens/modifier_management.dart';
import '../pos/screens/needs_store_screen.dart';
import '../pos/screens/order_audit_log_screen.dart';
import '../pos/screens/permission_screen.dart';
import '../pos/screens/pos_settings_screen.dart';
import '../pos/screens/reservation_list_screen.dart';
import '../pos/screens/rewards_management_screen.dart';
import '../pos/screens/role_management_screen.dart';
import '../pos/screens/settings_modules_screen.dart';
import '../pos/screens/shift_history_screen.dart';
import '../pos/screens/shift_screen.dart';
import '../pos/screens/store_settings_screen.dart';
import '../pos/screens/table_management_screen.dart';
import '../pos/screens/unit_management_screen.dart';
import '../pos/screens/user_account_screen.dart';
import '../reports/screens/reports_hub_screen.dart';

/// A label read from the app's translations (the registry is built before any [BuildContext] exists).
typedef MoreLabel = String Function(AppLocalizations l10n);

/// Something the More page lists inside a section: a single [MoreEntry] or a [MoreGroup] of them.
sealed class MoreItem {
  const MoreItem();

  /// Every route this item leads to, in order.
  Iterable<String> get routes;
}

/// One destination; [route] is the key of `DrawerPermissions.route` (the POS app's drawer uses the same names), [page] the screen it
/// opens.
class MoreEntry extends MoreItem {
  const MoreEntry(this.route, this.icon, this.label, this.page);

  final String route;
  final IconData icon;
  final MoreLabel label;
  final WidgetBuilder page;

  @override
  Iterable<String> get routes => <String>[route];
}

/// A collapsible group of entries (Shifts, Items, ...). [id] keys it.
class MoreGroup extends MoreItem {
  const MoreGroup(this.id, this.icon, this.label, this.entries);

  final String id;
  final IconData icon;
  final MoreLabel label;
  final List<MoreEntry> entries;

  @override
  Iterable<String> get routes => entries.map((final MoreEntry e) => e.route);
}

/// A top-level section with a fixed (never collapsible) header.
class MoreSection {
  const MoreSection(this.id, this.label, this.items);

  final String id;
  final MoreLabel label;
  final List<MoreItem> items;

  Iterable<String> get routes => items.expand((final MoreItem i) => i.routes);
}

/// The More tab's menu, as data: the same four sections as the POS app's drawer (Operations, Inventory & Catalog, Reports & Finance,
/// Administration; `frontend-flutter-pos/lib/features/pos/screens/drawer_registry.dart`), rendered with the same progressive disclosure
/// (see `MorePage`): what the user may not open is left out, a group left with one entry shows as that entry, and the group of the page
/// opened last opens by itself.
///
/// What the bottom bar already holds (Home, Register, Held Tickets, Receipts) is not repeated here. Every destination is listed once.
class MoreRegistry {
  const MoreRegistry._();

  static final List<MoreSection> sections = <MoreSection>[
    MoreSection('operations', (l) => l.drawerSectionOperations, <MoreItem>[
      MoreGroup('shifts', Icons.storefront_outlined, (l) => l.navShifts, <MoreEntry>[
        MoreEntry('shifts', Icons.lock_open_rounded, (l) => l.posDrawerManageShift, (_) => const ShiftScreen()),
        MoreEntry('shift-history', Icons.history_rounded, (l) => l.posDrawerShiftHistory, (_) => const ShiftHistoryScreen()),
      ]),
      MoreGroup('dining', Icons.table_restaurant_outlined, (l) => l.navTables, <MoreEntry>[
        MoreEntry('tables', Icons.list_alt_rounded, (l) => l.posDrawerTableList, (_) => const TableManagementScreen()),
        MoreEntry('reservations', Icons.event_seat_rounded, (l) => l.navReservations, (_) => const ReservationListScreen()),
        MoreEntry('needs-store', Icons.place_outlined, (l) => l.needsStoreTitle, (_) => const NeedsStoreScreen()),
      ]),
      MoreGroup('customers', Icons.people_outline, (l) => l.navCustomers, <MoreEntry>[
        MoreEntry('customers', Icons.list_alt_rounded, (l) => l.posDrawerCustomerList, (_) => const CustomerManagementScreen()),
        MoreEntry('rewards', Icons.card_giftcard_outlined, (l) => l.rewardsManagementTitle, (_) => const RewardsManagementScreen()),
      ]),
      MoreEntry('order-audit-log', Icons.fact_check_outlined, (l) => l.posDrawerOrderAuditLog, (_) => const OrderAuditLogScreen()),
    ]),
    MoreSection('inventory-catalog', (l) => l.drawerSectionInventoryCatalog, <MoreItem>[
      MoreGroup('inventory-management', Icons.inventory_2_outlined, (l) => l.posDrawerInventoryManagement, <MoreEntry>[
        MoreEntry('inventory', Icons.search_rounded, (l) => l.posDrawerStockLookup, (_) => const InventoryHubScreen()),
        MoreEntry('purchase-orders', Icons.shopping_cart_outlined, (l) => l.posDrawerPurchaseOrders, (_) => const PurchaseOrdersScreen()),
        MoreEntry('suppliers', Icons.local_shipping_outlined, (l) => l.posDrawerSuppliers, (_) => const SuppliersScreen()),
        MoreEntry('transfer-orders', Icons.swap_horiz_rounded, (l) => l.posDrawerTransferOrders, (_) => const TransferOrdersScreen()),
        MoreEntry('stock-adjustments', Icons.tune_rounded, (l) => l.posDrawerStockAdjustments, (_) => const StockAdjustmentsScreen()),
        MoreEntry('inventory-counts', Icons.playlist_add_check_rounded, (l) => l.posDrawerInventoryCounts, (_) => const InventoryCountsScreen()),
        MoreEntry('productions', Icons.precision_manufacturing_outlined, (l) => l.posDrawerProductions, (_) => const ProductionsScreen()),
        MoreEntry('inventory-history', Icons.history_rounded, (l) => l.posDrawerInventoryHistory, (_) => const InventoryHistoryScreen()),
        MoreEntry('inventory-valuation', Icons.attach_money_rounded, (l) => l.posDrawerInventoryValuation,
            (_) => const InventoryValuationScreen()),
        MoreEntry('daily-purchases', Icons.shopping_basket_outlined, (l) => l.posDrawerDailyPurchases, (_) => const DailyPurchasesScreen()),
        MoreEntry('inventory-summary', Icons.insights_outlined, (l) => l.posDrawerInventorySummary, (_) => const InventorySummaryScreen()),
      ]),
      MoreGroup('items', Icons.sell_outlined, (l) => l.navItems, <MoreEntry>[
        MoreEntry('items', Icons.list_alt_rounded, (l) => l.posDrawerItemList, (_) => const ItemManagementScreen()),
        MoreEntry('categories', Icons.category_outlined, (l) => l.navCategories, (_) => const CategoryManagementScreen()),
        MoreEntry('modifiers', Icons.tune_rounded, (l) => l.posDrawerModifiers, (_) => const ModifierManagement()),
        MoreEntry('units', Icons.straighten_rounded, (l) => l.posDrawerUnits, (_) => const UnitManagementScreen()),
        MoreEntry('discounts', Icons.percent_rounded, (l) => l.posDrawerDiscounts, (_) => const DiscountManagementScreen()),
      ]),
    ]),
    MoreSection('reports-finance', (l) => l.drawerSectionReportsFinance, <MoreItem>[
      // the hub lists every report the user may open (by category)
      MoreEntry('reports', Icons.show_chart, (l) => l.navReports, (_) => const ReportsHubScreen()),
      MoreGroup('finance', Icons.account_balance_wallet_outlined, (l) => l.navFinance, <MoreEntry>[
        MoreEntry('expenses', Icons.receipt_long_outlined, (l) => l.financeExpensesTitle,
            (_) => const FinanceEntriesScreen(kind: FinanceKind.expense)),
        MoreEntry('other-income', Icons.savings_outlined, (l) => l.financeOtherIncomeTitle,
            (_) => const FinanceEntriesScreen(kind: FinanceKind.income)),
      ]),
    ]),
    MoreSection('administration', (l) => l.drawerSectionAdministration, <MoreItem>[
      MoreGroup('employees', Icons.badge_outlined, (l) => l.posDrawerEmployees, <MoreEntry>[
        MoreEntry('employeelist', Icons.toc_rounded, (l) => l.posDrawerEmployeesList, (_) => const EmployeeManagementScreen()),
        MoreEntry('useraccount', Icons.account_box, (l) => l.posDrawerUserAccount, (_) => const UserAccountScreen()),
        MoreEntry('accessRole', Icons.accessibility_new, (l) => l.posDrawerRole, (_) => const RoleManagementScreen()),
        MoreEntry('permission', Icons.paste_rounded, (l) => l.posDrawerPermission, (_) => const PermissionScreen()),
      ]),
      MoreGroup('settings', Icons.settings_outlined, (l) => l.navSettings, <MoreEntry>[
        MoreEntry('settings', Icons.tune_rounded, (l) => l.settingsTitle, (_) => const SettingsModulesScreen()),
        MoreEntry('pos-settings', Icons.point_of_sale_outlined, (l) => l.settingsPosSettings, (_) => const PosSettingsScreen()),
        MoreEntry('store-settings', Icons.storefront_outlined, (l) => l.storeSettingsTitle, (_) => const StoreSettingsScreen()),
      ]),
    ]),
  ];

  /// Every route the More page can lead to, in order.
  static Iterable<String> get routes => sections.expand((final MoreSection s) => s.routes);

  /// The group holding [route], or null for a top-level entry / a route the page does not list.
  static MoreGroup? groupOf(final String route) {
    for (final MoreSection s in sections) {
      for (final MoreItem i in s.items) {
        if (i is MoreGroup && i.entries.any((final MoreEntry e) => e.route == route)) return i;
      }
    }
    return null;
  }
}
