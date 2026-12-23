import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/x_report_model.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/shift_model.dart';
import 'package:frontend_flutter_pos/features/pos/screens/x_report_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/shift_service.dart';
import 'package:frontend_flutter_pos/features/reports/models/report_models.dart';
import 'package:frontend_flutter_pos/features/reports/screens/daily_report_screen.dart';
import 'package:frontend_flutter_pos/features/reports/screens/reports_hub_screen.dart';
import 'package:frontend_flutter_pos/features/reports/services/report_service.dart';

import 'package:frontend_flutter_pos/features/reports/providers/daily_report_provider.dart';
import 'daily_report_stub.dart';
import 'test_l10n_helper.dart';
import 'x_report_fixture.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'fixtures/role_permissions.dart';

/// Phase 2E-2: the POS X Report screen - a read-only display of the server's snapshot.

class _FakeShifts extends ShiftService {
  _FakeShifts() : super(ApiService());

  /// What the next request does: complete with a report, or throw. Replace between taps.
  Future<XReport> Function() next = () async => XReport.fromJson(xReportJson());
  int calls = 0;

  @override
  Future<XReport> getCurrentXReport() {
    calls++;
    return next();
  }

  @override
  Future<Shift?> getCurrentShift() async => null;
  @override
  Future<Shift> openShift(double openingCash) => throw UnimplementedError();
  @override
  Future<Shift> closeShift(int shiftId, double closingCash) => throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> getClosePrecheck(int shiftId) async => const {};
  @override
  Future<List<Shift>> getShiftHistory() async => const [];
}

class _FakeReports implements ReportService {
  @override
  Future<DailyReportResponse> dailyReport(String date) => Completer<DailyReportResponse>().future; // never answers

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pump(WidgetTester tester, _FakeShifts shifts, {Widget home = const XReportScreen()}) async {
  tester.view.physicalSize = const Size(900, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      shiftServiceProvider.overrideWithValue(shifts),
      reportServiceProvider.overrideWithValue(_FakeReports()),
      currentUserProvider.overrideWithValue(kManagerUser),
      dailyReportServiceProvider.overrideWithValue(StubDailyReportService()),
      currencyCodeProvider.overrideWith((ref) async => 'KHR'),
    ],
    child: MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: home,
    ),
  ));
}

Finder _k(String key) => find.byKey(ValueKey(key));
String _text(WidgetTester tester, String key) => tester.widget<Text>(_k(key)).data!;

