// The named routes of the app: the pages inside the drawer shell, their permission guard, and the landing page after sign-in.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frontend_flutter_pos/features/pos/screens/create_modifier.dart';
import 'package:frontend_flutter_pos/features/pos/screens/employee_management_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/modifier_management.dart';
import 'package:frontend_flutter_pos/features/pos/screens/permission_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/role_management_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/user_account_screen.dart';
import 'core/models/auth_models.dart';
import 'core/navigation/register_navigation.dart';
import 'features/finance/models/finance_models.dart';
import 'features/finance/screens/finance_entries_screen.dart';
import 'features/finance/screens/owner_eod_screen.dart';
import 'features/home/app_landing.dart';
import 'features/home/screens/home_dashboard_screen.dart';
import 'features/home/screens/no_access_screen.dart';
import 'features/home/widgets/route_guard.dart';
import 'features/inventory/screens/daily_purchases_screen.dart';
import 'features/inventory/screens/inventory_counts_screen.dart';
import 'features/inventory/screens/inventory_history_screen.dart';
import 'features/inventory/screens/inventory_hub_screen.dart';
import 'features/inventory/screens/inventory_summary_screen.dart';
import 'features/inventory/screens/inventory_valuation_screen.dart';
import 'features/inventory/screens/productions_screen.dart';
import 'features/inventory/screens/purchase_orders_screen.dart';
import 'features/inventory/screens/stock_adjustments_screen.dart';
import 'features/inventory/screens/suppliers_screen.dart';
import 'features/inventory/screens/transfer_orders_screen.dart';
import 'features/pos/screens/category_management_screen.dart';
import 'features/pos/screens/create_table.dart';
import 'features/pos/screens/customer_management_screen.dart';
import 'features/pos/screens/device_management_screen.dart';
import 'features/pos/screens/discount_management_screen.dart';
import 'features/pos/screens/drawer_permissions.dart';
import 'features/pos/screens/drawer_shell.dart';
import 'features/pos/screens/item_management_screen.dart';
import 'features/pos/screens/needs_store_screen.dart';
import 'features/pos/screens/open_ticket_page.dart';
import 'features/pos/screens/order_audit_log_screen.dart';
import 'features/pos/screens/pos_screen.dart';
import 'features/pos/screens/pos_settings_screen.dart';
import 'features/pos/screens/receipts_screen.dart';
import 'features/pos/screens/register_device_screen.dart';
import 'features/pos/screens/reservation_list_screen.dart';
import 'features/pos/screens/rewards_management_screen.dart';
import 'features/pos/screens/settings_modules_screen.dart';
import 'features/pos/screens/shift_history_screen.dart';
import 'features/pos/screens/shift_screen.dart';
import 'features/pos/screens/store_settings_screen.dart';
import 'features/pos/screens/stores_registers_screen.dart';
import 'features/pos/screens/table_management_screen.dart';
import 'features/pos/screens/unit_management_screen.dart';
import 'features/pos/screens/x_report_screen.dart';
import 'features/pos/screens/z_report_select_screen.dart';
import 'features/pos/widgets/device_binding_gate.dart';
import 'features/reports/screens/cashier_performance_screen.dart';
import 'features/reports/screens/category_performance_screen.dart';
import 'features/reports/screens/cogs_report_screen.dart';
import 'features/reports/screens/daily_report_screen.dart';
import 'features/reports/screens/discounts_screen.dart';
import 'features/reports/screens/income_report_screen.dart';
import 'features/reports/screens/monthly_sales_screen.dart';
import 'features/reports/screens/payment_mix_screen.dart';
import 'features/reports/screens/profit_loss_screen.dart';
import 'features/reports/screens/purchase_cost_screen.dart';
import 'features/reports/screens/reports_hub_screen.dart';
import 'features/reports/screens/sales_by_item_screen.dart';
import 'features/reports/screens/sales_by_modifier_screen.dart';
import 'features/reports/screens/sales_report_screen.dart';
import 'features/reports/screens/sales_summary_report_screen.dart';
import 'features/reports/screens/stock_movement_screen.dart';
import 'features/reports/screens/taxes_screen.dart';
import 'features/reports/screens/top_products_screen.dart';

