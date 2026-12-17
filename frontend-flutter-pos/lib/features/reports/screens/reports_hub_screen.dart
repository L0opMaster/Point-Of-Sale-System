import 'package:flutter/material.dart';
import 'package:pos_core_commons/pos_core_commons.dart';
import '../../inventory/widgets/current_store_line.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../pos/screens/x_report_screen.dart';
import '../../pos/screens/z_report_select_screen.dart';
import 'daily_report_screen.dart';
import 'sales_summary_report_screen.dart';
import 'sales_report_screen.dart';
import 'category_performance_screen.dart';
import '../../finance/models/finance_models.dart';
import '../../finance/screens/finance_entries_screen.dart';
import 'cogs_report_screen.dart';
import 'income_report_screen.dart';
import 'monthly_sales_screen.dart';
import 'profit_loss_screen.dart';
import 'purchase_cost_screen.dart';
import 'top_products_screen.dart';
import 'payment_mix_screen.dart';
import 'cashier_performance_screen.dart';
import 'stock_movement_screen.dart';
import 'sales_by_item_screen.dart';
import 'sales_by_modifier_screen.dart';
import 'discounts_screen.dart';
import 'taxes_screen.dart';
import '../../../core/providers/auth_provider.dart';
import '../../pos/screens/drawer_shell.dart';
import '../../../core/utils/financial_access.dart';
import '../../../core/utils/permissions.dart';
import '../../../core/utils/reports_access.dart';
import '../../../core/utils/shift_access.dart';

