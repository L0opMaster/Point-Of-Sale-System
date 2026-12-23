import 'fixtures/role_permissions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/pos_theme.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/widgets/pos_filter_chip.dart';
import 'package:frontend_flutter_pos/features/reports/models/report_models.dart';
import 'package:frontend_flutter_pos/features/reports/screens/cogs_report_screen.dart';
import 'package:frontend_flutter_pos/features/reports/screens/income_report_screen.dart';
import 'package:frontend_flutter_pos/features/reports/screens/profit_loss_screen.dart';
import 'package:frontend_flutter_pos/features/reports/screens/purchase_cost_screen.dart';
import 'package:frontend_flutter_pos/features/reports/screens/reports_hub_screen.dart';
import 'package:frontend_flutter_pos/features/reports/services/cost_report_pdfs.dart';
import 'package:frontend_flutter_pos/features/reports/services/report_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ── what the backend sends (the two reports) ─────────────────────────────

Map<String, dynamic> _profitJson({
  num salesRevenue = 1000000,
  num cogs = 400000,
  num gross = 600000,
  num grossPct = 60,
  num net = 550000,
  num netPct = 50,
  bool costComplete = true,
}) =>
    {
      'totals': {
        'salesRevenue': salesRevenue,
        'refundedRevenue': 20000,
        'taxCollected': 30000,
        'otherIncome': 100000,
        'totalIncome': 1100000,
        'cogs': cogs,
        'grossProfit': gross,
        'grossMarginPercent': grossPct,
        'expenses': 50000,
        'payroll': 60000,
        'employeeExpenses': 0,
        'dailyPurchases': 40000,
        'dailyPurchasesIncluded': true,
        'operatingExpenses': 150000,
        'netProfit': net,
        'netMarginPercent': netPct,
        'uncostedLines': costComplete ? 0 : 3,
        'uncostedRevenue': costComplete ? 0 : 75000,
        'costComplete': costComplete,
      },
      'daily': [
        {
          'date': '2026-10-05',
          'salesRevenue': 0,
          'otherIncome': 0,
          'cogs': 0,
          'grossProfit': 0,
          'operatingExpenses': 0,
          'netProfit': 0,
        }, // a quiet day: left out of the list
        {
          'date': '2026-10-06',
          'salesRevenue': salesRevenue,
          'otherIncome': 100000,
          'cogs': cogs,
          'grossProfit': gross,
          'operatingExpenses': 150000,
          'netProfit': net,
        },
      ],
      'expenseByCategory': [
        {
          'key': 'category-1',
          'nameEn': 'Rent',
          'nameKm': 'ថ្លៃជួល',
          'amount': 50000,
          'count': 1,
        },
        {
          'key': 'payroll',
          'nameEn': 'Payroll',
          'nameKm': 'ប្រាក់ខែ',
          'amount': 60000,
          'count': 1,
        },
      ],
    };

Map<String, dynamic> _cogsJson() => {
      'totals': {
        'revenue': 8000,
        'cogs': 4000,
        'grossProfit': 4000,
        'grossMarginPercent': 50,
        'uncostedLines': 1,
        'uncostedRevenue': 5000,
        'costComplete': false,
      },
      'rows': [
        {
          'date': '2026-10-06',
          'saleNumber': 'S-0001',
          'channel': 'WAITER',
          'productNameEn': 'Coffee',
          'productNameKm': 'កាហ្វេ',
          'quantitySold': 2,
          'quantityReturned': 0,
          'unitCost': 2000,
          'revenue': 8000,
          'cogs': 4000,
          'grossProfit': 4000,
        },
        {
          'date': '2026-10-01',
          'saleNumber': 'S-0000',
          'channel': 'POS',
          'productNameEn': 'Old Tea',
          'productNameKm': 'តែចាស់',
          'quantitySold': 1,
          'quantityReturned': 0,
          'unitCost': null,
          'revenue': 5000,
          'cogs': 0,
          'grossProfit': null,
        },
      ],
    };

