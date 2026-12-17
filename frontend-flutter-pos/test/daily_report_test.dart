import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/config/currency_utils.dart';
import 'package:frontend_flutter_pos/core/models/daily_report_model.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/reports/providers/daily_report_provider.dart';
import 'package:frontend_flutter_pos/features/reports/screens/daily_report_screen.dart';

import 'daily_report_fixture.dart';
import 'test_l10n_helper.dart';

/// Phase 2G-5: the POS Daily Report screen. A read-only display of the server's business-day report: the tests assert
/// that figures are shown as sent, that nothing is derived in the app, and that the credit-return cash is never counted twice.

class _FakeDaily implements DailyReportService {
  Future<DailyReport> Function(DailyReportFilters f) handler = (f) async => DailyReport.fromJson(dailyJson());
  final calls = <DailyReportFilters>[];

  @override
  Future<DailyReport> fetch(DailyReportFilters filters) {
    calls.add(filters);
    return handler(filters);
  }
}

Future<ProviderContainer> _pumpScreen(WidgetTester tester, _FakeDaily fake, {User? user}) async {
  tester.view.physicalSize = const Size(1366, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(overrides: [
    dailyReportServiceProvider.overrideWithValue(fake),
    // the screen opens on TODAY's business day; pin the day so the test does not depend on the date it runs on
    dailyReportProvider.overrideWith((ref) => DailyReportNotifier(fake, '2026-10-07')),
    currencyCodeProvider.overrideWith((ref) async => 'KHR'),
    if (user != null && user.roles.contains('OWNER')) storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
    if (user != null) currentUserProvider.overrideWithValue(user),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: const MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: DailyReportScreen(),
    ),
  ));
  await tester.pumpAndSettle();
  return container;
}

String _m(double v) => formatAmount(v, 'KHR');
Finder _k(String key) => find.byKey(ValueKey(key));

