import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/daily_close_model.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/features/pos/screens/z_report_select_screen.dart';
import 'package:frontend_flutter_pos/core/models/z_report_model.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/shift_model.dart';
import 'package:frontend_flutter_pos/features/pos/screens/daily_close_screen.dart';
import 'package:frontend_flutter_pos/features/pos/screens/z_report_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/daily_close_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/daily_close_print_document.dart';
import 'package:frontend_flutter_pos/features/pos/services/printing/z_report_print_document.dart';
import 'package:frontend_flutter_pos/features/pos/services/shift_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';

import 'test_l10n_helper.dart';
import 'z_report_fixture.dart';

// Multi-store step 12: the store daily close (decision 38) - read, printed under the store's header, shown; and the on-screen Z Report shows
// the store's address and phone like the print.

Map<String, dynamic> closeJson({bool all = false}) => {
      'date': '2026-10-20',
      'storeId': all ? null : 7,
      'storeName': all ? null : 'Branch A',
      'storeHeader': all ? null : {'businessName': 'Branch Cafe', 'address': 'Branch street 7', 'phone': '012 777', 'taxIdLine': 'VAT 99', 'footer': 'Thanks'},
      'shiftCount': 2,
      'shiftReports': [
        {'shiftId': 11, 'reportNumber': 'Z-2026-000010', 'registerCode': 'R1', 'registerName': 'Front', 'openedBy': 'Sok', 'closedAt': '2026-10-20T10:00:00Z', 'netSales': 30.0},
        {'shiftId': 12, 'reportNumber': 'KB-Z-2026-000003', 'registerCode': 'R2', 'registerName': 'Bar', 'openedBy': 'Dara', 'closedAt': '2026-10-20T11:00:00Z', 'netSales': 20.0},
      ],
      'sales': {'salesCount': 5, 'grossSales': 50.0, 'discounts': 2.5, 'tax': 0.0, 'netSales': 47.5, 'creditSalesCount': 0, 'creditSales': 0.0, 'refundedSalesCount': 1, 'creditReturns': 0.0},
      'discounts': 2.5,
      'payments': {
        'cash': 30.0,
        'nonCash': 17.5,
        'total': 47.5,
        'byMethod': [
          {'method': 'CASH', 'total': 30.0, 'count': 3},
          {'method': 'CARD', 'total': 17.5, 'count': 2},
        ],
      },
      'refunds': {'cashRefunds': -10.0, 'nonCashRefunds': 0.0, 'totalRefunds': -10.0, 'byMethod': []},
      'repayments': {'cashRepayments': 0.0, 'nonCashRepayments': 0.0, 'totalRepayments': 0.0, 'byMethod': []},
      'cashDrawer': {
        'openingCash': 200.0, 'cashSales': 30.0, 'cashRepayments': 0.0, 'cashRefunds': -10.0, 'cashIn': 0.0, 'paidIn': 0.0, 'cashOut': 0.0, 'paidOut': 0.0,
        'expectedCash': 220.0, 'closingCash': 221.0, 'variance': 1.0,
      },
      'voids': {'count': 2, 'total': 14.0},
      if (all) 'byStore': [],
    };

class _FakeClose implements DailyCloseService {
  final calls = <String>[];
  Map<String, dynamic> answer = closeJson();

  @override
  Future<DailyClose> dailyClose(String date, {int? storeId}) async {
    calls.add('$date/$storeId');
    return DailyClose.fromJson(answer);
  }
}