Map<String, dynamic> _incomeJson() => {
      'totals': {
        'salesRevenue': 1018000,
        'otherIncome': 500,
        'totalIncome': 1018500,
        'taxCollected': 1000,
        'cashReceivedOnSales': 19000,
        'receivableOutstanding': 1000000,
      },
      'collectionTotals': {
        'immediatePayments': 19000,
        'creditRepayments': 400000,
        'refundsPaid': 1000,
        'netCashFromCustomers': 418000,
        'receivableOutstandingNow': 600000,
        'creditSalesRevenue': 1000000,
      },
      'byChannel': [
        {'key': 'WAITER', 'amount': 1000000, 'count': 1},
        {'key': 'QR', 'amount': 10000, 'count': 1},
        {'key': 'POS', 'amount': 8000, 'count': 1},
        {'key': 'OTHER', 'amount': 500, 'count': 1},
      ],
      'rows': [
        {
          'date': '2026-10-06',
          'source': 'SALE',
          'documentNumber': 'S-0002',
          'channel': 'WAITER',
          'counterparty': 'Walk-in',
          'status': 'CREDIT',
          'amount': 1000000,
          'cashReceived': 0,
          'outstanding': 1000000,
        },
        {
          'date': '2026-10-06',
          'source': 'OTHER',
          'documentNumber': 'INC-000001',
          'category': 'Interest',
          'status': 'APPROVED',
          'amount': 500,
        },
      ],
    };

final _billed = _profitJson();

Map<String, dynamic> _costJson(String basis) => {
      'costBasis': basis,
      'suppliers': [
        {
          'supplierName': 'Acme Meats',
          'purchaseOrders': 1,
          'goodsReceipts': 1,
          'supplierBills': 1,
          'orderedValue': 500000,
          'receivedValue': 300000,
          'billedValue': 320000,
          'paidValue': 100000,
          'outstandingValue': 220000,
          'costValue': basis == 'BILLED' ? 320000 : 300000,
        },
        {
          'supplierName': 'Beta Drinks',
          'purchaseOrders': 1,
          'goodsReceipts': 1,
          'supplierBills': 1,
          'orderedValue': 200000,
          'receivedValue': 200000,
          'billedValue': 200000,
          'paidValue': 200000,
          'outstandingValue': 0,
          'costValue': 200000,
        },
      ],
      'daily': [
        {
          'date': '2026-10-05',
          'supplierCost': 320000,
          'dailyPurchaseCount': 2,
          'dailyPurchases': 56500,
          'totalCost': 376500,
        },
      ],
      'totals': {
        'orderedValue': 700000,
        'receivedValue': 500000,
        'billedValue': 520000,
        'paidValue': 300000,
        'outstandingValue': 220000,
        'supplierCost': basis == 'BILLED' ? 520000 : 500000,
        'dailyPurchaseCount': 3,
        'dailyPurchases': 68500,
        'totalPurchaseCost': basis == 'BILLED' ? 588500 : 568500,
      },
    };

/// Answers both reports and remembers every request.
class _FakeReports implements ReportService {
  final List<String> requests = [];
  final List<bool> dailyPurchaseFlags = [];
  final List<String?> profitModes = [];
  Map<String, dynamic>? profitOverride;

  @override
  Future<ProfitLossReport> profitLoss({
    required String from,
    required String to,
    bool includeDailyPurchases = true,
    String? profitMode,
  }) async {
    requests.add('profit $from..$to');
    dailyPurchaseFlags.add(includeDailyPurchases);
    profitModes.add(profitMode);
    final json = Map<String, dynamic>.of(profitOverride ?? _billed);
    if (profitMode != null) {
      json['profitMode'] = profitMode;
    }
    if (json['totals'] is Map) {
      json['totals'] = {
        ...(json['totals'] as Map<String, dynamic>),
        'dailyPurchasesIncluded': includeDailyPurchases,
      };
    }
    return ProfitLossReport.fromJson(json);
  }

  @override
  Future<CogsReport> cogs({required String from, required String to}) async {
    requests.add('cogs $from..$to');
    return CogsReport.fromJson(_cogsJson());
  }

  @override
  Future<IncomeReport> income({
    required String from,
    required String to,
  }) async {
    requests.add('income $from..$to');
    return IncomeReport.fromJson(_incomeJson());
  }

