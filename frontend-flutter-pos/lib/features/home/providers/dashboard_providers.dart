// The Dashboard's tiles, each read from an endpoint the app already uses (no dashboard endpoint exists on the server).
//
// Store scope comes from the request side, as on every other screen: StoreScopedReads adds the active store to these reads (the owner's
// switcher choice, else the device's store), and leaves it out of the combinable reports in "All stores". A branch manager therefore always
// reads their own store, and the server checks that store again. Every provider watches the store context's epoch, so switching the store
// reloads the tiles.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/utils/dashboard_access.dart';
import '../../finance/models/finance_models.dart';
import '../../finance/services/finance_service.dart';
import '../../inventory/services/inventory_all_stores_service.dart';
import '../../pos/models/shift_model.dart';
import '../../pos/services/held_ticket_service.dart';
import '../../pos/services/shift_service.dart';
import '../../reports/models/report_models.dart';
import '../../reports/services/report_service.dart';

/// The date range the tiles read, in the device's local calendar (the server's reports take plain `yyyy-MM-dd` dates).
class DashboardDates {
  const DashboardDates._();

  static String iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String today([DateTime? now]) => iso(now ?? DateTime.now());

  static String monthStart([DateTime? now]) {
    final n = now ?? DateTime.now();
    return iso(DateTime(n.year, n.month));
  }
}

/// True when top management is looking at every store together ("All stores" in the switcher): the Global Dashboard.
final Provider<bool> dashboardAllStoresProvider = Provider<bool>(
  (ref) => ref.watch(canSwitchStoreProvider) && ref.watch(storeContextProvider.select((c) => c.allStores)),
);

void _followStore(Ref ref) => ref.watch(storeContextProvider.select((c) => c.epoch));

/// Today's sales totals (`GET /api/reports/sales-summary`).
final dashboardSalesProvider = FutureProvider.autoDispose<SalesSummaryTotals>((ref) async {
  _followStore(ref);
  final today = DashboardDates.today();
  final report = await ref.read(reportServiceProvider).salesSummary(from: today, to: today);
  return report.totals ?? SalesSummaryTotals();
});

class DashboardShifts {
  const DashboardShifts({required this.open, this.pendingApproval});

  /// Shifts of the store still open.
  final int open;

  /// Closed shifts whose counted variance waits for a decision; null when the user may not decide them.
  final int? pendingApproval;
}

/// The store's open shifts (`GET /api/shifts`) and, for whoever decides variances, those awaiting approval.
final dashboardShiftsProvider = FutureProvider.autoDispose<DashboardShifts>((ref) async {
  _followStore(ref);
  final service = ref.read(shiftServiceProvider);
  final mayDecide = DashboardAccess.canViewPendingApprovals(ref.read(currentUserProvider));
  final results = await Future.wait<List<Shift>>([
    service.listShifts(),
    if (mayDecide) service.getPendingApproval(),
  ]);
  return DashboardShifts(
    open: results[0].where((s) => s.isOpen).length,
    pendingApproval: mayDecide ? results[1].length : null,
  );
});

/// How many tickets are held in the store (`GET /api/pos/held-tickets`).
final dashboardHeldTicketsProvider = FutureProvider.autoDispose<int>((ref) async {
  _followStore(ref);
  return (await ref.read(heldTicketServiceProvider).fetchHeldTickets()).length;
});

/// This month's purchasing (`GET /api/reports/purchase-summary`); "All stores" asks for every store explicitly, as the Inventory Summary does.
final dashboardPurchasesProvider = FutureProvider.autoDispose<PurchaseSummaryReport>((ref) async {
  _followStore(ref);
  final from = DashboardDates.monthStart();
  final to = DashboardDates.today();
  if (ref.read(dashboardAllStoresProvider)) {
    return ref.read(inventoryAllStoresServiceProvider).allPurchaseSummary(from: from, to: to);
  }
  return ref.read(reportServiceProvider).purchaseSummary(from: from, to: to);
});

class DashboardFinance {
  const DashboardFinance({this.expenses, this.income});

  /// Approved expenses / other income this month; null when the user may not read that list.
  final double? expenses;
  final double? income;
}

/// This month's approved expenses and other income (`GET /api/expenses`, `GET /api/other-incomes`); drafts do not count, as in the reports.
final dashboardFinanceProvider = FutureProvider.autoDispose<DashboardFinance>((ref) async {
  _followStore(ref);
  final user = ref.read(currentUserProvider);
  final service = ref.read(financeServiceProvider);
  final from = DashboardDates.monthStart();
  final to = DashboardDates.today();
  Future<double?> total(FinanceKind kind, bool allowed) async {
    if (!allowed) return null;
    final entries = await service.list(kind, from: from, to: to);
    return entries.where((e) => e.isApproved).fold<double>(0, (sum, e) => sum + e.amount);
  }

  final results = await Future.wait<double?>([
    total(FinanceKind.expense, DashboardAccess.canViewExpenses(user)),
    total(FinanceKind.income, DashboardAccess.canViewIncome(user)),
  ]);
  return DashboardFinance(expenses: results[0], income: results[1]);
});
