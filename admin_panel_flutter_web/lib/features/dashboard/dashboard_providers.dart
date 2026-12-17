// The Dashboard's tiles, ported from the POS (features/home/providers/dashboard_providers.dart): each read from an endpoint the apps already
// use (the server has no dashboard endpoint).
//
// Store scope: every tile watches [storeQueryProvider], so switching the store in the App Bar reloads them. One store sends `storeId`; "All
// stores" sends none, and an all-stores caller who names no store gets every store (purchasing asks with `allStores=true`, as the POS's
// Inventory Summary does). A user locked to their own store sends none either: the server answers with their store and checks it again.
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/access/dashboard_access.dart';
import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';

/// The date range the tiles read, in the browser's local calendar (the server's reports take plain `yyyy-MM-dd` dates).
class DashboardDates {
  const DashboardDates._();

  static String iso(final DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String today([final DateTime? now]) => iso(now ?? DateTime.now());

  static String monthStart([final DateTime? now]) {
    final DateTime n = now ?? DateTime.now();
    return iso(DateTime(n.year, n.month));
  }
}

Dio _client(final Ref ref) => ref.watch(authServiceProvider).client;

class DashboardSales {
  const DashboardSales({required this.totalSales, required this.orders});

  final double totalSales;
  final int orders;
}

/// Today's sales totals (`GET /api/reports/sales-summary`).
final dashboardSalesProvider = FutureProvider.autoDispose<DashboardSales>((ref) async {
  final String today = DashboardDates.today();
  final response = await _client(ref).get<Map<String, dynamic>>(
    '/api/reports/sales-summary',
    queryParameters: {'from': today, 'to': today, ...ref.watch(storeQueryProvider)},
  );
  final Map<String, dynamic> totals = (response.data?['totals'] as Map<String, dynamic>?) ?? const {};
  return DashboardSales(
    totalSales: (totals['totalSales'] as num?)?.toDouble() ?? 0,
    orders: (totals['orders'] as num?)?.toInt() ?? 0,
  );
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
  final Dio client = _client(ref);
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final bool mayDecide = DashboardAccess.canViewPendingApprovals(ref.read(currentUserProvider));
  final results = await Future.wait<Response<List<dynamic>>>([
    client.get<List<dynamic>>('/api/shifts', queryParameters: store),
    if (mayDecide) client.get<List<dynamic>>('/api/shifts/pending-approval', queryParameters: store),
  ]);
  final List<dynamic> shifts = results[0].data ?? const [];
  return DashboardShifts(
    open: shifts.where((s) => s is Map && '${s['status']}'.toUpperCase() == 'OPEN').length,
    pendingApproval: mayDecide ? (results[1].data ?? const []).length : null,
  );
});

/// How many tickets are held in the store (`GET /api/pos/held-tickets`).
final dashboardHeldTicketsProvider = FutureProvider.autoDispose<int>((ref) async {
  final response = await _client(ref).get<List<dynamic>>('/api/pos/held-tickets', queryParameters: ref.watch(storeQueryProvider));
  return (response.data ?? const []).length;
});

class DashboardPurchases {
  const DashboardPurchases({required this.receivedValue, required this.purchaseOrders});

  final double receivedValue;
  final int purchaseOrders;
}

/// This month's purchasing (`GET /api/reports/purchase-summary`); "All stores" asks for every store explicitly, as the Inventory Summary does.
final dashboardPurchasesProvider = FutureProvider.autoDispose<DashboardPurchases>((ref) async {
  final bool allStores = ref.watch(allStoresViewProvider);
  final response = await _client(ref).get<Map<String, dynamic>>(
    '/api/reports/purchase-summary',
    queryParameters: {
      'from': DashboardDates.monthStart(),
      'to': DashboardDates.today(),
      if (allStores) 'allStores': true else ...ref.watch(storeQueryProvider),
    },
  );
  final Map<String, dynamic> totals = (response.data?['totals'] as Map<String, dynamic>?) ?? const {};
  return DashboardPurchases(
    receivedValue: (totals['receivedValue'] as num?)?.toDouble() ?? 0,
    purchaseOrders: (totals['purchaseOrders'] as num?)?.toInt() ?? 0,
  );
});

class DashboardFinance {
  const DashboardFinance({this.expenses, this.income});

  /// Approved expenses / other income this month; null when the user may not read that list.
  final double? expenses;
  final double? income;
}

/// This month's approved expenses and other income (`GET /api/expenses`, `GET /api/other-incomes`); drafts do not count, as in the reports.
final dashboardFinanceProvider = FutureProvider.autoDispose<DashboardFinance>((ref) async {
  final Dio client = _client(ref);
  final Map<String, dynamic> store = ref.watch(storeQueryProvider);
  final user = ref.read(currentUserProvider);
  final Map<String, dynamic> query = {'from': DashboardDates.monthStart(), 'to': DashboardDates.today(), ...store};

  Future<double?> total(final String path, final bool allowed) async {
    if (!allowed) return null;
    final response = await client.get<List<dynamic>>(path, queryParameters: query);
    return (response.data ?? const [])
        .whereType<Map<dynamic, dynamic>>()
        // a row without a status is approved, as the POS reads it
        .where((e) => '${e['status'] ?? 'APPROVED'}'.toUpperCase() == 'APPROVED')
        .fold<double>(0, (sum, e) => sum + ((e['amount'] as num?)?.toDouble() ?? 0));
  }

  final results = await Future.wait<double?>([
    total('/api/expenses', DashboardAccess.canViewExpenses(user)),
    total('/api/other-incomes', DashboardAccess.canViewIncome(user)),
  ]);
  return DashboardFinance(expenses: results[0], income: results[1]);
});
