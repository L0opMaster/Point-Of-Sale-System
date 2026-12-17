// Finance rows carry a store tag (decision 33): the expense / income form shows and sends the store ("Company-wide" only for a user with
// access to every store), the list shows each row's store, and the profit and loss / income reports show the store they are for, with the
// company-wide rows apart.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/finance/models/finance_models.dart';
import 'package:frontend_flutter_pos/features/finance/screens/finance_entries_screen.dart';
import 'package:frontend_flutter_pos/features/finance/services/finance_service.dart';
import 'package:frontend_flutter_pos/features/reports/models/report_models.dart';
import 'package:frontend_flutter_pos/features/reports/screens/income_report_screen.dart';
import 'package:frontend_flutter_pos/features/reports/screens/profit_loss_screen.dart';
import 'package:frontend_flutter_pos/features/reports/services/report_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';


class _FakeFinance implements FinanceService {
  final List<FinanceEntry> updated = [];
  final List<FinanceEntry> rows;
  _FakeFinance(this.rows);

  @override
  Future<List<FinanceEntry>> list(FinanceKind kind, {required String from, required String to}) async => rows;

  @override
  Future<List<FinanceCategory>> categories(FinanceKind kind) async => const [FinanceCategory(id: 1, nameEn: 'Rent')];

  @override
  Future<FinanceEntry> update(FinanceKind kind, FinanceEntry entry) async {
    updated.add(entry);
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


Future<void> _save(WidgetTester tester, AppLocalizations l10n) async {
  await tester.tap(find.text(l10n.commonSave));
  await tester.pumpAndSettle();
}

Future<void> _openRow(WidgetTester tester, String text) async {
  await tester.tap(find.textContaining(text).first);
  await tester.pumpAndSettle();
}

// Multi-store step 11 (decision 34): an all-stores user re-tags a row by editing it - to a store, or to / from company-wide.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a company-wide row (left by the migration) is moved to a store by editing it', (tester) async {
    final fake = _FakeFinance(const [FinanceEntry(id: 2, date: '2026-10-06', categoryId: 1, description: 'Insurance', amount: 20, companyWide: true)]);
    final l10n = await _pump(tester, fake, _two, allStores: true);
    await _openRow(tester, 'Insurance');
    await tester.tap(find.byKey(const ValueKey('finance-store')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Branch B').last);
    await tester.pumpAndSettle();
    await _save(tester, l10n);
    expect(fake.updated.single.storeId, 2);
    expect(fake.updated.single.companyWide, isFalse);
  });

  testWidgets('a store row is made company-wide by editing it', (tester) async {
    final fake = _FakeFinance(const [FinanceEntry(id: 1, date: '2026-10-06', categoryId: 1, description: 'Rent A', amount: 10, storeId: 1, storeName: 'Branch A')]);
    final l10n = await _pump(tester, fake, _two, allStores: true);
    await _openRow(tester, 'Rent A');
    await tester.tap(find.byKey(const ValueKey('finance-store')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.financeCompanyWideOption).last);
    await tester.pumpAndSettle();
    await _save(tester, l10n);
    expect(fake.updated.single.companyWide, isTrue);
    expect(fake.updated.single.storeId, isNull);
  });

  testWidgets('a user who may not use every store is not offered Company-wide when editing', (tester) async {
    final fake = _FakeFinance(const [FinanceEntry(id: 1, date: '2026-10-06', categoryId: 1, description: 'Rent A', amount: 10, storeId: 1, storeName: 'Branch A')]);
    final l10n = await _pump(tester, fake, _two, allStores: false);
    await _openRow(tester, 'Rent A');
    await tester.tap(find.byKey(const ValueKey('finance-store')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.financeCompanyWideOption), findsNothing);
  });
}
