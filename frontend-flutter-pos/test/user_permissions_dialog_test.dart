import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/pos/models/user_account_model.dart';
import 'package:frontend_flutter_pos/features/pos/services/user_account_service.dart';
import 'package:frontend_flutter_pos/features/pos/widgets/user_permissions_dialog.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_km.dart';

import 'test_l10n_helper.dart';

final _l10n = AppLocalizationsEn();

PermissionOption _o(String name) => PermissionOption(name: name);

class _FakeService extends UserAccountService {
  _FakeService(this.info);

  UserPermissionsResponse info;
  List<String>? sent;

  @override
  Future<List<UserAccountResponse>> listUsers() async => const [];
  @override
  Future<UserAccountResponse> createUser(UserAccountCreateRequest request) => throw UnimplementedError();
  @override
  Future<UserAccountResponse> setUserStatus(int id, bool active) => throw UnimplementedError();

  @override
  Future<UserPermissionsResponse> getPermissions(int id) async => info;

  @override
  Future<UserPermissionsResponse> setPermissions(int id, List<String> permissions, {String? reason}) async {
    sent = permissions;
    return info;
  }
}

UserPermissionsResponse _info({
  List<String> rolePermissions = const ['POS_REGISTER_VIEW'],
  List<String> extraPermissions = const [],
  List<String> grantable = const [],
}) =>
    UserPermissionsResponse(
      userId: 7,
      roles: const ['CASHIER'],
      rolePermissions: rolePermissions,
      extraPermissions: extraPermissions,
      grantable: [for (final g in grantable) _o(g)],
    );

