import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/access/dashboard_access.dart';
import '../../core/auth/session_provider.dart';
import '../../core/format/currency.dart';
import '../../core/stores/store_scope.dart';
import '../shell/nav_registry.dart';
import '../shell/nav_state.dart';
import 'dashboard_providers.dart';

/// The Dashboard, ported from the POS's `HomeDashboardScreen`. Two modes of one page:
///
/// * Store Dashboard - one store: a branch manager's own store, or the store top management picked in the App Bar.
/// * Global Dashboard - top management with "All stores": sales, purchasing and finance add every store up. Shifts and held tickets
///   belong to one store, so they are left out there (a hint says how to see them).
///
/// Each tile is shown only with the permission its endpoint checks (see [DashboardAccess]) and loads on its own, so one refused or failed
/// read never blanks the page. The tiles sit in a responsive grid: four columns on a 1080p monitor, fewer as the window narrows.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  /// The App Bar title of the page.
  static String titleFor(final bool global) => global ? 'Global Dashboard' : 'Store Dashboard';

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final bool global = ref.watch(allStoresViewProvider);
    final String cur = ref.watch(currencyCodeProvider).valueOrNull ?? 'KHR';
    String money(final double v) => formatAmount(v, cur);

    final tiles = <Widget>[
      if (DashboardAccess.canViewSales(user))
        _DashboardTile<DashboardSales>(
          key: const ValueKey('dashboard-tile-sales'),
          icon: Icons.point_of_sale_rounded,
          color: const Color(0xFF2E7D32),
          title: "Today's sales",
          value: ref.watch(dashboardSalesProvider),
          onRetry: () => ref.invalidate(dashboardSalesProvider),
          route: 'report-sales-summary',
          primary: (t) => money(t.totalSales),
          secondary: (t) => '${t.orders} orders',
        ),
      if (!global && DashboardAccess.canViewShifts(user))
        _DashboardTile<DashboardShifts>(
          key: const ValueKey('dashboard-tile-shifts'),
          icon: Icons.schedule_rounded,
          color: const Color(0xFF00796B),
          title: 'Open shifts',
          value: ref.watch(dashboardShiftsProvider),
          onRetry: () => ref.invalidate(dashboardShiftsProvider),
          route: 'shift-history',
          primary: (s) => '${s.open}',
          secondary: (s) => switch (s.pendingApproval) {
            null => null,
            0 => 'Nothing awaiting approval',
            final int n => '$n awaiting approval',
          },
        ),
      if (!global && (user?.hasModule(ModuleKeys.diningWaiter) ?? true) && DashboardAccess.canViewHeldTickets(user))
        _DashboardTile<int>(
          key: const ValueKey('dashboard-tile-held'),
          icon: Icons.pause_circle_outline_rounded,
          color: const Color(0xFFEF6C00),
          title: 'Held tickets',
          value: ref.watch(dashboardHeldTicketsProvider),
          onRetry: () => ref.invalidate(dashboardHeldTicketsProvider),
          route: 'open-tickets',
          primary: (n) => '$n',
        ),
      if ((user?.hasModule(ModuleKeys.purchasing) ?? true) &&
          (user?.hasModule(ModuleKeys.inventory) ?? true) &&
          DashboardAccess.canViewInventory(user))
        _DashboardTile<DashboardPurchases>(
          key: const ValueKey('dashboard-tile-purchases'),
          icon: Icons.inventory_2_rounded,
          color: const Color(0xFF6A1B9A),
          title: 'Purchases this month',
          value: ref.watch(dashboardPurchasesProvider),
          onRetry: () => ref.invalidate(dashboardPurchasesProvider),
          route: 'inventory-summary',
          primary: (p) => money(p.receivedValue),
          secondary: (p) => '${p.purchaseOrders} purchase orders',
        ),
      if ((user?.hasModule(ModuleKeys.finance) ?? true) &&
          (DashboardAccess.canViewExpenses(user) || DashboardAccess.canViewIncome(user)))
        _DashboardTile<DashboardFinance>(
          key: const ValueKey('dashboard-tile-finance'),
          icon: Icons.account_balance_wallet_outlined,
          color: const Color(0xFF1565C0),
          title: 'Finance this month',
          value: ref.watch(dashboardFinanceProvider),
          onRetry: () => ref.invalidate(dashboardFinanceProvider),
          route: DashboardAccess.canViewExpenses(user) ? 'expenses' : 'other-income',
          primary: (f) => f.expenses != null ? 'Expenses ${money(f.expenses!)}' : 'Other income ${money(f.income ?? 0)}',
          secondary: (f) => f.expenses != null && f.income != null ? 'Other income ${money(f.income!)}' : null,
        ),
    ];

    final bool storeOnlyHidden = global &&
        (DashboardAccess.canViewShifts(user) ||
            ((user?.hasModule(ModuleKeys.diningWaiter) ?? true) && DashboardAccess.canViewHeldTickets(user)));
    final Color secondaryText = Theme.of(context).colorScheme.onSurfaceVariant;

    return LayoutBuilder(
      builder: (context, constraints) {
        const double gap = 20;
        final double width = constraints.maxWidth - 2 * gap;
        final int columns = DashboardGrid.columnsFor(width);
        final double tileWidth = (width - gap * (columns - 1)) / columns;
        return ListView(
          padding: const EdgeInsets.all(gap),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    global ? 'All stores combined' : 'Today and this month in the selected store',
                    key: const ValueKey('dashboard-subtitle'),
                    style: TextStyle(fontSize: 15, color: secondaryText),
                  ),
                ),
                IconButton(
                  key: const ValueKey('dashboard-refresh'),
                  tooltip: 'Refresh',
                  icon: const Icon(Icons.refresh),
                  onPressed: () => ref
                    ..invalidate(dashboardSalesProvider)
                    ..invalidate(dashboardShiftsProvider)
                    ..invalidate(dashboardHeldTicketsProvider)
                    ..invalidate(dashboardPurchasesProvider)
                    ..invalidate(dashboardFinanceProvider),
                ),
              ],
            ),
            const SizedBox(height: gap / 2),
            if (tiles.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Text(
                  'Your permissions give this dashboard nothing to show. Use the menu to open the pages you can use.',
                  key: const ValueKey('dashboard-empty'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: secondaryText),
                ),
              )
            else
              Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [for (final Widget t in tiles) SizedBox(width: tileWidth, child: t)],
              ),
            if (storeOnlyHidden) ...[
              const SizedBox(height: gap),
              Row(
                key: const ValueKey('dashboard-pick-store-hint'),
                children: [
                  Icon(Icons.info_outline, size: 18, color: secondaryText),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Shifts and held tickets belong to one store: pick a store in the bar above to see them.',
                      style: TextStyle(color: secondaryText),
                    ),
                  ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

/// How many tile columns fit [width] (the content area, without the side menu): 4 on a 1080p monitor, down to 1 in a narrow window.
class DashboardGrid {
  const DashboardGrid._();

  static int columnsFor(final double width) => width >= 1400 ? 4 : (width >= 1000 ? 3 : (width >= 600 ? 2 : 1));
}

/// One figure of the Dashboard: loading, failed (with a retry), or its value. Clicking it opens the page with the details.
class _DashboardTile<T> extends ConsumerWidget {
  const _DashboardTile({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.value,
    required this.onRetry,
    required this.route,
    required this.primary,
    this.secondary,
  });

  final IconData icon;
  final Color color;
  final String title;
  final AsyncValue<T> value;
  final VoidCallback onRetry;

  /// The page with the details (a [NavRegistry] route; opened only when the user may open it).
  final String route;
  final String Function(T value) primary;
  final String? Function(T value)? secondary;

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool canOpen = NavRegistry.entryOf(route)?.visibleTo(ref.watch(currentUserProvider)) ?? false;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: canOpen ? () => ref.read(currentRouteProvider.notifier).state = route : null,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: color.withValues(alpha: 0.12),
                child: Icon(icon, color: color),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 6),
                    value.when(
                      // a reload after a store switch shows the spinner, never the previous store's figure
                      skipLoadingOnReload: false,
                      loading: () => const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                      ),
                      error: (_, _) => Row(
                        children: [
                          Flexible(child: Text('Could not load', style: TextStyle(color: scheme.error))),
                          IconButton(tooltip: 'Retry', icon: const Icon(Icons.refresh, size: 20), onPressed: onRetry),
                        ],
                      ),
                      data: (v) {
                        final String? second = secondary?.call(v);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(primary(v), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
                            if (second != null) ...[
                              const SizedBox(height: 2),
                              Text(second, style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                            ],
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
