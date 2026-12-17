import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/auth_service.dart';
import '../../core/auth/session_provider.dart';
import '../shell/nav_registry.dart';
import '../shell/nav_state.dart';

/// One report the hub offers: the page it opens (a [NavRegistry] route, so the shell guards it again) and who may see it.
class HubReport {
  const HubReport(this.route, this.icon, this.title, this.subtitle, this.color, this.permissions);

  final String route;
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;

  /// The report's category view (any-of), as the POS's `ReportsAccess` / `FinancialAccess` / `ShiftAccess` check it.
  final List<String> permissions;
}

class HubSection {
  const HubSection(this.id, this.title, this.icon, this.reports);

  final String id;
  final String title;
  final IconData icon;
  final List<HubReport> reports;
}

/// The Reports Hub, ported from the POS's `ReportsHubScreen`: the same sections, reports and permission rules. On the desktop each
/// section is a grid of report cards (up to four across a 1080p screen) instead of one long column.
///
/// Every card shows only for the user who may open it (its category's `_VIEW`); a section with no card left is not drawn at all.
class ReportsHubScreen extends ConsumerWidget {
  const ReportsHubScreen({super.key});

  static const List<String> _sales = ['REPORTS_SALES_VIEW'];
  static const List<String> _staff = ['REPORTS_STAFF_VIEW'];
  static const List<String> _profit = ['REPORTS_PROFIT_VIEW'];

  static const List<HubSection> sections = [
    HubSection('sales', 'Sales Reports', Icons.trending_up, [
      HubReport('report-sales-summary', Icons.date_range_rounded, 'Sales Summary', 'Daily sales totals with filters by store & cashier',
          Color(0xFF2E7D32), _sales),
      HubReport('report-sales-by-item', Icons.inventory_rounded, 'Sales by Item', 'Quantity sold, gross, discount & net per product',
          Color(0xFF388E3C), _sales),
      HubReport('report-sales-by-category', Icons.category_rounded, 'Sales by Category', 'Revenue & quantity per product category',
          Color(0xFF43A047), _sales),
      HubReport('report-sales-by-employee', Icons.person_rounded, 'Sales by Cashier', 'Sales totals & transaction counts per cashier',
          Color(0xFF558B2F), _staff),
      HubReport('report-sales-by-payment-type', Icons.payment_rounded, 'Sales by Payment Type', 'Revenue breakdown by payment method',
          Color(0xFF81C784), _sales),
      HubReport('report-receipts', Icons.receipt_long_rounded, 'Detailed Sales', 'In-depth sales with items, customers & payments',
          Color(0xFF00695C), _sales),
      HubReport('report-sales-by-modifier', Icons.tune_rounded, 'Sales by Modifier', 'Revenue & quantity per modifier option',
          Color(0xFF00897B), _sales),
      HubReport('report-discounts', Icons.discount_rounded, 'Discounts', 'Discounts applied across receipts', Color(0xFFEF6C00), _staff),
      HubReport('report-taxes', Icons.request_quote_rounded, 'Taxes', 'Taxable sales & tax collected per day', Color(0xFF6D4C41),
          ['REPORTS_TAXES_VIEW']),
    ]),
    HubSection('other', 'Other Reports', Icons.insights_rounded, [
      HubReport('report-x', Icons.receipt_long_rounded, 'X Report', 'Read-only snapshot of the current shift on a register',
          Color(0xFF00796B), ['SHIFTS_XREPORT_VIEW']),
      HubReport('report-z', Icons.lock_clock_rounded, 'Z Report', 'Final, stored report of a closed shift', Color(0xFF004D40),
          ['SHIFTS_ZREPORT_VIEW']),
      HubReport('report-daily', Icons.summarize_rounded, 'Daily Report', "Today's sales snapshot with top products & payments",
          Color(0xFF1B5E20), ['REPORTS_DAILY_VIEW']),
      HubReport('report-top-products', Icons.star_rounded, 'Top Products', 'Best-selling items by quantity & revenue', Color(0xFF66BB6A),
          _sales),
    ]),
    HubSection('performance', 'Performance', Icons.people_outline, [
      HubReport('report-monthly', Icons.calendar_month_rounded, 'Monthly Sales', 'Revenue trend across months in a year',
          Color(0xFF1976D2), _sales),
    ]),
    HubSection('inventory', 'Inventory', Icons.inventory_2_rounded, [
      HubReport('report-stock-movements', Icons.swap_vert_rounded, 'Stock Movements', 'In/out movements within a date range',
          Color(0xFF6A1B9A), ['REPORTS_INVENTORY_VIEW', 'INV_SUMMARY_VIEW']),
    ]),
    HubSection('profit', 'Profit & Costs', Icons.account_balance_wallet_outlined, [
      HubReport('report-profit-loss', Icons.trending_up_rounded, 'Profit & Loss', 'Income, costs and profit for a period',
          Color(0xFF00695C), _profit),
      HubReport('report-income', Icons.point_of_sale_rounded, 'Income', 'Sales revenue and other income, kept apart', Color(0xFF2E7D32),
          ['REPORTS_FINANCE_VIEW']),
      HubReport('report-cogs', Icons.inventory_2_outlined, 'Cost of goods sold', "What the items you sold cost, from each sale's own cost",
          Color(0xFFEF6C00), _profit),
      HubReport('expenses', Icons.receipt_long_outlined, 'Expenses', 'Rent, electricity, salaries, marketing and other costs',
          Color(0xFFC62828), ['FINANCE_EXPENSES_VIEW']),
      HubReport('other-income', Icons.savings_outlined, 'Other income', 'Money earned outside sales', Color(0xFF558B2F),
          ['FINANCE_INCOME_VIEW']),
      HubReport('report-purchase-cost', Icons.local_shipping_outlined, 'Purchase Cost', 'What purchasing cost, by supplier and by day',
          Color(0xFF0277BD), _profit),
    ]),
  ];