/// Every page that opens inside [DrawerShell] (so it has the drawer), by route. Each one must have a rule in [DrawerPermissions.route]
/// (or be open to everyone): a test checks it, so a new page cannot slip in unguarded.
final Map<String, WidgetBuilder> shellRoutes = <String, WidgetBuilder>{
  // where managers and owners land; top management may use it on any device (see DeviceBindingGate.allowTopManagement)
  '/home': (final BuildContext context) => const DeviceBindingGate(allowTopManagement: true, child: HomeDashboardScreen()),
  '/no-access': (final BuildContext context) => const NoAccessScreen(),
  '/settings': (final BuildContext context) => const SettingsModulesScreen(),
  '/my-account': (final BuildContext context) =>
      const SettingsModulesScreen(deviceOnly: true),
  '/pos-settings': (final BuildContext context) => const PosSettingsScreen(),
  '/store-settings': (final BuildContext context) => const StoreSettingsScreen(),
  '/register-device': (final BuildContext context) =>
      const RegisterDeviceScreen(),
  '/stores-registers': (final BuildContext context) =>
      const StoresRegistersScreen(),
  '/devices': (final BuildContext context) => const DeviceManagementScreen(),
  '/customers': (final BuildContext context) =>
      const CustomerManagementScreen(),
  '/rewards': (final BuildContext context) => const RewardsManagementScreen(),
  '/add-customer': (final BuildContext context) => const CustomerFormScreen(),
  '/open-tickets': (final BuildContext context) => const OpenTicketPage(),
  '/receipts': (final BuildContext context) => const ReceiptsScreen(),
  '/order-audit-log': (final BuildContext context) =>
      const OrderAuditLogScreen(),
  '/shifts': (final BuildContext context) => const DeviceBindingGate(child: ShiftScreen()),
  '/shift-history': (final BuildContext context) => const ShiftHistoryScreen(),
  '/tables': (final BuildContext context) => const TableManagementScreen(),
  '/add-table': (final BuildContext context) => const CreateTable(),
  '/needs-store': (final BuildContext context) => const NeedsStoreScreen(),
  '/reservations': (final BuildContext context) =>
      const ReservationListScreen(),
  // ── Item management (full CRUD) ──
  '/items': (final BuildContext context) => const ItemManagementScreen(),
  '/add-item': (final BuildContext context) => const ProductFormScreen(
        isEdit: false,
      ),
  '/categories': (final BuildContext context) =>
      const CategoryManagementScreen(),
  '/modifiers': (final BuildContext context) => const ModifierManagement(),
  '/create-modifier': (final BuildContext context) => const CreateModifier(),
  '/units': (final BuildContext context) => const UnitManagementScreen(),
  '/discounts': (final BuildContext context) =>
      const DiscountManagementScreen(),
  // ── Inventory Management ──
  '/inventory': (final BuildContext context) => const InventoryHubScreen(),
  '/purchase-orders': (final BuildContext context) =>
      const PurchaseOrdersScreen(),
  '/transfer-orders': (final BuildContext context) =>
      const TransferOrdersScreen(),
  '/stock-adjustments': (final BuildContext context) =>
      const StockAdjustmentsScreen(),
  '/inventory-counts': (final BuildContext context) =>
      const InventoryCountsScreen(),
  '/productions': (final BuildContext context) => const ProductionsScreen(),
  '/suppliers': (final BuildContext context) => const SuppliersScreen(),
  '/inventory-history': (final BuildContext context) =>
      const InventoryHistoryScreen(),
  '/inventory-valuation': (final BuildContext context) =>
      const InventoryValuationScreen(),
  '/inventory-summary': (final BuildContext context) =>
      const InventorySummaryScreen(),
  '/daily-purchases': (final BuildContext context) =>
      const DailyPurchasesScreen(),
  // ── Reports ──
  '/reports': (final BuildContext context) => const ReportsHubScreen(),
  '/report-sales-summary': (final BuildContext context) =>
      const SalesSummaryReportScreen(),
  '/report-sales-by-item': (final BuildContext context) =>
      const SalesByItemScreen(),
  '/report-sales-by-category': (final BuildContext context) =>
      const CategoryPerformanceScreen(),
  '/report-sales-by-employee': (final BuildContext context) =>
      const CashierPerformanceScreen(),
  '/report-sales-by-payment-type': (final BuildContext context) =>
      const PaymentMixScreen(),
  '/report-receipts': (final BuildContext context) => const SalesReportScreen(),
  '/report-daily': (final BuildContext context) => const DailyReportScreen(),
  // the reports that are only reachable through the Reports hub: shell routes too, so the shell store bar is on them
  '/report-x': (final BuildContext context) => const XReportScreen(),
  '/report-z': (final BuildContext context) => const ZReportSelectScreen(),
  '/report-top-products': (final BuildContext context) => const TopProductsScreen(),
  '/report-monthly': (final BuildContext context) => const MonthlySalesScreen(),
  '/report-stock-movements': (final BuildContext context) => const StockMovementScreen(),
  '/report-sales-by-modifier': (final BuildContext context) =>
      const SalesByModifierScreen(),
  '/report-discounts': (final BuildContext context) => const DiscountsScreen(),
  '/report-taxes': (final BuildContext context) => const TaxesScreen(),
  // ── Profit & costs (Owner / Manager; the backend enforces it too) ──
  '/report-profit-loss': (final BuildContext context) =>
      const ProfitLossScreen(),
  '/report-income': (final BuildContext context) => const IncomeReportScreen(),
  '/owner-eod': (final BuildContext context) => const OwnerEodScreen(),
  '/report-cogs': (final BuildContext context) => const CogsReportScreen(),
  '/report-purchase-cost': (final BuildContext context) =>
      const PurchaseCostScreen(),
  '/expenses': (final BuildContext context) =>
      const FinanceEntriesScreen(kind: FinanceKind.expense),
  '/other-income': (final BuildContext context) =>
      const FinanceEntriesScreen(kind: FinanceKind.income),

  // --- employee ---
  '/employeelist': (final BuildContext context) =>
      const EmployeeManagementScreen(),
  '/useraccount': (final BuildContext context) => const UserAccountScreen(),
  '/accessRole': (final BuildContext context) => const RoleManagementScreen(),
  '/permission': (final BuildContext context) => const PermissionScreen(),
};

