import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/widgets/pos_filter_chip.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/models/daily_purchase_models.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/models/purchase_totals.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/services/daily_purchase_service.dart';
import 'package:frontend_flutter_mobile_app/features/inventory/screens/inventory_summary_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/models/report_models.dart';
import 'package:frontend_flutter_mobile_app/features/reports/services/report_service.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

StockMovementRow _move(String type, double qty) =>
    StockMovementRow(productId: 1, movementType: type, quantity: qty);

/// Answers the two reports the screen asks for, and remembers every range.
class _FakeReports implements ReportService {
  final List<String> ranges = [];

  @override
  Future<PurchaseSummaryReport> purchaseSummary({
    required String from,
    required String to,
  }) async {
    ranges.add('$from..$to');
    return PurchaseSummaryReport.fromJson({
      'totals': {
        'purchaseOrders': 3,
        'goodsReceipts': 2,
        'orderedValue': 42000,
        'receivedValue': 30000,
      },
      'rows': [
        {
          'date': from,
          'purchaseOrders': 3,
          'goodsReceipts': 2,
          'orderedValue': 42000,
          'receivedValue': 30000,
        },
      ],
    });
  }

  @override
  Future<List<StockMovementRow>> stockMovements({
    required String from,
    required String to,
  }) async => [
    _move('GRN', 30),
    _move('ADJUSTMENT', 24),
    _move('SALE', -3),
    _move('ADJUSTMENT', -7),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('StockMovementTotals', () {
    test('adds up what came in, what went out and the net', () {
      final t = StockMovementTotals.of([
        _move('GRN', 30),
        _move('ADJUSTMENT', 24),
        _move('SALE', -3),
        _move('ADJUSTMENT', -7),
      ]);
      expect(t.stockIn, 54);
      expect(t.stockOut, 10);
      expect(t.net, 44);
      expect(t.count, 4);
    });

    test('groups by movement type, biggest change first', () {
      final t = StockMovementTotals.of([
        _move('GRN', 30),
        _move('ADJUSTMENT', 24),
        _move('SALE', -3),
        _move('ADJUSTMENT', -7),
      ]);
      expect(t.byType.map((e) => '${e.key}:${e.value}'), [
        'GRN:30.0',
        'ADJUSTMENT:17.0',
        'SALE:-3.0',
      ]);
    });

    test('no movements is all zero', () {
      final t = StockMovementTotals.of(const []);
      expect([t.stockIn, t.stockOut, t.net, t.count], [0, 0, 0, 0]);
      expect(t.byType, isEmpty);
    });
  });

  test('PurchaseSummaryReport reads the totals and the daily rows', () {
    final r = PurchaseSummaryReport.fromJson({
      'totals': {
        'purchaseOrders': 3,
        'goodsReceipts': 2,
        'orderedValue': 42000.5,
        'receivedValue': 30000,
      },
      'rows': [
        {'date': '2026-10-06', 'purchaseOrders': 3, 'orderedValue': 42000},
      ],
    });
    expect(r.purchaseOrders, 3);
    expect(r.goodsReceipts, 2);
    expect(r.orderedValue, 42000.5);
    expect(r.receivedValue, 30000);
    expect(r.rows.single.date, '2026-10-06');
    // Missing fields default to zero rather than throwing.
    expect(r.rows.single.goodsReceipts, 0);
    expect(PurchaseSummaryReport.fromJson(const {}).purchaseOrders, 0);
  });

  testWidgets('shows the totals for the period and reloads when it changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final fake = _FakeReports();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [reportServiceProvider.overrideWithValue(fake)],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: InventorySummaryScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(InventorySummaryScreen)),
    );

    // Starts on Today: one request, for a single day.
    expect(fake.ranges, hasLength(1));
    final today = fake.ranges.single.split('..');
    expect(today[0], today[1]);

    // The cards: 3 orders, 2 receipts, 54 in, 10 out, net +44.
    expect(find.text(l10n.inventorySummaryPurchaseOrders), findsOneWidget);
    expect(find.text('3'), findsWidgets);
    expect(find.text('2'), findsWidgets);
    expect(find.text('54'), findsOneWidget);
    expect(find.text('10'), findsOneWidget);
    expect(find.textContaining('+44'), findsOneWidget);
    // By movement type: GRN and ADJUSTMENT listed.
    expect(find.text('GRN'), findsOneWidget);
    expect(find.text('+30'), findsOneWidget);
    expect(find.text('ADJUSTMENT'), findsOneWidget);

    // Switch to This month: it asks again, for the whole month.
    await tester.tap(find.byIcon(Icons.calendar_today_outlined).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.reportFilterThisMonth).last);
    await tester.pumpAndSettle();