class _FakeShifts extends ShiftService {
  _FakeShifts() : super(ApiService());
  @override
  Future<ZReport> getZReport(int shiftId) async => ZReport.fromJson(zReportJson()
    ..['storeHeader'] = {'businessName': 'Branch Cafe', 'address': 'Branch street 7', 'phone': '012 777'});
  @override
  Future<Shift?> getCurrentShift() async => null;
  @override
  Future<List<ZReportListItem>> getZReportList() async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _labels = ZReportPrintLabels.fromL10n(AppLocalizationsEn());

void main() {
  test('the model reads the close', () {
    final c = DailyClose.fromJson(closeJson());
    expect(c.storeName, 'Branch A');
    expect(c.shiftCount, 2);
    expect(c.shiftReports.map((z) => z.reportNumber), ['Z-2026-000010', 'KB-Z-2026-000003']);
    expect(c.sales.netSales, 47.5);
    expect(c.payments.byMethod.first.method, 'CASH');
    expect(c.voids.count, 2);
    expect(c.storeHeader!.address, 'Branch street 7');
    expect(c.byStore, isNull);
  });

  test('the all-stores close lists each store', () {
    final j = closeJson(all: true)..['byStore'] = [closeJson()];
    final c = DailyClose.fromJson(j);
    expect(c.storeName, isNull);
    expect(c.byStore!.single.storeName, 'Branch A');
  });

  test('the print is under the store header and carries the day\'s figures', () {
    final d = DailyClosePrintDocument.fromClose(DailyClose.fromJson(closeJson()), _labels, currency: 'USD', businessName: 'Company', printedAt: DateTime(2026, 10, 21));
    expect(d.businessName, 'Branch Cafe');
    final header = d.header.map((r) => '${r.label}|${r.value}').join('\n');
    expect(header, contains('Branch street 7'));
    expect(header, contains('012 777'));
    expect(header, contains('Branch A'));
    expect(header, contains('2026-10-20'));
    final all = d.sections.expand((s) => [s.title, ...s.rows.map((r) => '${r.label}|${r.value}')]).join('\n');
    expect(all, contains('Z-2026-000010'));
    expect(all, contains('KB-Z-2026-000003'));
    expect(all, contains('47.50'));
    expect(all, contains('CASH'));
  });

  test('without a store header the print falls back to the name it is given', () {
    final j = closeJson()..['storeHeader'] = null;
    expect(DailyClosePrintDocument.fromClose(DailyClose.fromJson(j), _labels, currency: 'USD', businessName: 'Company').businessName, 'Company');
  });

  Future<void> pump(WidgetTester tester, Widget home, List<Override> overrides) async {
    tester.view.physicalSize = const Size(900, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [currencyCodeProvider.overrideWith((ref) async => 'USD'), ...overrides],
      child: MaterialApp(localizationsDelegates: testLocalizationsDelegates, supportedLocales: testSupportedLocales, home: home),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('the screen shows the store, the shifts and the day\'s figures, and offers the two prints', (tester) async {
    final fake = _FakeClose();
    await pump(tester, const DailyCloseScreen(), [dailyCloseServiceProvider.overrideWithValue(fake)]);
    expect(find.byKey(const ValueKey('daily-close-store')), findsOneWidget);
    expect(find.textContaining('Branch A'), findsWidgets);
    expect(find.textContaining('Branch street 7'), findsOneWidget);
    expect(find.textContaining('Z-2026-000010'), findsOneWidget);
    expect(find.textContaining('KB-Z-2026-000003'), findsOneWidget);
    expect(find.byKey(const ValueKey('daily-close-print-80mm')), findsOneWidget);
    expect(find.byKey(const ValueKey('daily-close-print-a4')), findsOneWidget);
    expect(fake.calls, hasLength(1));
  });

  testWidgets('a day with no shift says so', (tester) async {
    final fake = _FakeClose()..answer = (closeJson()..['shiftCount'] = 0..['shiftReports'] = []);
    await pump(tester, const DailyCloseScreen(), [dailyCloseServiceProvider.overrideWithValue(fake)]);
    expect(find.byKey(const ValueKey('daily-close-empty')), findsOneWidget);
  });

  testWidgets('the on-screen Z Report shows the store address and phone, like the print', (tester) async {
    await pump(tester, const ZReportScreen(shiftId: 123), [shiftServiceProvider.overrideWithValue(_FakeShifts())]);
    expect(find.textContaining('Branch street 7'), findsOneWidget);
    expect(find.textContaining('012 777'), findsOneWidget);
  });

  for (final c in <(String, List<String>, bool)>[
    ('a cashier', ['POS_REGISTER_SELL', 'SHIFTS_ZREPORT_VIEW'], false),
    ('a purged report viewer (REPORTS_VIEW)', ['REPORTS_VIEW'], false),
    ('a purged shift manager (SHIFT_MANAGE)', ['SHIFT_MANAGE'], false),
    ('a daily-close holder', ['SHIFTS_ZREPORT_DAILY_CLOSE'], true),
  ]) {
    testWidgets('the daily-close icon on the Z list: ${c.$1} ${c.$3 ? 'sees it' : 'does not'}', (tester) async {
      final user = User(id: 1, email: 'u@k', fullName: 'U', roles: const ['X'], permissions: c.$2);
      await pump(tester, const ZReportSelectScreen(), [
        shiftServiceProvider.overrideWithValue(_FakeShifts()),
        currentUserProvider.overrideWithValue(user),
      ]);
      expect(find.byKey(const ValueKey('z-select-daily-close')), c.$3 ? findsOneWidget : findsNothing);
    });
  }
}
