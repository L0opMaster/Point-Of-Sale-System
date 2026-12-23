import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/features/reports/models/report_models.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/cogs_report_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/income_report_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/profit_loss_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/services/report_service.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Real backend responses for one controlled two-day dataset, captured by the
/// backend's own integration test (CustomerCreditFinancialIntegrationTest
/// #twoDayScenario...). The same files are checked into the POS and the mobile
/// app, and this same test runs in both: the figures on screen must be exactly
/// the figures the backend produced, so the two apps cannot disagree.
///
///   Day 1: cash sale 500,000 + credit sale 1,000,000 (COGS 900,000),
///          other income 100,000, expense 100,000, nothing paid yet.
///   Day 2: the customer pays 500,000.
Map<String, dynamic> _fixture(String name) =>
    jsonDecode(File('test/fixtures/backend/$name.json').readAsStringSync())
        as Map<String, dynamic>;

class _Reports implements ReportService {
  final String suffix;
  _Reports(this.suffix);

  @override
  Future<ProfitLossReport> profitLoss({
    required String from,
    required String to,
    bool includeDailyPurchases = true,
    String? profitMode,
  }) async => ProfitLossReport.fromJson(_fixture('profit-loss-$suffix'));

  @override
  Future<IncomeReport> income({
    required String from,
    required String to,
  }) async => IncomeReport.fromJson(_fixture('income-$suffix'));

  @override
  Future<CogsReport> cogs({required String from, required String to}) async =>
      CogsReport.fromJson(_fixture('cogs-$suffix'));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

Future<void> _pump(WidgetTester tester, Widget screen, String suffix) async {
  tester.view.physicalSize = const Size(400, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [reportServiceProvider.overrideWithValue(_Reports(suffix))],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: screen,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('models read the real backend responses', () {
    test('day 1 profit and loss', () {
      final r = ProfitLossReport.fromJson(_fixture('profit-loss-day1'));
      expect(r.salesRevenue, 1500000);
      expect(r.otherIncome, 100000);
      expect(r.totalIncome, 1600000);
      expect(r.cogs, 900000);
      expect(r.grossProfit, 600000);
      expect(r.operatingExpenses, 100000);
      expect(r.netProfit, 600000);
      expect(r.costComplete, isTrue);
    });

    test('day 2: a repayment adds no revenue, cost or profit', () {
      final r = ProfitLossReport.fromJson(_fixture('profit-loss-day2'));
      expect([
        r.salesRevenue,
        r.otherIncome,
        r.cogs,
        r.grossProfit,
        r.netProfit,
      ], everyElement(0));
      final i = IncomeReport.fromJson(_fixture('income-day2'));
      expect(i.totalIncome, 0);
      expect(i.creditRepayments, 500000, reason: 'it is customer cash');
      expect(i.receivableOutstandingNow, 500000, reason: 'AR down to 500,000');
    });

    test('day 1 income keeps sales, other income, cash and AR apart', () {
      final i = IncomeReport.fromJson(_fixture('income-day1'));
      expect(
        [i.salesRevenue, i.otherIncome, i.totalIncome],
        [1500000, 100000, 1600000],
      );
      expect([i.immediatePayments, i.creditRepayments], [500000, 0]);
      expect(i.receivableOutstandingNow, 1000000);
      expect(i.creditSalesRevenue, 1000000);
    });

    test('day 1 COGS lines carry the frozen cost', () {
      final c = CogsReport.fromJson(_fixture('cogs-day1'));
      expect([c.revenue, c.cogs, c.grossProfit], [1500000, 900000, 600000]);
      expect(c.rows.map((r) => r.unitCost).toSet(), {300000, 600000});
    });
  });

  group('the screens show exactly those figures', () {
    testWidgets('day 1 profit and loss', (tester) async {
      await _pump(tester, const ProfitLossScreen(), 'day1');
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('net-profit'))).data,
        contains('600,000'),
      );
      expect(find.textContaining('1,500,000'), findsWidgets); // sales revenue
      expect(find.textContaining('900,000'), findsWidgets); // COGS
      expect(find.byKey(const ValueKey('cost-incomplete')), findsNothing);
    });

    testWidgets('day 2 profit and loss is flat', (tester) async {
      await _pump(tester, const ProfitLossScreen(), 'day2');
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('net-profit'))).data,
        contains('0'),
      );
      expect(find.textContaining('1,500,000'), findsNothing);
    });

    testWidgets('day 2 income shows the 500,000 as collections, not income', (
      tester,
    ) async {
      await _pump(tester, const IncomeReportScreen(), 'day2');
      final collections = find.byKey(const ValueKey('income-collections'));
      expect(
        find.descendant(
          of: collections,
          matching: find.textContaining('500,000'),
        ),
        findsWidgets,
      );
      expect(find.textContaining('1,600,000'), findsNothing);
    });

    testWidgets('day 1 income shows AR 1,000,000 and total income 1,600,000', (
      tester,
    ) async {
      await _pump(tester, const IncomeReportScreen(), 'day1');
      expect(find.textContaining('1,600,000'), findsWidgets);
      final collections = find.byKey(const ValueKey('income-collections'));
      expect(
        find.descendant(
          of: collections,
          matching: find.textContaining('1,000,000'),
        ),
        findsWidgets,
      );
    });

    testWidgets('day 1 COGS', (tester) async {
      await _pump(tester, const CogsReportScreen(), 'day1');
      expect(find.textContaining('900,000'), findsWidgets);
      expect(find.textContaining('600,000'), findsWidgets);
    });
  });
}
