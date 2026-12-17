import 'fixtures/role_permissions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/models/auth_models.dart';
import 'package:frontend_flutter_mobile_app/core/providers/auth_provider.dart';
import 'package:frontend_flutter_mobile_app/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_mobile_app/features/finance/models/finance_models.dart';
import 'package:frontend_flutter_mobile_app/features/finance/screens/finance_entries_screen.dart';
import 'package:frontend_flutter_mobile_app/features/finance/services/finance_service.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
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

/// Reads the reports (REPORTS_VIEW) but has no expense-management permission.
const _accountantViewer = User(
  id: 3,
  email: 'accountant@kaknnea.local',
  fullName: 'Accountant',
  roles: ['ACCOUNTANT'],
  permissions: ['REPORTS_VIEW'],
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

    testWidgets('a manager still gets add, edit and delete', (tester) async {
      await _pump(tester, FinanceKind.expense, _FakeFinance());
      expect(find.byKey(const ValueKey('finance-add')), findsOneWidget);
      expect(find.byType(PopupMenuButton<String>), findsWidgets);
    });

    testWidgets('"All stores" disables add, edit and delete even for a manager', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            financeServiceProvider.overrideWithValue(_FakeFinance()),
            currentUserProvider.overrideWithValue(_manager),
            allStoresViewProvider.overrideWith((ref) => true),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: FinanceEntriesScreen(kind: FinanceKind.expense),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('October rent'), findsOneWidget);
      expect(find.byKey(const ValueKey('finance-add')), findsNothing);
      expect(find.byType(PopupMenuButton<String>), findsNothing);
    });
  });
}
