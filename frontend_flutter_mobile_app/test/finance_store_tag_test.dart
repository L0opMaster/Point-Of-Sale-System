// Finance rows carry a store tag (decision 33): the expense / income form shows and sends the store ("Company-wide" only for a user with
// access to every store), the list shows each row's store, and the profit and loss / income reports show the store they are for, with the
// company-wide rows apart.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/models/auth_models.dart';
import 'package:frontend_flutter_mobile_app/core/providers/auth_provider.dart';
import 'package:frontend_flutter_mobile_app/core/providers/me_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/features/finance/models/finance_models.dart';
import 'package:frontend_flutter_mobile_app/features/finance/screens/finance_entries_screen.dart';
import 'package:frontend_flutter_mobile_app/features/finance/services/finance_service.dart';
import 'package:frontend_flutter_mobile_app/features/reports/models/report_models.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/income_report_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/profit_loss_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/services/report_service.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';

class _FakeFinance implements FinanceService {
  final List<FinanceEntry> created = [];
  final List<FinanceEntry> rows;
  _FakeFinance([this.rows = const []]);

  @override
  Future<List<FinanceEntry>> list(FinanceKind kind, {required String from, required String to}) async => rows;

  @override
  Future<List<FinanceCategory>> categories(FinanceKind kind) async => const [FinanceCategory(id: 1, nameEn: 'Rent')];

  @override
  Future<FinanceEntry> create(FinanceKind kind, FinanceEntry entry) async {
    created.add(entry);
    return entry;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _StoresApi extends ApiService {
  _StoresApi(this.stores);
  final List<Map<String, dynamic>> stores;

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) async {
    expect(path, '/api/users/me/stores');
    return stores as T;
  }
}

const _manager = User(id: 1, email: 'm@k', fullName: 'M', roles: ['MANAGER'], permissions: kManagerPermissions);
const _two = [
  {'id': 1, 'name': 'Branch A'},
  {'id': 2, 'name': 'Branch B'},
];

Future<AppLocalizations> _pump(WidgetTester tester, _FakeFinance fake, List<Map<String, dynamic>> stores, {required bool allStores}) async {
  tester.view.physicalSize = const Size(600, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      financeServiceProvider.overrideWithValue(fake),
      currentUserProvider.overrideWithValue(_manager),
      apiServiceProvider.overrideWithValue(_StoresApi(stores)),
      storePolicyProvider.overrideWith((ref) => StorePolicy(allStoresAccess: allStores)),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: const FinanceEntriesScreen(kind: FinanceKind.expense),
    ),
  ));
  await tester.pumpAndSettle();
  return AppLocalizations.of(tester.element(find.byType(Scaffold).first));
}

