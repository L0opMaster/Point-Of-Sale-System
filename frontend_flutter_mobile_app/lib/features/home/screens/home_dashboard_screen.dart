import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/utils/dashboard_access.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/permissions.dart';
import '../../../core/utils/pos_access.dart';
import '../../../core/widgets/store_switcher.dart';
import '../../finance/models/finance_models.dart';
import '../../finance/screens/finance_entries_screen.dart';
import '../../inventory/screens/inventory_summary_screen.dart';
import '../../pos/screens/shift_history_screen.dart';
import '../../reports/models/report_models.dart';
import '../../reports/screens/sales_summary_report_screen.dart';
import '../app_landing.dart';
import '../providers/dashboard_providers.dart';

/// The Home tab: where managers and owners land - the phone version of the POS app's Dashboard, one card per row.
///
/// * Store Dashboard - the selected store (a branch manager's own).
/// * Global Dashboard - an all-stores user on "All stores" (the switcher in the app bar): sales, purchasing and finance add every store
///   up. Shifts and held tickets belong to one store, so they are left out there (a hint says how to see them).
///
/// Each card is shown only with the permission its endpoint checks (see [DashboardAccess]) and loads on its own, so one refused or failed
/// read never blanks the page. A user who may also sell (a dual-role manager) gets an "Open Register" button on top.
class HomeDashboardScreen extends ConsumerWidget {
  const HomeDashboardScreen({super.key, this.onOpenRegister, this.onOpenTickets});

  /// Switches to the Register tab (the shell owns the tabs).
  final VoidCallback? onOpenRegister;