Future<_FakeService> _open(WidgetTester tester, UserPermissionsResponse info) async {
  tester.view.physicalSize = const Size(1200, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final service = _FakeService(info);
  await tester.pumpWidget(ProviderScope(
    overrides: [userAccountServiceProvider.overrideWithValue(service)],
    child: MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: Consumer(
        builder: (context, ref, _) => Scaffold(
          body: TextButton(
            onPressed: () => showUserPermissionsDialog(
                context, ref, UserAccountResponse(id: 7, email: 'a@b.c', fullName: 'Sok', active: true, roles: const ['CASHIER'])),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return service;
}

Future<void> _expand(WidgetTester tester, String groupId) async {
  await tester.tap(find.byKey(ValueKey('perm-group-$groupId')));
  await tester.pumpAndSettle();
}

Finder _group(String id) => find.byKey(ValueKey('perm-group-$id'));
Finder _master(String id) => find.byKey(ValueKey('perm-group-check-$id'));
Finder _row(String permission) => find.byKey(ValueKey('perm-$permission'));
bool? _masterValue(WidgetTester tester, String id) => tester.widget<Checkbox>(_master(id)).value;

void main() {
  test('extraPermissionsToSend keeps extras the caller cannot see, and the legacy rows the dialog never shows', () {
    final info = _info(
      extraPermissions: ['VOID_SALE', 'CASH_EVENT', 'ADMIN'],
      grantable: ['VOID_SALE', 'DISCOUNT_APPLY', 'ADMIN'],
    );
    expect(extraPermissionsToSend(info, {'DISCOUNT_APPLY'}), ['DISCOUNT_APPLY', 'CASH_EVENT', 'ADMIN']);
    // nothing is sent twice
    expect(extraPermissionsToSend(info, {'VOID_SALE', 'DISCOUNT_APPLY'}).where((p) => p == 'VOID_SALE'), hasLength(1));
  });

  group('the tree', () {
    testWidgets('has the drawer\'s menus in the drawer\'s order, only those with something the caller may grant', (tester) async {
      await _open(
        tester,
        _info(grantable: ['SETTINGS_TAX_VIEW', 'POS_REGISTER_VIEW', 'INV_STOCK_LEVELS_VIEW', 'REPORTS_SALES_VIEW', 'SHIFTS_CURRENT_VIEW', 'CUSTOMERS_LIST_VIEW']),
      );
      final order = ['pos', 'inventory', 'reports', 'customers', 'shifts', 'settings'];
      final tops = [for (final id in order) tester.getTopLeft(_group(id)).dy];
      expect(tops, [...tops]..sort(), reason: 'drawer order');
      for (final absent in ['register', 'receipts', 'items', 'employees', 'tables', 'reservations', 'other']) {
        expect(_group(absent), findsNothing, reason: absent);
      }
      // the menus carry the drawer's own titles
      expect(find.text(_l10n.permGroupPosSales), findsOneWidget);
      expect(find.text(_l10n.posDrawerInventoryManagement), findsOneWidget);
      expect(find.text(_l10n.navReports), findsOneWidget);
      expect(find.text(_l10n.permGroupCustomersLoyalty), findsOneWidget);
      expect(find.text(_l10n.navShiftsCash), findsOneWidget);
      expect(find.text(_l10n.navSettings), findsOneWidget);
    });

    testWidgets('Finance (step 9): its own menu after Reports with the 2 sections and their actions nested; EXPENSE_APPROVE lives under "Other permissions" and the purged EXPENSE_VIEW / EXPENSE_MANAGE are not offered', (tester) async {
      await _open(
        tester,
        _info(grantable: [
          'REPORTS_SALES_VIEW', 'FINANCE_EXPENSES_VIEW', 'FINANCE_EXPENSES_CREATE', 'FINANCE_EXPENSES_EDIT', 'FINANCE_EXPENSES_DELETE',
          'FINANCE_EXPENSES_APPROVE', 'FINANCE_EXPENSES_CATEGORIES_MANAGE', 'FINANCE_INCOME_VIEW', 'FINANCE_INCOME_CREATE',
          'FINANCE_INCOME_EDIT', 'FINANCE_INCOME_DELETE', 'FINANCE_INCOME_APPROVE', 'FINANCE_INCOME_CATEGORIES_MANAGE',
          'EXPENSE_VIEW', 'EXPENSE_MANAGE', 'EXPENSE_APPROVE',
        ]),
      );
      expect(find.text(_l10n.navFinance), findsOneWidget);
      expect(tester.getTopLeft(_group('finance')).dy, greaterThan(tester.getTopLeft(_group('reports')).dy), reason: 'right after Reports');
      await _expand(tester, 'finance');
      for (final p in [
        'FINANCE_EXPENSES_VIEW', 'FINANCE_EXPENSES_CREATE', 'FINANCE_EXPENSES_EDIT', 'FINANCE_EXPENSES_DELETE', 'FINANCE_EXPENSES_APPROVE',
        'FINANCE_EXPENSES_CATEGORIES_MANAGE', 'FINANCE_INCOME_VIEW', 'FINANCE_INCOME_CREATE', 'FINANCE_INCOME_EDIT', 'FINANCE_INCOME_DELETE',
        'FINANCE_INCOME_APPROVE', 'FINANCE_INCOME_CATEGORIES_MANAGE',
      ]) {
        expect(_row(p), findsOneWidget, reason: p);
      }
      expect(find.text(_l10n.permFinanceExpensesCreate), findsOneWidget);
      expect(find.text(_l10n.permFinanceIncomeApprove), findsOneWidget);
      expect(find.text(_l10n.permFinanceCategoriesManage), findsNWidgets(2));
      // the legacy rows are not in Finance, nor in Reports: EXPENSE_APPROVE is under "Other permissions", the purged two are not offered at all
      for (final p in ['EXPENSE_VIEW', 'EXPENSE_MANAGE', 'EXPENSE_APPROVE']) {
        expect(_row(p), findsNothing, reason: '$p is not a row of an open menu');
      }
      await _expand(tester, 'other');
      expect(_row('EXPENSE_APPROVE'), findsOneWidget);
      for (final p in ['EXPENSE_VIEW', 'EXPENSE_MANAGE']) {
        expect(_row(p), findsNothing, reason: '$p was purged: nothing offers it any more');
      }
    });

    testWidgets('Employees & Identity (step 10): one menu with the 3 screens and their 15 actions nested; the purged EMPLOYEE_* / USERS_MANAGE / ROLE_MANAGE rows are not offered', (tester) async {
      const all = [
        'HR_EMPLOYEES_VIEW', 'HR_EMPLOYEES_SALARY_VIEW', 'HR_EMPLOYEES_CREATE', 'HR_EMPLOYEES_EDIT', 'HR_EMPLOYEES_DELETE', 'HR_POSITIONS_MANAGE',
        'HR_DEPARTMENTS_MANAGE', 'USERS_VIEW', 'USERS_CREATE', 'USERS_STATUS_MANAGE', 'USERS_ROLE_ASSIGN', 'USERS_PERMISSIONS_MANAGE',
        'USERS_STORES_MANAGE', 'ROLES_VIEW', 'ROLES_PERMISSIONS_EDIT', 'ROLES_GRANT_ALL', 'ROLES_AUDIT_VIEW', 'ROLES_CATALOG_VIEW',
      ];
      const legacy = ['EMPLOYEE_VIEW', 'EMPLOYEE_MANAGE', 'USERS_MANAGE', 'ROLE_MANAGE'];
      await _open(tester, _info(grantable: [...all, ...legacy]));
      expect(find.text(_l10n.permGroupEmployeesIdentity), findsOneWidget);
      await _expand(tester, 'employees');
      for (final p in all) {
        expect(_row(p), findsOneWidget, reason: p);
      }
      expect(find.text(_l10n.permHrEmployeesSalaryView), findsOneWidget);
      expect(find.text(_l10n.permUsersRoleAssign), findsOneWidget);
      expect(find.text(_l10n.permRolesGrantAll), findsOneWidget);
      for (final p in legacy) {
        expect(_row(p), findsNothing, reason: '$p was purged: it is not offered anywhere');
      }
      expect(find.text(_l10n.permGroupOther), findsNothing, reason: 'nothing is left over for Other permissions');
    });

    testWidgets('each menu says who it is recommended for, with how many of its permissions are on', (tester) async {
      await _open(tester, _info(rolePermissions: ['POS_REGISTER_VIEW'], grantable: ['POS_REGISTER_VIEW', 'POS_RECEIPTS_VOID', 'INV_STOCK_LEVELS_VIEW', 'SETTINGS_TAX_VIEW']));
      expect(find.text('Recommended for Cashiers, Managers · 1/2'), findsOneWidget); // POS_REGISTER_VIEW comes from the role
      expect(find.text('Recommended for Managers · 0/1'), findsOneWidget); // inventory
      expect(find.text('Recommended for Owners, Managers · 0/1'), findsOneWidget); // settings
    });

    testWidgets('a permission row is named after the drawer entry it opens, and lists the other entries it opens', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: ['POS_REGISTER_VIEW', 'INV_STOCK_LEVELS_VIEW']));
      await _expand(tester, 'pos');
      expect(find.descendant(of: _row('POS_REGISTER_VIEW'), matching: find.text(_l10n.posDrawerRegister)), findsOneWidget);
      expect(find.text(_l10n.permOpens(_l10n.posDrawerHeldTickets)), findsOneWidget);
      await _expand(tester, 'inventory');
      expect(find.descendant(of: _row('INV_STOCK_LEVELS_VIEW'), matching: find.text(_l10n.posDrawerStockLookup)), findsOneWidget);
    });

    testWidgets('the Inventory Management menu is 3 levels: 10 screens, each with its sensitive actions nested (33 rows; the inventory summary is a legacy report permission now)', (tester) async {
      final all = ['INV_STOCK_LEVELS_VIEW', 'INV_PURCHASES_VIEW', 'INV_TRANSFERS_VIEW', 'INV_ADJUSTMENTS_VIEW', 'INV_COUNTS_VIEW', 'INV_PRODUCTION_VIEW', 'INV_SUPPLIERS_VIEW', 'INV_HISTORY_VIEW', 'INV_VALUATION_VIEW', 'INV_DAILY_PURCHASE_VIEW', 'INV_PURCHASES_CREATE', 'INV_PURCHASES_APPROVE', 'INV_PURCHASES_CANCEL', 'INV_PURCHASES_RECEIVE', 'INV_PURCHASES_RETURN', 'INV_TRANSFERS_CREATE', 'INV_TRANSFERS_COMPLETE', 'INV_TRANSFERS_CANCEL', 'INV_ADJUSTMENTS_CREATE', 'INV_ADJUSTMENTS_STOCK_IN', 'INV_ADJUSTMENTS_CONVERT', 'INV_COUNTS_START', 'INV_COUNTS_ENTER', 'INV_COUNTS_POST', 'INV_PRODUCTION_RECIPE_MANAGE', 'INV_PRODUCTION_CREATE', 'INV_PRODUCTION_START', 'INV_PRODUCTION_COMPLETE', 'INV_PRODUCTION_CANCEL', 'INV_SUPPLIERS_MANAGE', 'INV_SUPPLIERS_DELETE', 'INV_DAILY_PURCHASE_MANAGE', 'INV_DAILY_PURCHASE_DELETE'];
      await _open(tester, _info(rolePermissions: [], grantable: all));
      expect(find.text('Recommended for Managers · 0/33'), findsOneWidget);
      await _expand(tester, 'inventory');
      for (final p in all) {
        expect(_row(p), findsOneWidget, reason: p);
      }
      // screens are named after their drawer entry
      expect(find.descendant(of: _row('INV_PURCHASES_VIEW'), matching: find.text(_l10n.posDrawerPurchaseOrders)), findsOneWidget);
      expect(find.descendant(of: _row('INV_COUNTS_POST'), matching: find.text(_l10n.permInvCountsPost)), findsOneWidget);
      expect(find.descendant(of: _row('INV_PURCHASES_APPROVE'), matching: find.text(_l10n.permInvPurchasesApprove)), findsOneWidget);
      // actions sit INDENTED under their screen, in order, below it
      for (final pair in const [
        ['INV_PURCHASES_VIEW', 'INV_PURCHASES_APPROVE'],
        ['INV_TRANSFERS_VIEW', 'INV_TRANSFERS_COMPLETE'],
        ['INV_COUNTS_VIEW', 'INV_COUNTS_POST'],
        ['INV_SUPPLIERS_VIEW', 'INV_SUPPLIERS_DELETE'],
      ]) {
        final screen = tester.getTopLeft(find.descendant(of: _row(pair[0]), matching: find.byType(Checkbox)));
        final action = tester.getTopLeft(find.descendant(of: _row(pair[1]), matching: find.byType(Checkbox)));
        expect(action.dx, greaterThan(screen.dx), reason: '${pair[1]} is nested under ${pair[0]}');
        expect(action.dy, greaterThan(screen.dy), reason: '${pair[1]} is below ${pair[0]}');
      }
      // a screen without sensitive actions has none nested
      expect(tester.getTopLeft(_row('INV_HISTORY_VIEW')).dx, tester.getTopLeft(_row('INV_STOCK_LEVELS_VIEW')).dx);
    });

    testWidgets('ticking an action also ticks its screen; clearing the screen clears its actions; other screens are untouched', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: ['INV_STOCK_LEVELS_VIEW', 'INV_PURCHASES_VIEW', 'INV_TRANSFERS_VIEW', 'INV_ADJUSTMENTS_VIEW', 'INV_COUNTS_VIEW', 'INV_PRODUCTION_VIEW', 'INV_SUPPLIERS_VIEW', 'INV_HISTORY_VIEW', 'INV_VALUATION_VIEW', 'INV_DAILY_PURCHASE_VIEW', 'INV_PURCHASES_CREATE', 'INV_PURCHASES_APPROVE', 'INV_PURCHASES_CANCEL', 'INV_PURCHASES_RECEIVE', 'INV_PURCHASES_RETURN', 'INV_TRANSFERS_CREATE', 'INV_TRANSFERS_COMPLETE', 'INV_TRANSFERS_CANCEL', 'INV_ADJUSTMENTS_CREATE', 'INV_ADJUSTMENTS_STOCK_IN', 'INV_ADJUSTMENTS_CONVERT', 'INV_COUNTS_START', 'INV_COUNTS_ENTER', 'INV_COUNTS_POST', 'INV_PRODUCTION_RECIPE_MANAGE', 'INV_PRODUCTION_CREATE', 'INV_PRODUCTION_START', 'INV_PRODUCTION_COMPLETE', 'INV_PRODUCTION_CANCEL', 'INV_SUPPLIERS_MANAGE', 'INV_SUPPLIERS_DELETE', 'INV_DAILY_PURCHASE_MANAGE', 'INV_DAILY_PURCHASE_DELETE']));
      await _expand(tester, 'inventory');
      bool? on(String p) => tester.widget<CheckboxListTile>(_row(p)).value;
      Future<void> tap(String p) async {
        await tester.ensureVisible(_row(p));
        await tester.tap(_row(p));
        await tester.pumpAndSettle();
      }

      await tap('INV_COUNTS_POST');
      expect(on('INV_COUNTS_POST'), isTrue);
      expect(on('INV_COUNTS_VIEW'), isTrue, reason: 'an action is useless without its screen');
      expect(on('INV_COUNTS_START'), isFalse);
      expect(on('INV_PURCHASES_VIEW'), isFalse);
      await tap('INV_COUNTS_START');
      await tap('INV_COUNTS_VIEW'); // clearing the screen
      expect(on('INV_COUNTS_VIEW'), isFalse);
      expect(on('INV_COUNTS_POST'), isFalse);
      expect(on('INV_COUNTS_START'), isFalse);
      // ticking the screen alone gives no action
      await tap('INV_COUNTS_VIEW');
      expect(on('INV_COUNTS_VIEW'), isTrue);
      expect(on('INV_COUNTS_POST'), isFalse);
    });

    testWidgets('saving sends the screen together with the ticked action, and nothing else', (tester) async {
      final service = await _open(tester, _info(rolePermissions: [], grantable: ['INV_STOCK_LEVELS_VIEW', 'INV_PURCHASES_VIEW', 'INV_TRANSFERS_VIEW', 'INV_ADJUSTMENTS_VIEW', 'INV_COUNTS_VIEW', 'INV_PRODUCTION_VIEW', 'INV_SUPPLIERS_VIEW', 'INV_HISTORY_VIEW', 'INV_VALUATION_VIEW', 'INV_DAILY_PURCHASE_VIEW', 'INV_PURCHASES_CREATE', 'INV_PURCHASES_APPROVE', 'INV_PURCHASES_CANCEL', 'INV_PURCHASES_RECEIVE', 'INV_PURCHASES_RETURN', 'INV_TRANSFERS_CREATE', 'INV_TRANSFERS_COMPLETE', 'INV_TRANSFERS_CANCEL', 'INV_ADJUSTMENTS_CREATE', 'INV_ADJUSTMENTS_STOCK_IN', 'INV_ADJUSTMENTS_CONVERT', 'INV_COUNTS_START', 'INV_COUNTS_ENTER', 'INV_COUNTS_POST', 'INV_PRODUCTION_RECIPE_MANAGE', 'INV_PRODUCTION_CREATE', 'INV_PRODUCTION_START', 'INV_PRODUCTION_COMPLETE', 'INV_PRODUCTION_CANCEL', 'INV_SUPPLIERS_MANAGE', 'INV_SUPPLIERS_DELETE', 'INV_DAILY_PURCHASE_MANAGE', 'INV_DAILY_PURCHASE_DELETE']));
      await _expand(tester, 'inventory');
      await tester.ensureVisible(_row('INV_PURCHASES_APPROVE'));
      await tester.tap(_row('INV_PURCHASES_APPROVE'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('user-permissions-save')));
      await tester.pumpAndSettle();
      expect(service.sent!.toSet(), {'INV_PURCHASES_APPROVE', 'INV_PURCHASES_VIEW'});
    });

    testWidgets('what the role already gives is locked and ticked; clearing its screen never touches it', (tester) async {
      await _open(tester, _info(rolePermissions: ['INV_TRANSFERS_VIEW', 'INV_TRANSFERS_CREATE'], grantable: ['INV_STOCK_LEVELS_VIEW', 'INV_PURCHASES_VIEW', 'INV_TRANSFERS_VIEW', 'INV_ADJUSTMENTS_VIEW', 'INV_COUNTS_VIEW', 'INV_PRODUCTION_VIEW', 'INV_SUPPLIERS_VIEW', 'INV_HISTORY_VIEW', 'INV_VALUATION_VIEW', 'INV_DAILY_PURCHASE_VIEW', 'INV_PURCHASES_CREATE', 'INV_PURCHASES_APPROVE', 'INV_PURCHASES_CANCEL', 'INV_PURCHASES_RECEIVE', 'INV_PURCHASES_RETURN', 'INV_TRANSFERS_CREATE', 'INV_TRANSFERS_COMPLETE', 'INV_TRANSFERS_CANCEL', 'INV_ADJUSTMENTS_CREATE', 'INV_ADJUSTMENTS_STOCK_IN', 'INV_ADJUSTMENTS_CONVERT', 'INV_COUNTS_START', 'INV_COUNTS_ENTER', 'INV_COUNTS_POST', 'INV_PRODUCTION_RECIPE_MANAGE', 'INV_PRODUCTION_CREATE', 'INV_PRODUCTION_START', 'INV_PRODUCTION_COMPLETE', 'INV_PRODUCTION_CANCEL', 'INV_SUPPLIERS_MANAGE', 'INV_SUPPLIERS_DELETE', 'INV_DAILY_PURCHASE_MANAGE', 'INV_DAILY_PURCHASE_DELETE']));
      await _expand(tester, 'inventory');
      expect(tester.widget<CheckboxListTile>(_row('INV_TRANSFERS_CREATE')).onChanged, isNull);
      expect(tester.widget<CheckboxListTile>(_row('INV_TRANSFERS_CREATE')).value, isTrue);
      expect(tester.widget<CheckboxListTile>(_row('INV_TRANSFERS_COMPLETE')).value, isFalse);
      await tester.ensureVisible(_row('INV_TRANSFERS_COMPLETE'));
      await tester.tap(_row('INV_TRANSFERS_COMPLETE'));
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(_row('INV_TRANSFERS_COMPLETE')).value, isTrue);
      expect(tester.widget<CheckboxListTile>(_row('INV_TRANSFERS_VIEW')).value, isTrue, reason: 'locked by the role');
    });

    testWidgets('the menu master ticks and clears every screen and action at once', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: ['INV_STOCK_LEVELS_VIEW', 'INV_PURCHASES_VIEW', 'INV_TRANSFERS_VIEW', 'INV_ADJUSTMENTS_VIEW', 'INV_COUNTS_VIEW', 'INV_PRODUCTION_VIEW', 'INV_SUPPLIERS_VIEW', 'INV_HISTORY_VIEW', 'INV_VALUATION_VIEW', 'INV_DAILY_PURCHASE_VIEW', 'INV_PURCHASES_CREATE', 'INV_PURCHASES_APPROVE', 'INV_PURCHASES_CANCEL', 'INV_PURCHASES_RECEIVE', 'INV_PURCHASES_RETURN', 'INV_TRANSFERS_CREATE', 'INV_TRANSFERS_COMPLETE', 'INV_TRANSFERS_CANCEL', 'INV_ADJUSTMENTS_CREATE', 'INV_ADJUSTMENTS_STOCK_IN', 'INV_ADJUSTMENTS_CONVERT', 'INV_COUNTS_START', 'INV_COUNTS_ENTER', 'INV_COUNTS_POST', 'INV_PRODUCTION_RECIPE_MANAGE', 'INV_PRODUCTION_CREATE', 'INV_PRODUCTION_START', 'INV_PRODUCTION_COMPLETE', 'INV_PRODUCTION_CANCEL', 'INV_SUPPLIERS_MANAGE', 'INV_SUPPLIERS_DELETE', 'INV_DAILY_PURCHASE_MANAGE', 'INV_DAILY_PURCHASE_DELETE']));
      await tester.tap(_master('inventory'));
      await tester.pumpAndSettle();
      expect(_masterValue(tester, 'inventory'), isTrue);
      expect(find.text('Recommended for Managers · 33/33'), findsOneWidget);
      await tester.tap(_master('inventory'));
      await tester.pumpAndSettle();
      expect(_masterValue(tester, 'inventory'), isFalse);
    });

    testWidgets('a caller who may hand out an action but not its screen sees the action at the top level of the menu', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: ['INV_COUNTS_POST', 'INV_HISTORY_VIEW']));
      await _expand(tester, 'inventory');
      expect(_row('INV_COUNTS_POST'), findsOneWidget);
      expect(_row('INV_COUNTS_VIEW'), findsNothing);
      expect(tester.getTopLeft(_row('INV_COUNTS_POST')).dx, tester.getTopLeft(_row('INV_HISTORY_VIEW')).dx);
      await tester.ensureVisible(_row('INV_COUNTS_POST'));
      await tester.tap(_row('INV_COUNTS_POST'));
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(_row('INV_COUNTS_POST')).value, isTrue);
      expect(tester.widget<CheckboxListTile>(_row('INV_HISTORY_VIEW')).value, isFalse);
    });

    testWidgets('the purged and step-1 inventory names are never offered', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: ['INV_COUNTS_VIEW', 'INVENTORY_MANAGE', 'PURCHASE_MANAGE', 'INV_COUNTS']));
      await _expand(tester, 'inventory');
      expect(_row('INV_COUNTS_VIEW'), findsOneWidget);
      expect(_group('other'), findsNothing, reason: 'nothing left to list under "Other"');
      expect(_row('INVENTORY_MANAGE'), findsNothing, reason: 'purged');
      expect(_row('PURCHASE_MANAGE'), findsNothing, reason: 'purged');
      expect(_row('INV_COUNTS'), findsNothing, reason: 'the V188 name is retired');
    });

    testWidgets('the Items menu is 3 levels: 6 screens in drawer order, each with its actions nested (22 rows)', (tester) async {
      final all = ['CATALOG_ITEMS_VIEW', 'CATALOG_CATEGORIES_VIEW', 'CATALOG_MODIFIERS_VIEW', 'CATALOG_UNITS_VIEW', 'CATALOG_DISCOUNTS_VIEW', 'CATALOG_PRICE_LISTS_VIEW', 'CATALOG_ITEMS_CREATE', 'CATALOG_ITEMS_EDIT', 'CATALOG_ITEMS_COST_ADJUST', 'CATALOG_ITEMS_DELETE', 'CATALOG_CATEGORIES_CREATE', 'CATALOG_CATEGORIES_EDIT', 'CATALOG_MODIFIERS_CREATE', 'CATALOG_MODIFIERS_EDIT', 'CATALOG_MODIFIERS_DELETE', 'CATALOG_MODIFIERS_ASSIGN', 'CATALOG_UNITS_CREATE', 'CATALOG_UNITS_EDIT', 'CATALOG_DISCOUNTS_CREATE', 'CATALOG_DISCOUNTS_EDIT', 'CATALOG_DISCOUNTS_DELETE', 'CATALOG_PRICE_LISTS_MANAGE'];
      await _open(tester, _info(rolePermissions: [], grantable: all));
      expect(find.text('Recommended for Managers · 0/22'), findsOneWidget);
      await _expand(tester, 'items');
      for (final p in all) {
        expect(_row(p), findsOneWidget, reason: p);
      }
      // screens are named after their drawer entry; actions have their own labels
      expect(find.descendant(of: _row('CATALOG_ITEMS_VIEW'), matching: find.text(_l10n.posDrawerItemList)), findsOneWidget);
      expect(find.descendant(of: _row('CATALOG_CATEGORIES_VIEW'), matching: find.text(_l10n.navCategories)), findsOneWidget);
      expect(find.descendant(of: _row('CATALOG_MODIFIERS_VIEW'), matching: find.text(_l10n.posDrawerModifiers)), findsOneWidget);
      expect(find.descendant(of: _row('CATALOG_UNITS_VIEW'), matching: find.text(_l10n.posDrawerUnits)), findsOneWidget);
      expect(find.descendant(of: _row('CATALOG_DISCOUNTS_VIEW'), matching: find.text(_l10n.posDrawerDiscounts)), findsOneWidget);
      expect(find.descendant(of: _row('CATALOG_PRICE_LISTS_VIEW'), matching: find.text(_l10n.permCatalogPriceLists)), findsOneWidget);
      expect(find.descendant(of: _row('CATALOG_ITEMS_COST_ADJUST'), matching: find.text('Adjust Cost')), findsOneWidget);
      expect(find.descendant(of: _row('CATALOG_MODIFIERS_ASSIGN'), matching: find.text(_l10n.permCatalogModifiersAssign)), findsOneWidget);
      // the screens come in the drawer's order, top to bottom
      final tops = [for (final p in ['CATALOG_ITEMS_VIEW', 'CATALOG_CATEGORIES_VIEW', 'CATALOG_MODIFIERS_VIEW', 'CATALOG_UNITS_VIEW', 'CATALOG_DISCOUNTS_VIEW', 'CATALOG_PRICE_LISTS_VIEW']) tester.getTopLeft(_row(p)).dy];
      expect(tops, [...tops]..sort());
      // actions sit INDENTED under their screen
      for (final pair in const [
        ['CATALOG_ITEMS_VIEW', 'CATALOG_ITEMS_CREATE'],
        ['CATALOG_ITEMS_VIEW', 'CATALOG_ITEMS_DELETE'],
        ['CATALOG_CATEGORIES_VIEW', 'CATALOG_CATEGORIES_EDIT'],
        ['CATALOG_MODIFIERS_VIEW', 'CATALOG_MODIFIERS_ASSIGN'],
        ['CATALOG_UNITS_VIEW', 'CATALOG_UNITS_EDIT'],
        ['CATALOG_DISCOUNTS_VIEW', 'CATALOG_DISCOUNTS_DELETE'],
        ['CATALOG_PRICE_LISTS_VIEW', 'CATALOG_PRICE_LISTS_MANAGE'],
      ]) {
        final screen = tester.getTopLeft(find.descendant(of: _row(pair[0]), matching: find.byType(Checkbox)));
        final action = tester.getTopLeft(find.descendant(of: _row(pair[1]), matching: find.byType(Checkbox)));
        expect(action.dx, greaterThan(screen.dx), reason: '${pair[1]} is nested under ${pair[0]}');
        expect(action.dy, greaterThan(screen.dy), reason: '${pair[1]} is below ${pair[0]}');
      }
    });

    testWidgets('ticking an Items action also ticks its screen; clearing the screen clears its actions; other screens are untouched', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: ['CATALOG_ITEMS_VIEW', 'CATALOG_CATEGORIES_VIEW', 'CATALOG_MODIFIERS_VIEW', 'CATALOG_UNITS_VIEW', 'CATALOG_DISCOUNTS_VIEW', 'CATALOG_PRICE_LISTS_VIEW', 'CATALOG_ITEMS_CREATE', 'CATALOG_ITEMS_EDIT', 'CATALOG_ITEMS_COST_ADJUST', 'CATALOG_ITEMS_DELETE', 'CATALOG_CATEGORIES_CREATE', 'CATALOG_CATEGORIES_EDIT', 'CATALOG_MODIFIERS_CREATE', 'CATALOG_MODIFIERS_EDIT', 'CATALOG_MODIFIERS_DELETE', 'CATALOG_MODIFIERS_ASSIGN', 'CATALOG_UNITS_CREATE', 'CATALOG_UNITS_EDIT', 'CATALOG_DISCOUNTS_CREATE', 'CATALOG_DISCOUNTS_EDIT', 'CATALOG_DISCOUNTS_DELETE', 'CATALOG_PRICE_LISTS_MANAGE']));
      await _expand(tester, 'items');
      bool? on(String p) => tester.widget<CheckboxListTile>(_row(p)).value;
      Future<void> tap(String p) async {
        await tester.ensureVisible(_row(p));
        await tester.tap(_row(p));
        await tester.pumpAndSettle();
      }

      await tap('CATALOG_ITEMS_COST_ADJUST');
      expect(on('CATALOG_ITEMS_COST_ADJUST'), isTrue);
      expect(on('CATALOG_ITEMS_VIEW'), isTrue, reason: 'an action is useless without its screen');
      expect(on('CATALOG_ITEMS_EDIT'), isFalse);
      expect(on('CATALOG_CATEGORIES_VIEW'), isFalse);
      await tap('CATALOG_ITEMS_DELETE');
      await tap('CATALOG_ITEMS_VIEW'); // clearing the screen
      expect(on('CATALOG_ITEMS_VIEW'), isFalse);
      expect(on('CATALOG_ITEMS_COST_ADJUST'), isFalse);
      expect(on('CATALOG_ITEMS_DELETE'), isFalse);
      // a modifier assignment ticks the Modifiers screen, not the Items one
      await tap('CATALOG_MODIFIERS_ASSIGN');
      expect(on('CATALOG_MODIFIERS_VIEW'), isTrue);
      expect(on('CATALOG_ITEMS_VIEW'), isFalse);
      // the price list action ticks the price list view
      await tap('CATALOG_PRICE_LISTS_MANAGE');
      expect(on('CATALOG_PRICE_LISTS_VIEW'), isTrue);
    });

    testWidgets('saving sends the Items screen together with the ticked action, and nothing else', (tester) async {
      final service = await _open(tester, _info(rolePermissions: [], grantable: ['CATALOG_ITEMS_VIEW', 'CATALOG_CATEGORIES_VIEW', 'CATALOG_MODIFIERS_VIEW', 'CATALOG_UNITS_VIEW', 'CATALOG_DISCOUNTS_VIEW', 'CATALOG_PRICE_LISTS_VIEW', 'CATALOG_ITEMS_CREATE', 'CATALOG_ITEMS_EDIT', 'CATALOG_ITEMS_COST_ADJUST', 'CATALOG_ITEMS_DELETE', 'CATALOG_CATEGORIES_CREATE', 'CATALOG_CATEGORIES_EDIT', 'CATALOG_MODIFIERS_CREATE', 'CATALOG_MODIFIERS_EDIT', 'CATALOG_MODIFIERS_DELETE', 'CATALOG_MODIFIERS_ASSIGN', 'CATALOG_UNITS_CREATE', 'CATALOG_UNITS_EDIT', 'CATALOG_DISCOUNTS_CREATE', 'CATALOG_DISCOUNTS_EDIT', 'CATALOG_DISCOUNTS_DELETE', 'CATALOG_PRICE_LISTS_MANAGE']));
      await _expand(tester, 'items');
      await tester.ensureVisible(_row('CATALOG_UNITS_EDIT'));
      await tester.tap(_row('CATALOG_UNITS_EDIT'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('user-permissions-save')));
      await tester.pumpAndSettle();
      expect(service.sent!.toSet(), {'CATALOG_UNITS_EDIT', 'CATALOG_UNITS_VIEW'});
    });

    testWidgets('the Items menu master ticks and clears all 22 rows', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: ['CATALOG_ITEMS_VIEW', 'CATALOG_CATEGORIES_VIEW', 'CATALOG_MODIFIERS_VIEW', 'CATALOG_UNITS_VIEW', 'CATALOG_DISCOUNTS_VIEW', 'CATALOG_PRICE_LISTS_VIEW', 'CATALOG_ITEMS_CREATE', 'CATALOG_ITEMS_EDIT', 'CATALOG_ITEMS_COST_ADJUST', 'CATALOG_ITEMS_DELETE', 'CATALOG_CATEGORIES_CREATE', 'CATALOG_CATEGORIES_EDIT', 'CATALOG_MODIFIERS_CREATE', 'CATALOG_MODIFIERS_EDIT', 'CATALOG_MODIFIERS_DELETE', 'CATALOG_MODIFIERS_ASSIGN', 'CATALOG_UNITS_CREATE', 'CATALOG_UNITS_EDIT', 'CATALOG_DISCOUNTS_CREATE', 'CATALOG_DISCOUNTS_EDIT', 'CATALOG_DISCOUNTS_DELETE', 'CATALOG_PRICE_LISTS_MANAGE']));
      await tester.tap(_master('items'));
      await tester.pumpAndSettle();
      expect(_masterValue(tester, 'items'), isTrue);
      expect(find.text('Recommended for Managers · 22/22'), findsOneWidget);
      await tester.tap(_master('items'));
      await tester.pumpAndSettle();
      expect(_masterValue(tester, 'items'), isFalse);
    });

    testWidgets('the sample-data permission lands under "Other", never under a screen of the Items menu', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: ['CATALOG_ITEMS_VIEW', 'CATALOG_ITEMS_SEED']));
      await _expand(tester, 'items');
      expect(_row('CATALOG_ITEMS_VIEW'), findsOneWidget);
      expect(_row('CATALOG_ITEMS_SEED'), findsNothing);
      await _expand(tester, 'other');
      expect(_row('CATALOG_ITEMS_SEED'), findsOneWidget);
      // ticking the Items menu master never ticks the sample-data permission
      await tester.tap(_master('items'));
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(_row('CATALOG_ITEMS_SEED')).value, isFalse);
    });

    const settingsAll = [
      'SETTINGS_GENERAL_VIEW', 'SETTINGS_GENERAL_MANAGE',
      'SETTINGS_COMPANY_VIEW', 'SETTINGS_COMPANY_MANAGE',
      'SETTINGS_TAX_VIEW', 'SETTINGS_TAX_MANAGE',
      'SETTINGS_PAYMENT_METHODS_VIEW', 'SETTINGS_PAYMENT_METHODS_MANAGE',
      'SETTINGS_CURRENCIES_VIEW', 'SETTINGS_CURRENCIES_MANAGE', 'SETTINGS_CURRENCIES_RATE_MANAGE',
      'SETTINGS_PRINTERS_VIEW', 'SETTINGS_PRINTERS_MANAGE',
      'SETTINGS_POS_VIEW', 'SETTINGS_POS_MANAGE', 'SETTINGS_POS_SECURITY_MANAGE',
      'SETTINGS_STORE_VIEW', 'SETTINGS_STORE_MANAGE', 'SETTINGS_COMPANY_DEFAULTS_MANAGE', 'SETTINGS_LIMITS_MANAGE',
    ];

    testWidgets('the Settings menu is 3 levels: 8 categories with their 12 actions nested (20 rows), and the older store-admin permission', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: [...settingsAll, 'STORE_MANAGE']));
      expect(find.text('Recommended for Owners, Managers · 0/21'), findsOneWidget);
      await _expand(tester, 'settings');
      for (final p in settingsAll) {
        expect(_row(p), findsOneWidget, reason: p);
      }
      expect(find.descendant(of: _row('STORE_MANAGE'), matching: find.text(_l10n.storesRegistersTitle)), findsOneWidget);
      // categories carry the hub's own names, actions have their own
      expect(find.descendant(of: _row('SETTINGS_CURRENCIES_VIEW'), matching: find.text(_l10n.settingsCurrencies)), findsOneWidget);
      expect(find.descendant(of: _row('SETTINGS_CURRENCIES_RATE_MANAGE'), matching: find.text('Change Exchange Rates')), findsOneWidget);
      expect(find.descendant(of: _row('SETTINGS_POS_SECURITY_MANAGE'), matching: find.text('PIN, Discount Reason & Presets')), findsOneWidget);
      expect(find.descendant(of: _row('SETTINGS_STORE_VIEW'), matching: find.text('Store Values & Limits')), findsOneWidget);
      // an action sits below its category, indented
      for (final pair in const [
        ['SETTINGS_CURRENCIES_VIEW', 'SETTINGS_CURRENCIES_RATE_MANAGE'],
        ['SETTINGS_POS_VIEW', 'SETTINGS_POS_SECURITY_MANAGE'],
        ['SETTINGS_STORE_VIEW', 'SETTINGS_LIMITS_MANAGE'],
      ]) {
        final screen = tester.getTopLeft(find.descendant(of: _row(pair[0]), matching: find.byType(Checkbox)));
        final action = tester.getTopLeft(find.descendant(of: _row(pair[1]), matching: find.byType(Checkbox)));
        expect(action.dx, greaterThan(screen.dx), reason: '${pair[1]} is nested under ${pair[0]}');
        expect(action.dy, greaterThan(screen.dy), reason: '${pair[1]} is below ${pair[0]}');
      }
    });

    testWidgets('SETTINGS_MAINTENANCE_RUN sits under "Other permissions" (the purged SETTINGS_MANAGE is not offered); the Settings menu checkbox never ticks it', (tester) async {
      final svc = await _open(tester, _info(rolePermissions: [], grantable: [...settingsAll, 'SETTINGS_MANAGE', 'SETTINGS_MAINTENANCE_RUN']));
      // the Settings menu counts only its own 20 rows
      expect(find.text('Recommended for Owners, Managers · 0/20'), findsOneWidget);
      await _expand(tester, 'other');
      expect(_row('SETTINGS_MANAGE'), findsNothing);
      expect(_row('SETTINGS_MAINTENANCE_RUN'), findsOneWidget);
      await tester.tap(_master('settings'));
      await tester.pumpAndSettle();
      expect(_masterValue(tester, 'settings'), isTrue);
      await tester.tap(find.byKey(const ValueKey('user-permissions-save')));
      await tester.pumpAndSettle();
      expect(svc.sent!.toSet(), settingsAll.toSet(), reason: 'SETTINGS_MANAGE / SETTINGS_MAINTENANCE_RUN must not come with the menu checkbox');
    });

    testWidgets('ticking an action also ticks the category it lives on, and clearing the category clears its actions', (tester) async {
      final svc = await _open(tester, _info(rolePermissions: [], grantable: settingsAll));
      await _expand(tester, 'settings');
      await tester.tap(find.descendant(of: _row('SETTINGS_CURRENCIES_RATE_MANAGE'), matching: find.byType(Checkbox)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('user-permissions-save')));
      await tester.pumpAndSettle();
      expect(svc.sent!.toSet(), {'SETTINGS_CURRENCIES_RATE_MANAGE', 'SETTINGS_CURRENCIES_VIEW'});
    });

    const reportsAll = [
      'REPORTS_DAILY_VIEW', 'REPORTS_DAILY_EXPORT', 'REPORTS_SALES_VIEW', 'REPORTS_SALES_EXPORT', 'REPORTS_STAFF_VIEW', 'REPORTS_TAXES_VIEW',
      'REPORTS_INVENTORY_VIEW', 'REPORTS_INVENTORY_EXPORT', 'REPORTS_FINANCE_VIEW', 'REPORTS_PROFIT_VIEW', 'REPORTS_PROFIT_EXPORT', 'REPORTS_AUDIT_VIEW',
    ];

    testWidgets('the Reports menu is 3 levels: 8 categories with their 4 exports nested (12 rows)', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: reportsAll));
      expect(find.text('Recommended for Managers, Accountants · 0/12'), findsOneWidget);
      await _expand(tester, 'reports');
      for (final p in reportsAll) {
        expect(_row(p), findsOneWidget, reason: p);
      }
      expect(find.descendant(of: _row('REPORTS_PROFIT_VIEW'), matching: find.text('Profit & Cost')), findsOneWidget);
      expect(find.descendant(of: _row('REPORTS_SALES_EXPORT'), matching: find.text('Export')), findsOneWidget);
      for (final pair in const [
        ['REPORTS_DAILY_VIEW', 'REPORTS_DAILY_EXPORT'],
        ['REPORTS_SALES_VIEW', 'REPORTS_SALES_EXPORT'],
        ['REPORTS_INVENTORY_VIEW', 'REPORTS_INVENTORY_EXPORT'],
        ['REPORTS_PROFIT_VIEW', 'REPORTS_PROFIT_EXPORT'],
      ]) {
        final screen = tester.getTopLeft(find.descendant(of: _row(pair[0]), matching: find.byType(Checkbox)));
        final action = tester.getTopLeft(find.descendant(of: _row(pair[1]), matching: find.byType(Checkbox)));
        expect(action.dx, greaterThan(screen.dx), reason: '${pair[1]} is nested under ${pair[0]}');
        expect(action.dy, greaterThan(screen.dy), reason: '${pair[1]} is below ${pair[0]}');
      }
    });

    testWidgets('COST_VIEW and INV_SUMMARY_VIEW sit under "Other permissions" (the purged REPORTS_VIEW is not offered); the Reports menu checkbox never ticks them', (tester) async {
      const legacy = ['COST_VIEW', 'INV_SUMMARY_VIEW'];
      final svc = await _open(tester, _info(rolePermissions: [], grantable: [...reportsAll, ...legacy, 'REPORTS_VIEW']));
      expect(find.text('Recommended for Managers, Accountants · 0/12'), findsOneWidget, reason: 'the menu counts only its own 12 rows');
      await _expand(tester, 'other');
      for (final p in legacy) {
        expect(_row(p), findsOneWidget, reason: p);
      }
      expect(_row('REPORTS_VIEW'), findsNothing, reason: 'purged');
      await tester.tap(_master('reports'));
      await tester.pumpAndSettle();
      expect(_masterValue(tester, 'reports'), isTrue);
      await tester.tap(find.byKey(const ValueKey('user-permissions-save')));
      await tester.pumpAndSettle();
      expect(svc.sent!.toSet(), reportsAll.toSet(), reason: 'the old permissions must not come with the menu checkbox');
    });

    testWidgets('ticking an export also ticks its category (Export Profit -> Profit & Cost)', (tester) async {
      final svc = await _open(tester, _info(rolePermissions: [], grantable: reportsAll));
      await _expand(tester, 'reports');
      await tester.tap(find.descendant(of: _row('REPORTS_PROFIT_EXPORT'), matching: find.byType(Checkbox)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('user-permissions-save')));
      await tester.pumpAndSettle();
      expect(svc.sent!.toSet(), {'REPORTS_PROFIT_EXPORT', 'REPORTS_PROFIT_VIEW'});
    });

    const customersAll = [
      'CUSTOMERS_LIST_VIEW', 'CUSTOMERS_LIST_CREATE', 'CUSTOMERS_LIST_EDIT', 'CUSTOMERS_LIST_DELETE',
      'CUSTOMERS_CREDIT_VIEW', 'CUSTOMERS_CREDIT_LIMIT_MANAGE', 'CUSTOMERS_CREDIT_HOLD_MANAGE', 'CUSTOMERS_CREDIT_COLLECT',
      'CUSTOMERS_CREDIT_OPENING_BALANCE', 'CUSTOMERS_CREDIT_ADJUST',
      'CUSTOMERS_LOYALTY_VIEW', 'CUSTOMERS_LOYALTY_ADJUST_POINTS',
      'CUSTOMERS_REWARDS_VIEW', 'CUSTOMERS_REWARDS_MANAGE',
    ];

    testWidgets('the Customers & Loyalty menu is 3 levels: 4 screens with their 10 actions nested (14 rows)', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: customersAll));
      expect(find.text('Recommended for Cashiers, Managers · 0/14'), findsOneWidget);
      expect(find.text('Customers & Loyalty'), findsOneWidget);
      await _expand(tester, 'customers');
      for (final p in customersAll) {
        expect(_row(p), findsOneWidget, reason: p);
      }
      expect(find.descendant(of: _row('CUSTOMERS_LIST_VIEW'), matching: find.text(_l10n.posDrawerCustomerList)), findsOneWidget);
      expect(find.descendant(of: _row('CUSTOMERS_CREDIT_VIEW'), matching: find.text('Credit Accounts')), findsOneWidget);
      expect(find.descendant(of: _row('CUSTOMERS_CREDIT_ADJUST'), matching: find.text('Credit/Debit Notes')), findsOneWidget);
      expect(find.descendant(of: _row('CUSTOMERS_REWARDS_VIEW'), matching: find.text(_l10n.rewardsManagementTitle)), findsOneWidget);
      // actions sit INDENTED under their screen, below it
      for (final pair in const [
        ['CUSTOMERS_LIST_VIEW', 'CUSTOMERS_LIST_DELETE'],
        ['CUSTOMERS_CREDIT_VIEW', 'CUSTOMERS_CREDIT_HOLD_MANAGE'],
        ['CUSTOMERS_LOYALTY_VIEW', 'CUSTOMERS_LOYALTY_ADJUST_POINTS'],
        ['CUSTOMERS_REWARDS_VIEW', 'CUSTOMERS_REWARDS_MANAGE'],
      ]) {
        final screen = tester.getTopLeft(find.descendant(of: _row(pair[0]), matching: find.byType(Checkbox)));
        final action = tester.getTopLeft(find.descendant(of: _row(pair[1]), matching: find.byType(Checkbox)));
        expect(action.dx, greaterThan(screen.dx), reason: '${pair[1]} is nested under ${pair[0]}');
        expect(action.dy, greaterThan(screen.dy), reason: '${pair[1]} is below ${pair[0]}');
      }
    });

    testWidgets('the four old customer permissions were purged: they are not offered, and the menu checkbox never ticks them', (tester) async {
      const legacy = ['CUSTOMER_VIEW', 'CUSTOMER_MANAGE', 'CUSTOMER_CREDIT_MANAGE', 'LOYALTY_MANAGE'];
      final svc = await _open(tester, _info(rolePermissions: [], grantable: [...customersAll, ...legacy]));
      expect(find.text('Recommended for Cashiers, Managers · 0/14'), findsOneWidget, reason: 'the menu counts only its own 14 rows');
      expect(find.text(_l10n.permGroupOther), findsNothing, reason: 'nothing is left over for Other permissions');
      for (final p in legacy) {
        expect(_row(p), findsNothing, reason: p);
      }
      await tester.tap(_master('customers'));
      await tester.pumpAndSettle();
      expect(_masterValue(tester, 'customers'), isTrue);
      await tester.tap(find.byKey(const ValueKey('user-permissions-save')));
      await tester.pumpAndSettle();
      expect(svc.sent!.toSet(), customersAll.toSet(), reason: 'the old permissions must not come with the menu checkbox');
    });

    testWidgets('ticking an action also ticks its screen (Credit Limit -> Credit Accounts)', (tester) async {
      final svc = await _open(tester, _info(rolePermissions: [], grantable: customersAll));
      await _expand(tester, 'customers');
      await tester.tap(find.descendant(of: _row('CUSTOMERS_CREDIT_LIMIT_MANAGE'), matching: find.byType(Checkbox)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('user-permissions-save')));
      await tester.pumpAndSettle();
      expect(svc.sent!.toSet(), {'CUSTOMERS_CREDIT_LIMIT_MANAGE', 'CUSTOMERS_CREDIT_VIEW'});
    });

    const posAll = [
      'POS_REGISTER_VIEW', 'POS_REGISTER_SELL', 'POS_REGISTER_PAY', 'POS_REGISTER_PAY_LATER', 'POS_REGISTER_DISCOUNT', 'POS_REGISTER_DISCOUNT_OVER_LIMIT', 'POS_REGISTER_PRICE_OVERRIDE',
      'POS_RECEIPTS_VIEW', 'POS_RECEIPTS_VIEW_ALL', 'POS_RECEIPTS_REPRINT_ANY', 'POS_RECEIPTS_REFUND', 'POS_RECEIPTS_REFUND_APPROVE', 'POS_RECEIPTS_VOID', 'POS_RECEIPTS_RESTORE',
      'POS_ORDER_AUDIT_VIEW',
    ];

    testWidgets('the POS & Sales menu is 3 levels: Register (6 actions), Receipts (6 actions) and Order Audit, with their English names (15 rows)', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: posAll));
      expect(find.text('Recommended for Cashiers, Managers · 0/15'), findsOneWidget);
      expect(find.text('POS & Sales'), findsOneWidget);
      await _expand(tester, 'pos');
      for (final p in posAll) {
        expect(_row(p), findsOneWidget, reason: p);
      }
      for (final e in {
        'POS_REGISTER_VIEW': 'Register',
        'POS_REGISTER_SELL': 'Sell',
        'POS_REGISTER_PAY': 'Pay',
        'POS_REGISTER_PAY_LATER': 'Pay Later',
        'POS_REGISTER_DISCOUNT': 'Discount',
        'POS_REGISTER_DISCOUNT_OVER_LIMIT': 'Discount Over Limit',
        'POS_REGISTER_PRICE_OVERRIDE': 'Price Override',
        'POS_RECEIPTS_VIEW': 'Receipts',
        'POS_RECEIPTS_VIEW_ALL': 'View All Stores',
        'POS_RECEIPTS_REPRINT_ANY': 'Reprint Any Date',
        'POS_RECEIPTS_REFUND': 'Refund',
        'POS_RECEIPTS_REFUND_APPROVE': 'Refund Approver',
        'POS_RECEIPTS_VOID': 'Void',
        'POS_RECEIPTS_RESTORE': 'Restore',
      }.entries) {
        expect(find.descendant(of: _row(e.key), matching: find.text(e.value)), findsOneWidget, reason: e.key);
      }
      expect(find.descendant(of: _row('POS_ORDER_AUDIT_VIEW'), matching: find.text(_l10n.posDrawerOrderAuditLog)), findsOneWidget);
      // the order: Register, its actions, Receipts, its actions, Order Audit - each action indented under its own screen
      final tops = [for (final p in posAll) tester.getTopLeft(_row(p)).dy];
      expect(tops, [...tops]..sort(), reason: 'screens and their actions in the drawer order');
      for (final pair in const [
        ['POS_REGISTER_VIEW', 'POS_REGISTER_PAY_LATER'],
        ['POS_RECEIPTS_VIEW', 'POS_RECEIPTS_VOID'],
      ]) {
        final screen = tester.getTopLeft(find.descendant(of: _row(pair[0]), matching: find.byType(Checkbox)));
        final action = tester.getTopLeft(find.descendant(of: _row(pair[1]), matching: find.byType(Checkbox)));
        expect(action.dx, greaterThan(screen.dx), reason: '${pair[1]} is nested under ${pair[0]}');
      }
      // Order Audit has no actions: it sits at the screen level
      expect(tester.getTopLeft(_row('POS_ORDER_AUDIT_VIEW')).dx, tester.getTopLeft(_row('POS_REGISTER_VIEW')).dx);
    });

    testWidgets('the POS & Sales names come out in Khmer too', (tester) async {
      final km = AppLocalizationsKm();
      for (final text in [
        km.permGroupPosSales, km.permPosRegisterSell, km.permPosRegisterPay, km.permPosRegisterPayLater, km.permPosRegisterDiscount,
        km.permPosRegisterDiscountOverLimit, km.permPosRegisterPriceOverride, km.permPosReceiptsViewAll, km.permPosReceiptsReprintAny,
        km.permPosReceiptsRefund, km.permPosReceiptsRefundApprove, km.permPosReceiptsVoid, km.permPosReceiptsRestore,
      ]) {
        expect(text.trim(), isNotEmpty);
      }
      expect(km.permGroupPosSales, isNot(_l10n.permGroupPosSales));
      expect(km.permPosRegisterPayLater, isNot(_l10n.permPosRegisterPayLater));
      expect(km.permPosReceiptsVoid, isNot(_l10n.permPosReceiptsVoid));
    });

    testWidgets('ticking an action ticks its screen (Pay Later -> Register, Void -> Receipts); clearing a screen clears its actions; the other screen is untouched', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: posAll));
      await _expand(tester, 'pos');
      bool? on(String p) => tester.widget<CheckboxListTile>(_row(p)).value;
      Future<void> tap(String p) async {
        await tester.ensureVisible(_row(p));
        await tester.tap(_row(p));
        await tester.pumpAndSettle();
      }

      await tap('POS_REGISTER_PAY_LATER');
      expect(on('POS_REGISTER_PAY_LATER'), isTrue);
      expect(on('POS_REGISTER_VIEW'), isTrue, reason: 'an action is useless without its screen');
      expect(on('POS_REGISTER_SELL'), isFalse);
      expect(on('POS_RECEIPTS_VIEW'), isFalse);
      await tap('POS_RECEIPTS_VOID');
      expect(on('POS_RECEIPTS_VIEW'), isTrue);
      expect(on('POS_RECEIPTS_REFUND'), isFalse);
      await tap('POS_REGISTER_VIEW'); // clearing the Register screen
      expect(on('POS_REGISTER_VIEW'), isFalse);
      expect(on('POS_REGISTER_PAY_LATER'), isFalse);
      expect(on('POS_RECEIPTS_VIEW'), isTrue, reason: 'Receipts keeps what it had');
      expect(on('POS_RECEIPTS_VOID'), isTrue);
      // ticking the screen alone gives no action
      await tap('POS_REGISTER_VIEW');
      expect(on('POS_REGISTER_VIEW'), isTrue);
      expect(on('POS_REGISTER_SELL'), isFalse);
    });

    testWidgets('saving sends the screen together with the ticked action, and nothing else', (tester) async {
      final service = await _open(tester, _info(rolePermissions: [], grantable: posAll));
      await _expand(tester, 'pos');
      await tester.ensureVisible(_row('POS_RECEIPTS_RESTORE'));
      await tester.tap(_row('POS_RECEIPTS_RESTORE'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('user-permissions-save')));
      await tester.pumpAndSettle();
      expect(service.sent!.toSet(), {'POS_RECEIPTS_RESTORE', 'POS_RECEIPTS_VIEW'});
    });

    testWidgets('the master checkbox of POS & Sales ticks all 15 and clears them again; a role\'s own permission is locked and counted', (tester) async {
      final svc = await _open(tester, _info(rolePermissions: ['POS_REGISTER_VIEW'], grantable: posAll));
      expect(_masterValue(tester, 'pos'), isNull, reason: '1 of 15 comes from the role');
      await tester.tap(_master('pos'));
      await tester.pumpAndSettle();
      expect(_masterValue(tester, 'pos'), isTrue);
      await tester.tap(find.byKey(const ValueKey('user-permissions-save')));
      await tester.pumpAndSettle();
      expect(svc.sent!.toSet(), posAll.toSet()..remove('POS_REGISTER_VIEW'), reason: 'role permissions are never stored as extras');
    });

    testWidgets('the approval-action till names (VOID_SALE, POS_REFUND ...) are listed under "Other permissions", not in the POS & Sales menu; POS_SALE is not offered', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: ['POS_SALE', 'VOID_SALE', 'POS_REFUND', 'DISCOUNT_APPLY', 'DISCOUNT_OVER_LIMIT', 'PRICE_OVERRIDE', 'ORDER_AUDIT_VIEW']));
      expect(_group('pos'), findsNothing, reason: 'nothing of the new menu is grantable here');
      await _expand(tester, 'other');
      for (final p in ['VOID_SALE', 'POS_REFUND', 'DISCOUNT_APPLY', 'DISCOUNT_OVER_LIMIT', 'PRICE_OVERRIDE', 'ORDER_AUDIT_VIEW']) {
        expect(_row(p), findsOneWidget, reason: p);
      }
      expect(_row('POS_SALE'), findsNothing, reason: 'purged');
    });

    testWidgets('PAYMENT_PROCESS was purged: it is not a row of POS & Sales and is not offered', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: ['POS_REGISTER_VIEW', 'PAYMENT_PROCESS']));
      await _expand(tester, 'pos');
      expect(_row('PAYMENT_PROCESS'), findsNothing);
    });

    const diningAll = [
      'DINING_TABLES_VIEW', 'DINING_TABLES_EDIT', 'DINING_TABLES_DELETE', 'DINING_TABLES_QR', 'DINING_TABLES_QR_REGENERATE', 'DINING_TABLES_ASSIGN_STORE',
      'DINING_RESERVATIONS_VIEW', 'DINING_RESERVATIONS_CREATE', 'DINING_RESERVATIONS_ARRIVE', 'DINING_RESERVATIONS_CANCEL',
      'DINING_TICKETS_VIEW', 'DINING_TICKETS_RELEASE', 'DINING_TICKETS_VOID', 'DINING_TICKETS_MOVE', 'DINING_TICKETS_SPLIT_MERGE', 'DINING_TICKETS_CLOSE_SESSION',
      'DINING_KITCHEN_VIEW', 'DINING_KITCHEN_SEND', 'DINING_KITCHEN_OPERATE', 'DINING_KITCHEN_CANCEL', 'DINING_KITCHEN_DELIVER',
    ];

    testWidgets('the Dining & Tickets menu is 3 levels: Tables (5 actions), Reservations (3), Held Tickets (5) and Kitchen (4) - 21 rows, nested in order', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: diningAll));
      expect(find.text('Dining & Tickets'), findsOneWidget);
      expect(find.text('Recommended for Cashiers, Managers · 0/21'), findsOneWidget);
      await _expand(tester, 'dining');
      for (final p in diningAll) {
        expect(_row(p), findsOneWidget, reason: p);
      }
      for (final e in {
        'DINING_TABLES_VIEW': 'Tables',
        'DINING_TABLES_EDIT': 'Edit / Status',
        'DINING_TABLES_DELETE': 'Delete',
        'DINING_TABLES_QR': 'Generate QR',
        'DINING_TABLES_QR_REGENERATE': 'Regenerate QR',
        'DINING_TABLES_ASSIGN_STORE': 'Assign Store',
        'DINING_RESERVATIONS_VIEW': 'Reservations',
        'DINING_RESERVATIONS_CREATE': 'Create',
        'DINING_RESERVATIONS_ARRIVE': 'Arrive / Seat',
        'DINING_RESERVATIONS_CANCEL': 'Cancel / No-show',
        'DINING_TICKETS_VIEW': 'Held Tickets',
        'DINING_TICKETS_RELEASE': 'Release Stuck Ticket',
        'DINING_TICKETS_VOID': 'Void',
        'DINING_TICKETS_MOVE': 'Move Table',
        'DINING_TICKETS_SPLIT_MERGE': 'Split / Merge',
        'DINING_TICKETS_CLOSE_SESSION': 'Close Session',
        'DINING_KITCHEN_VIEW': 'Kitchen',
        'DINING_KITCHEN_SEND': 'Send to Kitchen',
        'DINING_KITCHEN_OPERATE': 'Operate / Bump',
        'DINING_KITCHEN_CANCEL': 'Cancel',
        'DINING_KITCHEN_DELIVER': 'Mark Delivered',
      }.entries) {
        expect(find.descendant(of: _row(e.key), matching: find.text(e.value)), findsOneWidget, reason: e.key);
      }
      final tops = [for (final p in diningAll) tester.getTopLeft(_row(p)).dy];
      expect(tops, [...tops]..sort(), reason: 'Tables, Reservations, Held Tickets, Kitchen - each screen followed by its actions');
      for (final pair in const [
        ['DINING_TABLES_VIEW', 'DINING_TABLES_QR'],
        ['DINING_RESERVATIONS_VIEW', 'DINING_RESERVATIONS_CANCEL'],
        ['DINING_TICKETS_VIEW', 'DINING_TICKETS_VOID'],
        ['DINING_KITCHEN_VIEW', 'DINING_KITCHEN_SEND'],
      ]) {
        final screen = tester.getTopLeft(find.descendant(of: _row(pair[0]), matching: find.byType(Checkbox)));
        final action = tester.getTopLeft(find.descendant(of: _row(pair[1]), matching: find.byType(Checkbox)));
        expect(action.dx, greaterThan(screen.dx), reason: '${pair[1]} is nested under ${pair[0]}');
      }
    });

    testWidgets('ticking a dining action ticks its screen (Move Table -> Held Tickets, Cancel -> Reservations); clearing a screen clears its actions', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: diningAll));
      await _expand(tester, 'dining');
      bool? on(String p) => tester.widget<CheckboxListTile>(_row(p)).value;
      Future<void> tap(String p) async {
        await tester.ensureVisible(_row(p));
        await tester.tap(_row(p));
        await tester.pumpAndSettle();
      }

      await tap('DINING_TICKETS_MOVE');
      expect(on('DINING_TICKETS_MOVE'), isTrue);
      expect(on('DINING_TICKETS_VIEW'), isTrue, reason: 'an action is useless without its screen');
      expect(on('DINING_TICKETS_VOID'), isFalse);
      expect(on('DINING_TABLES_VIEW'), isFalse);
      await tap('DINING_RESERVATIONS_CANCEL');
      expect(on('DINING_RESERVATIONS_VIEW'), isTrue);
      expect(on('DINING_RESERVATIONS_CREATE'), isFalse);
      await tap('DINING_TICKETS_VIEW'); // clearing the screen
      expect(on('DINING_TICKETS_VIEW'), isFalse);
      expect(on('DINING_TICKETS_MOVE'), isFalse);
      expect(on('DINING_RESERVATIONS_CANCEL'), isTrue, reason: 'Reservations keeps what it had');
      await tap('DINING_KITCHEN_VIEW');
      expect(on('DINING_KITCHEN_SEND'), isFalse, reason: 'ticking a screen alone gives no action');
    });

    testWidgets('saving sends the screen together with the ticked action, and the master checkbox ticks all 21', (tester) async {
      final service = await _open(tester, _info(rolePermissions: [], grantable: diningAll));
      await _expand(tester, 'dining');
      await tester.ensureVisible(_row('DINING_TABLES_QR_REGENERATE'));
      await tester.tap(_row('DINING_TABLES_QR_REGENERATE'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('user-permissions-save')));
      await tester.pumpAndSettle();
      expect(service.sent!.toSet(), {'DINING_TABLES_QR_REGENERATE', 'DINING_TABLES_VIEW'});

      final all = await _open(tester, _info(rolePermissions: [], grantable: diningAll));
      await tester.tap(_master('dining'));
      await tester.pumpAndSettle();
      expect(_masterValue(tester, 'dining'), isTrue);
      await tester.tap(find.byKey(const ValueKey('user-permissions-save')));
      await tester.pumpAndSettle();
      expect(all.sent!.toSet(), diningAll.toSet());
    });

    testWidgets('the older dining permissions the server still lists are under "Other permissions", not in the Dining & Tickets menu; the purged ones are not offered', (tester) async {
      const legacy = ['RESERVATION_VIEW', 'DINING_SESSION_VIEW', 'HELD_TICKET_RELEASE'];
      const purged = ['RESERVATION_MANAGE', 'TABLE_MANAGE', 'DINING_SESSION_MANAGE', 'KITCHEN_OPERATE'];
      await _open(tester, _info(rolePermissions: [], grantable: [...legacy, ...purged]));
      expect(_group('dining'), findsNothing, reason: 'nothing of the new menu is grantable here');
      await _expand(tester, 'other');
      for (final p in legacy) {
        expect(_row(p), findsOneWidget, reason: p);
      }
      for (final p in purged) {
        expect(_row(p), findsNothing, reason: p);
      }
    });

    const shiftsAll = [
      'SHIFTS_CURRENT_VIEW', 'SHIFTS_CURRENT_OPEN', 'SHIFTS_CURRENT_CLOSE', 'SHIFTS_CURRENT_FORCE_CLOSE', 'SHIFTS_VARIANCE_APPROVE',
      'SHIFTS_CASH_VIEW', 'SHIFTS_CASH_IN', 'SHIFTS_CASH_OUT', 'SHIFTS_CASH_OUT_OVER_LIMIT', 'SHIFTS_CASH_OPEN_DRAWER',
      'SHIFTS_HISTORY_VIEW', 'SHIFTS_XREPORT_VIEW',
      'SHIFTS_ZREPORT_VIEW', 'SHIFTS_REPORTS_VIEW_ALL', 'SHIFTS_ZREPORT_DAILY_CLOSE',
      'SHIFTS_REGISTERS_VIEW', 'SHIFTS_REGISTERS_MANAGE', 'SHIFTS_REGISTERS_BIND_DEVICE',
    ];

    testWidgets('the Shifts & Cash menu is 3 levels: Current Shift (4 actions), Cash Events (4), History, X Report, Z Report (2), Registers (2) - 18 rows, nested in order', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: shiftsAll));
      expect(find.text('Shifts & Cash'), findsOneWidget);
      expect(find.text('Recommended for Cashiers, Managers · 0/18'), findsOneWidget);
      await _expand(tester, 'shifts');
      for (final p in shiftsAll) {
        expect(_row(p), findsOneWidget, reason: p);
      }
      for (final e in {
        'SHIFTS_CURRENT_VIEW': 'Current Shift',
        'SHIFTS_CURRENT_OPEN': 'Open Shift',
        'SHIFTS_CURRENT_CLOSE': 'Close Own Shift',
        'SHIFTS_CURRENT_FORCE_CLOSE': 'Force Close Others',
        'SHIFTS_VARIANCE_APPROVE': 'Approve Variances',
        'SHIFTS_CASH_VIEW': 'Cash Events',
        'SHIFTS_CASH_IN': 'Cash In / Paid In',
        'SHIFTS_CASH_OUT': 'Cash Out / Paid Out',
        'SHIFTS_CASH_OUT_OVER_LIMIT': 'Cash Out Over Limit',
        'SHIFTS_CASH_OPEN_DRAWER': 'Open Drawer',
        'SHIFTS_HISTORY_VIEW': 'Shift History',
        'SHIFTS_XREPORT_VIEW': 'X Report',
        'SHIFTS_ZREPORT_VIEW': 'Z Report',
        'SHIFTS_REPORTS_VIEW_ALL': 'View All Cashiers',
        'SHIFTS_ZREPORT_DAILY_CLOSE': 'Store Daily Close',
        'SHIFTS_REGISTERS_VIEW': 'Registers & Devices',
        'SHIFTS_REGISTERS_MANAGE': 'Manage Registers',
        'SHIFTS_REGISTERS_BIND_DEVICE': 'Bind Devices',
      }.entries) {
        expect(find.descendant(of: _row(e.key), matching: find.text(e.value)), findsOneWidget, reason: e.key);
      }
      final tops = [for (final p in shiftsAll) tester.getTopLeft(_row(p)).dy];
      expect(tops, [...tops]..sort(), reason: 'each screen followed by its actions, in the drawer order');
      for (final pair in const [
        ['SHIFTS_CURRENT_VIEW', 'SHIFTS_VARIANCE_APPROVE'],
        ['SHIFTS_CASH_VIEW', 'SHIFTS_CASH_OPEN_DRAWER'],
        ['SHIFTS_ZREPORT_VIEW', 'SHIFTS_ZREPORT_DAILY_CLOSE'],
        ['SHIFTS_REGISTERS_VIEW', 'SHIFTS_REGISTERS_BIND_DEVICE'],
      ]) {
        final screen = tester.getTopLeft(find.descendant(of: _row(pair[0]), matching: find.byType(Checkbox)));
        final action = tester.getTopLeft(find.descendant(of: _row(pair[1]), matching: find.byType(Checkbox)));
        expect(action.dx, greaterThan(screen.dx), reason: '${pair[1]} is nested under ${pair[0]}');
      }
      // History and X Report have no actions: they sit at the screen level
      expect(tester.getTopLeft(_row('SHIFTS_HISTORY_VIEW')).dx, tester.getTopLeft(_row('SHIFTS_CURRENT_VIEW')).dx);
      expect(tester.getTopLeft(_row('SHIFTS_XREPORT_VIEW')).dx, tester.getTopLeft(_row('SHIFTS_CURRENT_VIEW')).dx);
    });

    testWidgets('ticking a shift action ticks its screen (Cash Out -> Cash Events, Daily Close -> Z Report); clearing a screen clears its actions', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: shiftsAll));
      await _expand(tester, 'shifts');
      bool? on(String p) => tester.widget<CheckboxListTile>(_row(p)).value;
      Future<void> tap(String p) async {
        await tester.ensureVisible(_row(p));
        await tester.tap(_row(p));
        await tester.pumpAndSettle();
      }

      await tap('SHIFTS_CASH_OUT');
      expect(on('SHIFTS_CASH_OUT'), isTrue);
      expect(on('SHIFTS_CASH_VIEW'), isTrue, reason: 'an action is useless without its screen');
      expect(on('SHIFTS_CASH_IN'), isFalse);
      expect(on('SHIFTS_CURRENT_VIEW'), isFalse);
      await tap('SHIFTS_ZREPORT_DAILY_CLOSE');
      expect(on('SHIFTS_ZREPORT_VIEW'), isTrue);
      expect(on('SHIFTS_REPORTS_VIEW_ALL'), isFalse);
      await tap('SHIFTS_CASH_VIEW'); // clearing the screen
      expect(on('SHIFTS_CASH_VIEW'), isFalse);
      expect(on('SHIFTS_CASH_OUT'), isFalse);
      expect(on('SHIFTS_ZREPORT_DAILY_CLOSE'), isTrue, reason: 'the Z Report keeps what it had');
      await tap('SHIFTS_CURRENT_VIEW');
      expect(on('SHIFTS_CURRENT_OPEN'), isFalse, reason: 'ticking a screen alone gives no action');
    });

    testWidgets('saving sends the screen with the ticked action; the master checkbox ticks all 18', (tester) async {
      final service = await _open(tester, _info(rolePermissions: [], grantable: shiftsAll));
      await _expand(tester, 'shifts');
      await tester.ensureVisible(_row('SHIFTS_CURRENT_FORCE_CLOSE'));
      await tester.tap(_row('SHIFTS_CURRENT_FORCE_CLOSE'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('user-permissions-save')));
      await tester.pumpAndSettle();
      expect(service.sent!.toSet(), {'SHIFTS_CURRENT_FORCE_CLOSE', 'SHIFTS_CURRENT_VIEW'});

      final all = await _open(tester, _info(rolePermissions: [], grantable: shiftsAll));
      await tester.tap(_master('shifts'));
      await tester.pumpAndSettle();
      expect(_masterValue(tester, 'shifts'), isTrue);
      await tester.tap(find.byKey(const ValueKey('user-permissions-save')));
      await tester.pumpAndSettle();
      expect(all.sent!.toSet(), shiftsAll.toSet());
    });

    testWidgets('the per-event shift permissions are under "Other permissions", not in the Shifts & Cash menu; the purged SHIFT_MANAGE is not offered', (tester) async {
      const legacy = ['SHIFT_OPEN', 'SHIFT_CLOSE', 'CASH_EVENT'];
      await _open(tester, _info(rolePermissions: [], grantable: [...legacy, 'SHIFT_MANAGE']));
      expect(_group('shifts'), findsNothing, reason: 'nothing of the new menu is grantable here');
      await _expand(tester, 'other');
      for (final p in legacy) {
        expect(_row(p), findsOneWidget, reason: p);
      }
      expect(_row('SHIFT_MANAGE'), findsNothing);
    });

    testWidgets('a permission the caller may NOT grant is not offered; legacy rows are never offered; unplaced ones land in "Other"', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: ['POS_REGISTER_VIEW', 'ADMIN', 'OWNER', 'REPORT_VIEW', 'SOME_NEW_PERMISSION']));
      await _expand(tester, 'pos');
      expect(_row('POS_RECEIPTS_REFUND'), findsNothing, reason: 'not grantable');
      expect(_row('ADMIN'), findsNothing);
      expect(_row('OWNER'), findsNothing);
      expect(_row('REPORT_VIEW'), findsNothing);
      await _expand(tester, 'other');
      expect(_row('SOME_NEW_PERMISSION'), findsOneWidget);
      expect(find.text(_l10n.permGroupOther), findsOneWidget);
    });
  });

  group('the master checkbox', () {
    testWidgets('ticks every available child, and clears them again', (tester) async {
      final svc = await _open(tester, _info(rolePermissions: [], grantable: ['POS_REGISTER_VIEW', 'POS_ORDER_AUDIT_VIEW', 'POS_RECEIPTS_VOID']));
      expect(_masterValue(tester, 'pos'), isFalse);
      await tester.tap(_master('pos'));
      await tester.pumpAndSettle();
      expect(_masterValue(tester, 'pos'), isTrue);
      await _expand(tester, 'pos');
      for (final p in ['POS_REGISTER_VIEW', 'POS_ORDER_AUDIT_VIEW', 'POS_RECEIPTS_VOID']) {
        expect(tester.widget<CheckboxListTile>(_row(p)).value, isTrue, reason: p);
      }
      await tester.tap(find.byKey(const ValueKey('user-permissions-save')));
      await tester.pumpAndSettle();
      expect(svc.sent!.toSet(), {'POS_REGISTER_VIEW', 'POS_ORDER_AUDIT_VIEW', 'POS_RECEIPTS_VOID'});
    });

    testWidgets('clears the group when everything is already on', (tester) async {
      final svc = await _open(tester,
          _info(rolePermissions: [], extraPermissions: ['POS_REGISTER_VIEW', 'POS_RECEIPTS_VOID'], grantable: ['POS_REGISTER_VIEW', 'POS_RECEIPTS_VOID']));
      expect(_masterValue(tester, 'pos'), isTrue);
      await tester.tap(_master('pos'));
      await tester.pumpAndSettle();
      expect(_masterValue(tester, 'pos'), isFalse);
      await tester.tap(find.byKey(const ValueKey('user-permissions-save')));
      await tester.pumpAndSettle();
      expect(svc.sent, isEmpty);
    });

    testWidgets('shows a dash while only some children are on, and a child toggle moves it', (tester) async {
      await _open(tester, _info(rolePermissions: [], grantable: ['POS_REGISTER_VIEW', 'POS_RECEIPTS_VOID']));
      await _expand(tester, 'pos');
      await tester.tap(_row('POS_RECEIPTS_VOID'));
      await tester.pumpAndSettle();
      expect(_masterValue(tester, 'pos'), isNull, reason: 'indeterminate');
      await tester.tap(_row('POS_REGISTER_VIEW'));
      await tester.pumpAndSettle();
      expect(_masterValue(tester, 'pos'), isTrue);
    });

    testWidgets('leaves what the role already gives alone: locked and ticked, and a group of only those has a disabled master', (tester) async {
      final svc = await _open(tester, _info(rolePermissions: ['POS_REGISTER_VIEW', 'POS_RECEIPTS_VOID'], grantable: ['POS_REGISTER_VIEW', 'POS_RECEIPTS_VOID', 'POS_ORDER_AUDIT_VIEW']));
      // the master only moves the one that is not from the role
      await tester.tap(_master('pos'));
      await tester.pumpAndSettle();
      await _expand(tester, 'pos');
      expect(tester.widget<CheckboxListTile>(_row('POS_REGISTER_VIEW')).onChanged, isNull);
      expect(tester.widget<CheckboxListTile>(_row('POS_ORDER_AUDIT_VIEW')).value, isTrue);
      await tester.tap(find.byKey(const ValueKey('user-permissions-save')));
      await tester.pumpAndSettle();
      expect(svc.sent, ['POS_ORDER_AUDIT_VIEW'], reason: 'role permissions are never stored as extras');
    });

    testWidgets('a group whose permissions all come from the role has its master disabled', (tester) async {
      await _open(tester, _info(rolePermissions: ['SETTINGS_TAX_VIEW'], grantable: ['SETTINGS_TAX_VIEW']));
      expect(tester.widget<Checkbox>(_master('settings')).onChanged, isNull);
      expect(_masterValue(tester, 'settings'), isTrue);
    });
  });

  testWidgets('hidden extras (not grantable by this caller) are sent back unchanged when saving', (tester) async {
    final svc = await _open(tester,
        _info(rolePermissions: [], extraPermissions: ['CASH_EVENT', 'ADMIN'], grantable: ['POS_REGISTER_VIEW', 'ADMIN']));
    await tester.tap(_master('pos'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('user-permissions-save')));
    await tester.pumpAndSettle();
    expect(svc.sent!.toSet(), {'POS_REGISTER_VIEW', 'CASH_EVENT', 'ADMIN'});
  });
}