  @override
  Future<PurchaseCostReport> purchaseCost({
    required String from,
    required String to,
    CostBasis costBasis = CostBasis.received,
  }) async {
    requests.add('cost $from..$to ${costBasis.api}');
    return PurchaseCostReport.fromJson(_costJson(costBasis.api));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

Future<AppLocalizations> _pump(
  WidgetTester tester,
  Widget screen,
  _FakeReports fake,
) async {
  tester.view.physicalSize = const Size(360, 900); // a phone
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      // Print and PDF need REPORTS_PROFIT_EXPORT (or the legacy REPORTS_VIEW and COST_VIEW together)
      overrides: [reportServiceProvider.overrideWithValue(fake), currentUserProvider.overrideWithValue(kManagerUser)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: screen,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return AppLocalizations.of(tester.element(find.byType(Scaffold).first));
}

PosFilterChip _chip(WidgetTester t, String key) =>
    t.widget<PosFilterChip>(find.byKey(ValueKey(key)));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('report models', () {
    test('ProfitLossReport reads revenue, COGS, expenses and the days', () {
      final r = ProfitLossReport.fromJson(_billed);
      expect(
        [r.salesRevenue, r.otherIncome, r.totalIncome, r.cogs],
        [1000000.0, 100000.0, 1100000.0, 400000.0],
      );
      expect([r.grossProfit, r.grossMarginPercent], [600000.0, 60.0]);
      expect(
        [r.expenses, r.payroll, r.dailyPurchases, r.operatingExpenses],
        [50000.0, 60000.0, 40000.0, 150000.0],
      );
      expect([r.netProfit, r.netMarginPercent], [550000.0, 50.0]);
      expect([r.refundedRevenue, r.taxCollected], [20000.0, 30000.0]);
      expect(r.costComplete, isTrue);
      expect(r.daily, hasLength(2));
      expect(r.daily.last.cogs, 400000);
      expect(r.daily.first.hasActivity, isFalse);
      expect(r.expenseByCategory.map((c) => c.nameEn), ['Rent', 'Payroll']);
      // Missing fields are zero, not a crash.
      expect(ProfitLossReport.fromJson(const {}).netProfit, 0);
    });

    test('CogsReport keeps an unknown cost unknown (null, not zero)', () {
      final r = CogsReport.fromJson(_cogsJson());
      expect(r.rows.first.unitCost, 2000);
      expect(r.rows.first.costKnown, isTrue);
      expect(r.rows.last.unitCost, isNull);
      expect(r.rows.last.costKnown, isFalse);
      expect(r.rows.last.grossProfit, isNull);
      expect(r.costComplete, isFalse);
      expect([r.uncostedLines, r.uncostedRevenue], [1, 5000.0]);
    });

    test(
      'IncomeReport separates sales from other income and cash from owed',
      () {
        final r = IncomeReport.fromJson(_incomeJson());
        expect(
          [r.salesRevenue, r.otherIncome, r.totalIncome],
          [1018000.0, 500.0, 1018500.0],
        );
        expect(
          [r.cashReceivedOnSales, r.receivableOutstanding],
          [19000.0, 1000000.0],
        );
        expect(r.rows.first.isSale, isTrue);
        expect(r.rows.last.isSale, isFalse);
        expect(r.byChannel.map((c) => c.key), ['WAITER', 'QR', 'POS', 'OTHER']);
      },
    );

    test(
        'SalesByItemRow reads COGS and profit from the backend, never from the item',
        () {
      final r = SalesByItemRow.fromJson({
        'productId': 1,
        'nameEn': 'Coffee',
        'categoryNameEn': 'Drinks',
        'quantitySold': 2,
        'grossSales': 8000,
        'discount': 0,
        'netSales': 8000,
        'revenue': 8000,
        'cogs': 4000,
        'grossProfit': 4000,
        'grossMarginPercent': 50,
        'uncostedLines': 1,
      });
      expect([r.revenue, r.cogs, r.grossProfit, r.grossMarginPercent],
          [8000.0, 4000.0, 4000.0, 50.0]);
      expect(r.categoryNameEn, 'Drinks');
      expect(r.uncostedLines, 1);
      // An older backend without the fields reads as zero, not a crash.
      expect(SalesByItemRow.fromJson({'productId': 1, 'nameEn': 'x'}).cogs, 0);
    });

    test('PurchaseCostReport reads suppliers, days and totals', () {
      final r = PurchaseCostReport.fromJson(_costJson('BILLED'));
      expect(r.suppliers.map((s) => s.name), ['Acme Meats', 'Beta Drinks']);
      expect(r.suppliers.first.cost, 320000);
      expect(r.suppliers.first.outstanding, 220000);
      expect(
        [r.supplierCost, r.dailyPurchases, r.totalCost],
        [520000.0, 68500.0, 588500.0],
      );
      expect(r.dailyCount, 3);
      expect(r.daily.single.totalCost, 376500);
      expect(PurchaseCostReport.fromJson(const {}).totalCost, 0);
    });

    test('the cost basis is sent as the backend expects it', () {
      expect(CostBasis.billed.api, 'BILLED');
      expect(CostBasis.received.api, 'RECEIVED');
    });
  });

  group('Profit & Loss screen (phone width)', () {
    testWidgets('shows revenue, COGS, gross and net profit with margins', (
      tester,
    ) async {
      final fake = _FakeReports();
      final l10n = await _pump(tester, const ProfitLossScreen(), fake);

      expect(find.text(l10n.profitSalesRevenue), findsWidgets);
      expect(find.text(l10n.profitCogs), findsWidgets);
      expect(find.text(l10n.profitGrossProfit), findsOneWidget);
      expect(find.text(l10n.profitNetProfit), findsWidgets);
      expect(find.textContaining('1,000,000'), findsWidgets);
      expect(find.textContaining('400,000'), findsWidgets);
      expect(find.textContaining('600,000'), findsWidgets);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('net-profit'))).data,
        contains('550,000'),
      );
      expect(find.textContaining('60.00%'), findsOneWidget);
      expect(find.textContaining('50.00%'), findsOneWidget);
      // Other income and the total are shown apart from sales.
      expect(
        find.textContaining('${l10n.profitOtherIncome} ៛100,000'),
        findsOneWidget,
      );
    });

    testWidgets(
      'has no Billed / Received switch: purchases are not in profit',
      (tester) async {
        await _pump(tester, const ProfitLossScreen(), _FakeReports());
        expect(find.byKey(const ValueKey('cost-basis-billed')), findsNothing);
        expect(find.byKey(const ValueKey('cost-basis-received')), findsNothing);
      },
    );

    testWidgets('warns when some sales have no recorded cost', (tester) async {
      final fake = _FakeReports()
        ..profitOverride = _profitJson(costComplete: false);
      final l10n = await _pump(tester, const ProfitLossScreen(), fake);

      expect(find.byKey(const ValueKey('cost-incomplete')), findsOneWidget);
      expect(
        find.text(l10n.profitCostIncomplete(3, '៛75,000')),
        findsOneWidget,
      );
    });

    testWidgets('no warning when every sale has its cost', (tester) async {
      await _pump(tester, const ProfitLossScreen(), _FakeReports());
      expect(find.byKey(const ValueKey('cost-incomplete')), findsNothing);
    });

    testWidgets('breaks expenses down by category', (tester) async {
      await _pump(tester, const ProfitLossScreen(), _FakeReports());
      await tester.scrollUntilVisible(
        find.text('Rent'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Rent'), findsOneWidget);
      expect(find.text('Payroll'), findsWidgets);
    });

    testWidgets('lists only the days that had something, newest first', (
      tester,
    ) async {
      await _pump(tester, const ProfitLossScreen(), _FakeReports());
      await tester.scrollUntilVisible(
        find.text('2026-10-06'),
        300,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.text('2026-10-06'), findsOneWidget);
      expect(find.text('2026-10-05'), findsNothing); // a quiet day
    });

    testWidgets(
      'Show all asks for everything, and again goes back to this month',
      (tester) async {
        final fake = _FakeReports();
        await _pump(tester, const ProfitLossScreen(), fake);
        final month = fake.requests.last.split(' ')[1].split('..')[0];
        expect(month.endsWith('-01'), isTrue); // starts on This month

        await tester.tap(find.byKey(const ValueKey('cost-show-all')));
        await tester.pumpAndSettle();
        final all = fake.requests.last.split(' ')[1].split('..');
        expect(all[0], '2000-01-01');
        expect(
          DateTime.parse(all[1]).isAfter(DateTime.now()),
          isTrue,
        ); // up to tomorrow
        expect(_chip(tester, 'cost-show-all').selected, isTrue);

        await tester.tap(find.byKey(const ValueKey('cost-show-all')));
        await tester.pumpAndSettle();
        expect(fake.requests.last.split(' ')[1].split('..')[0], month);
        expect(_chip(tester, 'cost-show-all').selected, isFalse);
      },
    );

    testWidgets(
        'Daily Purchases starts ON, says Included, and sends true to the server',
        (tester) async {
      final fake = _FakeReports();
      final l10n = await _pump(tester, const ProfitLossScreen(), fake);

      expect(fake.dailyPurchaseFlags, [true]);
      expect(find.text(l10n.profitIncludeDailyPurchases + ':'), findsOneWidget);
      expect(_chip(tester, 'daily-purchases-on').selected, isTrue);
      expect(_chip(tester, 'daily-purchases-off').selected, isFalse);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('daily-purchases-status')))
            .data,
        l10n.profitDailyPurchasesIncluded,
      );
    });

