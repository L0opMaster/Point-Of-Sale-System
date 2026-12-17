import '../models/auth_models.dart';
import 'dining_access.dart';
import 'financial_access.dart';
import 'permissions.dart';
import 'reports_access.dart';
import 'shift_access.dart';

/// What the Dashboard (`/home`) shows a user. Every tile is one existing endpoint and opens with exactly the permission that endpoint's
/// guard accepts, so a tile never answers 403:
///
/// * Today's sales - `GET /api/reports/sales-summary` (`REPORTS_SALES_VIEW`)
/// * Shifts - `GET /api/shifts` (`SHIFTS_HISTORY_VIEW`), plus `GET /api/shifts/pending-approval` with `SHIFTS_VARIANCE_APPROVE`
/// * Held tickets - `GET /api/pos/held-tickets` (the Held Tickets screen's rule)
/// * Purchases - `GET /api/reports/purchase-summary` (`REPORTS_INVENTORY_VIEW` or `INV_SUMMARY_VIEW`)
/// * Finance - `GET /api/expenses` / `GET /api/other-incomes` (their `_VIEW`)
///
/// Held tickets alone do not open the Dashboard: a cashier holds that view and belongs on the Register. Permissions only: no role name is consulted.
class DashboardAccess {
  const DashboardAccess._();

  static const List<String> sales = ReportsAccess.sales;
  static const List<String> shifts = ShiftAccess.history;
  static const List<String> heldTickets = DiningAccess.tickets;
  static const List<String> inventory = ReportsAccess.inventory;
  static const List<String> expenses = FinancialAccess.expensesView;
  static const List<String> income = FinancialAccess.incomeView;

  /// The Dashboard opens with any management tile's view (any-of; the drawer's rules use the same shape).
  static const List<String> home = <String>[...sales, ...shifts, ...inventory, ...expenses, ...income];

  static bool canOpen(final User? user) => Permissions.hasAny(user, home);
  static bool canViewSales(final User? user) => Permissions.hasAny(user, sales);
  static bool canViewShifts(final User? user) => Permissions.hasAny(user, shifts);
  static bool canViewPendingApprovals(final User? user) => ShiftAccess.canDecideShifts(user);
  static bool canViewHeldTickets(final User? user) => Permissions.hasAny(user, heldTickets);
  static bool canViewInventory(final User? user) => Permissions.hasAny(user, inventory);
  static bool canViewExpenses(final User? user) => Permissions.hasAny(user, expenses);
  static bool canViewIncome(final User? user) => Permissions.hasAny(user, income);
}
