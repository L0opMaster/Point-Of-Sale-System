import 'package:flutter/material.dart';

import '../../../l10n/generated/app_localizations.dart';

/// A label read from the app's translations (the registry is built before any [BuildContext] exists).
typedef DrawerLabel = String Function(AppLocalizations l10n);

/// Something the drawer lists inside a section: a single [DrawerEntry] or a [DrawerGroup] of them.
sealed class DrawerItem {
  const DrawerItem();

  /// Every route this item leads to, in drawer order.
  Iterable<String> get routes;
}

/// One tappable destination; [route] is the named route without the slash (the key of `DrawerPermissions.route`).
class DrawerEntry extends DrawerItem {
  const DrawerEntry(this.route, this.icon, this.label);

  final String route;
  final IconData icon;
  final DrawerLabel label;

  @override
  Iterable<String> get routes => <String>[route];
}

/// A collapsible group of entries (Reports, Items, ...). [id] keys its expanded state.
class DrawerGroup extends DrawerItem {
  const DrawerGroup(this.id, this.icon, this.label, this.entries);

  final String id;
  final IconData icon;
  final DrawerLabel label;
  final List<DrawerEntry> entries;

  @override
  Iterable<String> get routes => entries.map((final DrawerEntry e) => e.route);
}

/// A top-level drawer section with a fixed (never collapsible) header.
class DrawerSection {
  const DrawerSection(this.id, this.label, this.items);

  final String id;
  final DrawerLabel label;
  final List<DrawerItem> items;

  Iterable<String> get routes => items.expand((final DrawerItem i) => i.routes);
}

/// The drawer's whole menu, as data: four sections (Operations, Inventory & Catalog, Reports & Finance, Administration), each holding entries
/// and groups. The drawer renders it with progressive disclosure (see `PosDrawer`): what the user may not open is left out, a group left with
/// one entry shows as that entry, and the group of the page on screen opens by itself.
///
/// Every destination is listed ONCE: the X and Z reports live under Shifts & Cash, the receipts list under Receipts (the Reports hub still
/// lists every report). "My account & device" and Logout sit below the sections, for everyone.
class DrawerRegistry {
  const DrawerRegistry._();

