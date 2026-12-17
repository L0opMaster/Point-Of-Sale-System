import 'fixtures/role_permissions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_pos/features/finance/models/finance_models.dart';
import 'package:frontend_flutter_pos/features/finance/screens/finance_entries_screen.dart';
import 'package:frontend_flutter_pos/features/finance/services/finance_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Remembers every call and answers from memory.
class _FakeFinance implements FinanceService {
  final List<String> calls = [];
  final List<FinanceEntry> rows = [
    const FinanceEntry(
      id: 1,
      number: 'EXP-000001',
      date: '2026-10-06',
      categoryId: 1,
      categoryNameEn: 'Rent',
      description: 'October rent',
      amount: 50000,
      paymentMethod: 'BANK_TRANSFER',
    ),
    const FinanceEntry(
      id: 2,
      number: 'EXP-000002',
      date: '2026-10-05',
      categoryId: 2,
      categoryNameEn: 'Electricity',
      description: 'Old draft bill',
      amount: 9999,
      status: 'DRAFT',
    ),
  ];

  @override
  Future<List<FinanceEntry>> list(
    FinanceKind kind, {
    required String from,
    required String to,
  }) async {
    calls.add('list ${kind.entriesPath} $from..$to');
    return rows;
  }

  @override
  Future<void> delete(FinanceKind kind, int id) async {
    calls.add('delete ${kind.entriesPath}/$id');
    rows.removeWhere((r) => r.id == id);
  }