Future<void> _fillAndSave(WidgetTester tester, AppLocalizations l10n) async {
  await tester.tap(find.byKey(const ValueKey('finance-add')));
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester, AppLocalizations l10n) async {
  await tester.enterText(find.byKey(const ValueKey('finance-amount')), '25');
  await tester.enterText(find.byKey(const ValueKey('finance-description')), 'Gas');
  await tester.tap(find.text(l10n.commonSave));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('FinanceEntry', () {
    test('reads its store, and "company-wide" when it has none', () {
      final a = FinanceEntry.fromJson({'id': 1, 'expenseDate': '2026-10-06', 'categoryId': 1, 'description': 'd', 'amount': 1, 'storeId': 2, 'storeName': 'Branch B', 'companyWide': false},
          kind: FinanceKind.expense);
      expect([a.storeId, a.storeName, a.companyWide], [2, 'Branch B', false]);
      final b = FinanceEntry.fromJson({'id': 2, 'expenseDate': '2026-10-06', 'categoryId': 1, 'description': 'd', 'amount': 1, 'companyWide': true}, kind: FinanceKind.expense);
      expect(b.companyWide, isTrue);
      expect(b.storeId, isNull);
    });

    test('is sent with its store, or as company-wide, or with neither (the server uses the caller\'s store)', () {
      const withStore = FinanceEntry(date: '2026-10-06', categoryId: 1, description: 'd', amount: 1, storeId: 2);
      expect(withStore.toJson(FinanceKind.expense)['storeId'], 2);
      expect(withStore.toJson(FinanceKind.expense).containsKey('companyWide'), isFalse);
      const company = FinanceEntry(date: '2026-10-06', categoryId: 1, description: 'd', amount: 1, companyWide: true);
      expect(company.toJson(FinanceKind.expense)['companyWide'], isTrue);
      expect(company.toJson(FinanceKind.expense).containsKey('storeId'), isFalse);
      const none = FinanceEntry(date: '2026-10-06', categoryId: 1, description: 'd', amount: 1);
      expect(none.toJson(FinanceKind.expense).containsKey('storeId'), isFalse);
      expect(none.toJson(FinanceKind.expense).containsKey('companyWide'), isFalse);
    });
  });

  group('the form', () {
    testWidgets('an all-stores user can choose a store or Company-wide, and company-wide is sent as such', (tester) async {
      final fake = _FakeFinance();
      final l10n = await _pump(tester, fake, _two, allStores: true);
      await _fillAndSave(tester, l10n);
      expect(find.byKey(const ValueKey('finance-store')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('finance-store')));
      await tester.pumpAndSettle();
      expect(find.text('Branch A'), findsWidgets);
      expect(find.text('Branch B'), findsWidgets);
      await tester.tap(find.text(l10n.financeCompanyWideOption).last);
      await tester.pumpAndSettle();
      await _save(tester, l10n);
      expect(fake.created.single.companyWide, isTrue);
      expect(fake.created.single.storeId, isNull);
    });

    testWidgets('a store is sent when one is chosen', (tester) async {
      final fake = _FakeFinance();
      final l10n = await _pump(tester, fake, _two, allStores: true);
      await _fillAndSave(tester, l10n);
      await tester.tap(find.byKey(const ValueKey('finance-store')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Branch B').last);
      await tester.pumpAndSettle();
      await _save(tester, l10n);
      expect(fake.created.single.storeId, 2);
      expect(fake.created.single.companyWide, isFalse);
    });

    testWidgets('a user of two stores who may not use every store has no Company-wide option', (tester) async {
      final fake = _FakeFinance();
      final l10n = await _pump(tester, fake, _two, allStores: false);
      await _fillAndSave(tester, l10n);
      await tester.tap(find.byKey(const ValueKey('finance-store')));
      await tester.pumpAndSettle();
      expect(find.text(l10n.financeCompanyWideOption), findsNothing);
      expect(find.text('Branch A'), findsWidgets);
    });

    testWidgets('a user of one store sees no store choice, and sends none (the server uses their store)', (tester) async {
      final fake = _FakeFinance();
      final l10n = await _pump(tester, fake, const [
        {'id': 1, 'name': 'Branch A'},
      ], allStores: false);
      await _fillAndSave(tester, l10n);
      expect(find.byKey(const ValueKey('finance-store')), findsNothing);
      await _save(tester, l10n);
      expect(fake.created.single.storeId, isNull);
      expect(fake.created.single.companyWide, isFalse);
    });
  });

  testWidgets('each row of the list says which store it belongs to', (tester) async {
    final fake = _FakeFinance(const [
      FinanceEntry(id: 1, date: '2026-10-06', categoryId: 1, description: 'Rent A', amount: 10, storeId: 1, storeName: 'Branch A'),
      FinanceEntry(id: 2, date: '2026-10-06', categoryId: 1, description: 'Insurance', amount: 20, companyWide: true),
    ]);
    final l10n = await _pump(tester, fake, _two, allStores: true);
    expect(find.textContaining('Branch A'), findsWidgets);
    expect(find.textContaining(l10n.financeCompanyWideOption), findsOneWidget);
  });

  group('reports', () {
    const pl = {
      'storeId': 1,
      'storeName': 'Branch A',
      'totals': {'salesRevenue': 100, 'expenses': 40, 'operatingExpenses': 40, 'netProfit': 60},
      'companyWide': {'storeName': 'Company-wide (not allocated)', 'expenses': 10, 'otherIncome': 3, 'operatingExpenses': 10, 'netProfit': -7},
    };
    const combined = {
      'totals': {'salesRevenue': 150, 'expenses': 50, 'operatingExpenses': 50, 'netProfit': 100},
      'companyWide': {'storeName': 'Company-wide (not allocated)', 'expenses': 10, 'operatingExpenses': 10, 'netProfit': -10},
      'byStore': [
        {'storeId': 1, 'storeName': 'Branch A', 'salesRevenue': 100, 'expenses': 40, 'operatingExpenses': 40, 'netProfit': 60},
        {'storeId': 2, 'storeName': 'Branch B', 'salesRevenue': 50, 'expenses': 0, 'operatingExpenses': 0, 'netProfit': 50},
      ],
    };

    test('the report models read the store, the company-wide part and the per-store breakdown', () {
      final r = ProfitLossReport.fromJson(Map<String, dynamic>.of(combined));
      expect(r.storeName, isNull);
      expect(r.companyWide!.expenses, 10);
      expect(r.byStore.map((s) => s.storeName), ['Branch A', 'Branch B']);
      expect(ProfitLossReport.fromJson(Map<String, dynamic>.of(pl)).storeName, 'Branch A');
      expect(ProfitLossReport.fromJson(const {}).companyWide, isNull, reason: 'a one-store shop\'s report has no such part');
      expect(IncomeReport.fromJson({'storeName': 'Branch A', 'companyWide': {'otherIncome': 7}}).companyWide!.otherIncome, 7);
    });

    testWidgets('profit and loss names the store and shows the company-wide rows apart', (tester) async {
      final fake = _FakeReports(pl: pl);
      await _pumpReport(tester, const ProfitLossScreen(), fake);
      expect(find.text('Store: Branch A'), findsOneWidget);
      expect(find.byKey(const ValueKey('profit-company-wide')), findsOneWidget);
      expect(find.byKey(const ValueKey('profit-by-store')), findsNothing);
    });

    testWidgets('the combined profit and loss lists each store', (tester) async {
      final fake = _FakeReports(pl: combined);
      await _pumpReport(tester, const ProfitLossScreen(), fake);
      expect(find.byKey(const ValueKey('profit-by-store')), findsOneWidget);
      expect(find.byKey(const ValueKey('profit-store-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('profit-store-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('profit-company-wide')), findsOneWidget);
    });

    testWidgets('a one-store shop\'s report shows no store parts', (tester) async {
      final fake = _FakeReports(pl: const {
        'totals': {'salesRevenue': 100, 'operatingExpenses': 40, 'netProfit': 60},
      });
      await _pumpReport(tester, const ProfitLossScreen(), fake);
      expect(find.byKey(const ValueKey('profit-company-wide')), findsNothing);
      expect(find.byKey(const ValueKey('profit-by-store')), findsNothing);
      expect(find.textContaining('Store:'), findsNothing);
    });

    testWidgets('the income report names the store', (tester) async {
      final fake = _FakeReports(incomeJson: const {
        'storeName': 'Branch A',
        'totals': {'salesRevenue': 100, 'otherIncome': 5, 'totalIncome': 105},
        'companyWide': {'otherIncome': 7},
      });
      await _pumpReport(tester, const IncomeReportScreen(), fake);
      expect(find.text('Store: Branch A'), findsOneWidget);
      expect(find.byKey(const ValueKey('income-company-wide')), findsOneWidget);
    });
  });
}

class _FakeReports implements ReportService {
  _FakeReports({this.pl, this.incomeJson});
  final Map<String, dynamic>? pl;
  final Map<String, dynamic>? incomeJson;

  @override
  Future<ProfitLossReport> profitLoss({
    required String from,
    required String to,
    bool includeDailyPurchases = true,
    String? profitMode,
  }) async =>
      ProfitLossReport.fromJson(Map<String, dynamic>.of(pl ?? const {}));

  @override
  Future<IncomeReport> income({required String from, required String to}) async => IncomeReport.fromJson(Map<String, dynamic>.of(incomeJson ?? const {}));

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

Future<void> _pumpReport(WidgetTester tester, Widget screen, _FakeReports fake) async {
  tester.view.physicalSize = const Size(600, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [reportServiceProvider.overrideWithValue(fake)],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: screen,
    ),
  ));
  await tester.pumpAndSettle();
}