/// Reports hub — Loyverse-inspired main reports menu with categorized cards.
class ReportsHubScreen extends ConsumerWidget {
  const ReportsHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final canSales = ReportsAccess.canViewSales(user);
    final canStaff = ReportsAccess.canViewStaff(user);
    final canDaily = ReportsAccess.canViewDaily(user);
    final canTaxes = ReportsAccess.canViewTaxes(user);
    final canInventory = (user?.hasModule(ModuleKeys.inventory) ?? true) && ReportsAccess.canViewInventory(user);
    final canFinance = (user?.hasModule(ModuleKeys.finance) ?? true) && ReportsAccess.canViewFinance(user);
    // profit & loss, COGS: REPORTS_PROFIT_VIEW + FINANCE module; purchase cost: + PURCHASING module
    final canProfit = (user?.hasModule(ModuleKeys.finance) ?? true) && ReportsAccess.canViewProfit(user);
    final canPurchaseCost = (user?.hasModule(ModuleKeys.purchasing) ?? true) && ReportsAccess.canViewProfit(user);
    // expenses and other income are not reports of a category: each keeps its own Finance view (FINANCE_*_VIEW, or the legacy permissions)
    final canViewExpenses = (user?.hasModule(ModuleKeys.finance) ?? true) && FinancialAccess.canViewExpenses(user);
    final canViewOtherIncome = (user?.hasModule(ModuleKeys.finance) ?? true) && FinancialAccess.canViewOtherIncome(user);
    // the X and Z reports belong to Shifts & Cash (step 5)
    final canXReport = Permissions.hasAny(user, ShiftAccess.xReport);
    final canZReport = Permissions.hasAny(user, ShiftAccess.zReport);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.reportsTitle),
        backgroundColor: PosTheme.primaryGreen,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const CurrentStoreLine(),
          // Every tile shows only for the user who may open it: its category's _VIEW, see ReportsAccess. A section with
          // no tile left is not drawn at all.
          if (canSales || canStaff || canTaxes) ...[
            _sectionHeader(context, context.l10n.reportsHubSalesReportsSection,
                Icons.trending_up),
            const SizedBox(height: 8),
            if (canSales)
              _reportCard(
                context,
                icon: Icons.date_range_rounded,
                title: context.l10n.reportsSalesSummary,
                subtitle: context.l10n.reportsHubSalesSummarySubtitle,
                color: const Color(0xFF2E7D32),
                onTap: () => _pushInShell(context, '/report-sales-summary',
                    const SalesSummaryReportScreen()),
              ),
            if (canSales)
              _reportCard(
                context,
                icon: Icons.inventory_rounded,
                title: context.l10n.reportsSalesByItem,
                subtitle: context.l10n.reportsHubSalesByItemSubtitle,
                color: const Color(0xFF388E3C),
                onTap: () => _pushInShell(context, '/report-sales-by-item',
                    const SalesByItemScreen()),
              ),
            if (canSales)
              _reportCard(
                context,
                icon: Icons.category_rounded,
                title: context.l10n.reportsSalesByCategory,
                subtitle: context.l10n.reportsHubSalesByCategorySubtitle,
                color: const Color(0xFF43A047),
                onTap: () => _pushInShell(context, '/report-sales-by-category',
                    const CategoryPerformanceScreen()),
              ),
            if (canStaff)
              _reportCard(
                context,
                icon: Icons.person_rounded,
                title: context.l10n.cashierPerformanceTitle,
                subtitle: context.l10n.reportsHubSalesByCashierSubtitle,
                color: const Color(0xFF558B2F),
                onTap: () => _pushInShell(context, '/report-sales-by-employee',
                    const CashierPerformanceScreen()),
              ),
            if (canSales)
              _reportCard(
                context,
                icon: Icons.payment_rounded,
                title: context.l10n.reportsSalesByPaymentType,
                subtitle: context.l10n.reportsHubPaymentMixSubtitle,
                color: const Color(0xFF81C784),
                onTap: () => _pushInShell(context,
                    '/report-sales-by-payment-type', const PaymentMixScreen()),
              ),
            if (canSales)
              _reportCard(
                context,
                icon: Icons.receipt_long_rounded,
                title: context.l10n.navReceipts,
                subtitle: context.l10n.reportsHubReceiptsSubtitle,
                color: const Color(0xFF00695C),
                onTap: () => _pushInShell(
                    context, '/report-receipts', const SalesReportScreen()),
              ),
            if (canSales)
              _reportCard(
                context,
                icon: Icons.tune_rounded,
                title: context.l10n.reportsHubSalesByModifierTitle,
                subtitle: context.l10n.reportsHubSalesByModifierSubtitle,
                color: const Color(0xFF00897B),
                onTap: () => _pushInShell(context, '/report-sales-by-modifier',
                    const SalesByModifierScreen()),
              ),
            if (canStaff)
              _reportCard(
                context,
                icon: Icons.discount_rounded,
                title: context.l10n.reportsDiscounts,
                subtitle: context.l10n.reportsHubDiscountsSubtitle,
                color: const Color(0xFFEF6C00),
                onTap: () => _pushInShell(
                    context, '/report-discounts', const DiscountsScreen()),
              ),
            if (canTaxes)
              _reportCard(
                context,
                icon: Icons.request_quote_rounded,
                title: context.l10n.reportsTaxes,
                subtitle: context.l10n.reportsHubTaxesSubtitle,
                color: const Color(0xFF6D4C41),
                onTap: () =>
                    _pushInShell(context, '/report-taxes', const TaxesScreen()),
              ),
            const SizedBox(height: 20),
          ],
          if (canXReport || canZReport || canDaily || canSales) ...[
            _sectionHeader(context, context.l10n.reportsHubOtherReportsSection,
                Icons.insights_rounded),
            const SizedBox(height: 8),
            if (canXReport)
              _reportCard(
                context,
                icon: Icons.receipt_long_rounded,
                title: context.l10n.xReportTitle,
                subtitle: context.l10n.xReportHubSubtitle,
                color: const Color(0xFF00796B),
                onTap: () =>
                    _pushInShell(context, '/report-x', const XReportScreen()),
              ),
            if (canZReport)
              _reportCard(
                context,
                icon: Icons.lock_clock_rounded,
                title: context.l10n.zReportTitle,
                subtitle: context.l10n.zReportHubSubtitle,
                color: const Color(0xFF004D40),
                onTap: () => _pushInShell(
                    context, '/report-z', const ZReportSelectScreen()),
              ),
            if (canDaily)
              _reportCard(
                context,
                icon: Icons.summarize_rounded,
                title: context.l10n.reportsHubDailyReportTitle,
                subtitle: context.l10n.reportsHubDailyReportSubtitle,
                color: const Color(0xFF1B5E20),
                onTap: () => _pushInShell(
                    context, '/report-daily', const DailyReportScreen()),
              ),
            if (canSales)
              _reportCard(
                context,
                icon: Icons.star_rounded,
                title: context.l10n.reportsHubTopProductsTitle,
                subtitle: context.l10n.reportsHubTopProductsSubtitle,
                color: const Color(0xFF66BB6A),
                onTap: () => _pushInShell(
                    context, '/report-top-products', const TopProductsScreen()),
              ),
            const SizedBox(height: 20),
          ],
          if (canSales) ...[
            _sectionHeader(context, context.l10n.reportsHubPerformanceSection,
                Icons.people_outline),
            const SizedBox(height: 8),
            if (canSales)
              _reportCard(
                context,
                icon: Icons.calendar_month_rounded,
                title: context.l10n.reportsHubMonthlySalesTitle,
                subtitle: context.l10n.reportsHubMonthlySalesSubtitle,
                color: const Color(0xFF1976D2),
                onTap: () => _pushInShell(
                    context, '/report-monthly', const MonthlySalesScreen()),
              ),
            const SizedBox(height: 20),
          ],
          if (canInventory) ...[
            _sectionHeader(
                context, context.l10n.navInventory, Icons.inventory_2_rounded),
            const SizedBox(height: 8),
            if (canInventory)
              _reportCard(
                context,
                icon: Icons.swap_vert_rounded,
                title: context.l10n.reportsHubStockMovementsTitle,
                subtitle: context.l10n.reportsHubStockMovementsSubtitle,
                color: const Color(0xFF6A1B9A),
                onTap: () => _pushInShell(context, '/report-stock-movements',
                    const StockMovementScreen()),
              ),
            const SizedBox(height: 20),
          ],
          if (canProfit || canFinance || canViewExpenses || canViewOtherIncome || canPurchaseCost) ...[
            _sectionHeader(context, context.l10n.reportsHubProfitCostSection,
                Icons.account_balance_wallet_outlined),
            const SizedBox(height: 8),
            if (canProfit)
              _reportCard(
                context,
                icon: Icons.trending_up_rounded,
                title: context.l10n.reportsProfitLossTitle,
                subtitle: context.l10n.reportsProfitLossSubtitle,
                color: const Color(0xFF00695C),
                onTap: () => _pushInShell(
                    context, '/report-profit-loss', const ProfitLossScreen()),
              ),
            if (canFinance)
              _reportCard(
                context,
                icon: Icons.point_of_sale_rounded,
                title: context.l10n.reportsIncomeTitle,
                subtitle: context.l10n.reportsIncomeSubtitle,
                color: const Color(0xFF2E7D32),
                onTap: () => _pushInShell(
                    context, '/report-income', const IncomeReportScreen()),
              ),
            if (canProfit)
              _reportCard(
                context,
                icon: Icons.inventory_2_outlined,
                title: context.l10n.reportsCogsTitle,
                subtitle: context.l10n.reportsCogsSubtitle,
                color: const Color(0xFFEF6C00),
                onTap: () => _pushInShell(
                    context, '/report-cogs', const CogsReportScreen()),
              ),
            if (canViewExpenses)
              _reportCard(
                context,
                icon: Icons.receipt_long_outlined,
                title: context.l10n.financeExpensesTitle,
                subtitle: context.l10n.financeExpensesSubtitle,
                color: const Color(0xFFC62828),
                onTap: () => _pushInShell(context, '/expenses',
                    const FinanceEntriesScreen(kind: FinanceKind.expense)),
              ),
            if (canViewOtherIncome)
              _reportCard(
                context,
                icon: Icons.savings_outlined,
                title: context.l10n.financeOtherIncomeTitle,
                subtitle: context.l10n.financeOtherIncomeSubtitle,
                color: const Color(0xFF558B2F),
                onTap: () => _pushInShell(context, '/other-income',
                    const FinanceEntriesScreen(kind: FinanceKind.income)),
              ),
            if (canPurchaseCost)
              _reportCard(
                context,
                icon: Icons.local_shipping_outlined,
                title: context.l10n.reportsPurchaseCostTitle,
                subtitle: context.l10n.reportsPurchaseCostSubtitle,
                color: const Color(0xFF0277BD),
                onTap: () => _pushInShell(context, '/report-purchase-cost',
                    const PurchaseCostScreen()),
              ),
            const SizedBox(height: 20),
          ],
        ],
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: PosTheme.textHint),
          const SizedBox(width: 8),
          Text(
            title,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: PosTheme.textHint,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _reportCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: PosTheme.dividerColor),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: PosTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 12,
                        color: PosTheme.textHint,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right,
                  size: 20, color: PosTheme.textHint),
            ],
          ),
        ),
      ),
    );
  }

  /// Opens a report that has a drawer-shell route as a sub-page of the shell, so the shell's store bar (top management) is on it; outside the
  /// shell it is a plain push.
  void _pushInShell(BuildContext context, String route, Widget screen) {
    final shell = DrawerShellScope.maybeOf(context);
    if (shell != null) {
      shell.open(route);
    } else {
      _push(context, screen);
    }
  }

  void _push(BuildContext context, Widget screen) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }
}