/// [shellRoutes], each page behind [RouteGuard]. The shell swaps pages without the navigator (drawer picks, Settings sub-pages, report
/// drill-downs), so the guard sits on the page itself rather than only in [generateShellRoute].
final Map<String, WidgetBuilder> guardedShellRoutes = <String, WidgetBuilder>{
  for (final MapEntry<String, WidgetBuilder> e in shellRoutes.entries)
    e.key: (final BuildContext context) => RouteGuard(route: e.key, child: e.value(context)),
};

/// `onGenerateRoute` for the shell pages: a page the user may not open ([RouteAccess.canOpen]) opens the shell on "No access" instead,
/// before anything of the page is built.
Route<void>? generateShellRoute(final RouteSettings settings, final User? user) {
  final String? name = settings.name;
  if (name == null || !shellRoutes.containsKey(name)) return null;
  final String initial = RouteAccess.canOpen(
    user,
    name,
    showPosDeviceControls: user?.showPosDeviceControls ?? true,
  )
      ? name
      : AppLanding.noAccess;
  return PageRouteBuilder<void>(
    settings: settings,
    // No transition: the shell replaces the POS view instantly.
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (context, _, __) => DrawerShell(
      initialRoute: initial,
      routes: guardedShellRoutes,
    ),
  );
}

/// The app's first page for a signed-in user: the Register for staff, otherwise the shell on their landing page (the Dashboard for
/// managers and owners). It follows the user's permissions, and tells [RegisterNavigation] what it shows.
class LandingRoot extends ConsumerWidget {
  const LandingRoot({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String route = ref.watch(landingRouteProvider);
    RegisterNavigation.rootRoute = route;
    if (route == RegisterNavigation.registerRoute) {
      // The cart and the shift controls stay closed to a device that is not bound to a register (see DeviceBindingGate).
      return const DeviceBindingGate(child: PosScreen());
    }
    return DrawerShell(key: ValueKey<String>('landing:$route'), initialRoute: route, routes: guardedShellRoutes);
  }
}