  @override
  Future<List<FinanceCategory>> categories(FinanceKind kind) async => const [
    FinanceCategory(id: 1, nameEn: 'Rent'),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

const _manager = User(
  id: 1,
  email: 'manager@kaknnea.local',
  fullName: 'Manager',
  roles: ['MANAGER'],
  permissions: kManagerPermissions,
);

const _owner = User(
  id: 2,
  email: 'owner@kaknnea.local',
  fullName: 'Owner',
  roles: ['OWNER'],
  permissions: kManagerPermissions,
);

/// Reads the finance lists (the two _VIEW rights) but has no expense-management permission.
const _accountantViewer = User(
  id: 3,
  email: 'accountant@kaknnea.local',
  fullName: 'Accountant',
  roles: ['ACCOUNTANT'],
  permissions: ['FINANCE_EXPENSES_VIEW', 'FINANCE_INCOME_VIEW'],
);

Future<AppLocalizations> _pump(
  WidgetTester tester,
  FinanceKind kind,
  _FakeFinance fake, {
  User user = _manager,
}) async {
  tester.view.physicalSize = const Size(360, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        financeServiceProvider.overrideWithValue(fake),
        if (user.roles.contains('OWNER')) storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
        currentUserProvider.overrideWithValue(user),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: FinanceEntriesScreen(kind: kind),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return AppLocalizations.of(tester.element(find.byType(Scaffold).first));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('FinanceEntry', () {
    test('an expense is sent with its own date field', () {
      const e = FinanceEntry(
        date: '2026-10-06',
        categoryId: 3,
        description: 'Rent',
        amount: 50000,
        reference: ' INV-1 ',
      );
      expect(e.toJson(FinanceKind.expense), {
        'expenseDate': '2026-10-06',
        'categoryId': 3,
        'description': 'Rent',
        'amount': 50000.0,
        'paymentMethod': 'CASH',
        'reference': 'INV-1',
      });
    });

    test('other income is sent with its date and who paid', () {
      const e = FinanceEntry(
        date: '2026-10-06',
        categoryId: 3,
        description: 'Bottle deposit',
        amount: 500,
        payerName: 'Recycler',
      );
      final json = e.toJson(FinanceKind.income);
      expect(json['incomeDate'], '2026-10-06');
      expect(json['payerName'], 'Recycler');
      expect(json.containsKey('expenseDate'), isFalse);
    });

    test('an expense never sends a payer', () {
      const e = FinanceEntry(
        date: '2026-10-06',
        categoryId: 3,
        description: 'x',
        amount: 1,
        payerName: 'ignored',
      );
      expect(e.toJson(FinanceKind.expense).containsKey('payerName'), isFalse);
    });

    test('reads the number and date from the right field of each kind', () {
      final expense = FinanceEntry.fromJson({
        'id': 1,
        'expenseNumber': 'EXP-1',
        'expenseDate': '2026-10-06',
        'categoryId': 2,
        'description': 'd',
        'amount': 12.5,
      }, kind: FinanceKind.expense);
      expect([expense.number, expense.date], ['EXP-1', '2026-10-06']);
      final income = FinanceEntry.fromJson({
        'id': 1,
        'incomeNumber': 'INC-1',
        'incomeDate': '2026-10-07',
        'categoryId': 2,
        'description': 'd',
        'amount': 1,
        'status': 'DRAFT',
      }, kind: FinanceKind.income);
      expect([income.number, income.date], ['INC-1', '2026-10-07']);
      expect(income.isApproved, isFalse);
    });
  });

  group('Expenses screen (phone width)', () {
    testWidgets('lists the entries for the period', (tester) async {
      final fake = _FakeFinance();
      await _pump(tester, FinanceKind.expense, fake);

      expect(fake.calls.single, startsWith('list /api/expenses '));
      expect(find.text('October rent'), findsOneWidget);
      expect(find.text('Old draft bill'), findsOneWidget);
    });

    testWidgets('the total counts approved entries only, like the reports', (
      tester,
    ) async {
      await _pump(tester, FinanceKind.expense, _FakeFinance());

      final total = tester.widget<Text>(
        find.byKey(const ValueKey('finance-total')),
      );
      expect(total.data, contains('50,000'));
      expect(total.data, isNot(contains('59,999')));
    });

    testWidgets('a draft entry is marked as a draft', (tester) async {
      final l10n = await _pump(tester, FinanceKind.expense, _FakeFinance());
      expect(find.textContaining(l10n.financeStatusDraft), findsOneWidget);
    });

    testWidgets('Add opens the form with category, amount and method', (
      tester,
    ) async {
      final l10n = await _pump(tester, FinanceKind.expense, _FakeFinance());

      await tester.tap(find.byKey(const ValueKey('finance-add')));
      await tester.pumpAndSettle();

      expect(find.text(l10n.financeAddExpense), findsWidgets);
      expect(find.byKey(const ValueKey('finance-category')), findsOneWidget);
      expect(find.byKey(const ValueKey('finance-amount')), findsOneWidget);
      expect(find.byKey(const ValueKey('finance-method')), findsOneWidget);
      // An expense has no "received from".
      expect(find.byKey(const ValueKey('finance-payer')), findsNothing);
    });

    testWidgets('saving an empty form is refused with a message', (
      tester,
    ) async {
      final l10n = await _pump(tester, FinanceKind.expense, _FakeFinance());
      await tester.tap(find.byKey(const ValueKey('finance-add')));
      await tester.pumpAndSettle();

      await tester.tap(find.text(l10n.commonSave));
      await tester.pumpAndSettle();

      expect(find.textContaining(l10n.financeRequired), findsOneWidget);
    });

    testWidgets('deleting asks first, then removes the entry', (tester) async {
      final fake = _FakeFinance();
      final l10n = await _pump(tester, FinanceKind.expense, fake);

      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.commonDelete));
      await tester.pumpAndSettle();
      expect(find.text(l10n.financeDeleteTitle), findsOneWidget);
      expect(fake.calls.where((c) => c.startsWith('delete')), isEmpty);

      await tester.tap(find.text(l10n.commonDelete).last);
      await tester.pumpAndSettle();

      expect(fake.calls, contains('delete /api/expenses/1'));
      expect(find.text('October rent'), findsNothing);
    });
  });

  group('Other income screen', () {
    testWidgets('talks to the other-income endpoint and asks who paid', (
      tester,
    ) async {
      final fake = _FakeFinance();
      final l10n = await _pump(tester, FinanceKind.income, fake);

      expect(fake.calls.single, startsWith('list /api/other-incomes '));
      expect(find.text(l10n.financeOtherIncomeTitle), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('finance-add')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('finance-payer')), findsOneWidget);
    });
  });

