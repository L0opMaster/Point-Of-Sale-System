// The mobile app follows the POS app's strict granular permissions: a legacy-only name (POS_SALE, REPORTS_VIEW, TABLE_MANAGE,
// INVENTORY_MANAGE, and the retired PRODUCT_MANAGE, CATEGORY_MANAGE, ...) opens nothing, while the few names the server's guards still
// accept next to the granular ones (SHIFT_OPEN, ...) keep working.
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/models/auth_models.dart';
import 'package:frontend_flutter_mobile_app/core/utils/shift_access.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/user_account_model.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/drawer_permissions.dart';

User _user(List<String> permissions) =>
    User(id: 1, email: 'u@k', fullName: 'U', roles: const ['CUSTOM'], permissions: permissions);

void main() {
  group('legacy-only permissions open nothing', () {
    final legacy = _user(const [
      'POS_SALE', 'PAYMENT_PROCESS', 'REPORTS_VIEW', 'TABLE_MANAGE', 'INVENTORY_MANAGE', 'PURCHASE_MANAGE', 'SHIFT_MANAGE',
      'EXPENSE_MANAGE', 'EXPENSE_VIEW', 'CUSTOMER_MANAGE', 'USERS_MANAGE', 'ROLE_MANAGE', 'SETTINGS_MANAGE',
    ]);

    for (final route in [
      'pos', 'open-tickets', 'receipts', 'tables', 'add-table', 'inventory', 'purchase-orders', 'daily-purchases',
      'report-sales-summary', 'report-income', 'expenses', 'other-income', 'customers', 'shifts', 'shift-history',
      'useraccount', 'accessRole', 'settings',
    ]) {
      test(route, () => expect(DrawerPermissions.canOpen(legacy, route), isFalse));
    }
  });

  group('the granular permission opens it', () {
    final cases = <String, String>{
      'pos': 'POS_REGISTER_VIEW',
      'open-tickets': 'DINING_TICKETS_VIEW',
      'receipts': 'POS_RECEIPTS_VIEW',
      'tables': 'DINING_TABLES_VIEW',
      'inventory': 'INV_STOCK_LEVELS_VIEW',
      'purchase-orders': 'INV_PURCHASES_VIEW',
      'report-sales-summary': 'REPORTS_SALES_VIEW',
      'report-income': 'REPORTS_FINANCE_VIEW',
      'report-profit-loss': 'REPORTS_PROFIT_VIEW',
      'expenses': 'FINANCE_EXPENSES_VIEW',
      'other-income': 'FINANCE_INCOME_VIEW',
      'customers': 'CUSTOMERS_LIST_VIEW',
      'employeelist': 'HR_EMPLOYEES_VIEW',
      'useraccount': 'USERS_VIEW',
      'accessRole': 'ROLES_VIEW',
      'shifts': 'SHIFTS_CURRENT_VIEW',
      'shift-history': 'SHIFTS_HISTORY_VIEW',
      'reservations': 'DINING_RESERVATIONS_VIEW',
    };
    cases.forEach((route, permission) {
      test('$route <- $permission', () {
        expect(DrawerPermissions.canOpen(_user([permission]), route), isTrue);
        expect(DrawerPermissions.canOpen(_user(const ['SOMETHING_ELSE']), route), isFalse);
      });
    });
    test('the PERM_ prefix is the same permission', () {
      expect(DrawerPermissions.canOpen(_user(const ['PERM_POS_REGISTER_VIEW']), 'pos'), isTrue);
    });
  });

  group('the names the server still accepts next to the granular ones keep working', () {
    test('the retired catalog / inventory names (V206) open no entry', () {
      const retired = ['PRODUCT_MANAGE', 'CATEGORY_MANAGE', 'MODIFIER_MANAGE', 'DISCOUNT_MANAGE', 'INVENTORY_ADJUST', 'TRANSFER_MANAGE', 'SUPPLIER_MANAGE'];
      for (final r in DrawerPermissions.route.keys) {
        expect(DrawerPermissions.canOpen(_user(retired), r), isFalse, reason: r);
      }
    });
    test('SHIFT_OPEN / SHIFT_CLOSE / CASH_EVENT work for the shift actions', () {
      expect(ShiftAccess.canOpenShift(_user(const ['SHIFT_OPEN'])), isTrue);
      expect(ShiftAccess.canCloseOwnShift(_user(const ['SHIFT_CLOSE'])), isTrue);
      expect(ShiftAccess.canCashIn(_user(const ['CASH_EVENT'])), isTrue);
      expect(ShiftAccess.canCashOut(_user(const ['CASH_EVENT'])), isTrue);
    });
    test('SHIFT_MANAGE (purged) does not close a shift', () {
      expect(ShiftAccess.canCloseOwnShift(_user(const ['SHIFT_MANAGE'])), isFalse);
    });
  });

  group('UserAccountResponse.allStoresAccess', () {
    test('is read from the server, false when missing, never taken from the role', () {
      expect(UserAccountResponse.fromJson({'id': 1, 'roles': ['OWNER'], 'allStoresAccess': true}).allStoresAccess, isTrue);
      expect(UserAccountResponse.fromJson({'id': 2, 'roles': ['OWNER']}).allStoresAccess, isFalse);
      expect(UserAccountResponse.fromJson({'id': 3, 'roles': ['CASHIER'], 'allStoresAccess': false}).allStoresAccess, isFalse);
    });
  });
}