  static final List<DrawerSection> sections = <DrawerSection>[
    DrawerSection('operations', (l) => l.drawerSectionOperations, <DrawerItem>[
      DrawerEntry('home', Icons.space_dashboard_rounded, (l) => l.navHome),
      DrawerEntry('pos', Icons.point_of_sale_rounded, (l) => l.posDrawerRegister),
      // Held Tickets, Tables and Reservations are one menu: "Dining & Tickets"
      DrawerGroup('dining', Icons.table_restaurant_rounded, (l) => l.navDiningTickets, <DrawerEntry>[
        DrawerEntry('open-tickets', Icons.history_rounded, (l) => l.posDrawerHeldTickets),
        DrawerEntry('tables', Icons.list_alt_rounded, (l) => l.posDrawerTableList),
        DrawerEntry('add-table', Icons.add_box_outlined, (l) => l.posDrawerAddTable),
        DrawerEntry('needs-store', Icons.place_outlined, (l) => l.needsStoreTitle),
        DrawerEntry('reservations', Icons.event_seat_rounded, (l) => l.navReservations),
      ]),
      DrawerGroup('receipts', Icons.receipt_long_rounded, (l) => l.navReceipts, <DrawerEntry>[
        DrawerEntry('receipts', Icons.receipt_long_rounded, (l) => l.navReceipts),
        DrawerEntry('order-audit-log', Icons.fact_check_outlined, (l) => l.posDrawerOrderAuditLog),
      ]),
      DrawerGroup('customers', Icons.people_outline_rounded, (l) => l.navCustomers, <DrawerEntry>[
        DrawerEntry('customers', Icons.list_alt_rounded, (l) => l.posDrawerCustomerList),
        DrawerEntry('add-customer', Icons.person_add_alt_1_rounded, (l) => l.posDrawerAddCustomer),
      ]),
      DrawerGroup('shifts', Icons.schedule_rounded, (l) => l.navShiftsCash, <DrawerEntry>[
        DrawerEntry('shifts', Icons.lock_open_rounded, (l) => l.posDrawerManageShift),
        DrawerEntry('shift-history', Icons.history_rounded, (l) => l.posDrawerShiftHistory),
        DrawerEntry('report-x', Icons.receipt_long_rounded, (l) => l.xReportTitle),
        DrawerEntry('report-z', Icons.lock_clock_rounded, (l) => l.zReportTitle),
        DrawerEntry('register-device', Icons.point_of_sale_outlined, (l) => l.registerDeviceTitle),
        DrawerEntry('stores-registers', Icons.store_outlined, (l) => l.storesRegistersTitle),
        DrawerEntry('devices', Icons.phonelink_setup_outlined, (l) => l.deviceMgmtTitle),
      ]),
    ]),
    DrawerSection('inventory-catalog', (l) => l.drawerSectionInventoryCatalog, <DrawerItem>[
      DrawerGroup('inventory-management', Icons.inventory_2_rounded, (l) => l.posDrawerInventoryManagement, <DrawerEntry>[
        DrawerEntry('inventory', Icons.search_rounded, (l) => l.posDrawerStockLookup),
        DrawerEntry('purchase-orders', Icons.shopping_cart_outlined, (l) => l.posDrawerPurchaseOrders),
        DrawerEntry('transfer-orders', Icons.swap_horiz_rounded, (l) => l.posDrawerTransferOrders),
        DrawerEntry('stock-adjustments', Icons.tune_rounded, (l) => l.posDrawerStockAdjustments),
        DrawerEntry('inventory-counts', Icons.playlist_add_check_rounded, (l) => l.posDrawerInventoryCounts),
        DrawerEntry('productions', Icons.precision_manufacturing_outlined, (l) => l.posDrawerProductions),
        DrawerEntry('suppliers', Icons.local_shipping_outlined, (l) => l.posDrawerSuppliers),
        DrawerEntry('inventory-history', Icons.history_rounded, (l) => l.posDrawerInventoryHistory),
        DrawerEntry('inventory-valuation', Icons.attach_money_rounded, (l) => l.posDrawerInventoryValuation),
        DrawerEntry('daily-purchases', Icons.shopping_basket_outlined, (l) => l.posDrawerDailyPurchases),
        DrawerEntry('inventory-summary', Icons.insights_outlined, (l) => l.posDrawerInventorySummary),
      ]),
      DrawerGroup('items', Icons.sell_rounded, (l) => l.navItems, <DrawerEntry>[
        DrawerEntry('items', Icons.list_alt_rounded, (l) => l.posDrawerItemList),
        DrawerEntry('add-item', Icons.add_box_outlined, (l) => l.posDrawerAddItem),
        DrawerEntry('categories', Icons.category_outlined, (l) => l.navCategories),
        DrawerEntry('modifiers', Icons.tune_rounded, (l) => l.posDrawerModifiers),
        DrawerEntry('units', Icons.straighten_rounded, (l) => l.posDrawerUnits),
        DrawerEntry('discounts', Icons.percent_rounded, (l) => l.posDrawerDiscounts),
      ]),
    ]),
    DrawerSection('reports-finance', (l) => l.drawerSectionReportsFinance, <DrawerItem>[
      // the hub lists every report the user may open (by category); the entries below are shortcuts to the main ones
      DrawerGroup('reports', Icons.trending_up_rounded, (l) => l.navReports, <DrawerEntry>[
        DrawerEntry('reports', Icons.dashboard_customize_rounded, (l) => l.navReportsHub),
        DrawerEntry('report-sales-summary', Icons.date_range_rounded, (l) => l.reportsSalesSummary),
        DrawerEntry('report-sales-by-item', Icons.inventory_rounded, (l) => l.reportsSalesByItem),
        DrawerEntry('report-sales-by-category', Icons.category_rounded, (l) => l.reportsSalesByCategory),
        DrawerEntry('report-sales-by-employee', Icons.person_rounded, (l) => l.posDrawerSalesByCashier),
        DrawerEntry('report-sales-by-payment-type', Icons.payment_rounded, (l) => l.reportsSalesByPaymentType),
        DrawerEntry('report-sales-by-modifier', Icons.tune_rounded, (l) => l.posDrawerSalesByModifier),
        DrawerEntry('report-discounts', Icons.discount_rounded, (l) => l.reportsDiscounts),
        DrawerEntry('report-taxes', Icons.request_quote_rounded, (l) => l.reportsTaxes),
        // Income needs the finance view; profit, COGS and purchase cost need the profit view
        DrawerEntry('report-profit-loss', Icons.trending_up_rounded, (l) => l.reportsProfitLossTitle),
        DrawerEntry('report-income', Icons.point_of_sale_rounded, (l) => l.reportsIncomeTitle),
        DrawerEntry('report-cogs', Icons.inventory_2_outlined, (l) => l.reportsCogsTitle),
        DrawerEntry('report-purchase-cost', Icons.local_shipping_outlined, (l) => l.reportsPurchaseCostTitle),
        DrawerEntry('owner-eod', Icons.event_available_outlined, (l) => l.ownerEodTitle),
      ]),
      // Expenses and Other Income are their own menu (they used to sit under Reports)
      DrawerGroup('finance', Icons.account_balance_wallet_outlined, (l) => l.navFinance, <DrawerEntry>[
        DrawerEntry('expenses', Icons.receipt_long_outlined, (l) => l.financeExpensesTitle),
        DrawerEntry('other-income', Icons.savings_outlined, (l) => l.financeOtherIncomeTitle),
      ]),
    ]),
    DrawerSection('administration', (l) => l.drawerSectionAdministration, <DrawerItem>[
      DrawerGroup('employees', Icons.assignment_ind, (l) => l.posDrawerEmployees, <DrawerEntry>[
        DrawerEntry('employeelist', Icons.toc_rounded, (l) => l.posDrawerEmployeesList),
        DrawerEntry('useraccount', Icons.account_box, (l) => l.posDrawerUserAccount),
        DrawerEntry('accessRole', Icons.accessibility_new, (l) => l.posDrawerRole),
        DrawerEntry('permission', Icons.paste_rounded, (l) => l.posDrawerPermission),
      ]),
      DrawerEntry('settings', Icons.settings_outlined, (l) => l.navSettings),
      DrawerEntry('store-settings', Icons.storefront_outlined, (l) => l.storeSettingsTitle),
    ]),
  ];

  /// "My account & device": below the sections, for every signed-in user.
  static final DrawerEntry myAccount = DrawerEntry('my-account', Icons.manage_accounts_outlined, (l) => l.myAccountDeviceTitle);

  /// Every route the drawer can lead to, in drawer order.
  static Iterable<String> get routes => <String>[
        ...sections.expand((final DrawerSection s) => s.routes),
        myAccount.route,
      ];

  /// The group holding [route] (without the slash), or null for a top-level entry / a page the drawer does not list.
  static DrawerGroup? groupOf(final String route) {
    for (final DrawerSection s in sections) {
      for (final DrawerItem i in s.items) {
        if (i is DrawerGroup && i.entries.any((final DrawerEntry e) => e.route == route)) return i;
      }
    }
    return null;
  }
}
