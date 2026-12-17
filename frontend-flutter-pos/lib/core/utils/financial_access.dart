import '../models/auth_models.dart';
import 'permissions.dart';
import 'reports_access.dart';

/// Who sees the financial screens. These mirror the backend's own `@PreAuthorize` rules (the backend stays the authority; this
/// only keeps staff from seeing a tile that would answer 403). Permissions only: no role name is consulted.
///
/// Viewing and managing are separate: an accountant may read every financial report without being able to add, edit or delete an
/// expense. Cost figures (profit, COGS, purchase cost, valuation, item cost) need `COST_VIEW`.
class FinancialAccess {
  const FinancialAccess._();

  /// The income report: `REPORTS_FINANCE_VIEW`.
  static bool canViewFinancialReports(User? user) => ReportsAccess.canViewFinance(user);

  /// Anything that shows what an item COST us: profit & loss, COGS, purchase cost, inventory valuation, the cost column.
  static bool canViewCost(User? user) => Permissions.has(user, 'COST_VIEW');

  // ── Finance (V197): three levels - the Finance menu, a section's _VIEW (Expenses / Other income), the section's actions ──
  //
  // Every rule is the granular permission the server's guards on the expense and other-income controllers accept. `EXPENSE_APPROVE` stays next
  // to the two approve rights (it is the approval action's own name). The server decides every request; this is the "what is offered" rule.

  // expenses
  static const List<String> expensesView = <String>['FINANCE_EXPENSES_VIEW'];
  static const List<String> expensesCreate = <String>['FINANCE_EXPENSES_CREATE'];
  static const List<String> expensesEdit = <String>['FINANCE_EXPENSES_EDIT'];
  static const List<String> expensesDelete = <String>['FINANCE_EXPENSES_DELETE'];
  static const List<String> expensesApprove = <String>['FINANCE_EXPENSES_APPROVE', 'EXPENSE_APPROVE'];
  static const List<String> expensesCategories = <String>['FINANCE_EXPENSES_CATEGORIES_MANAGE'];

  // other income
  static const List<String> incomeView = <String>['FINANCE_INCOME_VIEW'];
  static const List<String> incomeCreate = <String>['FINANCE_INCOME_CREATE'];
  static const List<String> incomeEdit = <String>['FINANCE_INCOME_EDIT'];
  static const List<String> incomeDelete = <String>['FINANCE_INCOME_DELETE'];
  static const List<String> incomeApprove = <String>['FINANCE_INCOME_APPROVE', 'EXPENSE_APPROVE'];
  static const List<String> incomeCategories = <String>['FINANCE_INCOME_CATEGORIES_MANAGE'];

  /// The Finance menu shows when either section's view is held.
  static bool canOpenFinance(User? user) => canViewExpenses(user) || canViewOtherIncome(user);

  /// Read the expenses list: `FINANCE_EXPENSES_VIEW`.
  static bool canViewExpenses(User? user) => Permissions.hasAny(user, expensesView);

  /// Read the other-income list: `FINANCE_INCOME_VIEW`.
  static bool canViewOtherIncome(User? user) => Permissions.hasAny(user, incomeView);

  static bool canAddExpense(User? user) => Permissions.hasAny(user, expensesCreate);
  static bool canEditExpense(User? user) => Permissions.hasAny(user, expensesEdit);
  static bool canDeleteExpense(User? user) => Permissions.hasAny(user, expensesDelete);
  static bool canApproveExpense(User? user) => Permissions.hasAny(user, expensesApprove);

  /// The inline "New category" button of the expense form.
  static bool canManageExpenseCategories(User? user) => Permissions.hasAny(user, expensesCategories);

  static bool canAddOtherIncome(User? user) => Permissions.hasAny(user, incomeCreate);
  static bool canEditOtherIncome(User? user) => Permissions.hasAny(user, incomeEdit);
  static bool canDeleteOtherIncome(User? user) => Permissions.hasAny(user, incomeDelete);
  static bool canApproveOtherIncome(User? user) => Permissions.hasAny(user, incomeApprove);

  /// The inline "New category" button of the other-income form.
  static bool canManageOtherIncomeCategories(User? user) => Permissions.hasAny(user, incomeCategories);

  /// Add / edit / delete an expense or an other income: any one of the three granular rights.
  static bool canManageExpenses(User? user) =>
      canAddExpense(user) || canEditExpense(user) || canDeleteExpense(user);

  static bool canManageOtherIncome(User? user) =>
      canAddOtherIncome(user) || canEditOtherIncome(user) || canDeleteOtherIncome(user);
}
