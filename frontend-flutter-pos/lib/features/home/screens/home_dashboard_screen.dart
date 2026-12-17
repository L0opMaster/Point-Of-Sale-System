import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/config/currency_utils.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/navigation/register_navigation.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/utils/dashboard_access.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/permissions.dart';
import '../../../core/utils/pos_access.dart';
import '../../pos/screens/drawer_shell.dart';
import '../../reports/models/report_models.dart';
import '../app_landing.dart';
import '../providers/dashboard_providers.dart';

/// `/home`: where managers and owners land. Two modes of one page:
///
/// * Store Dashboard - one store: a branch manager's own (locked) store, or the store top management picked in the switcher.
/// * Global Dashboard - top management with "All stores": the sales, purchasing and finance tiles add every store up. Shifts and held
///   tickets belong to one store, so they are left out there (a hint says how to see them).
///
/// Each tile is shown only with the permission its endpoint checks (see [DashboardAccess]) and loads on its own, so one refused or failed
/// read never blanks the page. A user who may also sell (a dual-role manager) gets an "Open Register" button on top.
class HomeDashboardScreen extends ConsumerWidget {
  const HomeDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final user = ref.watch(currentUserProvider);
    final global = ref.watch(dashboardAllStoresProvider);
    final tier = ref.watch(appTierProvider);
    final cur = watchCurrency(ref);

    final tiles = <Widget>[
      if (DashboardAccess.canViewSales(user))
        _DashboardTile<SalesSummaryTotals>(
          key: const ValueKey('dashboard-tile-sales'),
          icon: Icons.point_of_sale_rounded,
          color: const Color(0xFF2E7D32),
          title: l10n.dashboardTodaySales,
          value: ref.watch(dashboardSalesProvider),
          onRetry: () => ref.invalidate(dashboardSalesProvider),
          route: '/report-sales-summary',
          primary: (t) => formatAmount(t.totalSales, cur),
          secondary: (t) => l10n.dashboardOrdersCount(t.orders),
        ),
      if (!global && DashboardAccess.canViewShifts(user))
        _DashboardTile<DashboardShifts>(
          key: const ValueKey('dashboard-tile-shifts'),
          icon: Icons.schedule_rounded,
          color: const Color(0xFF00796B),
          title: l10n.dashboardOpenShifts,
          value: ref.watch(dashboardShiftsProvider),
          onRetry: () => ref.invalidate(dashboardShiftsProvider),
          route: (ref.watch(dashboardShiftsProvider).valueOrNull?.pendingApproval ?? 0) > 0
              ? '/shifts'
              : '/shift-history',
          primary: (s) => '${s.open}',
          secondary: (s) => switch (s.pendingApproval) {
            null => null,
            0 => l10n.dashboardNoPendingApprovals,
            final int n => l10n.dashboardPendingApprovals(n),
          },
        ),
      if (!global &&
          (user?.hasModule(ModuleKeys.diningWaiter) ?? true) &&
          DashboardAccess.canViewHeldTickets(user) &&
          ref.watch(activeStoreFeaturesProvider).openTickets)
        _DashboardTile<int>(
          key: const ValueKey('dashboard-tile-held'),
          icon: Icons.pause_circle_outline_rounded,
          color: const Color(0xFFEF6C00),
          title: l10n.dashboardHeldTickets,
          value: ref.watch(dashboardHeldTicketsProvider),
          onRetry: () => ref.invalidate(dashboardHeldTicketsProvider),
          route: '/open-tickets',
          primary: (n) => '$n',
        ),
      if ((user?.hasModule(ModuleKeys.purchasing) ?? true) &&
          (user?.hasModule(ModuleKeys.inventory) ?? true) &&
          Permissions.has(user, 'INV_PURCHASES_VIEW') &&
          DashboardAccess.canViewInventory(user))
        _DashboardTile<PurchaseSummaryReport>(
          key: const ValueKey('dashboard-tile-purchases'),
          icon: Icons.inventory_2_rounded,
          color: const Color(0xFF6A1B9A),
          title: l10n.dashboardPurchasesMonth,
          value: ref.watch(dashboardPurchasesProvider),
          onRetry: () => ref.invalidate(dashboardPurchasesProvider),
          route: '/inventory-summary',
          primary: (p) => formatAmount(p.receivedValue, cur),
          secondary: (p) => l10n.dashboardPurchaseOrdersCount(p.purchaseOrders),
        ),
      if ((user?.hasModule(ModuleKeys.finance) ?? true) &&
          (DashboardAccess.canViewExpenses(user) || DashboardAccess.canViewIncome(user)))
        _DashboardTile<DashboardFinance>(
          key: const ValueKey('dashboard-tile-finance'),
          icon: Icons.account_balance_wallet_outlined,
          color: const Color(0xFF1565C0),
          title: l10n.dashboardFinanceMonth,
          value: ref.watch(dashboardFinanceProvider),
          onRetry: () => ref.invalidate(dashboardFinanceProvider),
          route: DashboardAccess.canViewExpenses(user) ? '/expenses' : '/other-income',
          primary: (f) => f.expenses != null
              ? l10n.dashboardExpensesLine(formatAmount(f.expenses!, cur))
              : l10n.dashboardIncomeLine(formatAmount(f.income ?? 0, cur)),
          secondary: (f) => f.expenses != null && f.income != null
              ? l10n.dashboardIncomeLine(formatAmount(f.income!, cur))
              : null,
        ),
    ];

