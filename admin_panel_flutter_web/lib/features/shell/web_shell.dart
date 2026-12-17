import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';
import '../audit/audit_log_screen.dart';
import '../auth/account_credentials_dialog.dart';
import '../catalog/catalog_api.dart' show Product;
import '../catalog/categories_screen.dart';
import '../catalog/discounts_screen.dart';
import '../catalog/items_screen.dart';
import '../catalog/modifiers_screen.dart';
import '../catalog/product_form_screen.dart';
import '../catalog/units_screen.dart';
import '../customers/customer_form_screen.dart';
import '../customers/customers_api.dart' show Customer;
import '../customers/customers_screen.dart';
import '../customers/rewards_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../finance/finance_api.dart';
import '../finance/finance_form_screen.dart';
import '../finance/finance_list_screen.dart';
import '../inventory/counts_screen.dart';
import '../inventory/daily_purchases_screen.dart';
import '../inventory/inventory_history_screen.dart';
import '../inventory/inventory_summary_screen.dart';
import '../inventory/inventory_valuation_screen.dart';
import '../inventory/productions_screen.dart';
import '../inventory/purchase_order_form_screen.dart';
import '../inventory/purchase_orders_screen.dart';
import '../inventory/stock_adjustments_screen.dart';
import '../inventory/stock_screen.dart';
import '../inventory/suppliers_screen.dart';
import '../inventory/transfer_form_screen.dart';
import '../inventory/transfers_screen.dart';
import '../access/access_api.dart';
import '../access/permission_catalog_screen.dart';
import '../access/platform_modules_screen.dart';
import '../access/role_audit_screen.dart';
import '../access/role_form_screen.dart';
import '../access/roles_screen.dart';
import '../access/users_screen.dart';
import '../employees/employee_form_screen.dart';
import '../employees/employees_provider.dart';
import '../employees/employees_screen.dart';
import '../operations/devices_screen.dart';
import '../operations/open_tickets_screen.dart';
import '../operations/order_audit_log_screen.dart';
import '../operations/receipts_screen.dart';
import '../operations/reservations_screen.dart';
import '../operations/stores_registers_screen.dart';
import '../operations/tables_screen.dart';
import '../reports/breakdown_reports_screen.dart';
import '../reports/detailed_sales_screen.dart';
import '../reports/owner_eod_screen.dart';
import '../reports/profit_loss_screen.dart';
import '../reports/remaining_reports_screen.dart';
import '../reports/reports_hub_screen.dart';
import '../reports/sales_summary_screen.dart';
import '../reports/shift_reports_screen.dart';
import '../settings/company_settings_screen.dart';
import '../settings/store_settings_screen.dart';
import 'nav_registry.dart';
import 'nav_state.dart';
import 'side_menu.dart';
import 'store_switcher.dart';

/// The signed-in panel: the permanent [SideMenu] on the left, and on the right the App Bar (page title, [StoreSwitcher], the user's menu)
/// over the page. Below [compactBelow] logical pixels of width the menu shrinks to an icon rail; it is never hidden.
class WebShell extends ConsumerStatefulWidget {
  const WebShell({super.key});

  static const double compactBelow = 1100;

  @override
  ConsumerState<WebShell> createState() => _WebShellState();
}

class _WebShellState extends ConsumerState<WebShell> {
  bool _collapsed = false;