  group('who may change entries', () {
    testWidgets(
        'a report viewer sees the expenses but gets no add, edit or delete', (
      tester,
    ) async {
      final fake = _FakeFinance();
      final l10n = await _pump(
        tester,
        FinanceKind.expense,
        fake,
        user: _accountantViewer,
      );

      expect(find.text('October rent'), findsOneWidget);
      expect(find.byKey(const ValueKey('finance-add')), findsNothing);
      expect(find.byType(PopupMenuButton<String>), findsNothing);
      // tapping a row must not open the edit dialog
      await tester.tap(find.text('October rent'));
      await tester.pumpAndSettle();
      expect(find.text(l10n.financeAddExpense), findsNothing);
      expect(fake.calls.length, 1); // only the list request
    });

    for (final kind in FinanceKind.values) {
      testWidgets('$kind: an owner on "All stores" gets a read-only list; back on one store the add, edit and delete return', (tester) async {
        await _pump(tester, kind, _FakeFinance(), user: _owner);
        final container = ProviderScope.containerOf(tester.element(find.byType(FinanceEntriesScreen)));
        expect(find.byKey(const ValueKey('finance-add')), findsOneWidget, reason: 'one store: manageable');

        container.read(storeContextProvider.notifier).selectAllStores();
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('finance-add')), findsNothing, reason: 'a new entry needs one store');
        expect(find.byType(PopupMenuButton<String>), findsNothing, reason: 'no edit or delete across stores');

        container.read(storeContextProvider.notifier).select(1);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('finance-add')), findsOneWidget);
      });
    }

    testWidgets('a manager still gets add, edit and delete', (tester) async {
      await _pump(tester, FinanceKind.expense, _FakeFinance());
      expect(find.byKey(const ValueKey('finance-add')), findsOneWidget);
      expect(find.byType(PopupMenuButton<String>), findsWidgets);
    });
  });

  // Finance (V197): add, edit, delete and the inline "New category" button are four separate rights per section.
  group('granular finance actions (FINANCE_*; the purged EXPENSE_MANAGE does nothing)', () {
    User holding(List<String> permissions) =>
        User(id: 9, email: 'f@kaknnea.local', fullName: 'F', roles: const ['X'], permissions: permissions);

    final addFab = find.byKey(const ValueKey('finance-add'));
    final rowMenu = find.byKey(const ValueKey('finance-row-menu-1'));
    final newCategory = find.byKey(const ValueKey('finance-new-category'));

    // section prefix per kind
    String perm(FinanceKind kind, String action) => '${kind == FinanceKind.expense ? 'FINANCE_EXPENSES' : 'FINANCE_INCOME'}_$action';

    for (final kind in FinanceKind.values) {
      testWidgets('$kind: the view alone offers no add button and no row actions, and a tap on a row opens nothing', (tester) async {
        final l10n = await _pump(tester, kind, _FakeFinance(), user: holding([perm(kind, 'VIEW')]));
        expect(find.text('October rent'), findsOneWidget);
        expect(addFab, findsNothing);
        expect(rowMenu, findsNothing);
        await tester.tap(find.text('October rent'));
        await tester.pumpAndSettle();
        expect(find.text(l10n.financeAddExpense), findsNothing);
        expect(find.byType(AlertDialog), findsNothing);
      });

      testWidgets('$kind: CREATE alone shows the add button - no edit or delete', (tester) async {
        await _pump(tester, kind, _FakeFinance(), user: holding([perm(kind, 'CREATE')]));
        expect(addFab, findsOneWidget);
        expect(rowMenu, findsNothing, reason: 'neither edit nor delete');
      });

      testWidgets('$kind: EDIT alone shows Edit in the row menu - no add button, no Delete', (tester) async {
        final l10n = await _pump(tester, kind, _FakeFinance(), user: holding([perm(kind, 'EDIT')]));
        expect(addFab, findsNothing);
        expect(rowMenu, findsOneWidget);
        await tester.tap(rowMenu);
        await tester.pumpAndSettle();
        expect(find.text(l10n.commonEdit), findsOneWidget);
        expect(find.text(l10n.commonDelete), findsNothing);
      });

      testWidgets('$kind: DELETE alone shows Delete in the row menu - no add button, no Edit, and a tap on the row does not edit', (tester) async {
        final l10n = await _pump(tester, kind, _FakeFinance(), user: holding([perm(kind, 'DELETE')]));
        expect(addFab, findsNothing);
        expect(rowMenu, findsOneWidget);
        await tester.tap(rowMenu);
        await tester.pumpAndSettle();
        expect(find.text(l10n.commonDelete), findsOneWidget);
        expect(find.text(l10n.commonEdit), findsNothing);
      });

      testWidgets('$kind: the purged EXPENSE_MANAGE gives no add, edit or delete; APPROVE and CATEGORIES_MANAGE alone give none of them', (tester) async {
        await _pump(tester, kind, _FakeFinance(), user: holding([perm(kind, 'VIEW'), 'EXPENSE_MANAGE']));
        expect(addFab, findsNothing);
        expect(rowMenu, findsNothing);

        await _pump(tester, kind, _FakeFinance(), user: holding([perm(kind, 'APPROVE'), perm(kind, 'CATEGORIES_MANAGE'), 'EXPENSE_APPROVE']));
        expect(addFab, findsNothing);
        expect(rowMenu, findsNothing);
      });
    }

    testWidgets('the other section\'s rights open nothing here (FINANCE_INCOME_* on the expense list, and the reverse)', (tester) async {
      await _pump(tester, FinanceKind.expense, _FakeFinance(), user: holding(const ['FINANCE_INCOME_CREATE', 'FINANCE_INCOME_EDIT', 'FINANCE_INCOME_DELETE']));
      expect(addFab, findsNothing);
      expect(rowMenu, findsNothing);
      await _pump(tester, FinanceKind.income, _FakeFinance(), user: holding(const ['FINANCE_EXPENSES_CREATE', 'FINANCE_EXPENSES_EDIT', 'FINANCE_EXPENSES_DELETE']));
      expect(addFab, findsNothing);
      expect(rowMenu, findsNothing);
    });

    for (final kind in FinanceKind.values) {
      testWidgets('$kind: the inline "New category" button needs CATEGORIES_MANAGE - adding an entry does not include it', (tester) async {
        // CREATE only: the form opens, the category list is there, the button is not
        await _pump(tester, kind, _FakeFinance(), user: holding([perm(kind, 'VIEW'), perm(kind, 'CREATE')]));
        await tester.tap(addFab);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('finance-category')), findsOneWidget, reason: 'the category dropdown stays');
        expect(newCategory, findsNothing);
      });

      testWidgets('$kind: with CATEGORIES_MANAGE the "New category" button is there (EXPENSE_MANAGE no longer)', (tester) async {
        for (final permissions in [
          [perm(kind, 'VIEW'), perm(kind, 'CREATE'), perm(kind, 'CATEGORIES_MANAGE')],
        ]) {
          await _pump(tester, kind, _FakeFinance(), user: holding(permissions));
          await tester.tap(addFab);
          await tester.pumpAndSettle();
          expect(newCategory, findsOneWidget, reason: '$permissions');
          await tester.tap(find.byType(TextButton).first);
          await tester.pumpAndSettle();
        }
      });

      testWidgets('$kind: editing an entry without CATEGORIES_MANAGE shows no "New category" button either', (tester) async {
        await _pump(tester, kind, _FakeFinance(), user: holding([perm(kind, 'VIEW'), perm(kind, 'EDIT')]));
        await tester.tap(find.text('October rent'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('finance-category')), findsOneWidget);
        expect(newCategory, findsNothing);
      });

      testWidgets('$kind: CATEGORIES_MANAGE of the OTHER section does not unlock the button', (tester) async {
        final other = kind == FinanceKind.expense ? FinanceKind.income : FinanceKind.expense;
        await _pump(tester, kind, _FakeFinance(), user: holding([perm(kind, 'CREATE'), perm(other, 'CATEGORIES_MANAGE')]));
        await tester.tap(addFab);
        await tester.pumpAndSettle();
        expect(newCategory, findsNothing);
      });
    }
  });
}