  /// Switches to the Tickets tab.
  final VoidCallback? onOpenTickets;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final user = ref.watch(currentUserProvider);
    final global = ref.watch(dashboardAllStoresProvider);
    final tier = ref.watch(appTierProvider);
    final cur = watchCurrency(ref);
    void push(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

    final tiles = <Widget>[
      if (DashboardAccess.canViewSales(user))
        _DashboardCard<SalesSummaryTotals>(
          key: const ValueKey('dashboard-tile-sales'),
          icon: Icons.point_of_sale_rounded,
          color: const Color(0xFF2E7D32),
          title: l10n.dashboardTodaySales,
          value: ref.watch(dashboardSalesProvider),
          onRetry: () => ref.invalidate(dashboardSalesProvider),
          onTap: () => push(const SalesSummaryReportScreen()),
          primary: (t) => formatAmount(t.totalSales, cur),
          secondary: (t) => l10n.dashboardOrdersCount(t.orders),
        ),
      if (!global && DashboardAccess.canViewShifts(user))
        _DashboardCard<DashboardShifts>(
          key: const ValueKey('dashboard-tile-shifts'),
          icon: Icons.schedule_rounded,
          color: const Color(0xFF00796B),
          title: l10n.dashboardOpenShifts,
          value: ref.watch(dashboardShiftsProvider),
          onRetry: () => ref.invalidate(dashboardShiftsProvider),
          onTap: () => push(const ShiftHistoryScreen()),
          primary: (s) => '${s.open}',
          secondary: (s) => switch (s.pendingApproval) {
            null => null,
            0 => l10n.dashboardNoPendingApprovals,
            final int n => l10n.dashboardPendingApprovals(n),
          },
        ),
      if (!global &&
          (user?.hasModule(ModuleKeys.diningWaiter) ?? true) &&
          DashboardAccess.canViewHeldTickets(user))
        _DashboardCard<int>(
          key: const ValueKey('dashboard-tile-held'),
          icon: Icons.pause_circle_outline_rounded,
          color: const Color(0xFFEF6C00),
          title: l10n.dashboardHeldTickets,
          value: ref.watch(dashboardHeldTicketsProvider),
          onRetry: () => ref.invalidate(dashboardHeldTicketsProvider),
          onTap: onOpenTickets,
          primary: (n) => '$n',
        ),
      if ((user?.hasModule(ModuleKeys.purchasing) ?? true) &&
          (user?.hasModule(ModuleKeys.inventory) ?? true) &&
          Permissions.has(user, 'INV_PURCHASES_VIEW') &&
          DashboardAccess.canViewInventory(user))
        _DashboardCard<PurchaseSummaryReport>(
          key: const ValueKey('dashboard-tile-purchases'),
          icon: Icons.inventory_2_rounded,
          color: const Color(0xFF6A1B9A),
          title: l10n.dashboardPurchasesMonth,
          value: ref.watch(dashboardPurchasesProvider),
          onRetry: () => ref.invalidate(dashboardPurchasesProvider),
          onTap: () => push(const InventorySummaryScreen()),
          primary: (p) => formatAmount(p.receivedValue, cur),
          secondary: (p) => l10n.dashboardPurchaseOrdersCount(p.purchaseOrders),
        ),
      if ((user?.hasModule(ModuleKeys.finance) ?? true) &&
          (DashboardAccess.canViewExpenses(user) || DashboardAccess.canViewIncome(user)))
        _DashboardCard<DashboardFinance>(
          key: const ValueKey('dashboard-tile-finance'),
          icon: Icons.account_balance_wallet_outlined,
          color: const Color(0xFF1565C0),
          title: l10n.dashboardFinanceMonth,
          value: ref.watch(dashboardFinanceProvider),
          onRetry: () => ref.invalidate(dashboardFinanceProvider),
          onTap: () => push(FinanceEntriesScreen(
            kind: DashboardAccess.canViewExpenses(user) ? FinanceKind.expense : FinanceKind.income,
          )),
          primary: (f) => f.expenses != null
              ? l10n.dashboardExpensesLine(formatAmount(f.expenses!, cur))
              : l10n.dashboardIncomeLine(formatAmount(f.income ?? 0, cur)),
          secondary: (f) => f.expenses != null && f.income != null
              ? l10n.dashboardIncomeLine(formatAmount(f.income!, cur))
              : null,
        ),
    ];

    // dual-role managers: whoever lands here and may also sell
    final canSell = tier != AppTier.staff && PosAccess.canOpenRegister(user) && onOpenRegister != null;
    final storeOnlyHidden = global && (DashboardAccess.canViewShifts(user) || DashboardAccess.canViewHeldTickets(user));

    return Scaffold(
      appBar: AppBar(
        title: Text(global ? l10n.dashboardGlobalTitle : l10n.dashboardStoreTitle),
        actions: [
          IconButton(
            key: const ValueKey('mobile-dashboard-refresh-button'),
            tooltip: l10n.commonRetry,
            icon: const Icon(Icons.refresh),
            onPressed: () async {
              await ref.read(permissionSyncProvider).refreshNow(force: true);
              if (ref.exists(dashboardSalesProvider)) ref.invalidate(dashboardSalesProvider);
              if (ref.exists(dashboardShiftsProvider)) ref.invalidate(dashboardShiftsProvider);
              if (ref.exists(dashboardHeldTicketsProvider)) ref.invalidate(dashboardHeldTicketsProvider);
              if (ref.exists(dashboardPurchasesProvider)) ref.invalidate(dashboardPurchasesProvider);
              if (ref.exists(dashboardFinanceProvider)) ref.invalidate(dashboardFinanceProvider);
            },
          ),
          const StoreSwitcher(includeAllStores: true),
          const SizedBox(width: 8),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          final futures = <Future<Object?>>[
            if (ref.exists(dashboardSalesProvider))
              ref.refresh(dashboardSalesProvider.future),
            if (ref.exists(dashboardShiftsProvider))
              ref.refresh(dashboardShiftsProvider.future),
            if (ref.exists(dashboardHeldTicketsProvider))
              ref.refresh(dashboardHeldTicketsProvider.future),
            if (ref.exists(dashboardPurchasesProvider))
              ref.refresh(dashboardPurchasesProvider.future),
            if (ref.exists(dashboardFinanceProvider))
              ref.refresh(dashboardFinanceProvider.future),
          ];
          await Future.wait(futures.map((f) => f.then<Object?>((v) => v, onError: (_) => null)));
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (global)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  l10n.dashboardAllStoresSubtitle,
                  key: const ValueKey('dashboard-global-subtitle'),
                  style: TextStyle(color: PosTheme.textSecondaryOf(context)),
                ),
              ),
            if (canSell) ...[
              Card(
                key: const ValueKey('dashboard-open-register'),
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(l10n.dashboardOpenRegisterHint, style: TextStyle(color: PosTheme.textSecondaryOf(context))),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        key: const ValueKey('dashboard-open-register-button'),
                        icon: const Icon(Icons.point_of_sale_rounded),
                        label: Text(l10n.dashboardOpenRegister),
                        onPressed: () {
                          // the Register always works in one store
                          ref.read(allStoresViewProvider.notifier).state = false;
                          onOpenRegister!();
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (tiles.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Text(
                  l10n.dashboardNothingToShow,
                  key: const ValueKey('dashboard-empty'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: PosTheme.textSecondaryOf(context)),
                ),
              ),
            // stacked, one card per row: a phone is too narrow for the POS app's grid
            for (final t in tiles) Padding(padding: const EdgeInsets.only(bottom: 12), child: t),
            if (storeOnlyHidden)
              Row(
                key: const ValueKey('dashboard-pick-store-hint'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 18, color: PosTheme.textHintOf(context)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(l10n.dashboardPickStoreHint, style: TextStyle(color: PosTheme.textSecondaryOf(context)))),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// One figure of the Dashboard: loading, failed (with a retry), or its value. Tapping it opens the page with the details.
class _DashboardCard<T> extends StatelessWidget {
  const _DashboardCard({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.value,
    required this.onRetry,
    required this.onTap,
    required this.primary,
    this.secondary,
  });

  final IconData icon;
  final Color color;
  final String title;
  final AsyncValue<T> value;
  final VoidCallback onRetry;
  final VoidCallback? onTap;
  final String Function(T value) primary;
  final String? Function(T value)? secondary;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              CircleAvatar(radius: 22, backgroundColor: color.withValues(alpha: 0.12), child: Icon(icon, color: color)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 14, color: PosTheme.textSecondaryOf(context))),
                    const SizedBox(height: 6),
                    value.when(
                      loading: () => const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                      ),
                      error: (_, _) => Row(
                        children: [
                          Flexible(
                            child: Text(context.l10n.dashboardTileFailed, style: const TextStyle(color: PosTheme.errorRed)),
                          ),
                          IconButton(
                            tooltip: context.l10n.commonRetry,
                            icon: const Icon(Icons.refresh, size: 20),
                            onPressed: onRetry,
                          ),
                        ],
                      ),
                      data: (v) {
                        final second = secondary?.call(v);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              primary(v),
                              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: PosTheme.textPrimaryOf(context)),
                            ),
                            if (second != null) ...[
                              const SizedBox(height: 2),
                              Text(second, style: TextStyle(fontSize: 13, color: PosTheme.textHintOf(context))),
                            ],
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              if (onTap != null) Icon(Icons.chevron_right, color: PosTheme.textHintOf(context)),
            ],
          ),
        ),
      ),
    );
  }
}