  /// The sections as [user] sees them: reports they may not open (or whose module is disabled) are dropped, and so is a section left empty.
  static List<HubSection> visibleFor(final AdminUser? user) => [
        for (final HubSection s in sections)
          if (s.reports
              .where((r) =>
                  (user?.hasModule(FeatureGate.moduleForRoute(r.route)) ?? false) &&
                  (user?.canAny(r.permissions) ?? false))
              .toList() case final reports when reports.isNotEmpty)
            HubSection(s.id, s.title, s.icon, reports),
      ];

  /// Report cards across [width]: four on a 1080p screen, fewer as the window narrows.
  static int columnsFor(final double width) => width >= 1400 ? 4 : (width >= 1000 ? 3 : (width >= 600 ? 2 : 1));

  @override
  Widget build(final BuildContext context, final WidgetRef ref) {
    final List<HubSection> visible = visibleFor(ref.watch(currentUserProvider));
    final Color hint = Theme.of(context).colorScheme.onSurfaceVariant;
    return LayoutBuilder(
      builder: (context, constraints) {
        const double gap = 16;
        final double width = constraints.maxWidth - 40;
        final int columns = columnsFor(width);
        final double cardWidth = (width - gap * (columns - 1)) / columns;
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (visible.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Text('Your permissions open no report.', key: const ValueKey('reports-hub-empty'), textAlign: TextAlign.center,
                    style: TextStyle(color: hint)),
              ),
            for (final HubSection s in visible) ...[
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 10),
                child: Row(
                  key: ValueKey('reports-section-${s.id}'),
                  children: [
                    Icon(s.icon, size: 18, color: hint),
                    const SizedBox(width: 8),
                    Text(s.title.toUpperCase(),
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: hint, letterSpacing: 0.5)),
                  ],
                ),
              ),
              Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final HubReport r in s.reports)
                    SizedBox(
                      width: cardWidth,
                      child: _ReportCard(
                        report: r,
                        onOpen: () => ref.read(currentRouteProvider.notifier).state = r.route,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 28),
            ],
          ],
        );
      },
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.report, required this.onOpen});

  final HubReport report;
  final VoidCallback onOpen;

  @override
  Widget build(final BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool ported = NavRegistry.isPorted(report.route);
    return Card(
      key: ValueKey('report-card-${report.route}'),
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: scheme.outlineVariant)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: report.color.withValues(alpha: ported ? 0.12 : 0.06), borderRadius: BorderRadius.circular(10)),
                child: Icon(report.icon, color: ported ? report.color : scheme.onSurfaceVariant, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(report.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                        ),
                        if (!ported) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text('POS only', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: scheme.onSurfaceVariant)),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(report.subtitle,
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, size: 20, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