void main() {
  group('model', () {
    test('parses every section the backend sends', () {
      final r = DailyReport.fromJson(dailyJson(
        filters: {'date': '2026-10-07', 'paymentMethod': 'KHQR'},
        semantics: {'sales': 'NOT_ATTRIBUTABLE', 'creditReturns': 'NOT_ATTRIBUTABLE', 'payments': 'FILTERED'},
        unassigned: {'scope': 'OUTSIDE_SELECTED_SCOPE', 'includedInTotals': false, 'totals': dailyTotalsJson(), 'shifts': []},
      ));
      expect(r.totals.sales!.totalSales, 1000);
      expect(r.totals.sales!.salesBeforeTax, 910);
      expect(r.totals.sales!.tax, 90);
      expect(r.totals.payments!.byMethod.map((m) => m.method), ['CASH', 'KHQR']);
      expect(r.totals.refunds!.cash, -10); // the server's sign is kept
      expect(r.totals.repayments!.total, 65);
      expect(r.totals.cashMovement!.netMovement, 550);
      final cr = r.totals.creditReturns!;
      expect(cr.cashRefunded, 10);
      expect(cr.includedInRefunds, isTrue);
      expect(cr.additionalCashOutflow, isFalse);
      expect(cr.bySource.single.source, 'LIVE');
      expect(cr.bySource.single.datePrecision, 'EXACT');
      final shift = r.stores.single.registers.single.shifts.single;
      expect(shift.dateSlice, isTrue);
      expect(shift.spansDates, isTrue);
      expect(shift.appearsBecause, ['ACTIVITY', 'CLOSED']);
      expect(shift.reconciliation!.source, 'Z_FINAL');
      expect(shift.reconciliation!.expectedCash, 650);
      expect(shift.reconciliation!.zReportNumber, 'Z-2026-000007');
      expect(r.filters!.paymentMethod, 'KHQR');
      expect(r.filterSemantics!['sales'], 'NOT_ATTRIBUTABLE');
      expect(r.unassigned!.scope, 'OUTSIDE_SELECTED_SCOPE');
      expect(r.unassigned!.includedInTotals, isFalse);
    });

    test('late completion fields are read as sent', () {
      final r = DailyReport.fromJson(dailyJson(totals: dailyTotalsJson(lateCount: 3)));
      expect(r.totals.sales!.lateCompletionCount, 3);
      expect(r.totals.sales!.lateCompletionTotal, 120);
      expect(r.totals.sales!.completedAfterShiftClose, isTrue);
    });

    test('optional sections may be missing: they stay null, never zero', () {
      final r = DailyReport.fromJson({
        'financials': {'date': '2026-10-07', 'totals': <String, dynamic>{}}
      });
      expect(r.totals.sales, isNull);
      expect(r.totals.payments, isNull);
      expect(r.totals.creditReturns, isNull);
      expect(r.stores, isEmpty);
      expect(r.unassigned, isNull);
      expect(r.filterSemantics, isNull);
    });

    test('a credit return from an older server without accounting flags parses with null flags', () {
      final r = DailyReport.fromJson({
        'financials': {
          'date': 'd',
          'totals': {
            'creditReturns': {'count': 1, 'returnedAmount': 5, 'returnedTax': 0, 'cashRefunded': 0}
          }
        }
      });
      expect(r.totals.creditReturns!.includedInRefunds, isNull);
      expect(r.totals.creditReturns!.bySource, isEmpty);
    });

    test('a response without financials is unreadable, not an empty day', () {
      expect(() => DailyReport.fromJson({'summary': {}}), throwsFormatException);
      expect(() => DailyReport.fromJson({'financials': {}}), throwsFormatException);
    });
  });

  group('provider', () {
    test('loads, sends the filters, and reads drop-down options from the unfiltered report', () async {
      final fake = _FakeDaily();
      final n = DailyReportNotifier(fake, '2026-10-07');
      expect(n.state.report, isNull);
      final f = n.load();
      expect(n.state.loading, isTrue);
      await f;
      expect(n.state.loading, isFalse);
      expect(n.state.report, isNotNull);
      expect(n.state.stores.single.label, 'Main Store');
      expect(n.state.registers.single.id, 11);
      expect(n.state.shifts.single.id, 101);
      expect(n.state.methods, ['CARD', 'CASH', 'KHQR']);
      expect(fake.calls.single.toQuery(), {'date': '2026-10-07'});
      n.dispose();
    });

    test('filter changes reload with exactly those filters; a store change clears register and shift', () async {
      final fake = _FakeDaily();
      final n = DailyReportNotifier(fake, '2026-10-07');
      await n.load();
      await n.setStore(1);
      await n.setRegister(11);
      await n.setShift(101);
      await n.setPaymentMethod('CASH');
      expect(fake.calls.last.toQuery(), {'date': '2026-10-07', 'storeId': 1, 'registerId': 11, 'shiftId': 101, 'paymentMethod': 'CASH'});
      await n.setStore(2);
      expect(fake.calls.last.toQuery(), {'date': '2026-10-07', 'storeId': 2, 'paymentMethod': 'CASH'});
      // choosing a store did not shrink the list of stores to pick from
      expect(n.state.stores.single.id, 1);
      await n.setDate('2026-10-06');
      expect(fake.calls.last.toQuery(), {'date': '2026-10-06'});
      n.dispose();
    });

    test('an API error leaves no report (never zeros) and a retry recovers', () async {
      final fake = _FakeDaily()..handler = (f) async => throw ApiException('boom', statusCode: 500);
      final n = DailyReportNotifier(fake, '2026-10-07');
      await n.load();
      expect(n.state.report, isNull);
      expect(n.state.failure, DailyReportFailure.other);
      fake.handler = (f) async => DailyReport.fromJson(dailyJson());
      await n.load();
      expect(n.state.failure, isNull);
      expect(n.state.report, isNotNull);
      n.dispose();
    });

    test('403 is a permission failure; an unreadable body is a malformed failure', () async {
      final fake = _FakeDaily()..handler = (f) async => throw ApiException('no', statusCode: 403);
      final n = DailyReportNotifier(fake, '2026-10-07');
      await n.load();
      expect(n.state.failure, DailyReportFailure.permissionDenied);
      fake.handler = (f) async => DailyReport.fromJson({'x': 1});
      await n.load();
      expect(n.state.failure, DailyReportFailure.malformed);
      n.dispose();
    });

    test('refresh keeps the report on screen while it runs; a late answer for old filters is ignored', () async {
      final fake = _FakeDaily();
      final n = DailyReportNotifier(fake, '2026-10-07');
      await n.load();
      final gate = Completer<DailyReport>();
      fake.handler = (f) => gate.future;
      final refresh = n.load(keepReport: true);
      expect(n.state.loading, isTrue);
      expect(n.state.report, isNotNull);
      gate.complete(DailyReport.fromJson(dailyJson()));
      await refresh;

      final slow = Completer<DailyReport>();
      fake.handler = (f) => f.paymentMethod == 'CASH' ? slow.future : Future.value(DailyReport.fromJson(dailyJson(totals: dailyTotalsJson(sales: 5))));
      final first = n.setPaymentMethod('CASH');
      await n.setPaymentMethod('KHQR');
      slow.complete(DailyReport.fromJson(dailyJson(totals: dailyTotalsJson(sales: 999))));
      await first;
      expect(n.state.filters.paymentMethod, 'KHQR');
      expect(n.state.report!.totals.sales!.totalSales, 5);
      n.dispose();
    });
  });

  group('screen', () {
    testWidgets('shows the title, the business day and the summary exactly as the server sent them', (tester) async {
      await _pumpScreen(tester, _FakeDaily());
      expect(find.text('Daily Report'), findsWidgets);
      expect(find.text('Business Day: 2026-10-07'), findsOneWidget);
      expect(find.descendant(of: _k('daily-summary-sales'), matching: find.text(_m(1000))), findsOneWidget);
      expect(find.descendant(of: _k('daily-summary-payments'), matching: find.text(_m(800))), findsOneWidget);
      expect(find.descendant(of: _k('daily-summary-refunds'), matching: find.text(_m(-10))), findsOneWidget);
      expect(find.descendant(of: _k('daily-summary-repayments'), matching: find.text(_m(65))), findsOneWidget);
      expect(find.descendant(of: _k('daily-summary-cash'), matching: find.text(_m(550))), findsOneWidget);
      // sales detail: total includes tax; before-tax and tax are the server's own figures
      expect(find.descendant(of: _k('daily-sales'), matching: find.text(_m(910))), findsOneWidget);
      expect(find.descendant(of: _k('daily-sales'), matching: find.text(_m(90))), findsOneWidget);
      expect(_k('daily-sales-total'), findsOneWidget);
      // payments / refunds / repayments by method
      expect(find.text('CASH (2)'), findsOneWidget);
      expect(find.text('KHQR (1)'), findsOneWidget);
      expect(find.descendant(of: _k('daily-refunds'), matching: find.text(_m(-10))), findsWidgets);
      expect(find.descendant(of: _k('daily-repayments'), matching: find.text(_m(60))), findsWidgets);
    });

    testWidgets('credit-return cash is shown as included in Refunds and never as a second outflow', (tester) async {
      await _pumpScreen(tester, _FakeDaily());
      expect(find.descendant(of: _k('daily-credit-returns'), matching: find.text(_m(50))), findsWidgets);
      expect(find.descendant(of: _k('daily-credit-returns'), matching: find.text(_m(4))), findsOneWidget);
      expect(find.byKey(const ValueKey('daily-cr-cash-refunded')), findsOneWidget);
      expect(tester.widget<Text>(_k('daily-cr-cash-refunded')).data, _m(10));
      expect(_k('daily-cr-included'), findsOneWidget);
      expect(find.textContaining('Included in Refunds'), findsOneWidget);
      // refunds -10 and credit-return cash 10: nothing anywhere says -20
      expect(find.text(_m(-20)), findsNothing);
      expect(find.text(_m(20)), findsNothing);
    });

    testWidgets('the included-in-Refunds note is not shown if the server does not say so', (tester) async {
      final fake = _FakeDaily()
        ..handler = (f) async {
          final j = dailyJson();
          final cr = (j['financials'] as Map)['totals']['creditReturns'] as Map;
          cr.remove('cashRefundAccounting');
          return DailyReport.fromJson(j);
        };
      await _pumpScreen(tester, fake);
      expect(_k('daily-cr-included'), findsNothing);
    });

    testWidgets('credit-return sources get friendly labels and an honest date precision', (tester) async {
      final fake = _FakeDaily()
        ..handler = (f) async => DailyReport.fromJson(dailyJson(totals: dailyTotalsJson(crSource: 'BACKFILL_UNDATED', crPrecision: 'SALE_DAY_FALLBACK')));
      await _pumpScreen(tester, fake);
      expect(find.text('Historical date fallback (1)'), findsOneWidget);
      expect(find.textContaining('real return date is unknown'), findsOneWidget);
      expect(find.text('Live (1)'), findsNothing);

      fake.handler = (f) async => DailyReport.fromJson(dailyJson(totals: dailyTotalsJson(crSource: 'BACKFILL_AUDIT')));
      await tester.tap(_k('daily-report-refresh'));
      await tester.pumpAndSettle();
      expect(find.text('Historical audit backfill (1)'), findsOneWidget);
      expect(find.text('Exact date'), findsWidgets);

      fake.handler = (f) async => DailyReport.fromJson(dailyJson());
      await tester.tap(_k('daily-report-refresh'));
      await tester.pumpAndSettle();
      expect(find.text('Live (1)'), findsOneWidget);
    });

    testWidgets('a payment-method filter says sales and credit returns are not filtered by it', (tester) async {
      final fake = _FakeDaily();
      await _pumpScreen(tester, fake);
      expect(_k('daily-sales-not-filtered'), findsNothing);
      fake.handler = (f) async => DailyReport.fromJson(dailyJson(
            filters: {'date': '2026-10-07', 'paymentMethod': f.paymentMethod},
            semantics: {
              'sales': 'NOT_ATTRIBUTABLE',
              'payments': 'FILTERED',
              'refunds': 'FILTERED',
              'repayments': 'FILTERED',
              'creditReturns': 'NOT_ATTRIBUTABLE',
              'cashMovement': 'PAYMENT_EVENTS_ONLY',
            },
          ));
      await tester.tap(_k('daily-filter-method'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('CASH').last);
      await tester.pumpAndSettle();
      expect(fake.calls.last.paymentMethod, 'CASH');
      expect(find.text('All sales - not filtered by payment method'), findsOneWidget);
      expect(find.text('All credit returns - not filtered by payment method'), findsOneWidget);
      expect(find.text('Cash payment events only'), findsOneWidget);
    });

    testWidgets('top management: no on-screen store filter (the shell store bar picks the store); the others stay', (tester) async {
      const king = User(id: 7, email: 'king@k', fullName: 'King', roles: ['OWNER']);
      await _pumpScreen(tester, _FakeDaily(), user: king);
      expect(_k('daily-filter-store'), findsNothing);
      expect(_k('daily-filter-register'), findsOneWidget);
      expect(_k('daily-filter-shift'), findsOneWidget);
      expect(_k('daily-filter-method'), findsOneWidget);
    });

    testWidgets('a store (or "All stores") picked in the shell store bar starts the report over for that scope', (tester) async {
      const king = User(id: 7, email: 'king@k', fullName: 'King', roles: ['OWNER']);
      final fake = _FakeDaily();
      final container = await _pumpScreen(tester, fake, user: king);
      // narrow to a register of the first store, as a user would
      await tester.tap(_k('daily-filter-register'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Front').last);
      await tester.pumpAndSettle();
      expect(fake.calls.last.registerId, 11);
      final before = fake.calls.length;

      container.read(storeContextProvider.notifier).select(2);
      await tester.pumpAndSettle();
      expect(fake.calls.length, greaterThan(before), reason: 'the report is read again for the new store');
      expect(fake.calls.last.registerId, isNull, reason: "another store's register must not stay selected");
      expect(fake.calls.last.storeId, isNull, reason: 'the store reaches the server like for every report, not as a filter here');
      expect(fake.calls.last.date, '2026-10-07', reason: 'the day is kept');

      final afterStore = fake.calls.length;
      container.read(storeContextProvider.notifier).selectAllStores();
      await tester.pumpAndSettle();
      expect(fake.calls.length, greaterThan(afterStore), reason: '"All stores" reads the combined report');
    });

    testWidgets('store, register and shift filters are offered from the report and sent to the server', (tester) async {
      final fake = _FakeDaily();
      await _pumpScreen(tester, fake);
      await tester.tap(_k('daily-filter-store'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Main Store').last);
      await tester.pumpAndSettle();
      expect(fake.calls.last.storeId, 1);
      await tester.tap(_k('daily-filter-register'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Front').last);
      await tester.pumpAndSettle();
      expect(fake.calls.last.registerId, 11);
      await tester.tap(_k('daily-filter-shift'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('#101 - John').last);
      await tester.pumpAndSettle();
      expect(fake.calls.last.shiftId, 101);
    });

    testWidgets('unassigned data is shown with the backend meaning: included, or outside the selected scope', (tester) async {
      final fake = _FakeDaily()
        ..handler = (f) async => DailyReport.fromJson(dailyJson(unassigned: {'scope': 'INCLUDED', 'includedInTotals': true, 'totals': dailyTotalsJson(), 'shifts': []}));
      await _pumpScreen(tester, fake);
      expect(_k('daily-unassigned-INCLUDED'), findsOneWidget);
      expect(find.text('Records with no shift. Included in the totals above.'), findsOneWidget);

      fake.handler = (f) async =>
          DailyReport.fromJson(dailyJson(unassigned: {'scope': 'OUTSIDE_SELECTED_SCOPE', 'includedInTotals': false, 'totals': dailyTotalsJson(), 'shifts': []}));
      await tester.tap(_k('daily-report-refresh'));
      await tester.pumpAndSettle();
      expect(_k('daily-unassigned-OUTSIDE_SELECTED_SCOPE'), findsOneWidget);
      expect(find.text('Outside selected scope - not included in the totals above.'), findsOneWidget);
    });

    testWidgets('an overnight shift shows why it is listed and that its figures are a date slice; reconciliation is separate',
        (tester) async {
      await _pumpScreen(tester, _FakeDaily());
      expect(find.text('Shift #101'), findsOneWidget);
      expect(find.text('Had activity'), findsOneWidget);
      expect(find.text('Closed this day'), findsOneWidget);
      expect(_k('daily-shift-spans-101'), findsOneWidget);
      expect(_k('daily-shift-slice-101'), findsOneWidget);
      // the shift's own business totals are the day's slice sent by the server
      expect(find.descendant(of: _k('daily-shift-101'), matching: find.text(_m(777))), findsOneWidget);
      // reconciliation lives in its own block with its own heading, not among the totals
      final recon = _k('daily-recon-101');
      expect(recon, findsOneWidget);
      expect(find.descendant(of: recon, matching: find.text('Shift Reconciliation')), findsOneWidget);
      expect(find.descendant(of: recon, matching: find.text(_m(650))), findsOneWidget);
      expect(find.descendant(of: recon, matching: find.text(_m(640))), findsOneWidget);
      expect(find.descendant(of: recon, matching: find.text(_m(-10))), findsOneWidget);
      expect(find.descendant(of: recon, matching: find.text('Z-2026-000007')), findsOneWidget);
      expect(find.descendant(of: _k('daily-sales'), matching: find.text(_m(650))), findsNothing);
      expect(find.descendant(of: _k('daily-summary-cash'), matching: find.text(_m(650))), findsNothing);
    });

    testWidgets('late completions are shown from the backend numbers', (tester) async {
      final fake = _FakeDaily()..handler = (f) async => DailyReport.fromJson(dailyJson(totals: dailyTotalsJson(lateCount: 3)));
      await _pumpScreen(tester, fake);
      expect(_k('daily-late'), findsOneWidget);
      expect(find.text('3 sales'), findsWidgets);
      expect(find.text('Completed after the originating shift was closed.'), findsOneWidget);
      expect(find.descendant(of: _k('daily-late'), matching: find.text(_m(120))), findsOneWidget);
    });

    testWidgets('no late-completion card when the backend reports none', (tester) async {
      await _pumpScreen(tester, _FakeDaily());
      expect(_k('daily-late'), findsNothing);
    });

    testWidgets('loading state is shown while the request runs', (tester) async {
      final gate = Completer<DailyReport>();
      final fake = _FakeDaily()..handler = (f) => gate.future;
      tester.view.physicalSize = const Size(1366, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [dailyReportServiceProvider.overrideWithValue(fake), currencyCodeProvider.overrideWith((ref) async => 'KHR')],
        child: const MaterialApp(localizationsDelegates: testLocalizationsDelegates, supportedLocales: testSupportedLocales, home: DailyReportScreen()),
      ));
      await tester.pump();
      await tester.pump();
      expect(_k('daily-report-loading'), findsOneWidget);
      expect(find.text('Loading Daily Report...'), findsOneWidget);
      gate.complete(DailyReport.fromJson(dailyJson()));
      await tester.pumpAndSettle();
      expect(_k('daily-report-loading'), findsNothing);
    });

    testWidgets('an error shows a message and Retry - never a report of zeros - and Retry reloads', (tester) async {
      final fake = _FakeDaily()..handler = (f) async => throw ApiException('boom', statusCode: 500);
      await _pumpScreen(tester, fake);
      expect(_k('daily-report-failure-other'), findsOneWidget);
      expect(find.textContaining('could not be loaded'), findsOneWidget);
      expect(_k('daily-summary-sales'), findsNothing);
      expect(find.text(_m(0)), findsNothing);
      // the filters stay available
      expect(_k('daily-filter-method'), findsOneWidget);
      fake.handler = (f) async => DailyReport.fromJson(dailyJson());
      await tester.tap(_k('daily-report-retry'));
      await tester.pumpAndSettle();
      expect(_k('daily-report-failure-other'), findsNothing);
      expect(_k('daily-summary-sales'), findsOneWidget);
    });

    testWidgets('a 403 shows the permission message', (tester) async {
      final fake = _FakeDaily()..handler = (f) async => throw ApiException('Access Denied', statusCode: 403);
      await _pumpScreen(tester, fake);
      expect(_k('daily-report-failure-permissionDenied'), findsOneWidget);
      expect(find.text('You do not have permission to view reports.'), findsOneWidget);
    });

    testWidgets('an empty business day is an empty state, not an error', (tester) async {
      final fake = _FakeDaily()
        ..handler = (f) async => DailyReport.fromJson({
              'financials': {'date': '2026-10-07', 'totals': <String, dynamic>{}, 'stores': []}
            });
      await _pumpScreen(tester, fake);
      expect(_k('daily-report-empty'), findsOneWidget);
      expect(find.text('No business activity for this date.'), findsOneWidget);
      expect(find.textContaining('could not be loaded'), findsNothing);
    });

    testWidgets('refresh requests fresh data with the current filters', (tester) async {
      final fake = _FakeDaily();
      await _pumpScreen(tester, fake);
      expect(fake.calls.length, 1);
      fake.handler = (f) async => DailyReport.fromJson(dailyJson(totals: dailyTotalsJson(sales: 4321)));
      await tester.tap(_k('daily-report-refresh'));
      await tester.pumpAndSettle();
      expect(fake.calls.length, 2);
      expect(fake.calls.last.toQuery(), fake.calls.first.toQuery());
      expect(find.descendant(of: _k('daily-summary-sales'), matching: find.text(_m(4321))), findsOneWidget);
    });
  });
}
