import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/company_provider.dart';
import 'package:frontend_flutter_pos/core/utils/permissions.dart';
import 'package:frontend_flutter_pos/features/pos/screens/_pos_drawer.dart';
import 'package:frontend_flutter_pos/features/pos/screens/drawer_permissions.dart';
import 'package:frontend_flutter_pos/features/pos/screens/drawer_registry.dart';
import 'package:frontend_flutter_pos/features/pos/screens/drawer_shell.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

final _l10n = AppLocalizationsEn();

User _user(String role, [List<String>? permissions]) => User(
      id: 1,
      email: '${role.toLowerCase()}@kaknnea.local',
      fullName: role,
      roles: [role],
      permissions: permissions ?? kRolePermissions[role],
    );

Future<void> _openDrawer(WidgetTester tester, User? user) async {
  tester.view.physicalSize = const Size(1200, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      companyProfileProvider.overrideWith((ref) async => {}),
      currentUserProvider.overrideWithValue(user),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: Scaffold(
        appBar: AppBar(title: const Text('POS')),
        drawer: const PosDrawer(),
        body: const SizedBox(),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  tester.firstState<ScaffoldState>(find.byType(Scaffold)).openDrawer();
  await tester.pumpAndSettle();
}

/// The drawer group [id] as rendered: an [ExpansionTile], or (when it is left with one entry) that entry alone.
Finder _group(String id) => find.byKey(ValueKey('drawer-group-$id'));

/// Opens the drawer group [id] (the drawer remembers expanded groups between tests, so look before tapping). A group left with a single
/// entry shows that entry directly: nothing to open.
Future<void> _expand(WidgetTester tester, String id) async {
  expect(_group(id), findsOneWidget, reason: 'menu $id is not in the drawer');
  final tile = find.descendant(of: _group(id), matching: find.byType(ExpansionTile));
  if (tile.evaluate().isEmpty) return;
  final tiles = find.descendant(of: tile, matching: find.byType(ListTile));
  if (tiles.evaluate().length <= 1) {
    await tester.tap(tiles.first);
    await tester.pumpAndSettle();
  }
}

/// Closes the drawer group [id] again: the drawer remembers expanded groups between tests, and a long open menu pushes the entries
/// below it (Settings...) out of the lazily built list.
Future<void> _collapse(WidgetTester tester, String id) async {
  final tile = find.descendant(of: _group(id), matching: find.byType(ExpansionTile));
  if (tile.evaluate().isEmpty) return;
  final tiles = find.descendant(of: tile, matching: find.byType(ListTile));
  if (tiles.evaluate().length > 1) {
    await tester.tap(tiles.first);
    await tester.pumpAndSettle();
  }
}

/// The key the drawer gives each of the 11 menus (Held Tickets, Tables and Reservations are entries of "Dining & Tickets"): a group, or a
/// top-level entry.
const Map<String, String> _menuKeys = {
  'Register': 'drawer-entry-pos',
  'Dining & Tickets': 'drawer-group-dining',
  'Inventory Management': 'drawer-group-inventory-management',
  'Receipts': 'drawer-group-receipts',
  'Reports': 'drawer-group-reports',
  'Finance': 'drawer-group-finance',
  'Items': 'drawer-group-items',
  'Employees': 'drawer-group-employees',
  'Customers': 'drawer-group-customers',
  'Shifts & Cash': 'drawer-group-shifts',
  'Settings': 'drawer-entry-settings',
};

/// The 11 drawer menus, as the signed-in user sees them.
Map<String, bool> _menus(WidgetTester tester) => {
      for (final e in _menuKeys.entries) e.key: find.byKey(ValueKey(e.value)).evaluate().isNotEmpty,
    };

/// True when the drawer shows [text].
bool _shown(String text) => find.descendant(of: find.byType(Drawer), matching: find.text(text)).evaluate().isNotEmpty;

Map<String, bool> _only(Iterable<String> visible) => {
      for (final m in [
        'Register', 'Dining & Tickets', 'Inventory Management', 'Receipts', 'Reports', 'Finance', 'Items',
        'Employees', 'Customers', 'Shifts & Cash', 'Settings',
      ])
        m: visible.contains(m),
    };

void main() {
  group('Permissions helper', () {
    test('matches names with or without the PERM_ prefix and never looks at roles', () {
      final u = User(id: 1, email: 'a@b', fullName: 'A', roles: const ['OWNER'], permissions: const ['PERM_POS_REGISTER_VIEW', 'VOID_SALE']);
      expect(Permissions.has(u, 'POS_REGISTER_VIEW'), isTrue);
      expect(Permissions.has(u, 'PERM_VOID_SALE'), isTrue);
      expect(Permissions.has(u, 'REPORTS_SALES_VIEW'), isFalse);
      expect(Permissions.has(const User(id: 1, email: 'a@b', fullName: 'A', roles: ['OWNER']), 'POS_REGISTER_VIEW'), isFalse,
          reason: 'OWNER as a role name gives nothing: the server sends the OWNER every permission');
      expect(Permissions.has(null, 'POS_REGISTER_VIEW'), isFalse);
      expect(Permissions.hasAny(u, ['REPORTS_SALES_VIEW', 'VOID_SALE']), isTrue);
    });
  });

  group('the 11 drawer menus by role (permissions as the server seeds them)', () {
    testWidgets('CASHIER', (tester) async {
      await _openDrawer(tester, _user('CASHIER'));
      expect(_menus(tester), _only(['Register', 'Dining & Tickets', 'Receipts', 'Customers', 'Shifts & Cash']));
    });

    testWidgets('MANAGER sees every menu: their store\'s Settings too (V186)', (tester) async {
      await _openDrawer(tester, _user('MANAGER'));
      expect(_menus(tester), _only([
        'Register', 'Dining & Tickets', 'Inventory Management', 'Receipts', 'Reports', 'Finance', 'Items', 'Employees',
        'Customers', 'Shifts & Cash', 'Settings',
      ]));
    });

    testWidgets('ACCOUNTANT: reports, customers, Receipts (view-all / reprint-any), the Z Report (Shifts & Cash), and the valuation and purchases entries of Inventory; no employee records (V207)', (tester) async {
      await _openDrawer(tester, _user('ACCOUNTANT'));
      expect(_menus(tester), _only(['Inventory Management', 'Receipts', 'Reports', 'Finance', 'Customers', 'Shifts & Cash']));
    });

    testWidgets('SYSTEM_ADMIN: the administration menus (Employees holds users and roles, and Settings) and an Items menu that holds only Units', (tester) async {
      // the SYSTEM_ADMIN holds the Units rights (CATALOG_UNITS_*), so the Items menu appears for them with that one entry (see the sub-items
      // group below), and the register rights (SHIFTS_REGISTERS_*), so Shifts & Cash shows the two register entries only
      await _openDrawer(tester, _user('SYSTEM_ADMIN'));
      expect(_menus(tester), _only(['Employees', 'Settings', 'Items', 'Shifts & Cash']));
    });

    testWidgets('OWNER sees all 10', (tester) async {
      await _openDrawer(tester, _user('OWNER'));
      expect(_menus(tester).values.every((v) => v), isTrue, reason: _menus(tester).toString());
    });

    testWidgets('signed out: no menu at all (only Logout)', (tester) async {
      await _openDrawer(tester, null);
      expect(_menus(tester).values.any((v) => v), isFalse);
    });

    testWidgets('a role with edited permissions gets exactly those menus', (tester) async {
      await _openDrawer(tester, _user('CASHIER', ['SETTINGS_TAX_VIEW', 'POS_REGISTER_VIEW', 'POS_RECEIPTS_VIEW', 'SHIFTS_CURRENT_VIEW']));
      expect(_menus(tester), _only(['Register', 'Dining & Tickets', 'Receipts', 'Settings', 'Shifts & Cash']));
    });
  });

  group('sub-items inside a menu follow permissions too', () {
    testWidgets('MANAGER: Employees shows the list and their store\'s user accounts, but not roles or permissions', (tester) async {
      await _openDrawer(tester, _user('MANAGER'));
      await _expand(tester, 'employees');
      expect(find.text(_l10n.posDrawerEmployeesList), findsOneWidget);
      expect(find.text(_l10n.posDrawerUserAccount), findsOneWidget);
      expect(find.text(_l10n.posDrawerRole), findsNothing);
      expect(find.text(_l10n.posDrawerPermission), findsNothing);
    });

    testWidgets('Employees & Identity (V198): each entry opens with its own view; an action alone, or a purged legacy permission, shows no Employees menu', (tester) async {
      await _openDrawer(tester, _user('X', ['HR_EMPLOYEES_VIEW']));
      expect(_menus(tester)['Employees'], isTrue);
      await _expand(tester, 'employees');
      expect(find.text(_l10n.posDrawerEmployeesList), findsOneWidget);
      expect(find.text(_l10n.posDrawerUserAccount), findsNothing);
      expect(find.text(_l10n.posDrawerRole), findsNothing);
      expect(find.text(_l10n.posDrawerPermission), findsNothing);

      await _openDrawer(tester, _user('X', ['USERS_VIEW']));
      await _expand(tester, 'employees');
      expect(find.text(_l10n.posDrawerUserAccount), findsOneWidget);
      expect(find.text(_l10n.posDrawerEmployeesList), findsNothing);

      await _openDrawer(tester, _user('X', ['ROLES_VIEW']));
      await _expand(tester, 'employees');
      expect(find.text(_l10n.posDrawerRole), findsOneWidget);
      expect(find.text(_l10n.posDrawerPermission), findsNothing, reason: 'the catalog is its own right');

      await _openDrawer(tester, _user('X', ['ROLES_CATALOG_VIEW']));
      await _expand(tester, 'employees');
      expect(find.text(_l10n.posDrawerPermission), findsOneWidget);
      expect(find.text(_l10n.posDrawerRole), findsNothing);

      // the purged legacy permissions open nothing
      await _openDrawer(tester, _user('X', ['EMPLOYEE_VIEW', 'EMPLOYEE_MANAGE', 'USERS_MANAGE', 'ROLE_MANAGE']));
      expect(_menus(tester)['Employees'], isFalse);

      await _openDrawer(tester, _user('X', ['HR_EMPLOYEES_CREATE', 'HR_EMPLOYEES_EDIT', 'HR_EMPLOYEES_SALARY_VIEW', 'USERS_CREATE', 'USERS_ROLE_ASSIGN', 'ROLES_PERMISSIONS_EDIT', 'ROLES_AUDIT_VIEW']));
      expect(_menus(tester)['Employees'], isFalse);
    });

    testWidgets('SYSTEM_ADMIN: Employees shows user accounts, roles and permissions but not the employee list', (tester) async {
      await _openDrawer(tester, _user('SYSTEM_ADMIN'));
      await _expand(tester, 'employees');
      expect(find.text(_l10n.posDrawerUserAccount), findsOneWidget);
      expect(find.text(_l10n.posDrawerRole), findsOneWidget);
      expect(find.text(_l10n.posDrawerPermission), findsOneWidget);
      expect(find.text(_l10n.posDrawerEmployeesList), findsNothing);
    });

    testWidgets('SYSTEM_ADMIN: the Items menu holds Units and nothing else', (tester) async {
      await _openDrawer(tester, _user('SYSTEM_ADMIN'));
      await _expand(tester, 'items');
      expect(find.text(_l10n.posDrawerUnits), findsOneWidget);
      for (final other in [_l10n.posDrawerItemList, _l10n.posDrawerAddItem, _l10n.navCategories, _l10n.posDrawerModifiers, _l10n.posDrawerDiscounts]) {
        expect(find.text(other), findsNothing, reason: other);
      }
    });

    testWidgets('Items: a screen\'s _VIEW shows that entry only; the CREATE action shows Add Item only', (tester) async {
      await _openDrawer(tester, _user('X', ['CATALOG_CATEGORIES_VIEW', 'CATALOG_ITEMS_CREATE']));
      await _expand(tester, 'items');
      expect(find.text(_l10n.navCategories), findsOneWidget);
      expect(find.text(_l10n.posDrawerAddItem), findsOneWidget);
      for (final other in [_l10n.posDrawerItemList, _l10n.posDrawerModifiers, _l10n.posDrawerUnits, _l10n.posDrawerDiscounts]) {
        expect(find.text(other), findsNothing, reason: other);
      }
    });

    testWidgets('Items: the retired catalog permissions show no Items menu at all', (tester) async {
      await _openDrawer(tester, _user('X', ['PRODUCT_MANAGE', 'CATEGORY_MANAGE', 'MODIFIER_MANAGE', 'DISCOUNT_MANAGE', 'POS_REGISTER_SELL']));
      expect(_menus(tester)['Items'], isFalse);
    });

    testWidgets('Items: an edit / delete action alone shows no Items menu at all', (tester) async {
      await _openDrawer(tester, _user('X', ['CATALOG_ITEMS_EDIT', 'CATALOG_ITEMS_DELETE', 'POS_REGISTER_SELL']));
      expect(_menus(tester)['Items'], isFalse);
    });

    testWidgets('ACCOUNTANT: Reports shows income and profit (COST_VIEW, which an accountant holds); Expenses and Other Income moved to the Finance menu', (tester) async {
      await _openDrawer(tester, _user('ACCOUNTANT'));
      await _expand(tester, 'reports');
      expect(find.text(_l10n.reportsProfitLossTitle), findsOneWidget);
      expect(find.text(_l10n.reportsIncomeTitle), findsOneWidget);
      expect(find.text(_l10n.financeExpensesTitle), findsNothing, reason: 'no longer under Reports');
      expect(find.text(_l10n.financeOtherIncomeTitle), findsNothing, reason: 'no longer under Reports');
      await _expand(tester, 'finance');
      expect(find.text(_l10n.financeExpensesTitle), findsOneWidget);
      expect(find.text(_l10n.financeOtherIncomeTitle), findsOneWidget);
    });

    testWidgets('Finance: an entry opens with its own _VIEW; the purged EXPENSE_* and REPORTS_VIEW open nothing', (tester) async {
      await _openDrawer(tester, _user('X', ['FINANCE_EXPENSES_VIEW']));
      expect(_menus(tester)['Finance'], isTrue);
      await _expand(tester, 'finance');
      expect(find.text(_l10n.financeExpensesTitle), findsOneWidget);
      expect(find.text(_l10n.financeOtherIncomeTitle), findsNothing);
      await _openDrawer(tester, _user('X', ['FINANCE_INCOME_VIEW']));
      await _expand(tester, 'finance');
      expect(find.text(_l10n.financeExpensesTitle), findsNothing);
      expect(find.text(_l10n.financeOtherIncomeTitle), findsOneWidget);
      // EXPENSE_VIEW / EXPENSE_MANAGE / REPORTS_VIEW are purged: no Finance menu
      for (final p in ['EXPENSE_VIEW', 'EXPENSE_MANAGE', 'REPORTS_VIEW']) {
        await _openDrawer(tester, _user('X', [p]));
        expect(_menus(tester)['Finance'], isFalse, reason: p);
      }
    });

    testWidgets('Finance: an action alone (add / edit / delete / approve / categories) shows no Finance menu', (tester) async {
      await _openDrawer(tester, _user('X', ['FINANCE_EXPENSES_CREATE', 'FINANCE_EXPENSES_EDIT', 'FINANCE_INCOME_DELETE', 'FINANCE_INCOME_APPROVE', 'FINANCE_EXPENSES_CATEGORIES_MANAGE', 'EXPENSE_APPROVE']));
      expect(_menus(tester)['Finance'], isFalse);
    });

    testWidgets('REPORTS_FINANCE_VIEW without REPORTS_PROFIT_VIEW hides profit, COGS and purchase cost', (tester) async {
      await _openDrawer(tester, _user('X', ['REPORTS_FINANCE_VIEW']));
      await _expand(tester, 'reports');
      expect(find.text(_l10n.reportsIncomeTitle), findsOneWidget);
      expect(find.text(_l10n.reportsProfitLossTitle), findsNothing);
      expect(find.text(_l10n.reportsCogsTitle), findsNothing);
      expect(find.text(_l10n.reportsPurchaseCostTitle), findsNothing);
    });

    testWidgets('POS & Sales: a user holding only the new _VIEW permissions sees Register, Held Tickets (Dining & Tickets), Receipts and Order Audit', (tester) async {
      await _openDrawer(tester, _user('X', ['POS_REGISTER_VIEW', 'POS_RECEIPTS_VIEW', 'POS_ORDER_AUDIT_VIEW']));
      expect(_menus(tester), _only(['Register', 'Dining & Tickets', 'Receipts']));
      await _expand(tester, 'receipts');
      expect(find.text(_l10n.posDrawerOrderAuditLog), findsOneWidget);
    });

    testWidgets('POS & Sales: the purged POS_SALE opens nothing; the old ORDER_AUDIT_VIEW still opens the audit log', (tester) async {
      await _openDrawer(tester, _user('X', ['POS_SALE']));
      expect(_menus(tester).values.any((v) => v), isFalse);
      await _openDrawer(tester, _user('X', ['POS_REGISTER_VIEW', 'POS_RECEIPTS_VIEW', 'ORDER_AUDIT_VIEW']));
      await _expand(tester, 'receipts');
      expect(find.text(_l10n.posDrawerOrderAuditLog), findsOneWidget);
    });

    testWidgets('POS & Sales: a Register action alone opens nothing, but view-all / reprint-any open Receipts (REPORTS_VIEW does not)', (tester) async {
      await _openDrawer(tester, _user('X', ['POS_REGISTER_PAY_LATER', 'POS_RECEIPTS_VOID']));
      expect(_menus(tester).values.any((v) => v), isFalse);
      for (final p in ['POS_RECEIPTS_VIEW_ALL', 'POS_RECEIPTS_REPRINT_ANY']) {
        await _openDrawer(tester, _user('X', [p]));
        expect(_menus(tester)['Receipts'], isTrue, reason: p);
        expect(_menus(tester)['Register'], isFalse, reason: p);
      }
      await _openDrawer(tester, _user('X', ['REPORTS_VIEW']));
      expect(_menus(tester)['Receipts'], isFalse);
    });

    /// The entries of the "Dining & Tickets" menu the user sees (the menu is opened first).
    Future<List<String>> diningEntries(WidgetTester tester, User user) async {
      await _openDrawer(tester, user);
      if (_group('dining').evaluate().isEmpty) return const [];
      await _expand(tester, 'dining');
      final all = {
        'Held Tickets': _l10n.posDrawerHeldTickets,
        'Table List': _l10n.posDrawerTableList,
        'Add Table': _l10n.posDrawerAddTable,
        'Needs a store': _l10n.needsStoreTitle,
        'Reservations': _l10n.navReservations,
      };
      final seen = [
        for (final e in all.entries)
          if (find.descendant(of: find.byType(Drawer), matching: find.text(e.value)).evaluate().isNotEmpty) e.key,
      ];
      await _collapse(tester, 'dining');
      return seen;
    }

    testWidgets('Dining & Tickets: one menu holding Held Tickets, Tables, Add Table, Needs a store and Reservations - a manager sees all five', (tester) async {
      expect(await diningEntries(tester, _user('MANAGER')), ['Held Tickets', 'Table List', 'Add Table', 'Needs a store', 'Reservations']);
    });

    testWidgets('Dining & Tickets: a cashier sees Held Tickets and Reservations, not the table administration', (tester) async {
      expect(await diningEntries(tester, _user('CASHIER')), ['Held Tickets', 'Reservations']);
    });

    testWidgets('Dining & Tickets: each new permission opens exactly its entry', (tester) async {
      for (final e in {
        'DINING_TICKETS_VIEW': ['Held Tickets'],
        'DINING_TABLES_VIEW': ['Table List'],
        'DINING_TABLES_EDIT': ['Add Table'],
        'DINING_TABLES_ASSIGN_STORE': ['Needs a store'],
        'DINING_RESERVATIONS_VIEW': ['Reservations'],
      }.entries) {
        expect(await diningEntries(tester, _user('X', [e.key])), e.value, reason: e.key);
      }
    });

    testWidgets('Dining & Tickets: an action alone (delete, QR, create, arrive, void, move, kitchen) opens no entry', (tester) async {
      for (final p in ['DINING_TABLES_DELETE', 'DINING_TABLES_QR', 'DINING_TABLES_QR_REGENERATE', 'DINING_RESERVATIONS_CREATE', 'DINING_RESERVATIONS_ARRIVE',
        'DINING_RESERVATIONS_CANCEL', 'DINING_TICKETS_RELEASE', 'DINING_TICKETS_VOID', 'DINING_TICKETS_MOVE', 'DINING_TICKETS_SPLIT_MERGE',
        'DINING_TICKETS_CLOSE_SESSION', 'DINING_KITCHEN_VIEW', 'DINING_KITCHEN_SEND']) {
        expect(await diningEntries(tester, _user('X', [p])), isEmpty, reason: p);
      }
    });

    testWidgets('Dining & Tickets: RESERVATION_VIEW still opens Reservations; the purged TABLE_MANAGE, PRODUCT_MANAGE, RESERVATION_MANAGE and POS_SALE open nothing', (tester) async {
      expect(await diningEntries(tester, _user('X', ['RESERVATION_VIEW'])), ['Reservations']);
      for (final p in ['TABLE_MANAGE', 'PRODUCT_MANAGE', 'RESERVATION_MANAGE', 'POS_SALE', 'DINING_SESSION_MANAGE', 'KITCHEN_OPERATE']) {
        expect(await diningEntries(tester, _user('X', [p])), isEmpty, reason: p);
      }
      expect(await diningEntries(tester, _user('X', ['PERM_POS_REGISTER_VIEW'])), ['Held Tickets']);
    });

    /// The entries of the "Shifts & Cash" menu the user sees (the menu is opened first).
    Future<List<String>> shiftEntries(WidgetTester tester, User user) async {
      await _openDrawer(tester, user);
      if (_group('shifts').evaluate().isEmpty) return const [];
      await _expand(tester, 'shifts');
      final all = {
        'Current Shift': _l10n.posDrawerManageShift,
        'Shift History': _l10n.posDrawerShiftHistory,
        'X Report': _l10n.xReportTitle,
        'Z Report': _l10n.zReportTitle,
        'Register & Device': _l10n.registerDeviceTitle,
        'Stores & Registers': _l10n.storesRegistersTitle,
      };
      final seen = [
        for (final e in all.entries)
          if (find.descendant(of: find.byType(Drawer), matching: find.text(e.value)).evaluate().isNotEmpty) e.key,
      ];
      await _collapse(tester, 'shifts');
      return seen;
    }

    testWidgets('Shifts & Cash: one menu with the shift, its history, the X and Z reports (now reachable) and the registers - a manager sees all six', (tester) async {
      expect(await shiftEntries(tester, _user('MANAGER')),
          ['Current Shift', 'Shift History', 'X Report', 'Z Report', 'Register & Device', 'Stores & Registers']);
    });

    testWidgets('Shifts & Cash: a cashier sees the shift and both reports (X and Z had no way in before), not the history or the register administration', (tester) async {
      expect(await shiftEntries(tester, _user('CASHIER')), ['Current Shift', 'X Report', 'Z Report']);
    });

    testWidgets('Shifts & Cash: an accountant reaches the Z Report only', (tester) async {
      expect(await shiftEntries(tester, _user('ACCOUNTANT')), ['Z Report']);
    });

    testWidgets('Shifts & Cash: each new permission opens exactly its entries', (tester) async {
      for (final e in {
        'SHIFTS_CURRENT_VIEW': ['Current Shift'],
        'SHIFTS_HISTORY_VIEW': ['Shift History'],
        'SHIFTS_XREPORT_VIEW': ['X Report'],
        'SHIFTS_ZREPORT_VIEW': ['Z Report'],
        'SHIFTS_REGISTERS_VIEW': ['Register & Device', 'Stores & Registers'],
      }.entries) {
        expect(await shiftEntries(tester, _user('X', [e.key])), e.value, reason: e.key);
      }
    });

    testWidgets('Shifts & Cash: an action alone (open, close, force close, cash, variance, view-all, daily close, manage, bind) opens nothing', (tester) async {
      for (final p in ['SHIFTS_CURRENT_OPEN', 'SHIFTS_CURRENT_CLOSE', 'SHIFTS_CURRENT_FORCE_CLOSE', 'SHIFTS_VARIANCE_APPROVE', 'SHIFTS_CASH_VIEW', 'SHIFTS_CASH_IN',
        'SHIFTS_CASH_OUT', 'SHIFTS_CASH_OUT_OVER_LIMIT', 'SHIFTS_CASH_OPEN_DRAWER', 'SHIFTS_REPORTS_VIEW_ALL', 'SHIFTS_ZREPORT_DAILY_CLOSE',
        'SHIFTS_REGISTERS_MANAGE', 'SHIFTS_REGISTERS_BIND_DEVICE']) {
        expect(await shiftEntries(tester, _user('X', [p])), isEmpty, reason: p);
      }
    });

    testWidgets('Shifts & Cash: SHIFT_OPEN and SHIFT_CLOSE still open the current shift; the purged SHIFT_MANAGE, POS_SALE, REPORTS_VIEW and SETTINGS_MANAGE open nothing', (tester) async {
      expect(await shiftEntries(tester, _user('X', ['SHIFT_OPEN'])), ['Current Shift']);
      expect(await shiftEntries(tester, _user('X', ['SHIFT_CLOSE'])), ['Current Shift']);
      expect(await shiftEntries(tester, _user('X', ['CASH_EVENT'])), isEmpty, reason: 'cash events live inside the shift screen');
      for (final p in ['SHIFT_MANAGE', 'POS_SALE', 'REPORTS_VIEW', 'SETTINGS_MANAGE']) {
        expect(await shiftEntries(tester, _user('X', [p])), isEmpty, reason: p);
      }
    });

    testWidgets('Receipts: the order audit log needs ORDER_AUDIT_VIEW', (tester) async {
      await _openDrawer(tester, _user('CASHIER'));
      // a cashier's Receipts group holds only the receipts entry
      await _expand(tester, 'receipts');
      expect(find.text(_l10n.posDrawerOrderAuditLog), findsNothing);
    });
  });

  group('Reports (3 levels): the Reports Hub is in the drawer, and the cost reports follow the profit rule', () {
    Future<List<String>> reportEntries(WidgetTester tester, User user) async {
      await _openDrawer(tester, user);
      if (_group('reports').evaluate().isEmpty) return const [];
      await _expand(tester, 'reports');
      final all = {
        'Hub': _l10n.navReportsHub,
        'Sales summary': _l10n.reportsSalesSummary,
        'Taxes': _l10n.reportsTaxes,
        'Income': _l10n.reportsIncomeTitle,
        'P&L': _l10n.reportsProfitLossTitle,
        'COGS': _l10n.reportsCogsTitle,
        'Purchase cost': _l10n.reportsPurchaseCostTitle,
      };
      return [
        for (final e in all.entries)
          if (find.descendant(of: find.byType(Drawer), matching: find.text(e.value)).evaluate().isNotEmpty) e.key,
      ];
    }

    testWidgets('any category view puts the Reports Hub in the drawer (with that category\'s own entries only)', (tester) async {
      expect(await reportEntries(tester, _user('X', ['REPORTS_SALES_VIEW'])), ['Hub', 'Sales summary']);
      expect(await reportEntries(tester, _user('X', ['REPORTS_TAXES_VIEW'])), ['Hub', 'Taxes']);
      expect(await reportEntries(tester, _user('X', ['REPORTS_FINANCE_VIEW'])), ['Hub', 'Income']);
      expect(await reportEntries(tester, _user('X', ['REPORTS_DAILY_VIEW'])), ['Hub']);
      expect(await reportEntries(tester, _user('X', ['REPORTS_STAFF_VIEW', 'REPORTS_AUDIT_VIEW'])), ['Hub']);
    });

    testWidgets('the purged REPORTS_VIEW opens no report entry', (tester) async {
      expect(await reportEntries(tester, _user('X', ['REPORTS_VIEW'])), isEmpty);
    });

    testWidgets('the cost reports need REPORTS_PROFIT_VIEW - REPORTS_VIEW with COST_VIEW no longer, and never COST_VIEW alone', (tester) async {
      expect(await reportEntries(tester, _user('X', ['REPORTS_PROFIT_VIEW'])), ['Hub', 'P&L', 'COGS', 'Purchase cost']);
      expect(await reportEntries(tester, _user('X', ['REPORTS_VIEW', 'COST_VIEW'])), isEmpty);
      expect(await reportEntries(tester, _user('X', ['COST_VIEW'])), isEmpty, reason: 'it used to show three entries that answered 403');
    });

    testWidgets('an export, COST_VIEW or INV_SUMMARY_VIEW alone opens no Reports entry', (tester) async {
      for (final p in ['REPORTS_SALES_EXPORT', 'REPORTS_DAILY_EXPORT', 'REPORTS_INVENTORY_EXPORT', 'REPORTS_PROFIT_EXPORT', 'COST_VIEW']) {
        expect(await reportEntries(tester, _user('X', [p])), isEmpty, reason: p);
      }
    });

    testWidgets('the seeded manager and accountant see the hub and the cost reports; the cashier no Reports menu', (tester) async {
      for (final role in ['MANAGER', 'ACCOUNTANT']) {
        final entries = await reportEntries(tester, _user(role));
        expect(entries, containsAll(['Hub', 'P&L', 'COGS', 'Purchase cost']), reason: role);
      }
      expect(await reportEntries(tester, _user('CASHIER')), isEmpty);
    });
  });

  group('Customers & Loyalty (3 levels): the list opens with its view, Add Customer with the create action', () {
    Future<List<String>> customerEntries(WidgetTester tester, User user) async {
      await _openDrawer(tester, user);
      if (_group('customers').evaluate().isEmpty) return const [];
      await _expand(tester, 'customers');
      final all = {'Customer List': _l10n.posDrawerCustomerList, 'Add Customer': _l10n.posDrawerAddCustomer};
      return [
        for (final e in all.entries)
          if (find.descendant(of: find.byType(Drawer), matching: find.text(e.value)).evaluate().isNotEmpty) e.key,
      ];
    }

    testWidgets('each new permission opens exactly its own entry', (tester) async {
      expect(await customerEntries(tester, _user('X', ['CUSTOMERS_LIST_VIEW'])), ['Customer List']);
      expect(await customerEntries(tester, _user('X', ['CUSTOMERS_LIST_CREATE'])), ['Add Customer']);
      expect(await customerEntries(tester, _user('X', ['CUSTOMERS_LIST_VIEW', 'CUSTOMERS_LIST_CREATE'])), ['Customer List', 'Add Customer']);
    });

    testWidgets('the purged CUSTOMER_VIEW / CUSTOMER_MANAGE open nothing', (tester) async {
      expect(await customerEntries(tester, _user('X', ['CUSTOMER_VIEW'])), isEmpty);
      expect(await customerEntries(tester, _user('X', ['CUSTOMER_MANAGE'])), isEmpty);
    });

    testWidgets('a credit / loyalty / rewards view or an action of the list alone opens no Customers entry', (tester) async {
      for (final p in ['CUSTOMERS_CREDIT_VIEW', 'CUSTOMERS_LOYALTY_VIEW', 'CUSTOMERS_REWARDS_VIEW', 'CUSTOMERS_LIST_EDIT', 'CUSTOMERS_LIST_DELETE',
        'CUSTOMER_CREDIT_MANAGE', 'LOYALTY_MANAGE']) {
        expect(await customerEntries(tester, _user('X', [p])), isEmpty, reason: p);
      }
    });

    testWidgets('the seeded cashier sees the list and Add Customer; the accountant sees the list only', (tester) async {
      expect(await customerEntries(tester, _user('CASHIER')), ['Customer List', 'Add Customer']);
      expect(await customerEntries(tester, _user('ACCOUNTANT')), ['Customer List']);
    });
  });

  group('Company & store settings entry', () {
    testWidgets('is its own entry under Settings for a user with the store settings rights', (tester) async {
      await _openDrawer(tester, _user('OWNER'));
      expect(find.text(_l10n.storeSettingsTitle), findsOneWidget);
      expect(find.text(_l10n.navSettings), findsOneWidget, reason: 'next to the Settings entry, not instead of it');
    });

    testWidgets('is hidden from a cashier', (tester) async {
      await _openDrawer(tester, _user('CASHIER'));
      expect(find.text(_l10n.storeSettingsTitle), findsNothing);
    });

    test('needs the store view / manage permission', () {
      expect(DrawerPermissions.route['store-settings'], ['SETTINGS_STORE_VIEW', 'SETTINGS_STORE_MANAGE']);
      expect(DrawerPermissions.canOpen(_user('OWNER'), 'store-settings'), isTrue);
      expect(DrawerPermissions.canOpen(_user('CASHIER'), 'store-settings'), isFalse);
    });
  });

  test('every drawer route has a permission mapping (a new page must be mapped on purpose)', () {
    expect(DrawerPermissions.route.keys, containsAll(['pos', 'open-tickets', 'receipts', 'settings', 'shifts', 'accessRole']));
    expect(DrawerPermissions.canOpen(_user('CASHIER'), 'not-a-route'), isFalse);
  });

  group('Drawer registry (4 sections, progressive disclosure)', () {
    List<String> sectionsShown(WidgetTester tester) => [
          for (final sec in DrawerRegistry.sections)
            if (find.byKey(ValueKey('drawer-section-${sec.id}')).evaluate().isNotEmpty) sec.id,
        ];

    testWidgets('the owner sees the four fixed sections in order, each header plain text (never an ExpansionTile)', (tester) async {
      await _openDrawer(tester, _user('OWNER'));
      expect(sectionsShown(tester), ['operations', 'inventory-catalog', 'reports-finance', 'administration']);
      for (final title in [_l10n.drawerSectionOperations, _l10n.drawerSectionInventoryCatalog, _l10n.drawerSectionReportsFinance,
        _l10n.drawerSectionAdministration]) {
        expect(find.text(title.toUpperCase()), findsOneWidget, reason: title);
        expect(find.ancestor(of: find.text(title.toUpperCase()), matching: find.byType(ExpansionTile)), findsNothing, reason: title);
      }
      final top = [for (final t in [_l10n.drawerSectionOperations, _l10n.drawerSectionInventoryCatalog]) tester.getTopLeft(find.text(t.toUpperCase())).dy];
      expect(top[0], lessThan(top[1]));
    });

    testWidgets('a section the user may open nothing in is left out: a cashier sees Operations only', (tester) async {
      await _openDrawer(tester, _user('CASHIER'));
      expect(sectionsShown(tester), ['operations']);
    });

    testWidgets('a group left with one entry shows as that entry (no group header to open)', (tester) async {
      await _openDrawer(tester, _user('X', ['INV_VALUATION_VIEW']));
      expect(_group('inventory-management'), findsOneWidget);
      expect(find.descendant(of: _group('inventory-management'), matching: find.byType(ExpansionTile)), findsNothing);
      expect(_shown(_l10n.posDrawerInventoryValuation), isTrue);
      expect(_shown(_l10n.posDrawerInventoryManagement), isFalse, reason: 'the group title gives way to its one entry');
    });

    testWidgets('a group with several entries stays a collapsible group', (tester) async {
      await _openDrawer(tester, _user('X', ['INV_VALUATION_VIEW', 'INV_STOCK_LEVELS_VIEW']));
      expect(find.descendant(of: _group('inventory-management'), matching: find.byType(ExpansionTile)), findsOneWidget);
    });

    testWidgets('the group of the page on screen opens by itself and highlights the page', (tester) async {
      tester.view.physicalSize = const Size(1200, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          companyProfileProvider.overrideWith((ref) async => {}),
          currentUserProvider.overrideWithValue(_user('OWNER')),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: DrawerShellScope(
            route: '/report-cogs',
            show: (_) {},
            open: (_) {},
            setPageBack: (_) {},
            child: const Scaffold(drawer: PosDrawer(), body: SizedBox()),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      tester.firstState<ScaffoldState>(find.byType(Scaffold)).openDrawer();
      await tester.pumpAndSettle();
      expect(tester.widget<ListTile>(find.widgetWithText(ListTile, _l10n.reportsCogsTitle)).selected, isTrue);
      // the other groups stay as they were left (closed here)
      expect(_shown(_l10n.posDrawerPurchaseOrders), isFalse);
    });

    testWidgets('managers and owners have the Dashboard entry; a cashier does not', (tester) async {
      for (final role in ['OWNER', 'MANAGER', 'ACCOUNTANT']) {
        await _openDrawer(tester, _user(role));
        expect(find.byKey(const ValueKey('drawer-entry-home')), findsOneWidget, reason: role);
      }
      await _openDrawer(tester, _user('CASHIER'));
      expect(find.byKey(const ValueKey('drawer-entry-home')), findsNothing);
    });

    test('every destination is listed once, and no two entries of a section share a label (no duplicate shortcuts)', () {
      final routes = DrawerRegistry.routes.toList();
      expect(routes.toSet().length, routes.length, reason: routes.toString());
      // (two different pages may share a word across sections: Items > Discounts manages them, Reports > Discounts reports on them)
      for (final sec in DrawerRegistry.sections) {
        final labels = <String>[
          for (final i in sec.items) ...switch (i) {
            DrawerEntry() => [i.label(_l10n)],
            DrawerGroup() => i.entries.map((e) => e.label(_l10n)),
          },
        ];
        expect(labels.toSet().length, labels.length, reason: '${sec.id}: $labels');
      }
    });

    test('the X and Z reports live under Shifts & Cash only, and the Reports menu has no second "Receipts"', () {
      expect(DrawerRegistry.groupOf('report-x')?.id, 'shifts');
      expect(DrawerRegistry.groupOf('report-z')?.id, 'shifts');
      expect(DrawerRegistry.groupOf('report-receipts'), isNull, reason: 'the receipts report stays in the Reports hub');
    });

    test('every drawer destination has a permission rule', () {
      for (final r in DrawerRegistry.routes) {
        expect(DrawerPermissions.route.containsKey(r) || DrawerPermissions.everyone.contains(r), isTrue, reason: r);
      }
    });

    test('showPosDeviceControls=false hides register-device, devices, and terminal-only stores-registers', () {
      final owner = _user('OWNER');
      expect(DrawerPermissions.canOpen(owner, 'register-device', showPosDeviceControls: true), isTrue);
      expect(DrawerPermissions.canOpen(owner, 'register-device', showPosDeviceControls: false), isFalse);
      expect(DrawerPermissions.canOpen(owner, 'devices', showPosDeviceControls: false), isFalse);
      expect(DrawerPermissions.canOpen(owner, 'shifts', showPosDeviceControls: false), isTrue);
      expect(DrawerPermissions.canOpen(owner, 'pos', showPosDeviceControls: false), isTrue);
    });
  });
}