    // dual-role managers: whoever lands here and may also sell
    final canSell = tier != AppTier.staff && PosAccess.canOpenRegister(user);
    final storeOnlyHidden = global && (DashboardAccess.canViewShifts(user) || DashboardAccess.canViewHeldTickets(user));

    return Scaffold(
      appBar: AppBar(
        title: Text(global ? l10n.dashboardGlobalTitle : l10n.dashboardStoreTitle),
        actions: [
          IconButton(
            key: const ValueKey('dashboard-refresh-button'),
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
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          final List<Future<void>> tasks = [
            if (ref.exists(dashboardSalesProvider))
              ref.refresh(dashboardSalesProvider.future).then((_) {}, onError: (_, __) {}),
            if (ref.exists(dashboardShiftsProvider))
              ref.refresh(dashboardShiftsProvider.future).then((_) {}, onError: (_, __) {}),
            if (ref.exists(dashboardHeldTicketsProvider))
              ref.refresh(dashboardHeldTicketsProvider.future).then((_) {}, onError: (_, __) {}),
            if (ref.exists(dashboardPurchasesProvider))
              ref.refresh(dashboardPurchasesProvider.future).then((_) {}, onError: (_, __) {}),
            if (ref.exists(dashboardFinanceProvider))
              ref.refresh(dashboardFinanceProvider.future).then((_) {}, onError: (_, __) {}),
          ];
          await Future.wait<void>(tasks);
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            const gap = 16.0;
            final width = constraints.maxWidth - 2 * gap;
            final columns = width >= 900 ? 3 : (width >= 560 ? 2 : 1);
            final tileWidth = (width - gap * (columns - 1)) / columns;
            return ListView(
              padding: const EdgeInsets.all(gap),
              children: [
                if (global)
                  Padding(
                    padding: const EdgeInsets.only(bottom: gap),
                    child: Text(
                      l10n.dashboardAllStoresSubtitle,
                      key: const ValueKey('dashboard-global-subtitle'),
                      style: TextStyle(fontSize: 15, color: PosTheme.textSecondaryOf(context)),
                    ),
                  ),
                if (canSell) ...[
                  _OpenRegisterCard(onOpen: () => _openRegister(context, ref)),
                  const SizedBox(height: gap),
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
                  )
                else
                  Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [for (final t in tiles) SizedBox(width: tileWidth, child: t)],
                  ),
                if (storeOnlyHidden) ...[
                  const SizedBox(height: gap),
                  Row(
                    key: const ValueKey('dashboard-pick-store-hint'),
                    children: [
                      Icon(Icons.info_outline, size: 18, color: PosTheme.textHintOf(context)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.dashboardPickStoreHint,
                          style: TextStyle(color: PosTheme.textSecondaryOf(context)),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  /// The Register always works in one store: leave "All stores" first.
  static void _openRegister(BuildContext context, WidgetRef ref) {
    ref.read(storeContextProvider.notifier).leaveAllStores();
    RegisterNavigation.backToRegister(Navigator.of(context));
  }
}

class _OpenRegisterCard extends StatelessWidget {
  const _OpenRegisterCard({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Card(
      key: const ValueKey('dashboard-open-register'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.point_of_sale_rounded, color: PosTheme.primaryGreen, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Text(l10n.dashboardOpenRegisterHint, style: TextStyle(color: PosTheme.textSecondaryOf(context))),
            ),
            const SizedBox(width: 12),
            FilledButton.icon(
              key: const ValueKey('dashboard-open-register-button'),
              icon: const Icon(Icons.arrow_forward_rounded),
              label: Text(l10n.dashboardOpenRegister),
              onPressed: onOpen,
            ),
          ],
        ),
      ),
    );
  }
}

/// One figure of the Dashboard: loading, failed (with a retry), or its value. Tapping it opens the page with the details.
class _DashboardTile<T> extends StatelessWidget {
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

  /// The page with the details (opened only when the user may open it; the shell guards it again).
  final String route;
  final String Function(T value) primary;
  final String? Function(T value)? secondary;

  @override
  Widget build(BuildContext context) {
    final shell = DrawerShellScope.maybeOf(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: shell == null ? null : () => shell.show(route),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: color.withValues(alpha: 0.12),
                child: Icon(icon, color: color),
              ),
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
                      error: (_, __) => Row(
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
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                color: PosTheme.textPrimaryOf(context),
                              ),
                            ),
                            if (second != null) ...[
                              const SizedBox(height: 2),
                              Text(second, style: TextStyle(fontSize: 13, color: PosTheme.textSecondaryOf(context))),
                            ],
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              if (shell != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(Icons.chevron_right, size: 20, color: PosTheme.textSecondaryOf(context)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