  @override
  Widget build(final BuildContext context) {
    final AdminUser? user = ref.watch(currentUserProvider);
    final List<NavSection> sections = NavRegistry.visibleFor(user);
    final String? requested = ref.watch(currentRouteProvider);
    // a page the user may not (or no longer) open falls back to their landing page
    final String? route = requested != null && (NavRegistry.entryOf(requested)?.visibleTo(user) ?? false)
        ? requested
        : NavRegistry.landingFor(user);
    final bool global = ref.watch(allStoresViewProvider);
    final String title = route == NavRegistry.home
        ? DashboardScreen.titleFor(global)
        : (route == null ? 'No access' : NavRegistry.entryOf(route)?.label ?? '');

    return LayoutBuilder(
      builder: (context, constraints) {
        final bool narrow = constraints.maxWidth < WebShell.compactBelow;
        return Scaffold(
          body: Row(
            children: [
              SideMenu(
                sections: sections,
                current: NavRegistry.menuRouteOf(route),
                compact: narrow || _collapsed,
                onToggleCompact: narrow ? null : () => setState(() => _collapsed = !_collapsed),
                onSelect: (r) => ref.read(currentRouteProvider.notifier).state = r,
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: Column(
                  children: [
                    AppBar(
                      automaticallyImplyLeading: false,
                      title: Text(title, key: const ValueKey('page-title'), overflow: TextOverflow.ellipsis),
                      actions: [
                        const StoreSwitcher(),
                        const SizedBox(width: 12),
                        if (user != null) _UserMenu(user: user, compact: constraints.maxWidth < 900),
                        const SizedBox(width: 12),
                      ],
                    ),
                    const Divider(height: 1),
                    Expanded(child: _page(route, ref.watch(formTargetProvider))),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  static Widget _page(final String? route, final Object? target) => switch (route) {
        NavRegistry.home => const DashboardScreen(),
        'reports' => const ReportsHubScreen(),
        'report-sales-summary' => const SalesSummaryScreen(),
        'report-sales-by-item' => const SalesByItemScreen(),
        'report-sales-by-category' => const SalesByCategoryScreen(),
        'report-sales-by-employee' => const SalesByCashierScreen(),
        'report-sales-by-payment-type' => const SalesByPaymentScreen(),
        'report-sales-by-modifier' => const SalesByModifierScreen(),
        'report-discounts' => const DiscountsReportScreen(),
        'report-taxes' => const TaxesReportScreen(),
        'report-income' => const IncomeReportScreen(),
        'report-cogs' => const CogsReportScreen(),
        'report-purchase-cost' => const PurchaseCostReportScreen(),
        'report-daily' => const DailyReportScreen(),
        'report-top-products' => const TopProductsReportScreen(),
        'report-monthly' => const MonthlySalesReportScreen(),
        'report-stock-movements' => const StockMovementsReportScreen(),
        'owner-eod' => const OwnerEodScreen(),
        'report-receipts' => const DetailedSalesScreen(),
        'report-profit-loss' => const ProfitLossScreen(),
        'shift-history' => const ShiftHistoryScreen(),
        'report-x' => const XReportScreen(),
        'report-z' => const ZReportScreen(),
        'stores-registers' => const StoresRegistersScreen(),
        'devices' => const DevicesScreen(),
        'receipts' => const ReceiptsScreen(),
        'order-audit-log' => const OrderAuditLogScreen(),
        'open-tickets' => const OpenTicketsScreen(),
        'tables' => const TablesScreen(),
        'reservations' => const ReservationsScreen(),
        'customers' => const CustomersScreen(),
        // the menu's "Add Customer": the customer form for a new one
        'add-customer' => const CustomerFormScreen(key: ValueKey('customer-form-new')),
        NavRegistry.customerForm => CustomerFormScreen(
            key: ValueKey('customer-form-${target is Customer ? target.id : 'new'}'),
            customer: target is Customer ? target : null,
          ),
        'rewards' => const RewardsScreen(),
        'settings' => const CompanySettingsScreen(),
        'store-settings' => const StoreSettingsScreen(),
        'platform-modules' => const PlatformModulesScreen(),
        'expenses' => const FinanceListScreen(key: ValueKey('finance-expenses'), kind: FinanceKind.expense),
        'other-income' => const FinanceListScreen(key: ValueKey('finance-income'), kind: FinanceKind.income),
        // a finance form needs what it edits: without it (a reload lost it) it is a new one of its kind
        NavRegistry.expenseForm || NavRegistry.incomeForm => FinanceFormScreen(
            key: ValueKey('finance-form-$route-${target is FinanceFormTarget ? target.entry?.id : 'new'}'),
            target: target is FinanceFormTarget
                ? target
                : FinanceFormTarget(route == NavRegistry.expenseForm ? FinanceKind.expense : FinanceKind.income),
          ),
        'employeelist' => const EmployeesScreen(),
        'useraccount' => const UsersScreen(),
        'accessRole' => const RolesScreen(),
        'permission' => const PermissionCatalogScreen(),
        'audit-logs' => const AuditLogScreen(platformMode: false),
        'platform-audit-logs' => const AuditLogScreen(platformMode: true),
        'items' => const ItemsScreen(),
        // the menu's "Add Item": the item form for a new one
        'add-item' => const ProductFormScreen(key: ValueKey('product-form-new')),
        NavRegistry.productForm => ProductFormScreen(
            key: ValueKey('product-form-${target is Product ? target.id : 'new'}'),
            product: target is Product ? target : null,
          ),
        'categories' => const CategoriesScreen(),
        'modifiers' => const ModifiersScreen(),
        'units' => const UnitsScreen(),
        'discounts' => const DiscountsScreen(),
        'inventory' => const StockScreen(),
        'inventory-counts' => const CountsScreen(),
        'suppliers' => const SuppliersScreen(),
        'purchase-orders' => const PurchaseOrdersScreen(),
        NavRegistry.purchaseOrderForm => const PurchaseOrderFormScreen(),
        'transfer-orders' => const TransfersScreen(),
        NavRegistry.transferForm => const TransferFormScreen(),
        'stock-adjustments' => const StockAdjustmentsScreen(),
        NavRegistry.adjustmentForm => const StockAdjustmentFormScreen(),
        'productions' => const ProductionsScreen(),
        NavRegistry.productionForm => const ProductionFormScreen(),
        'inventory-history' => const InventoryHistoryScreen(),
        'inventory-valuation' => const InventoryValuationScreen(),
        'daily-purchases' => const DailyPurchasesScreen(),
        'inventory-summary' => const InventorySummaryScreen(),
        NavRegistry.roleAudit => const RoleAuditScreen(),
        // a form keyed by what it edits, so opening another one starts fresh
        NavRegistry.employeeForm => EmployeeFormScreen(
            key: ValueKey('employee-form-${target is Employee ? target.id : 'new'}'),
            employee: target is Employee ? target : null,
          ),
        // a role page needs its role: without one (a reload lost it) it is the Roles list
        NavRegistry.roleForm => target is RoleModel
            ? RoleFormScreen(key: ValueKey('role-form-${target.id}'), role: target)
            : const RolesScreen(),
        null => const _NoAccessPage(),
        final String r => _NotPortedPage(label: NavRegistry.entryOf(r)?.label ?? r),
      };
}

class _UserMenu extends ConsumerWidget {
  const _UserMenu({required this.user, this.compact = false});

  final AdminUser user;
  final bool compact;

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String trimmed = user.displayName.trim();
    final String initial = trimmed.isEmpty ? '?' : trimmed.characters.first.toUpperCase();
    return PopupMenuButton<String>(
      key: const ValueKey('user-menu'),
      tooltip: user.email,
      position: PopupMenuPosition.under,
      onSelected: (v) async {
        if (v == 'my-account') {
          await showDialog<bool>(context: context, builder: (_) => const AccountCredentialsDialog());
        } else if (v == 'refresh-permissions') {
          await ref.read(sessionProvider.notifier).refresh();
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Permissions and modules refreshed.')));
          }
        } else if (v == 'sign-out') {
          await ref.read(sessionProvider.notifier).logout();
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem<String>(
          enabled: false,
          child: ListTile(
            title: Text(user.displayName, style: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w600)),
            subtitle: Text(
              user.username != null && user.username!.isNotEmpty ? '@${user.username} · ${user.email}' : user.email,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
          key: ValueKey('my-account-credentials'),
          value: 'my-account',
          child: ListTile(leading: Icon(Icons.manage_accounts_outlined), title: Text('Username & Password')),
        ),
        const PopupMenuItem<String>(
          key: ValueKey('refresh-permissions'),
          value: 'refresh-permissions',
          child: ListTile(leading: Icon(Icons.refresh), title: Text('Refresh permissions')),
        ),
        const PopupMenuItem<String>(
          key: ValueKey('sign-out'),
          value: 'sign-out',
          child: ListTile(leading: Icon(Icons.logout), title: Text('Sign out')),
        ),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: scheme.surface,
            foregroundColor: scheme.primary,
            child: Text(initial),
          ),
          if (!compact) ...[
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(user.displayName, overflow: TextOverflow.ellipsis),
            ),
          ],
          const Icon(Icons.arrow_drop_down),
        ],
      ),
    );
  }
}

/// A menu destination whose page has not been ported from the POS yet.
class _NotPortedPage extends StatelessWidget {
  const _NotPortedPage({required this.label});

  final String label;

  @override
  Widget build(final BuildContext context) => Center(
        key: const ValueKey('not-ported-page'),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.construction_rounded, size: 48, color: Theme.of(context).colorScheme.onSurfaceVariant),
              const SizedBox(height: 16),
              Text('$label is not on the web panel yet', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text('Use the POS app for this page in the meantime.'),
            ],
          ),
        ),
      );
}

/// A signed-in user whose permissions open no page at all.
class _NoAccessPage extends StatelessWidget {
  const _NoAccessPage();

  @override
  Widget build(final BuildContext context) => const Center(
        key: ValueKey('no-access-page'),
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text('Your account has no page it can open yet. Ask a manager to give your role the permissions you need.'),
        ),
      );
}
