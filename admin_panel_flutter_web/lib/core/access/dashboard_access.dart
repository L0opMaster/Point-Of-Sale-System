import '../auth/auth_service.dart';

/// What the Dashboard shows a user, ported from the POS (`DashboardAccess`). Every tile is one existing endpoint and appears with exactly
/// the permission that endpoint's guard accepts, so a tile never answers 403:
///
/// * Today's sales - `GET /api/reports/sales-summary` (`REPORTS_SALES_VIEW`)
/// * Shifts - `GET /api/shifts` (`SHIFTS_HISTORY_VIEW`), plus `GET /api/shifts/pending-approval` with `SHIFTS_VARIANCE_APPROVE`
/// * Held tickets - `GET /api/pos/held-tickets` (the Held Tickets screen's rule)
/// * Purchases (the Inventory Summary figure) - `GET /api/reports/purchase-summary` (`REPORTS_INVENTORY_VIEW` or `INV_SUMMARY_VIEW`)
/// * Finance - `GET /api/expenses` / `GET /api/other-incomes` (their `_VIEW`)
///
/// Permissions only: no role name is consulted.
class DashboardAccess {
  const DashboardAccess._();

  static const List<String> sales = ['REPORTS_SALES_VIEW'];
  static const List<String> shifts = ['SHIFTS_HISTORY_VIEW'];
  static const List<String> pendingApprovals = ['SHIFTS_VARIANCE_APPROVE'];
  static const List<String> heldTickets = ['DINING_TICKETS_VIEW', 'POS_REGISTER_VIEW'];
  static const List<String> inventory = ['REPORTS_INVENTORY_VIEW', 'INV_SUMMARY_VIEW'];
  static const List<String> expenses = ['FINANCE_EXPENSES_VIEW'];
  static const List<String> income = ['FINANCE_INCOME_VIEW'];

  /// The Dashboard opens with any management tile's view (held tickets alone do not: a cashier holds that view).
  static const List<String> home = [...sales, ...shifts, ...inventory, ...expenses, ...income];

  static bool canOpen(final AdminUser? user) => user?.canAny(home) ?? false;
  static bool canViewSales(final AdminUser? user) => user?.canAny(sales) ?? false;
  static bool canViewShifts(final AdminUser? user) => user?.canAny(shifts) ?? false;
  static bool canViewPendingApprovals(final AdminUser? user) => user?.canAny(pendingApprovals) ?? false;
  static bool canViewHeldTickets(final AdminUser? user) => user?.canAny(heldTickets) ?? false;
  static bool canViewInventory(final AdminUser? user) => user?.canAny(inventory) ?? false;
  static bool canViewExpenses(final AdminUser? user) => user?.canAny(expenses) ?? false;
  static bool canViewIncome(final AdminUser? user) => user?.canAny(income) ?? false;
}
