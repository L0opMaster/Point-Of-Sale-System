import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/x_report_model.dart';
import 'package:frontend_flutter_pos/core/models/z_report_model.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/shift_model.dart';
import 'package:frontend_flutter_pos/features/pos/providers/z_report_provider.dart';
import 'package:frontend_flutter_pos/features/pos/screens/x_report_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/z_report_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/z_report_select_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/shift_service.dart';
import 'package:frontend_flutter_pos/features/reports/models/report_models.dart';
import 'package:frontend_flutter_pos/features/reports/screens/reports_hub_screen.dart';
import 'package:frontend_flutter_pos/features/reports/services/report_service.dart';

import 'package:frontend_flutter_pos/features/reports/providers/daily_report_provider.dart';
import 'daily_report_stub.dart';
import 'test_l10n_helper.dart';
import 'x_report_fixture.dart';
import 'z_report_fixture.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'fixtures/role_permissions.dart';

/// Phase 2F-3: the POS Z Report screen - a read-only display of the server's STORED, final snapshot.

class _FakeShifts extends ShiftService {
  _FakeShifts() : super(ApiService());

  /// What the next Z Report request does: complete with a report, or throw. Replace between taps.
  Future<ZReport> Function() next = () async => ZReport.fromJson(zReportJson());
  int zCalls = 0;
  final requestedShiftIds = <int>[];

  /// The X Report is the LIVE one. The Z screen must never call it.
  int xCalls = 0;

  /// What the Z Report list endpoint returns (the server already limits it to what this user may open).
  Future<List<ZReportListItem>> Function() nextList = () async => const [];
  int zListCalls = 0;

  /// The shift-management history needs SHIFT_MANAGE. The Z picker must never depend on it.
  int historyCalls = 0;

  @override
  Future<ZReport> getZReport(int shiftId) {
    zCalls++;
    requestedShiftIds.add(shiftId);
    return next();
  }

  @override
  Future<XReport> getCurrentXReport() async {
    xCalls++;
    return XReport.fromJson(xReportJson());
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
  Future<List<ZReportListItem>> getZReportList() {
    zListCalls++;
    return nextList();
  }

  @override
  Future<List<Shift>> getShiftHistory() async {
    historyCalls++;
    throw ApiException('Forbidden', statusCode: 403); // a cashier has no SHIFT_MANAGE
  }
}

/// Records every path the API layer is asked for, so the endpoint can be asserted.
class _RecordingApi extends ApiService {
  final paths = <String>[];
  Object? answer;

