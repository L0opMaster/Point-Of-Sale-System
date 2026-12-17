import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/utils/financial_access.dart';

import 'fixtures/role_permissions.dart';

User _user(List<String> roles, [List<String>? permissions]) => User(
      id: 1,
      email: 'u@kaknnea.local',
      fullName: 'U',
      roles: roles,
      permissions: permissions ?? permissionsForRoles(roles),
    );

/// Permissions only, never role names: REPORTS_FINANCE_VIEW reads the income report, COST_VIEW reads anything that shows cost, and
/// managing expenses is a separate permission (the FINANCE_* rights). The purged REPORTS_VIEW / EXPENSE_* permissions grant nothing.
void main() {
  group('canViewFinancialReports (REPORTS_FINANCE_VIEW)', () {
    test('owner, manager and accountant hold it', () {
      expect(FinancialAccess.canViewFinancialReports(_user(['OWNER'])), isTrue);
      expect(FinancialAccess.canViewFinancialReports(_user(['MANAGER'])), isTrue);
      expect(FinancialAccess.canViewFinancialReports(_user(['ACCOUNTANT'])), isTrue);
    });

    test('a cashier, a system administrator and a signed-out user do not', () {
      expect(FinancialAccess.canViewFinancialReports(_user(['CASHIER'])), isFalse);
      expect(FinancialAccess.canViewFinancialReports(_user(['SYSTEM_ADMIN'])), isFalse);
      expect(FinancialAccess.canViewFinancialReports(null), isFalse);
    });

    test('the role name alone gives nothing: a MANAGER with no permissions sees nothing', () {
      expect(FinancialAccess.canViewFinancialReports(_user(['MANAGER'], const [])), isFalse);
      expect(FinancialAccess.canViewCost(_user(['OWNER'], const [])), isFalse);
    });

    test('an edited role is respected: any role holding the permission can', () {
      expect(FinancialAccess.canViewFinancialReports(_user(['CUSTOM'], ['REPORTS_FINANCE_VIEW'])), isTrue);
      expect(FinancialAccess.canViewFinancialReports(_user(['CUSTOM'], ['PERM_REPORTS_FINANCE_VIEW'])), isTrue);
      expect(FinancialAccess.canViewFinancialReports(_user(['CUSTOM'], ['REPORTS_VIEW'])), isFalse, reason: 'purged');
    });
  });

  group('cost needs COST_VIEW', () {
    test('manager and accountant see cost, a cashier does not', () {
      expect(FinancialAccess.canViewCost(_user(['MANAGER'])), isTrue);
      expect(FinancialAccess.canViewCost(_user(['ACCOUNTANT'])), isTrue);
      expect(FinancialAccess.canViewCost(_user(['CASHIER'])), isFalse);
    });

    test('REPORTS_FINANCE_VIEW alone does not show cost', () {
      expect(FinancialAccess.canViewCost(_user(['X'], ['REPORTS_FINANCE_VIEW'])), isFalse);
    });
  });

  group('managing is separate from viewing', () {
    test('the two views alone cannot add or edit expenses', () {
      final viewer = _user(['ACCOUNTANT'], ['FINANCE_EXPENSES_VIEW', 'FINANCE_INCOME_VIEW']);
      expect(FinancialAccess.canManageExpenses(viewer), isFalse);
      expect(FinancialAccess.canManageOtherIncome(viewer), isFalse);
    });

    test('the granular create / edit / delete rights manage; the purged EXPENSE_MANAGE does not', () {
      final u = _user(['ACCOUNTANT'], ['FINANCE_EXPENSES_EDIT', 'FINANCE_INCOME_DELETE']);
      expect(FinancialAccess.canManageExpenses(u), isTrue);
      expect(FinancialAccess.canManageOtherIncome(u), isTrue);
      final purged = _user(['ACCOUNTANT'], ['REPORTS_VIEW', 'EXPENSE_MANAGE']);
      expect(FinancialAccess.canManageExpenses(purged), isFalse);
      expect(FinancialAccess.canManageOtherIncome(purged), isFalse);
    });

    test('FINANCE_EXPENSES_VIEW reads expenses without managing them; the purged EXPENSE_VIEW reads nothing', () {
      final u = _user(['X'], ['FINANCE_EXPENSES_VIEW']);
      expect(FinancialAccess.canViewExpenses(u), isTrue);
      expect(FinancialAccess.canManageExpenses(u), isFalse);
      expect(FinancialAccess.canViewExpenses(_user(['X'], ['EXPENSE_VIEW'])), isFalse);
    });

    test('the granular rights are separate: each opens only its own action (V197)', () {
      final create = _user(['X'], ['FINANCE_EXPENSES_CREATE']);
      expect(FinancialAccess.canAddExpense(create), isTrue);
      expect(FinancialAccess.canEditExpense(create), isFalse);
      expect(FinancialAccess.canDeleteExpense(create), isFalse);
      expect(FinancialAccess.canManageExpenseCategories(create), isFalse);
      expect(FinancialAccess.canAddOtherIncome(create), isFalse, reason: 'the expense right is not the income right');
      final income = _user(['X'], ['FINANCE_INCOME_EDIT', 'FINANCE_INCOME_CATEGORIES_MANAGE']);
      expect(FinancialAccess.canEditOtherIncome(income), isTrue);
      expect(FinancialAccess.canManageOtherIncomeCategories(income), isTrue);
      expect(FinancialAccess.canDeleteOtherIncome(income), isFalse);
      expect(FinancialAccess.canEditExpense(income), isFalse);
      final legacy = _user(['X'], ['EXPENSE_MANAGE']);
      for (final can in [
        FinancialAccess.canAddExpense, FinancialAccess.canEditExpense, FinancialAccess.canDeleteExpense, FinancialAccess.canManageExpenseCategories,
        FinancialAccess.canAddOtherIncome, FinancialAccess.canEditOtherIncome, FinancialAccess.canDeleteOtherIncome, FinancialAccess.canManageOtherIncomeCategories,
      ]) {
        expect(can(legacy), isFalse, reason: 'EXPENSE_MANAGE was purged');
      }
      expect(FinancialAccess.canApproveExpense(legacy), isFalse, reason: 'approving is EXPENSE_APPROVE, not EXPENSE_MANAGE');
      expect(FinancialAccess.canApproveExpense(_user(['X'], ['EXPENSE_APPROVE'])), isTrue);
      expect(FinancialAccess.canApproveOtherIncome(_user(['X'], ['FINANCE_INCOME_APPROVE'])), isTrue);
    });

    test('viewing: the section views only; the purged REPORTS_VIEW opens nothing', () {
      expect(FinancialAccess.canViewExpenses(_user(['X'], ['FINANCE_EXPENSES_VIEW'])), isTrue);
      expect(FinancialAccess.canViewOtherIncome(_user(['X'], ['FINANCE_EXPENSES_VIEW'])), isFalse);
      expect(FinancialAccess.canViewOtherIncome(_user(['X'], ['FINANCE_INCOME_VIEW'])), isTrue);
      expect(FinancialAccess.canViewOtherIncome(_user(['X'], ['REPORTS_VIEW'])), isFalse);
      expect(FinancialAccess.canViewExpenses(_user(['X'], ['REPORTS_VIEW'])), isFalse);
      expect(FinancialAccess.canOpenFinance(_user(['X'], ['REPORTS_VIEW'])), isFalse);
      expect(FinancialAccess.canOpenFinance(_user(['X'], ['FINANCE_EXPENSES_CREATE', 'EXPENSE_APPROVE'])), isFalse, reason: 'an action opens no menu');
    });

    test('a cashier manages nothing', () {
      expect(FinancialAccess.canManageExpenses(_user(['CASHIER'])), isFalse);
      expect(FinancialAccess.canManageOtherIncome(_user(['CASHIER'])), isFalse);
    });
  });
}