    testWidgets(
        'turning Daily Purchases OFF asks again with false and says Excluded',
        (tester) async {
      final fake = _FakeReports();
      final l10n = await _pump(tester, const ProfitLossScreen(), fake);

      await tester.tap(find.byKey(const ValueKey('daily-purchases-off')));
      await tester.pumpAndSettle();

      expect(fake.dailyPurchaseFlags, [true, false]);
      expect(_chip(tester, 'daily-purchases-off').selected, isTrue);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('daily-purchases-status')))
            .data,
        l10n.profitDailyPurchasesExcluded,
      );
      // the double-counting risk is explained next to the switch
      expect(find.text(l10n.profitDailyPurchasesHint), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('daily-purchases-on')));
      await tester.pumpAndSettle();
      expect(fake.dailyPurchaseFlags, [true, false, true]);
    });

    testWidgets('only Profit & Loss has the Daily Purchases switch', (
      tester,
    ) async {
      await _pump(tester, const CogsReportScreen(), _FakeReports());
      expect(find.byKey(const ValueKey('daily-purchases-on')), findsNothing);
    });

    testWidgets('a loss is shown in red, a profit in green', (tester) async {
      final fake = _FakeReports()
        ..profitOverride = _profitJson(
          cogs: 1128500,
          gross: -128500,
          grossPct: -12.85,
          net: -178500,
          netPct: -17.85,
        );
      await _pump(tester, const ProfitLossScreen(), fake);

      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('net-profit')))
            .style!
            .color,
        PosTheme.errorRed,
      );
      expect(find.textContaining('-12.85%'), findsOneWidget);
    });

    testWidgets('Print and Save PDF are on once it has loaded', (tester) async {
      await _pump(tester, const ProfitLossScreen(), _FakeReports());
      IconButton btn(String k) =>
          tester.widget<IconButton>(find.byKey(ValueKey(k)));
      expect(btn('export-print').onPressed, isNotNull);
      expect(btn('export-pdf').onPressed, isNotNull);
    });

    testWidgets(
      'switching Profit Mode to Purchases passes profitMode=PURCHASES and shows Inventory Context',
      (tester) async {
        final fake = _FakeReports()
          ..profitOverride = {
            ..._profitJson(cogs: 0, gross: 1000000, net: 850000),
            'profitMode': 'COGS',
            'totals': {
              ...(_profitJson()['totals'] as Map<String, dynamic>),
              'supplierPurchases': 250000,
            },
            'inventoryContext': {
              'orderedValue': 400000,
              'receivedValue': 250000,
              'billedValue': 260000,
              'paidValue': 100000,
              'outstandingValue': 160000,
              'stockValuation': 900000,
            },
          };
        final l10n = await _pump(tester, const ProfitLossScreen(), fake);

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('profit-inventory-context')),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(const ValueKey('profit-inventory-context')),
            findsOneWidget);
        expect(find.textContaining('900,000'), findsWidgets);

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('profit-mode-purchases')),
          -300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const ValueKey('profit-mode-purchases')));
        await tester.pumpAndSettle();

        expect(fake.profitModes.last, 'PURCHASES');
        expect(find.text(l10n.profitModePurchasesHint), findsOneWidget);
      },
    );
  });

  group('report states', () {
    testWidgets('an API error shows the message and a Retry that asks again', (
      tester,
    ) async {
      final fake = _FailingOnce();
      final l10n = await _pump(tester, const ProfitLossScreen(), fake);

      expect(find.textContaining('server down'), findsOneWidget);
      expect(find.text(l10n.commonRetry), findsWidgets);

      await tester.tap(find.widgetWithText(ElevatedButton, l10n.commonRetry));
      await tester.pumpAndSettle();

      expect(fake.attempts, 2);
      expect(find.byKey(const ValueKey('net-profit')), findsOneWidget);
    });

    testWidgets(
        'an empty period says nothing was recorded, with zeros not blanks', (
      tester,
    ) async {
      final fake = _FakeReports()..profitOverride = const <String, dynamic>{};
      final l10n = await _pump(tester, const ProfitLossScreen(), fake);

      await tester.scrollUntilVisible(
        find.text(l10n.profitNoData),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(l10n.profitNoData), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('net-profit'))).data,
        contains('0'),
      );
    });

    testWidgets('very large amounts keep their thousands separators and fit', (
      tester,
    ) async {
      final fake = _FakeReports()
        ..profitOverride = _profitJson(
          salesRevenue: 1234567890123,
          cogs: 1000000000000,
          gross: 234567890123,
          net: 234567890123,
        );
      await _pump(tester, const ProfitLossScreen(), fake);

      expect(find.textContaining('1,234,567,890,123'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a negative net profit shows a minus sign and the loss colour',
        (
      tester,
    ) async {
      final fake = _FakeReports()
        ..profitOverride = _profitJson(net: -178500, netPct: -17.85);
      await _pump(tester, const ProfitLossScreen(), fake);

      final net = tester.widget<Text>(find.byKey(const ValueKey('net-profit')));
      expect(net.data, contains('-'));
      expect(net.data, contains('178,500'));
      expect(net.style!.color, PosTheme.errorRed);
    });

    testWidgets('the Khmer screen renders the Khmer labels without errors', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [reportServiceProvider.overrideWithValue(_FakeReports()), currentUserProvider.overrideWithValue(kManagerUser)],
          child: MaterialApp(
            locale: const Locale('km'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const ProfitLossScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final km = lookupAppLocalizations(const Locale('km'));

      expect(find.text(km.profitSalesRevenue), findsWidgets);
      expect(find.text(km.profitNetProfit), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('COGS screen (phone width)', () {
    testWidgets('shows each line with its historical cost', (tester) async {
      final fake = _FakeReports();
      final l10n = await _pump(tester, const CogsReportScreen(), fake);

      expect(fake.requests.single, startsWith('cogs '));
      expect(find.text('Coffee'), findsOneWidget);
      expect(find.textContaining('S-0001'), findsOneWidget);
      expect(find.textContaining(l10n.incomeChannelWaiter), findsOneWidget);
      expect(find.textContaining('2,000'), findsWidgets); // unit cost
      expect(find.textContaining('4,000'), findsWidgets); // COGS and profit
    });

    testWidgets(
      'a line with no recorded cost says so instead of inventing one',
      (tester) async {
        final l10n = await _pump(
          tester,
          const CogsReportScreen(),
          _FakeReports(),
        );
        await tester.scrollUntilVisible(
          find.text('Old Tea'),
          200,
          scrollable: find.byType(Scrollable).first,
        );

        expect(find.text(l10n.cogsCostUnknown), findsOneWidget);
        expect(find.byKey(const ValueKey('cost-incomplete')), findsOneWidget);
      },
    );

    testWidgets('can be printed or saved as PDF, and has no cost-basis switch',
        (
      tester,
    ) async {
      await _pump(tester, const CogsReportScreen(), _FakeReports());
      IconButton btn(String k) =>
          tester.widget<IconButton>(find.byKey(ValueKey(k)));
      expect(btn('export-print').onPressed, isNotNull);
      expect(btn('export-pdf').onPressed, isNotNull);
      expect(find.byKey(const ValueKey('cost-basis-billed')), findsNothing);
    });
  });

  group('Income screen (phone width)', () {
    testWidgets('keeps sales revenue, other income and total apart', (
      tester,
    ) async {
      final l10n = await _pump(
        tester,
        const IncomeReportScreen(),
        _FakeReports(),
      );

      expect(find.text(l10n.profitSalesRevenue), findsWidgets);
      expect(find.text(l10n.profitOtherIncome), findsWidgets);
      expect(find.text(l10n.profitTotalIncome), findsOneWidget);
      expect(find.textContaining('1,018,500'), findsWidgets);
    });

    testWidgets('shows cash received apart from what customers still owe', (
      tester,
    ) async {
      final l10n = await _pump(
        tester,
        const IncomeReportScreen(),
        _FakeReports(),
      );

      expect(find.text(l10n.incomeCashReceived), findsOneWidget);
      expect(find.textContaining('19,000'), findsWidgets);
      expect(find.text(l10n.incomeOwed), findsWidgets);
      expect(find.textContaining('1,000,000'), findsWidgets);
    });

    testWidgets('shows customer cash by payment date apart from income', (
      tester,
    ) async {
      final l10n = await _pump(
        tester,
        const IncomeReportScreen(),
        _FakeReports(),
      );
      await tester.scrollUntilVisible(
        find.text(l10n.incomeCollectionsTitle),
        200,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.text(l10n.incomeCreditRepayments), findsOneWidget);
      expect(find.textContaining('400,000'), findsWidgets);
      expect(find.textContaining('418,000'), findsWidgets);
      expect(find.text(l10n.incomeReceivableNow), findsOneWidget);
      // The repayments are not part of the income cards above.
      expect(find.textContaining('1,418,500'), findsNothing);
    });

    testWidgets('lists the sales channels', (tester) async {
      final l10n = await _pump(
        tester,
        const IncomeReportScreen(),
        _FakeReports(),
      );
      await tester.scrollUntilVisible(
        find.text(l10n.incomeByChannel),
        200,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.text(l10n.incomeChannelPOS), findsWidgets);
      expect(find.text(l10n.incomeChannelQR), findsWidgets);
      expect(find.text(l10n.incomeChannelWaiter), findsWidgets);
    });
  });

  group('Purchase Cost screen (phone width)', () {
    testWidgets(
      'shows the total, supplier cost, daily purchases and what is owed',
      (tester) async {
        final l10n = await _pump(
          tester,
          const PurchaseCostScreen(),
          _FakeReports(),
        );

        expect(
          find.text(l10n.purchaseCostTotal),
          findsWidgets,
        ); // the card, and each day
        expect(
          find.textContaining('568,500'),
          findsWidgets,
        ); // 500,000 + 68,500 (RECEIVED default)
        expect(find.textContaining('500,000'), findsWidgets); // supplier cost
        expect(find.textContaining('68,500'), findsWidgets); // daily purchases
        expect(find.textContaining('220,000'), findsWidgets); // still owed
      },
    );

    testWidgets(
      'lists each supplier with ordered, received, billed, paid and outstanding',
      (tester) async {
        final l10n = await _pump(
          tester,
          const PurchaseCostScreen(),
          _FakeReports(),
        );
        await tester.scrollUntilVisible(
          find.text('Acme Meats'),
          200,
          scrollable: find.byType(Scrollable).first,
        );

        expect(find.text('Acme Meats'), findsOneWidget);
        expect(find.text('Beta Drinks'), findsOneWidget);
        expect(find.text(l10n.purchaseCostCounted), findsWidgets);
        expect(find.textContaining('500,000'), findsWidgets); // Acme ordered
        expect(
          find.textContaining('300,000'),
          findsWidgets,
        ); // Acme received = counted
      },
    );

    testWidgets('Billed counts supplier invoices instead, and asks again', (
      tester,
    ) async {
      final fake = _FakeReports();
      await _pump(tester, const PurchaseCostScreen(), fake);
      expect(fake.requests.single, endsWith('RECEIVED'));

      await tester.tap(find.byKey(const ValueKey('cost-basis-billed')));
      await tester.pumpAndSettle();

      expect(fake.requests.last, endsWith('BILLED'));
      expect(find.textContaining('588,500'), findsWidgets); // 520,000 + 68,500
      expect(find.textContaining('568,500'), findsNothing);
    });

    testWidgets('shows a message when nothing was bought', (tester) async {
      final l10n = await _pump(
        tester,
        const PurchaseCostScreen(),
        _EmptyCost(),
      );

      expect(find.text(l10n.profitNoData), findsOneWidget);
    });
  });

  group('A4 PDFs', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    const company = {
      'businessName': 'Test Shop',
      'address': 'Phnom Penh',
      'phone': '012',
    };

    testWidgets('Income is a real PDF', (tester) async {
      final bytes = await tester.runAsync(
        () => buildIncomePdf(
          l10n: l10n,
          currency: 'KHR',
          report: IncomeReport.fromJson(_incomeJson()),
          periodLabel: '2026-10-01 — 2026-10-06',
          company: company,
          generatedAt: DateTime(2026, 10, 6),
        ),
      );
      expect(String.fromCharCodes(bytes!.sublist(0, 5)), '%PDF-');
    });

    testWidgets('COGS is a real PDF, with the unknown-cost warning',
        (tester) async {
      final bytes = await tester.runAsync(
        () => buildCogsPdf(
          l10n: l10n,
          currency: 'KHR',
          report: CogsReport.fromJson(_cogsJson()),
          periodLabel: '2026-10-01 — 2026-10-06',
          company: company,
          generatedAt: DateTime(2026, 10, 6),
        ),
      );
      expect(String.fromCharCodes(bytes!.sublist(0, 5)), '%PDF-');
    });

    testWidgets('Profit & Loss is a real PDF', (tester) async {
      final bytes = await tester.runAsync(
        () => buildProfitLossPdf(
          l10n: l10n,
          currency: 'KHR',
          report: ProfitLossReport.fromJson(_billed),
          periodLabel: '2026-10-01 — 2026-10-06',
          company: company,
          generatedAt: DateTime(2026, 10, 6),
        ),
      );
      expect(String.fromCharCodes(bytes!.sublist(0, 5)), '%PDF-');
    });

    testWidgets(
      'Purchase Cost is a real PDF, and more suppliers make it bigger',
      (tester) async {
        Future<int> size(PurchaseCostReport r) async => (await tester.runAsync(
              () => buildPurchaseCostPdf(
                l10n: l10n,
                currency: 'KHR',
                report: r,
                periodLabel: 'x',
                basisLabel: l10n.costBasisReceived,
                company: company,
                generatedAt: DateTime(2026, 10, 6),
              ),
            ))!
                .length;

        final full = PurchaseCostReport.fromJson(_costJson('BILLED'));
        final bytes = await tester.runAsync(
          () => buildPurchaseCostPdf(
            l10n: l10n,
            currency: 'KHR',
            report: full,
            periodLabel: 'x',
            basisLabel: 'Billed',
            company: company,
            generatedAt: DateTime(2026, 10, 6),
          ),
        );
        expect(String.fromCharCodes(bytes!.sublist(0, 5)), '%PDF-');
        expect(
          await size(full),
          greaterThan(await size(const PurchaseCostReport())),
        );
      },
    );
  });

  Future<AppLocalizations> pumpHub(WidgetTester tester, User user) async {
    tester.view.physicalSize = const Size(360, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [currentUserProvider.overrideWithValue(user)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ReportsHubScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return AppLocalizations.of(tester.element(find.byType(ReportsHubScreen)));
  }

  testWidgets('the Reports menu lists the financial reports for a manager', (
    tester,
  ) async {
    final l10n = await pumpHub(
      tester,
      const User(
        id: 1,
        email: 'manager@kaknnea.local',
        fullName: 'Manager',
        roles: ['MANAGER'],
        permissions: kManagerPermissions,
      ),
    );
    Finder title(String text) => find.text(text, skipOffstage: false);
    expect(title(l10n.reportsHubProfitCostSection), findsOneWidget);
    expect(title(l10n.reportsProfitLossTitle), findsOneWidget);
    expect(title(l10n.reportsPurchaseCostTitle), findsOneWidget);
    expect(title(l10n.reportsIncomeTitle), findsOneWidget);
    expect(title(l10n.reportsCogsTitle), findsOneWidget);
    expect(title(l10n.financeExpensesTitle), findsOneWidget);
    expect(title(l10n.financeOtherIncomeTitle), findsOneWidget);
  });

  testWidgets('the Reports menu lists the financial reports for an accountant', (
    tester,
  ) async {
    final l10n = await pumpHub(
      tester,
      const User(
        id: 3,
        email: 'accountant@kaknnea.local',
        fullName: 'Accountant',
        roles: ['ACCOUNTANT'],
        permissions: kAccountantPermissions,
      ),
    );
    Finder title(String text) => find.text(text, skipOffstage: false);
    expect(title(l10n.reportsProfitLossTitle), findsOneWidget);
    expect(title(l10n.reportsIncomeTitle), findsOneWidget);
    expect(title(l10n.reportsCogsTitle), findsOneWidget);
    expect(title(l10n.reportsPurchaseCostTitle), findsOneWidget);
    expect(title(l10n.financeExpensesTitle), findsOneWidget);
    expect(title(l10n.financeOtherIncomeTitle), findsOneWidget);
  });

  testWidgets('a cashier is not shown profit, COGS, expenses or other income', (
    tester,
  ) async {
    final l10n = await pumpHub(
      tester,
      const User(
        id: 2,
        email: 'cashier@kaknnea.local',
        fullName: 'Cashier',
        roles: ['CASHIER'],
        permissions: kCashierPermissions,
      ),
    );
    Finder title(String text) => find.text(text, skipOffstage: false);
    expect(title(l10n.reportsHubProfitCostSection), findsNothing);
    expect(title(l10n.reportsProfitLossTitle), findsNothing);
    expect(title(l10n.reportsCogsTitle), findsNothing);
    expect(title(l10n.financeExpensesTitle), findsNothing);
    expect(title(l10n.financeOtherIncomeTitle), findsNothing);
  });
}

/// Fails the first request, then answers.
class _FailingOnce extends _FakeReports {
  int attempts = 0;

  @override
  Future<ProfitLossReport> profitLoss({
    required String from,
    required String to,
    bool includeDailyPurchases = true,
    String? profitMode,
  }) async {
    attempts++;
    if (attempts == 1) throw Exception('server down');
    return super.profitLoss(
      from: from,
      to: to,
      includeDailyPurchases: includeDailyPurchases,
      profitMode: profitMode,
    );
  }
}

/// A period with no purchasing at all.
class _EmptyCost extends _FakeReports {
  @override
  Future<PurchaseCostReport> purchaseCost({
    required String from,
    required String to,
    CostBasis costBasis = CostBasis.received,
  }) async =>
      const PurchaseCostReport();
}
