import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/models/auth_models.dart';
import 'package:frontend_flutter_mobile_app/core/utils/financial_access.dart';

import 'fixtures/role_permissions.dart';

User _user(List<String> roles, [List<String>? permissions]) => User(
      id: 1,
      email: 'u@kaknnea.local',
      fullName: 'U',
      roles: roles,
      permissions: permissions ?? permissionsForRoles(roles),
    );

/// Permissions only, never role names: REPORTS_FINANCE_VIEW reads the income report, COST_VIEW reads anything that shows cost, and
/// each expense / other-income action is its own FINANCE_* permission.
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
    test('REPORTS_FINANCE_VIEW alone cannot add or edit expenses', () {
      final viewer = _user(['ACCOUNTANT'], ['REPORTS_FINANCE_VIEW']);
      expect(FinancialAccess.canManageExpenses(viewer), isFalse);
      expect(FinancialAccess.canManageOtherIncome(viewer), isFalse);
    });

    test('any one of create / edit / delete can', () {
      final u = _user(['ACCOUNTANT'], ['REPORTS_FINANCE_VIEW', 'FINANCE_EXPENSES_CREATE', 'FINANCE_INCOME_DELETE']);
      expect(FinancialAccess.canManageExpenses(u), isTrue);
      expect(FinancialAccess.canManageOtherIncome(u), isTrue);
    });

    test('FINANCE_EXPENSES_VIEW reads expenses without managing them', () {
      final u = _user(['X'], ['FINANCE_EXPENSES_VIEW']);
      expect(FinancialAccess.canViewExpenses(u), isTrue);
      expect(FinancialAccess.canManageExpenses(u), isFalse);
    });

    test('a cashier manages nothing', () {
      expect(FinancialAccess.canManageExpenses(_user(['CASHIER'])), isFalse);
      expect(FinancialAccess.canManageOtherIncome(_user(['CASHIER'])), isFalse);
    });
  });
}