  @override
  Future<T> get<T>(
    final String path, {
    final Map<String, dynamic>? queryParameters,
    final T Function(Object? data)? fromJson,
  }) async {
    paths.add(path);
    final a = answer;
    if (a is Exception) throw a;
    return a as T;
  }
}

class _FakeReports implements ReportService {
  @override
  Future<DailyReportResponse> dailyReport(String date) => Completer<DailyReportResponse>().future; // never answers

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pump(WidgetTester tester, _FakeShifts shifts, {Widget home = const ZReportScreen(shiftId: 123)}) async {
  tester.view.physicalSize = const Size(900, 3200);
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

ZReportListItem _item(int shiftId, {String? number, String openedBy = 'John'}) => ZReportListItem(
      shiftId: shiftId,
      reportNumber: number ?? 'Z-2026-${shiftId.toString().padLeft(6, '0')}',
      finalizedAt: DateTime(2026, 10, 7, 18),
      storeName: 'Main Store',
      registerCode: 'R01',
      registerName: 'Front',
      openedBy: openedBy,
      openedAt: DateTime(2026, 10, 7, 8),
      closedAt: DateTime(2026, 10, 7, 18),
      closingCash: 190,
      variance: 2,
    );

void main() {
  group('model', () {
    test('a full Z Report response parses section by section', () {
      final r = ZReport.fromJson(zReportJson());
      expect(r.reportNumber, 'Z-2026-000283');
      expect(r.schemaVersion, 1);
      expect(r.finalizedAt, isNotNull);
      expect(r.currency, 'KHR');
      expect(r.shift.shiftId, 123);
      expect(r.shift.status, 'CLOSED');
      expect(r.shift.storeName, 'Main Store');
      expect(r.shift.registerCode, 'R01');
      expect(r.shift.openedBy, 'John');
      expect(r.shift.closedBy, 'John');
      expect(r.shift.countedAt, isNotNull);
      expect(r.cashDrawer.openingCash, 100);
      expect(r.cashDrawer.cashSales, 80);
      expect(r.cashDrawer.cashRefunds, -2);
      expect(r.cashDrawer.cashOut, -5);
      expect(r.cashDrawer.expectedCash, 188);
      expect(r.cashDrawer.closingCash, 190);
      expect(r.cashDrawer.variance, 2);
      expect(r.sales.salesCount, 4);
      expect(r.sales.netSales, 290);
      expect(r.payments.byMethod.map((m) => m.method), ['CASH', 'KHQR', 'CARD']);
      expect(r.refunds.totalRefunds, -5);
      expect(r.repayments.totalRepayments, 30);
      expect(r.openItemsAtClose!.heldTickets, 2);
      expect(r.openItemsAtClose!.inProgressTickets, 1);
      expect(r.openItemsAtClose!.outstandingCredit, 50);
      expect(r.cashReconciled, isTrue);
      expect(r.forceClose, isNull);
    });

    test('optional approval and force-close fields parse when present and stay null when absent', () {
      final full = ZReport.fromJson(zReportJson(forceClose: {
        'forceClosedBy': 'Manager',
        'authorisedBy': 'Owner',
        'reason': 'Cashier went home',
      }));
      expect(full.approval!.closePath, 'APPROVED_AFTER_PENDING');
      expect(full.approval!.approvedBy, 'Manager');
      expect(full.approval!.approvedAt, isNotNull);
      expect(full.approval!.approvalNote, 'Variance reviewed');
      expect(full.approval!.varianceOverThreshold, isTrue);
      expect(full.forceClose!.forceClosedBy, 'Manager');
      expect(full.forceClose!.authorisedBy, 'Owner');
      expect(full.forceClose!.reason, 'Cashier went home');

      final bare = ZReport.fromJson(zReportJson(withApproval: false, withOpenItems: false));
      expect(bare.approval, isNull);
      expect(bare.forceClose, isNull);
      expect(bare.openItemsAtClose, isNull);
    });

    test('figuresBasis keeps CASHIER_COUNT, CLOSE and APPROVAL_FALLBACK as sent', () {
      for (final basis in ['CASHIER_COUNT', 'CLOSE', 'APPROVAL_FALLBACK']) {
        expect(ZReport.fromJson(zReportJson(figuresBasis: basis)).figuresBasis, basis);
      }
    });

    test('KHR values stay numeric and format as riel', () {
      final r = ZReport.fromJson(zReportJson());
      expect(r.cashDrawer.expectedCash, isA<double>());
      expect(r.sales.netSales, isA<double>());
      expect(r.cashDrawer.expectedCash, 188.0);
    });

    test('a missing required field is an error, never a silent zero', () {
      Map<String, dynamic> without(void Function(Map<String, dynamic>) edit) {
        final j = zReportJson();
        edit(j);
        return j;
      }

      expect(() => ZReport.fromJson(without((j) => (j['cashDrawer'] as Map).remove('expectedCash'))), throwsFormatException);
      expect(() => ZReport.fromJson(without((j) => (j['sales'] as Map).remove('netSales'))), throwsFormatException);
      expect(() => ZReport.fromJson(without((j) => (j['payments'] as Map).remove('total'))), throwsFormatException);
      expect(() => ZReport.fromJson(without((j) => j.remove('refunds'))), throwsFormatException);
      expect(() => ZReport.fromJson(without((j) => j.remove('repayments'))), throwsFormatException);
      expect(() => ZReport.fromJson(without((j) => j.remove('cashDrawer'))), throwsFormatException);
      expect(() => ZReport.fromJson(without((j) => j.remove('reportNumber'))), throwsFormatException);
      expect(() => ZReport.fromJson(without((j) => j.remove('figuresBasis'))), throwsFormatException);
      expect(() => ZReport.fromJson(without((j) => j.remove('cashReconciled'))), throwsFormatException);
      expect(() => ZReport.fromJson(without((j) => (j['shift'] as Map).remove('shiftId'))), throwsFormatException);
      expect(
          () => ZReport.fromJson(without((j) => (j['openItemsAtClose'] as Map).remove('outstandingCredit'))),
          throwsFormatException);
      // a money field of the wrong type is as bad as a missing one
      expect(() => ZReport.fromJson(without((j) => (j['cashDrawer'] as Map)['expectedCash'] = 'lots')),
          throwsFormatException);
    });
  });

  group('error wording', () {
    Object? thrown(void Function(Map<String, dynamic>) edit) {
      final j = zReportJson();
      edit(j);
      try {
        ZReport.fromJson(j);
      } on FormatException catch (e) {
        return e.message;
      }
      return null;
    }

    void expectZWording(Object? message, {required String mentions}) {
      expect(message, isA<String>());
      final m = message as String;
      expect(m, startsWith('Invalid Z Report response'));
      expect(m, contains(mentions));
      expect(m, isNot(contains('X Report')));
      expect(m, isNot(contains('Z Report section')));
    }

    test('malformed sales data names the Z Report and the sales section', () {
      expectZWording(thrown((j) => (j['sales'] as Map).remove('netSales')), mentions: 'sales');
      expectZWording(thrown((j) => (j['sales'] as Map)['grossSales'] = 'abc'), mentions: 'grossSales');
      expectZWording(thrown((j) => j['sales'] = 'oops'), mentions: 'sales');
      expectZWording(thrown((j) => j.remove('sales')), mentions: 'sales');
    });

    test('malformed payments, refunds, repayments and cash drawer data name the Z Report', () {
      expectZWording(thrown((j) => (j['payments'] as Map).remove('total')), mentions: 'payments');
      expectZWording(thrown((j) => (j['payments'] as Map).remove('byMethod')), mentions: 'payments');
      expectZWording(thrown((j) => (j['payments'] as Map)['byMethod'] = <dynamic>['not a row']), mentions: 'payments');
      expectZWording(thrown((j) => (j['refunds'] as Map).remove('totalRefunds')), mentions: 'refunds');
      expectZWording(thrown((j) => (j['repayments'] as Map).remove('totalRepayments')), mentions: 'repayments');
      expectZWording(thrown((j) => (j['cashDrawer'] as Map).remove('expectedCash')), mentions: 'cashDrawer');
      expectZWording(thrown((j) => (j['cashDrawer'] as Map)['openingCash'] = 'lots'), mentions: 'openingCash');
      expectZWording(thrown((j) => j.remove('cashDrawer')), mentions: 'cashDrawer');
    });

    test('top-level problems say Z Report too', () {
      expectZWording(thrown((j) => j.remove('reportNumber')), mentions: 'reportNumber');
      expectZWording(thrown((j) => j.remove('cashReconciled')), mentions: 'cashReconciled');
      expectZWording(thrown((j) => (j['shift'] as Map).remove('shiftId')), mentions: 'shiftId');
      expectZWording(thrown((j) => (j['openItemsAtClose'] as Map).remove('outstandingCredit')), mentions: 'outstandingCredit');
    });

    test('a missing money field is still an error and is never turned into zero', () {
      for (final edit in <void Function(Map<String, dynamic>)>[
        (j) => (j['sales'] as Map).remove('netSales'),
        (j) => (j['payments'] as Map).remove('cash'),
        (j) => (j['refunds'] as Map).remove('cashRefunds'),
        (j) => (j['repayments'] as Map).remove('cashRepayments'),
        (j) => (j['cashDrawer'] as Map).remove('cashSales'),
      ]) {
        final j = zReportJson();
        edit(j);
        expect(() => ZReport.fromJson(j), throwsFormatException);
      }
    });

    test('the provider keeps the Z Report wording as its failure detail', () async {
      final j = zReportJson();
      (j['sales'] as Map).remove('netSales');
      final n = ZReportNotifier(ApiShiftService(_RecordingApi()..answer = j), 123);
      await n.load();
      expect(n.state.failure, ZReportFailure.malformed);
      expect(n.state.failureDetail, startsWith('Invalid Z Report response'));
      expect(n.state.failureDetail, isNot(contains('X Report')));
      n.dispose();
    });
  });

  group('API and provider', () {
    test('asks for GET /api/shifts/{id}/z-report and nothing else', () async {
      final api = _RecordingApi()..answer = zReportJson();
      final report = await ApiShiftService(api).getZReport(123);
      expect(api.paths, ['/api/shifts/123/z-report']);
      expect(api.paths.any((p) => p.contains('x-report')), isFalse);
      expect(api.paths.any((p) => p.contains('shift-summary')), isFalse);
      expect(report.reportNumber, 'Z-2026-000283');
    });

    test('the list asks GET /api/shifts/z-report/history - not the SHIFT_MANAGE history', () async {
      final api = _RecordingApi()
        ..answer = [
          {
            'shiftId': 123,
            'reportNumber': 'Z-2026-000283',
            'finalizedAt': '2026-10-07T11:05:00Z',
            'storeName': 'Main Store',
            'registerCode': 'R01',
            'registerName': 'Front',
            'openedById': 4,
            'openedBy': 'John',
            'openedAt': '2026-10-07T01:00:00Z',
            'closedAt': '2026-10-07T11:05:00Z',
            'closingCash': 190.0,
            'variance': 2.0,
          },
        ];
      final items = await ApiShiftService(api).getZReportList();
      expect(api.paths, ['/api/shifts/z-report/history']);
      expect(api.paths.any((p) => p == '/api/shifts/history' || p == '/api/shifts'), isFalse);
      expect(items.single.shiftId, 123);
      expect(items.single.reportNumber, 'Z-2026-000283');
      expect(items.single.openedBy, 'John');
      expect(items.single.closingCash, 190);
    });

    test('a list entry missing its shift id or report number is malformed, not skipped or zeroed', () async {
      final api = _RecordingApi()
        ..answer = [
          {'reportNumber': 'Z-1'},
        ];
      final n = ZReportListNotifier(ApiShiftService(api));
      await n.load();
      expect(n.state.failure, ZReportListFailure.malformed);
      expect(n.state.items, isEmpty);
      n.dispose();
    });

    test('a server error becomes an error state, not a report', () async {
      final fake = _FakeShifts()..next = () async => throw ApiException('Server error: 500', statusCode: 500);
      final n = ZReportNotifier(fake, 123);
      await n.load();
      expect(n.state.failure, ZReportFailure.other);
      expect(n.state.report, isNull);
      expect(n.state.loading, isFalse);
      n.dispose();
    });

    test('failures are classified: permission, not finalized, not found', () async {
      Future<ZReportFailure?> failure(ApiException e) async {
        final fake = _FakeShifts()..next = () async => throw e;
        final n = ZReportNotifier(fake, 123);
        await n.load();
        final f = n.state.failure;
        n.dispose();
        return f;
      }

      expect(await failure(ApiException('Forbidden', statusCode: 403)), ZReportFailure.permissionDenied);
      expect(await failure(ApiException('Shift #7 has no finalized Z Report (it is not closed yet)', statusCode: 400)),
          ZReportFailure.notFinalized);
      expect(
          await failure(ApiException('Shift #7 has no finalized Z Report (it was closed before Z Reports existed)',
              statusCode: 400)),
          ZReportFailure.notFound);
      expect(await failure(ApiException('Shift not found', statusCode: 400)), ZReportFailure.notFound);
    });

    test('a response missing a money field is malformed - it never becomes a zero', () async {
      final j = zReportJson();
      (j['cashDrawer'] as Map).remove('expectedCash');
      final api = _RecordingApi()..answer = j;
      final n = ZReportNotifier(ApiShiftService(api), 123);
      await n.load();
      expect(n.state.failure, ZReportFailure.malformed);
      expect(n.state.report, isNull);
      n.dispose();
    });

    test('a second load while one is running is ignored', () async {
      final gate = Completer<ZReport>();
      final fake = _FakeShifts()..next = () => gate.future;
      final n = ZReportNotifier(fake, 123);
      final first = n.load();
      await n.load();
      expect(fake.zCalls, 1);
      gate.complete(ZReport.fromJson(zReportJson()));
      await first;
      expect(n.state.report, isNotNull);
      n.dispose();
    });
  });

  group('screen', () {
    testWidgets('shows the final report: number, FINAL status, shift, register, cashier, dates', (tester) async {
      final fake = _FakeShifts();
      await _pump(tester, fake);
      await tester.pumpAndSettle();

      expect(find.text('Z REPORT'), findsOneWidget);
      expect(find.text('FINAL SHIFT REPORT'), findsOneWidget);
      expect(_text(tester, 'z-report-number'), 'Z-2026-000283');
      expect(find.text('FINAL'), findsOneWidget);
      expect(find.text('Shift #123'), findsOneWidget);
      expect(find.text('Main Store'), findsOneWidget);
      expect(_text(tester, 'zr-register'), 'R01 · Front');
      expect(_text(tester, 'zr-cashier'), 'John');
      expect(_k('zr-finalized-at'), findsOneWidget);
      expect(find.text('Closed at'), findsOneWidget);
      expect(fake.requestedShiftIds, [123]);
      expect(fake.zCalls, 1);
    });

    testWidgets('cash drawer shows the counted, expected and variance figures and the reconciliation', (tester) async {
      await _pump(tester, _FakeShifts());
      await tester.pumpAndSettle();

      expect(_text(tester, 'zr-opening'), '៛100');
      expect(_text(tester, 'zr-cash-sales'), '៛80');
      expect(_text(tester, 'zr-cash-repayments'), '៛5');
      expect(_text(tester, 'zr-cash-refunds'), '-៛2');
      expect(_text(tester, 'zr-cash-in'), '៛10');
      expect(_text(tester, 'zr-cash-out'), '-៛5');
      expect(_text(tester, 'zr-expected'), '៛188');
      expect(_text(tester, 'zr-counted'), '៛190');
      expect(_text(tester, 'zr-variance'), '៛2');
      expect(_text(tester, 'zr-reconciled-text'), 'Reconciled');
    });

    testWidgets('expected cash is the SERVER\'s number - the screen never adds the lines up itself', (tester) async {
      final fake = _FakeShifts()
        ..next = () async => ZReport.fromJson(zReportJson(drawer: {
              'openingCash': 100.0,
              'cashSales': 80.0,
              'cashRepayments': 5.0,
              'cashRefunds': -2.0,
              'cashIn': 10.0,
              'paidIn': 0.0,
              'cashOut': -5.0,
              'paidOut': 0.0,
              'expectedCash': 999.0, // deliberately not 188
              'closingCash': 190.0,
              'variance': 2.0,
            }));
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      expect(_text(tester, 'zr-expected'), '៛999');
      expect(find.text('៛188'), findsNothing);
    });

    testWidgets('a report that is not cash reconciled says so', (tester) async {
      final fake = _FakeShifts()..next = () async => ZReport.fromJson(zReportJson(cashReconciled: false));
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      expect(_text(tester, 'zr-reconciled-text'), 'Not reconciled');
    });

    testWidgets('sales, payments, refunds and repayments are shown from the stored report', (tester) async {
      await _pump(tester, _FakeShifts());
      await tester.pumpAndSettle();

      expect(_text(tester, 'zr-sales-count'), '4');
      expect(_text(tester, 'zr-gross'), '៛300');
      expect(_text(tester, 'zr-discounts'), '៛20');
      expect(_text(tester, 'zr-tax'), '៛10');
      expect(_text(tester, 'zr-net'), '៛290');
      expect(_k('zr-credit-sales'), findsOneWidget);
      expect(_text(tester, 'zr-refunded-sales'), '1');

      // payment methods are rendered from the data, not a fixed list
      expect(_text(tester, 'zr-pay-CASH'), '៛80');
      expect(_text(tester, 'zr-pay-KHQR'), '៛50');
      expect(_text(tester, 'zr-pay-CARD'), '៛20');
      expect(_text(tester, 'zr-pay-total'), '៛150');

      expect(_text(tester, 'zr-refund-cash'), '-៛2');
      expect(_text(tester, 'zr-refund-noncash'), '-៛3');
      expect(_text(tester, 'zr-refund-CARD'), '-៛3');
      expect(_text(tester, 'zr-refund-total'), '-៛5');

      expect(_text(tester, 'zr-repay-cash'), '៛5');
      expect(_text(tester, 'zr-repay-KHQR'), '៛25');
      expect(_text(tester, 'zr-repay-total'), '៛30');
    });

    testWidgets('open items at close are labelled as frozen values', (tester) async {
      await _pump(tester, _FakeShifts());
      await tester.pumpAndSettle();
      expect(find.text('OPEN ITEMS AT CLOSE'), findsOneWidget);
      expect(find.textContaining('Not the current state'), findsOneWidget);
      expect(_text(tester, 'zr-held'), '2');
      expect(_text(tester, 'zr-in-progress'), '1');
      expect(_text(tester, 'zr-outstanding-credit'), '៛50');
    });

    testWidgets('approval metadata is shown when present', (tester) async {
      await _pump(tester, _FakeShifts());
      await tester.pumpAndSettle();
      expect(_text(tester, 'zr-closed-by'), 'John');
      expect(_text(tester, 'zr-approved-by'), 'Manager');
      expect(_k('zr-approved-at'), findsOneWidget);
      expect(_text(tester, 'zr-close-path'), 'Approved after pending');
      expect(_k('zr-counted-at'), findsOneWidget);
      expect(_text(tester, 'zr-approval-note'), 'Variance reviewed');
      expect(_k('zr-over-threshold'), findsOneWidget);
    });

    testWidgets('a pending-approved report shows the CASHIER_COUNT basis', (tester) async {
      await _pump(tester, _FakeShifts());
      await tester.pumpAndSettle();
      expect(_text(tester, 'zr-figures-basis'), 'Counted at cashier close');
    });

    testWidgets('a direct-close report shows the CLOSE basis and no approval rows', (tester) async {
      final fake = _FakeShifts()..next = () async => ZReport.fromJson(zReportDirectCloseJson());
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      expect(_text(tester, 'zr-figures-basis'), 'Captured at direct shift close');
      expect(_text(tester, 'zr-close-path'), 'Cashier close');
      // only fields that exist are shown: nobody approved a direct close
      expect(_k('zr-approved-by'), findsNothing);
      expect(_k('zr-approved-at'), findsNothing);
      expect(_k('zr-approval-note'), findsNothing);
      expect(find.text('Approved by'), findsNothing);
    });

    testWidgets('an approval-fallback report is labelled as such', (tester) async {
      final fake = _FakeShifts()..next = () async => ZReport.fromJson(zReportJson(figuresBasis: 'APPROVAL_FALLBACK'));
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      expect(_text(tester, 'zr-figures-basis'), 'Captured using approval-time fallback');
    });

    testWidgets('force-close information is shown when the report has it', (tester) async {
      final fake = _FakeShifts()
        ..next = () async => ZReport.fromJson(zReportJson(
              approval: {'closePath': 'FORCE_CLOSE', 'varianceOverThreshold': false},
              forceClose: {'forceClosedBy': 'Manager', 'authorisedBy': 'Owner', 'reason': 'Cashier went home'},
            ));
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      expect(_text(tester, 'zr-close-path'), 'Force close');
      expect(_text(tester, 'zr-force-closed-by'), 'Manager');
      expect(_text(tester, 'zr-authorised-by'), 'Owner');
      expect(_text(tester, 'zr-force-reason'), 'Cashier went home');
    });

    testWidgets('offers no mutation: no edit, save, recalculate, close or approve control - only refresh and the two print outputs', (tester) async {
      await _pump(tester, _FakeShifts());
      await tester.pumpAndSettle();

      expect(find.byType(ElevatedButton), findsNothing);
      expect(find.byType(TextButton), findsNothing);
      // printing and Excel export are output only: two print buttons + Export Excel
      expect(find.byType(OutlinedButton), findsNWidgets(3));
      expect(_k('z-report-print-80mm'), findsOneWidget);
      expect(_k('z-report-print-a4'), findsOneWidget);
      expect(_k('z-report-export-excel'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.byType(TextField), findsNothing);
      // the only action is re-reading the stored report
      expect(find.byType(IconButton), findsOneWidget);
      expect(_k('z-report-refresh'), findsOneWidget);
      // exact labels: "Approved by" is a legitimate field label, an "Approve" control is not
      for (final word in ['Save', 'Edit', 'Recalculate', 'Close report', 'Close shift', 'Approve', 'Reject']) {
        expect(find.text(word), findsNothing, reason: word);
      }
      expect(find.text('READ ONLY'), findsNothing); // that is the X Report's badge: a Z Report is FINAL
    });

    testWidgets('refresh re-reads the stored report: values stay identical, with no duplicate request', (tester) async {
      final fake = _FakeShifts();
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      final before = [for (final k in ['z-report-number', 'zr-expected', 'zr-counted', 'zr-variance', 'zr-net']) _text(tester, k)];

      final gate = Completer<ZReport>();
      fake.next = () => gate.future;
      await tester.tap(_k('z-report-refresh'));
      await tester.pump();
      expect(fake.zCalls, 2);
      expect(_k('z-report-refreshing'), findsOneWidget);
      expect(_text(tester, 'zr-expected'), '៛188'); // still showing the last good report
      expect(tester.widget<IconButton>(_k('z-report-refresh')).onPressed, isNull);
      await tester.tap(_k('z-report-refresh'), warnIfMissed: false);
      await tester.pump();
      expect(fake.zCalls, 2);

      gate.complete(ZReport.fromJson(zReportJson()));
      await tester.pumpAndSettle();
      final after = [for (final k in ['z-report-number', 'zr-expected', 'zr-counted', 'zr-variance', 'zr-net']) _text(tester, k)];
      expect(after, before);
      expect(_k('z-report-refreshing'), findsNothing);
      expect(fake.xCalls, 0);
    });

    testWidgets('a failed refresh keeps the report on screen and says so - it never shows zeros', (tester) async {
      final fake = _FakeShifts();
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      fake.next = () async => throw ApiException('Connection timeout');
      await tester.tap(_k('z-report-refresh'));
      await tester.pumpAndSettle();
      expect(_k('z-report-refresh-failed'), findsOneWidget);
      expect(find.textContaining('Unable to load Z Report'), findsOneWidget);
      expect(_text(tester, 'zr-expected'), '៛188');
      expect(fake.zCalls, 2); // no automatic retry
    });

    testWidgets('first load shows a loading state and no numbers', (tester) async {
      final gate = Completer<ZReport>();
      final fake = _FakeShifts()..next = () => gate.future;
      await _pump(tester, fake);
      await tester.pump();
      expect(_k('z-report-loading'), findsOneWidget);
      expect(_k('zr-expected'), findsNothing);
      gate.complete(ZReport.fromJson(zReportJson()));
      await tester.pumpAndSettle();
      expect(_k('z-report-loading'), findsNothing);
      expect(_k('zr-expected'), findsOneWidget);
    });

    testWidgets('a failed first load shows the error with a Retry and retries only when asked', (tester) async {
      final fake = _FakeShifts()..next = () async => throw ApiException('Server error: 500', statusCode: 500);
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      expect(_k('z-report-failure-other'), findsOneWidget);
      expect(find.textContaining('Unable to load Z Report'), findsOneWidget);
      expect(_k('zr-expected'), findsNothing);
      expect(fake.zCalls, 1);

      fake.next = () async => ZReport.fromJson(zReportJson());
      await tester.tap(_k('z-report-retry'));
      await tester.pumpAndSettle();
      expect(fake.zCalls, 2);
      expect(_k('zr-expected'), findsOneWidget);
    });

    testWidgets('no permission: a clear message and no report', (tester) async {
      final fake = _FakeShifts()..next = () async => throw ApiException('Forbidden', statusCode: 403);
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      expect(_k('z-report-failure-permissionDenied'), findsOneWidget);
      expect(find.text('You do not have permission to view this Z Report.'), findsOneWidget);
      expect(_k('zr-expected'), findsNothing);
    });

    testWidgets('a shift that is not finalized shows "not available", never a generated report', (tester) async {
      final fake = _FakeShifts()
        ..next = () async => throw ApiException('Shift #123 has no finalized Z Report (it is not closed yet)');
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      expect(_k('z-report-failure-notFinalized'), findsOneWidget);
      expect(find.text('Z Report not available'), findsOneWidget);
      expect(find.text('This shift has not been finalized yet.'), findsOneWidget);
      expect(_k('zr-expected'), findsNothing);
      expect(fake.xCalls, 0); // no live X Report as a stand-in
    });

    testWidgets('a shift with no stored report shows "not found"', (tester) async {
      final fake = _FakeShifts()
        ..next = () async =>
            throw ApiException('Shift #123 has no finalized Z Report (it was closed before Z Reports existed)');
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      expect(_k('z-report-failure-notFound'), findsOneWidget);
      expect(find.text('Z Report not found for this shift.'), findsOneWidget);
    });

    testWidgets('a malformed response shows an error, not zeros', (tester) async {
      final fake = _FakeShifts()
        ..next = () async {
          final j = zReportJson();
          (j['sales'] as Map).remove('netSales');
          return ZReport.fromJson(j);
        };
      await _pump(tester, fake);
      await tester.pumpAndSettle();
      expect(_k('z-report-failure-malformed'), findsOneWidget);
      expect(_k('zr-net'), findsNothing);
    });

    testWidgets('REGRESSION T2: shows the stored snapshot, not a recalculation of live data', (tester) async {
      // Stored at the cashier's count. The live state has since moved on (3 sales, net 150, nothing in progress,
      // outstanding credit 25) - the X Report fixture below is that live data. The screen must show the STORED one.
      final fake = _FakeShifts()..next = () async => ZReport.fromJson(zReportT2Json());
      await _pump(tester, fake);
      await tester.pumpAndSettle();

      expect(_text(tester, 'zr-sales-count'), '2');
      expect(_text(tester, 'zr-net'), '៛100');
      expect(_text(tester, 'zr-in-progress'), '1');
      expect(_text(tester, 'zr-outstanding-credit'), '៛50');
      expect(_text(tester, 'zr-pay-CASH'), '៛50');
      expect(_text(tester, 'zr-expected'), '៛150');
      expect(_text(tester, 'zr-counted'), '៛400');
      expect(_text(tester, 'zr-variance'), '៛250');

      // none of the hypothetical live figures appear, and the live endpoint was never touched
      expect(_text(tester, 'zr-sales-count'), isNot('3'));
      expect(_text(tester, 'zr-net'), isNot('៛150'));
      expect(_text(tester, 'zr-outstanding-credit'), isNot('៛25'));
      expect(fake.xCalls, 0);
      expect(fake.zCalls, 1);
    });
  });

  group('selection and navigation', () {
    testWidgets('a cashier sees their own finalized shifts - with no shift-management permission involved', (tester) async {
      final fake = _FakeShifts()..nextList = () async => [_item(123)];
      await _pump(tester, fake, home: const ZReportSelectScreen());
      await tester.pumpAndSettle();

      expect(fake.zListCalls, 1);
      expect(fake.historyCalls, 0); // the SHIFT_MANAGE-only history is not used
      expect(_k('z-select-shift-123'), findsOneWidget);
      expect(find.textContaining('Z-2026-000123'), findsOneWidget);
      expect(_k('z-select-failure-other'), findsNothing);
      expect(_k('z-select-failure-permissionDenied'), findsNothing);
    });

    testWidgets('a cashier opens their own Z Report from the list', (tester) async {
      final fake = _FakeShifts()..nextList = () async => [_item(123)];
      await _pump(tester, fake, home: const ZReportSelectScreen());
      await tester.pumpAndSettle();

      await tester.tap(_k('z-select-shift-123'));
      await tester.pumpAndSettle();
      expect(find.byType(ZReportScreen), findsOneWidget);
      expect(fake.requestedShiftIds, [123]); // GET /api/shifts/123/z-report
      expect(_text(tester, 'z-report-number'), 'Z-2026-000283');
      expect(fake.xCalls, 0);
    });

    testWidgets('only what the server lists is offered - the screen adds no shifts of its own', (tester) async {
      // The server lists the caller's finalized shifts only: an open or pending shift is simply not in the answer.
      final fake = _FakeShifts()..nextList = () async => [_item(123), _item(124, openedBy: 'John')];
      await _pump(tester, fake, home: const ZReportSelectScreen());
      await tester.pumpAndSettle();
      expect(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('z-select-shift-')),
          findsNWidgets(2));
      expect(_k('z-select-shift-201'), findsNothing);
      expect(fake.zCalls, 0); // listing fetches no report
    });

    testWidgets('a manager gets the broader list the server returns', (tester) async {
      final fake = _FakeShifts()
        ..nextList = () async => [_item(123), _item(124, openedBy: 'Mary'), _item(125, openedBy: 'Sok')];
      await _pump(tester, fake, home: const ZReportSelectScreen());
      await tester.pumpAndSettle();
      expect(_k('z-select-shift-123'), findsOneWidget);
      expect(_k('z-select-shift-124'), findsOneWidget);
      expect(_k('z-select-shift-125'), findsOneWidget);
      expect(find.text('Mary'), findsNothing); // openedBy is part of the subtitle block
      expect(find.textContaining('Mary'), findsOneWidget);
    });

    testWidgets('no finalized shifts: it says so', (tester) async {
      final fake = _FakeShifts();
      await _pump(tester, fake, home: const ZReportSelectScreen());
      await tester.pumpAndSettle();
      expect(_k('z-select-empty'), findsOneWidget);
      expect(find.text('No finalized shifts yet'), findsOneWidget);
    });

    testWidgets('a shift with no stored Z Report is handled when opened: "not found", never a generated report',
        (tester) async {
      final fake = _FakeShifts();
      fake.nextList = () async => [_item(123)];
      fake.next = () async =>
          throw ApiException('Shift #123 has no finalized Z Report (it was closed before Z Reports existed)');
      await _pump(tester, fake, home: const ZReportSelectScreen());
      await tester.pumpAndSettle();
      await tester.tap(_k('z-select-shift-123'));
      await tester.pumpAndSettle();
      expect(_k('z-report-failure-notFound'), findsOneWidget);
      expect(_k('zr-expected'), findsNothing);
      expect(fake.xCalls, 0);
    });

    testWidgets('a list failure shows an error with a Retry; it is not retried on its own', (tester) async {
      final fake = _FakeShifts()..nextList = () async => throw ApiException('Server error: 500', statusCode: 500);
      await _pump(tester, fake, home: const ZReportSelectScreen());
      await tester.pumpAndSettle();
      expect(_k('z-select-failure-other'), findsOneWidget);
      expect(fake.zListCalls, 1);

      fake.nextList = () async => [_item(123)];
      await tester.tap(_k('z-select-retry'));
      await tester.pumpAndSettle();
      expect(fake.zListCalls, 2);
      expect(_k('z-select-shift-123'), findsOneWidget);
    });

    testWidgets('a user the server refuses sees a permission message, not a list', (tester) async {
      final fake = _FakeShifts()..nextList = () async => throw ApiException('Forbidden', statusCode: 403);
      await _pump(tester, fake, home: const ZReportSelectScreen());
      await tester.pumpAndSettle();
      expect(_k('z-select-failure-permissionDenied'), findsOneWidget);
      expect(find.text('You do not have permission to list Z Reports.'), findsOneWidget);
    });

    testWidgets('Reports hub lists Z Report beside X Report and opens the shift picker', (tester) async {
      final fake = _FakeShifts()..nextList = () async => [_item(123)];
      await _pump(tester, fake, home: const ReportsHubScreen());
      await tester.pumpAndSettle();

      expect(find.text('X Report'), findsOneWidget);
      expect(find.text('Z Report'), findsOneWidget);

      await tester.tap(find.text('Z Report'));
      await tester.pumpAndSettle();
      expect(find.byType(ZReportSelectScreen), findsOneWidget);
      expect(find.byType(XReportScreen), findsNothing);
      expect(fake.xCalls, 0);
      expect(fake.zCalls, 0);
      expect(fake.historyCalls, 0);
    });
  });
}