    expect(fake.ranges, hasLength(2));
    final month = fake.ranges.last.split('..');
    expect(month[0].endsWith('-01'), isTrue);
    expect(
      DateTime.parse(month[1]).isAfter(DateTime.parse(month[0])) ||
          month[1] == month[0],
      isTrue,
    );
    expect(month[0] == month[1], isFalse);
  });

  testWidgets(
    'Show all asks for everything since the beginning, and again goes back to today',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final fake = _FakeReports();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [reportServiceProvider.overrideWithValue(fake)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const InventorySummaryScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final today = fake.ranges.last.split('..')[0];
      expect(fake.ranges.last.split('..')[1], today); // starts on Today

      final chip = find.byKey(const ValueKey('summary-show-all'));
      expect(tester.widget<PosFilterChip>(chip).selected, isFalse);

      await tester.tap(chip);
      await tester.pumpAndSettle();
      final all = fake.ranges.last.split('..');
      expect(all[0], '2000-01-01');
      expect(
        DateTime.parse(all[1]).isAfter(DateTime.now()),
        isTrue,
      ); // up to tomorrow
      expect(tester.widget<PosFilterChip>(chip).selected, isTrue);
      // Totals are still shown for the wider range.
      expect(find.text('54'), findsOneWidget);

      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(fake.ranges.last.split('..')[0], today);
      expect(tester.widget<PosFilterChip>(chip).selected, isFalse);
    },
  );

  // ── Supplier vs Supplier + Daily purchases ───────────────────────────

  group('combining supplier and daily purchases', () {
    DailyPurchase daily(String date, double total) => DailyPurchase(
      purchaseDate: date,
      itemName: 'x',
      quantity: 1,
      unitPrice: total,
      totalPrice: total,
    );

    test('one entry per date, newest first, with both kinds of purchase', () {
      final days = combinePurchaseDays(
        const [
          PurchaseSummaryRow(
            date: '2026-10-05',
            purchaseOrders: 2,
            goodsReceipts: 1,
            orderedValue: 100,
            receivedValue: 60,
          ),
          PurchaseSummaryRow(
            date: '2026-10-03',
            purchaseOrders: 1,
            orderedValue: 40,
          ),
        ],
        [
          daily('2026-10-05', 10),
          daily('2026-10-05', 5),
          daily('2026-10-04', 7), // a day with no supplier activity at all
        ],
      );

      expect(days.map((d) => d.date), [
        '2026-10-05',
        '2026-10-04',
        '2026-10-03',
      ]);
      final fifth = days[0];
      expect(
        [
          fifth.purchaseOrders,
          fifth.goodsReceipts,
          fifth.dailyCount,
          fifth.dailyAmount,
        ],
        [2, 1, 2, 15.0],
      );
      // The day only the market purchase happened on.
      expect(
        [days[1].purchaseOrders, days[1].dailyCount, days[1].dailyAmount],
        [0, 1, 7.0],
      );
      // A supplier-only day has no daily purchases.
      expect([days[2].orderedValue, days[2].dailyCount], [40.0, 0]);
    });

    test('no daily purchases leaves just the supplier days', () {
      final days = combinePurchaseDays(const [
        PurchaseSummaryRow(date: '2026-10-05', purchaseOrders: 1),
      ], const []);
      expect(days.single.dailyCount, 0);
    });

    test(
      'total purchases = goods received from suppliers + all daily purchases',
      () {
        expect(
          totalPurchases(
            supplierReceivedValue: 30000,
            daily: [
              daily('2026-10-05', 45000),
              daily('2026-10-05', 11500),
              daily('2026-10-04', 12000),
            ],
          ),
          98500,
        );
        expect(
          totalPurchases(supplierReceivedValue: 30000, daily: const []),
          30000,
        );
      },
    );
  });

  testWidgets(
    'Supplier / Supplier + Daily buttons: daily purchases only join the second one',
    (tester) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final reports = _FakeReports();
      final dailyService = _FakeDailyPurchases();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            reportServiceProvider.overrideWithValue(reports),
            dailyPurchaseServiceProvider.overrideWithValue(dailyService),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const InventorySummaryScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(InventorySummaryScreen)),
      );

      // Starts on "Supplier": no daily purchases fetched or shown.
      expect(dailyService.ranges, isEmpty);
      expect(find.text(l10n.inventorySummaryDailyPurchases), findsNothing);
      expect(find.text(l10n.inventorySummaryTotalPurchases), findsNothing);
      PosFilterChip chip(String key) =>
          tester.widget<PosFilterChip>(find.byKey(ValueKey(key)));
      expect(chip('summary-mode-supplier').selected, isTrue);
      expect(chip('summary-mode-combined').selected, isFalse);

      // "Supplier + Daily purchases": fetches them for the same period and adds two cards.
      await tester.tap(find.byKey(const ValueKey('summary-mode-combined')));
      await tester.pumpAndSettle();
      expect(dailyService.ranges, hasLength(1));
      expect(dailyService.ranges.single, reports.ranges.last); // same period
      expect(chip('summary-mode-combined').selected, isTrue);
      expect(chip('summary-mode-supplier').selected, isFalse);
      expect(find.text(l10n.inventorySummaryDailyPurchases), findsOneWidget);
      expect(find.text(l10n.inventorySummaryTotalPurchases), findsOneWidget);
      // 3 daily purchases; supplier received 30,000 + daily 68,500 = 98,500.
      expect(find.textContaining('98,500'), findsWidgets);
      expect(find.textContaining('68,500'), findsWidgets);

      // Back to "Supplier": the daily cards go away.
      await tester.tap(find.byKey(const ValueKey('summary-mode-supplier')));
      await tester.pumpAndSettle();
      expect(find.text(l10n.inventorySummaryDailyPurchases), findsNothing);
      expect(find.textContaining('98,500'), findsNothing);

      // Show all works together with the combined view.
      await tester.tap(find.byKey(const ValueKey('summary-mode-combined')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('summary-show-all')));
      await tester.pumpAndSettle();
      expect(dailyService.ranges.last.startsWith('2000-01-01'), isTrue);
      expect(find.text(l10n.inventorySummaryDailyPurchases), findsOneWidget);
    },
  );
  testWidgets('Print and Save PDF are on once the summary has loaded', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [reportServiceProvider.overrideWithValue(_FakeReports())],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const InventorySummaryScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    IconButton btn(String key) =>
        tester.widget<IconButton>(find.byKey(ValueKey(key)));
    expect(btn('export-print').onPressed, isNotNull);
    expect(btn('export-pdf').onPressed, isNotNull);
  });
}

/// Three day-to-day purchases (45,000 + 11,500 today, 12,000 yesterday).
class _FakeDailyPurchases implements DailyPurchaseService {
  final List<String> ranges = [];

  @override
  Future<List<DailyPurchase>> list({
    required String from,
    required String to,
  }) async {
    ranges.add('$from..$to');
    return [
      DailyPurchase(
        purchaseDate: from,
        itemName: 'Pork',
        quantity: 2.5,
        unit: 'kg',
        unitPrice: 18000,
        totalPrice: 45000,
      ),
      DailyPurchase(
        purchaseDate: from,
        itemName: 'Rice bag',
        quantity: 3,
        unit: 'bag',
        unitPrice: 4000,
        totalPrice: 11500,
      ),
      DailyPurchase(
        purchaseDate: from,
        itemName: 'Eggs',
        quantity: 30,
        unit: 'pcs',
        unitPrice: 400,
        totalPrice: 12000,
      ),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}