void main() {
  group('model', () {
    test('parses a realistic response section by section', () {
      final r = XReport.fromJson(xReportJson());
      expect(r.activeShift, isTrue);
      expect(r.shift.shiftId, 3991);
      expect(r.shift.status, 'OPEN');
      expect(r.shift.storeName, 'Main Store');
      expect(r.shift.registerCode, 'LIVE3-B1');
      expect(r.shift.openedBy, 'Manager User');
      expect(r.shift.openedAt, isNotNull);
      expect(r.cashDrawer.openingCash, 100);
      expect(r.cashDrawer.cashSales, 55);
      expect(r.cashDrawer.cashRepayments, 25);
      expect(r.cashDrawer.cashRefunds, -15);
      expect(r.cashDrawer.cashIn, 10);
      expect(r.cashDrawer.paidOut, -4);
      expect(r.cashDrawer.expectedCash, 171);
      expect(r.cashDrawer.closingCash, isNull); // not counted yet: stays null, not 0
      expect(r.cashDrawer.variance, isNull);
      expect(r.sales.salesCount, 3);
      expect(r.sales.grossSales, 150);
      expect(r.sales.discounts, 5);
      expect(r.sales.tax, 4.5);
      expect(r.sales.netSales, 149.5);
      expect(r.sales.creditSalesCount, 1);
      expect(r.payments.byMethod.map((m) => m.method), ['CASH', 'KHQR']);
      expect(r.payments.byMethod.first.isCash, isTrue);
      expect(r.refunds.cashRefunds, -15);
      expect(r.refunds.nonCashRefunds, -10);
      expect(r.refunds.totalRefunds, -25);
      expect(r.refunds.byMethod.length, 2);
      expect(r.repayments.totalRepayments, 25);
      expect(r.repayments.cashRepayments, 25);
    });

    test('keeps whatever method names the server sends - no fixed list', () {
      final j = xReportJson();
      (j['payments'] as Map)['byMethod'] = [
        {'method': 'WING', 'total': 7.0, 'count': 2},
        {'method': 'BANK_TRANSFER', 'total': 9.0, 'count': 1},
      ];
      expect(XReport.fromJson(j).payments.byMethod.map((m) => m.method), ['WING', 'BANK_TRANSFER']);
    });

    test('a missing money field is an error, never a silent zero', () {
      final j = xReportJson();
      ((j['cashDrawer']) as Map).remove('expectedCash');
      expect(() => XReport.fromJson(j), throwsFormatException);
      final k = xReportJson();
      (k['sales'] as Map).remove('netSales');
      expect(() => XReport.fromJson(k), throwsFormatException);
      final m = xReportJson()..remove('refunds');
      expect(() => XReport.fromJson(m), throwsFormatException);
    });

    test('a counted shift carries its counted cash and variance', () {
      final j = xReportJson(drawer: {
        ...xReportJson()['cashDrawer'] as Map<String, dynamic>,
        'closingCash': 170.0,
        'variance': -1.0,
      });
      final r = XReport.fromJson(j);
      expect(r.cashDrawer.closingCash, 170);
      expect(r.cashDrawer.variance, -1);
    });
  });

  group('screen', () {
    testWidgets('shows the server\'s report: shift, drawer, sales, payments, refunds, repayments', (tester) async {
      final fake = _FakeShifts();
      await _pump(tester, fake);
      await tester.pumpAndSettle();

      expect(find.text('X Report'), findsWidgets);
      expect(_k('x-report-read-only'), findsOneWidget);
      expect(find.text('READ ONLY'), findsOneWidget);
      expect(find.text('Shift #3991'), findsOneWidget);
      expect(find.text('Main Store'), findsOneWidget);
      expect(find.text('LIVE3-B1 · B1'), findsOneWidget);
      expect(find.text('Manager User'), findsOneWidget);
      expect(_text(tester, 'x-report-status'), 'Open');

      expect(_text(tester, 'xr-opening'), '៛100');
      expect(_text(tester, 'xr-cash-sales'), '៛55');
      expect(_text(tester, 'xr-cash-repayments'), '៛25');
      expect(_text(tester, 'xr-cash-refunds'), '-៛15');
      expect(_text(tester, 'xr-cash-in'), '៛10');
      expect(_text(tester, 'xr-paid-out'), '-៛4');
      expect(_text(tester, 'xr-expected'), '៛171');
      expect(_k('xr-counted'), findsNothing); // an X Report asks for no count and invents none
      expect(_k('xr-variance'), findsNothing);

      expect(_text(tester, 'xr-sales-count'), '3');
      expect(_text(tester, 'xr-gross'), '៛150');
      expect(_text(tester, 'xr-discounts'), '៛5');
      expect(_text(tester, 'xr-tax'), '៛5'); // the server's 4.5, shown by the KHR formatter's own rounding
      expect(_text(tester, 'xr-net'), '៛150');
      expect(_k('xr-credit-sales'), findsOneWidget);

      expect(_text(tester, 'xr-pay-CASH'), '៛55');
      expect(_text(tester, 'xr-pay-KHQR'), '៛35');
      expect(_text(tester, 'xr-refund-cash'), '-៛15');
      expect(_text(tester, 'xr-refund-noncash'), '-៛10');
      expect(_text(tester, 'xr-refund-CARD'), '-៛10');
      expect(_text(tester, 'xr-repay-total'), '៛25');
      expect(fake.calls, 1);
    });

    testWidgets('the expected cash is the SERVER\'s number - the screen never adds the lines up itself', (tester) async {
      // deliberately not 100 + 55 + 25 - 15 + 10 - 4: if the screen computed it, it would show 171
      final fake = _FakeShifts()..next = () async => XReport.fromJson(xReportJson(expected: 999));
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      expect(_text(tester, 'xr-expected'), '៛999');
      expect(find.text('៛171'), findsNothing);
    });

    testWidgets('first load shows a loading state and no numbers', (tester) async {
      final gate = Completer<XReport>();
      final fake = _FakeShifts()..next = () => gate.future;
      await _pump(tester, fake);
      await tester.pump();
      expect(_k('x-report-loading'), findsOneWidget);
      expect(_k('xr-expected'), findsNothing);
      gate.complete(XReport.fromJson(xReportJson()));
      await tester.pumpAndSettle();
      expect(_k('x-report-loading'), findsNothing);
      expect(_k('xr-expected'), findsOneWidget);
    });

    testWidgets('refresh asks the server again, keeps the report visible meanwhile, and ignores a second tap', (tester) async {
      final fake = _FakeShifts();
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      expect(fake.calls, 1);

      final gate = Completer<XReport>();
      fake.next = () => gate.future;
      await tester.tap(_k('x-report-refresh'));
      await tester.pump();
      expect(fake.calls, 2);
      expect(_k('x-report-refreshing'), findsOneWidget);
      expect(_text(tester, 'xr-expected'), '៛171'); // still showing the last good report
      expect(tester.widget<IconButton>(_k('x-report-refresh')).onPressed, isNull); // no duplicate request
      await tester.tap(_k('x-report-refresh'), warnIfMissed: false);
      await tester.pump();
      expect(fake.calls, 2);

      gate.complete(XReport.fromJson(xReportJson(expected: 180)));
      await tester.pumpAndSettle();
      expect(_text(tester, 'xr-expected'), '៛180');
      expect(_k('x-report-refreshing'), findsNothing);
    });

    testWidgets('a failed refresh keeps the previous report and says so - it does not show zeros', (tester) async {
      final fake = _FakeShifts();
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      fake.next = () async => throw ApiException('Connection timeout');
      await tester.tap(_k('x-report-refresh'));
      await tester.pumpAndSettle();
      expect(_k('x-report-refresh-failed'), findsOneWidget);
      expect(find.textContaining('Connection timeout'), findsOneWidget);
      expect(_text(tester, 'xr-expected'), '៛171');
      expect(fake.calls, 2); // no automatic retry
    });

    testWidgets('a failed first load shows the error with a Retry, no report, and retries only when asked', (tester) async {
      final fake = _FakeShifts()..next = () async => throw ApiException('Server error: 500', statusCode: 500);
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      expect(_k('x-report-failure-other'), findsOneWidget);
      expect(find.textContaining('Failed to load X Report'), findsOneWidget);
      expect(_k('xr-expected'), findsNothing);
      expect(fake.calls, 1);

      fake.next = () async => XReport.fromJson(xReportJson());
      await tester.tap(_k('x-report-retry'));
      await tester.pumpAndSettle();
      expect(fake.calls, 2);
      expect(_k('xr-expected'), findsOneWidget);
    });

    testWidgets('no active shift: a clear message, not an empty report', (tester) async {
      final fake = _FakeShifts()
        ..next = () async => throw ApiException('No active shift on this register', statusCode: 400);
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      expect(_k('x-report-failure-noActiveShift'), findsOneWidget);
      expect(find.text('No active shift is available for this register.'), findsOneWidget);
      expect(_k('x-report-content'), findsNothing);
    });

    testWidgets('403 shows the permission message', (tester) async {
      final fake = _FakeShifts()..next = () async => throw ApiException('Access forbidden', statusCode: 403);
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      expect(_k('x-report-failure-permissionDenied'), findsOneWidget);
      expect(find.text('You do not have permission to view the X Report.'), findsOneWidget);
      expect(_k('x-report-content'), findsNothing);
    });

    testWidgets('a malformed answer fails safely: nothing is shown instead of invented zeros', (tester) async {
      final bad = xReportJson();
      (bad['cashDrawer'] as Map).remove('expectedCash');
      final fake = _FakeShifts()..next = () async => XReport.fromJson(bad);
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      expect(_k('x-report-failure-malformed'), findsOneWidget);
      expect(_k('x-report-content'), findsNothing);
      expect(find.textContaining('incomplete X Report'), findsOneWidget);
    });

    testWidgets('read only: the screen offers no close, approve, reject, payment or refund action', (tester) async {
      await _pump(tester, _FakeShifts());
      await tester.pumpAndSettle();
      expect(find.byType(ElevatedButton), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
      // the only buttons are the two print outputs and Excel export (output only)
      expect(find.byType(OutlinedButton), findsNWidgets(3));
      expect(_k('x-report-print-80mm'), findsOneWidget);
      expect(_k('x-report-print-a4'), findsOneWidget);
      expect(_k('x-report-export-excel'), findsOneWidget);
      expect(find.byType(TextButton), findsNothing);
      expect(find.byType(TextField), findsNothing);
      // the one action is Refresh, in the app bar
      expect(find.byType(IconButton), findsOneWidget);
      for (final word in ['Close Shift', 'Force Close', 'Approve', 'Reject', 'Pay', 'Refund Sale']) {
        expect(find.text(word), findsNothing);
      }
    });
  });

  group('navigation', () {
    testWidgets('Reports -> X Report opens the X Report; the Daily Report card still opens the Daily Report', (tester) async {
      final fake = _FakeShifts();
      await _pump(tester, fake, home: const ReportsHubScreen());
      await tester.pumpAndSettle();

      // the two are distinct cards with distinct names
      expect(find.text('X Report'), findsOneWidget);
      expect(find.text('Daily Report'), findsOneWidget);
      expect(find.text('Daily / X-Report'), findsNothing);

      await tester.tap(find.text('X Report'));
      await tester.pumpAndSettle();
      expect(find.byType(XReportScreen), findsOneWidget);
      expect(fake.calls, 1);
      expect(find.byType(DailyReportScreen), findsNothing);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Daily Report'));
      await tester.pump();
      await tester.pump();
      expect(find.byType(DailyReportScreen), findsOneWidget);
      expect(find.byType(XReportScreen), findsNothing);
      expect(fake.calls, 1); // the Daily Report never touches the X Report endpoint
    });
  });
}
