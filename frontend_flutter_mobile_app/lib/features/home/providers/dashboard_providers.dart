// The Dashboard's tiles, each read from an endpoint the app already uses (no dashboard endpoint exists on the server) - the same tiles
// as the POS app's Dashboard.
//
// Store scope comes from the request side, as on every other screen: StoreScopedReads adds the selected store to these reads, and leaves
// it out of the reports and finance summaries in "All stores" (an all-stores user only). A branch manager therefore always reads their
// own store, and the server checks that store again. Every provider watches the selected store and "All stores", so switching reloads
// the tiles.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/me_provider.dart';
import '../../../core/providers/store_context_provider.dart';
import '../../../core/utils/dashboard_access.dart';
import '../../finance/models/finance_models.dart';
import '../../finance/services/finance_service.dart';
import '../../pos/services/held_ticket_service.dart';
import '../../pos/services/shift_service.dart';
import '../../reports/models/report_models.dart';
import '../../reports/services/report_service.dart';

/// The date range the tiles read, in the phone's local calendar (the server's reports take plain `yyyy-MM-dd` dates).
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

/// True when an all-stores user with multiple stores is looking at every store together ("All stores" in the switcher): the Global Dashboard.
final Provider<bool> dashboardAllStoresProvider = Provider<bool>(
  (ref) =>
      ref.watch(storePolicyProvider.select((p) => p.allStoresAccess)) &&
      ref.watch(allStoresViewProvider) &&
      ref.watch(storeContextProvider.select((c) => !c.isReady || c.stores.length > 1)),
);

void _followStore(Ref ref) {
  ref.watch(selectedStoreIdProvider);
  ref.watch(allStoresViewProvider);
}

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

/// The store's open shifts and, for whoever decides variances, those awaiting approval - both from `GET /api/shifts/history` (every shift
/// of the store, any status; `SHIFTS_HISTORY_VIEW`).
final dashboardShiftsProvider = FutureProvider.autoDispose<DashboardShifts>((ref) async {
  _followStore(ref);
  final mayDecide = DashboardAccess.canViewPendingApprovals(ref.read(currentUserProvider));
  final shifts = await ref.read(shiftServiceProvider).getShiftHistory();
  int count(String status) => shifts.where((s) => s.status.toUpperCase() == status).length;
  return DashboardShifts(open: count('OPEN'), pendingApproval: mayDecide ? count('PENDING_APPROVAL') : null);
});

/// How many tickets are held in the store (`GET /api/pos/held-tickets`).
final dashboardHeldTicketsProvider = FutureProvider.autoDispose<int>((ref) async {
  _followStore(ref);
  return (await ref.read(heldTicketServiceProvider).fetchHeldTickets()).length;
});

/// This month's purchasing (`GET /api/reports/purchase-summary`).
final dashboardPurchasesProvider = FutureProvider.autoDispose<PurchaseSummaryReport>((ref) async {
  _followStore(ref);
  return ref.read(reportServiceProvider).purchaseSummary(from: DashboardDates.monthStart(), to: DashboardDates.today());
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
