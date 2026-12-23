import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/daily_report_model.dart';
import 'package:frontend_flutter_pos/core/models/x_report_model.dart';
import 'package:frontend_flutter_pos/core/models/z_report_model.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/finance/models/finance_models.dart';
import 'package:frontend_flutter_pos/features/finance/screens/finance_entries_screen.dart';
import 'package:frontend_flutter_pos/features/finance/services/finance_service.dart';
import 'package:frontend_flutter_pos/features/finance/services/owner_eod_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/cash_event_model.dart';
import 'package:frontend_flutter_pos/features/pos/models/shift_model.dart';
import 'package:frontend_flutter_pos/features/reports/models/report_models.dart';
import 'package:frontend_flutter_pos/features/reports/screens/sales_summary_report_screen.dart';
import 'package:frontend_flutter_pos/features/reports/services/report_excel_export_service.dart';
import 'package:frontend_flutter_pos/features/reports/services/report_file_saver.dart';
import 'package:frontend_flutter_pos/features/reports/services/report_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

import 'test_l10n_helper.dart';

class _RecordingFileSaver implements ReportFileSaver {
  final List<(String filename, List<int> bytes)> saved = [];

  @override
  Future<String> save(String filename, List<int> bytes) async {
    saved.add((filename, bytes));
    return '/tmp/$filename';
  }
}

class _FakeReportService extends ReportService {
  @override
  Future<SalesSummaryReportResponse> salesSummary({
    required String from,
    required String to,
    int? storeId,
    int? cashierId,
    String? payment,
    int? fromHour,
    int? toHour,
    int? employeeId,
    int? page,
    int? size,
  }) async =>
      SalesSummaryReportResponse(
        fromDate: from,
        toDate: to,
        rows: [
          SalesSummaryRow(
            date: '2026-12-22',
            orders: 3,
            quantity: 5,
            gross: 15000,
            discount: 1000,
            tax: 1400,
            net: 14000,
          ),
        ],
        rowsMeta: const PageMeta(
          page: 0,
          size: 20,
          totalElements: 1,
          totalPages: 1,
        ),
        totals: SalesSummaryTotals(
          gross: 15000,
          discount: 1000,
          tax: 1400,
          net: 14000,
          quantity: 5,
          orders: 3,
        ),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFinanceService extends FinanceService {
  _FakeFinanceService() : super(ApiService());

  @override
  Future<List<FinanceEntry>> list(
    FinanceKind kind, {
    required String from,
    required String to,
  }) async =>
      [
        const FinanceEntry(
          id: 1,
          number: 'EXP-001',
          date: '2026-12-22',
          categoryId: 10,
          categoryNameEn: 'Utilities',
          description: 'Electricity',
          amount: 50000,
          paymentMethod: 'CASH',
          storeName: 'Main Store',
        ),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void _expectValidXlsx(List<int> bytes, {required List<String> mustContain}) {
  final archive = ZipDecoder().decodeBytes(bytes);
  expect(
    archive.files.map((f) => f.name),
    containsAll([
      '[Content_Types].xml',
      'xl/workbook.xml',
      'xl/sharedStrings.xml',
      'xl/worksheets/sheet1.xml',
    ]),
  );
  for (final file in archive.files) {
    final text = utf8.decode(file.content as List<int>);
    expect(() => XmlDocument.parse(text), returnsNormally);
  }
  final ss = utf8.decode(
    archive.files.firstWhere((f) => f.name == 'xl/sharedStrings.xml').content
        as List<int>,
  );
  for (final token in mustContain) {
    expect(ss, contains(token));
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('PosReportExcelBuilder builds valid .xlsx workbooks for every report/finance model', () {
    final l10n = AppLocalizationsEn();

    final summaryWb = PosReportExcelBuilder.salesSummary(
      l10n: l10n,
      currency: 'KHR',
      periodLabel: '2026-12-01 - 2026-12-23',
      rows: [
        SalesSummaryRow(date: '2026-12-22', orders: 4, quantity: 9, net: 25000),
      ],
    );
    _expectValidXlsx(summaryWb.encode(), mustContain: ['2026-12-22']);

    final dailyWb = PosReportExcelBuilder.dailyReport(
      l10n: l10n,
      currency: 'USD',
      report: const DailyReport(
        date: '2026-12-22',
        timezone: 'Asia/Phnom_Penh',
        totals: DailyTotals(
          sales: DailySalesTotals(
            salesCount: 2,
            subtotal: 100,
            discounts: 5,
            charges: 0,
            tax: 9.5,
            totalSales: 104.5,
            salesBeforeTax: 95,
            creditSalesCount: 0,
            creditSales: 0,
            completedAfterShiftClose: false,
            lateCompletionCount: 0,
            lateCompletionTotal: 0,
          ),
        ),
        stores: [],
      ),
    );
    _expectValidXlsx(dailyWb.encode(), mustContain: ['2026-12-22']);

    final xWb = PosReportExcelBuilder.xReport(
      l10n: l10n,
      currency: 'KHR',
      report: const XReport(
        generatedAt: null,
        activeShift: true,
        shift: XReportShift(shiftId: 12, status: 'OPEN', storeName: 'Main'),
        sales: XReportSales(
          salesCount: 1,
          grossSales: 1000,
          discounts: 0,
          tax: 0,
          netSales: 1000,
          creditSalesCount: 0,
          creditSales: 0,
          refundedSalesCount: 0,
          creditReturns: 0,
        ),
        payments: XReportPayments(cash: 1000, nonCash: 0, total: 1000, byMethod: []),
        refunds: XReportRefunds(cashRefunds: 0, nonCashRefunds: 0, totalRefunds: 0, byMethod: []),
        repayments: XReportRepayments(cashRepayments: 0, nonCashRepayments: 0, totalRepayments: 0, byMethod: []),
        cashDrawer: XReportCashDrawer(
          openingCash: 500,
          cashSales: 1000,
          cashRepayments: 0,
          cashRefunds: 0,
          cashIn: 0,
          paidIn: 0,
          cashOut: 0,
          paidOut: 0,
          expectedCash: 1500,
        ),
      ),
    );
    _expectValidXlsx(xWb.encode(), mustContain: ['Main']);

    final zWb = PosReportExcelBuilder.zReport(
      l10n: l10n,
      currency: 'KHR',
      report: const ZReport(
        reportNumber: 'Z-2026-0001',
        schemaVersion: 1,
        finalizedAt: null,
        currency: 'KHR',
        figuresBasis: 'CASHIER_COUNT',
        shift: ZReportShift(shiftId: 12, status: 'CLOSED', storeName: 'Main'),
        sales: XReportSales(
          salesCount: 1,
          grossSales: 1000,
          discounts: 0,
          tax: 0,
          netSales: 1000,
          creditSalesCount: 0,
          creditSales: 0,
          refundedSalesCount: 0,
          creditReturns: 0,
        ),
        payments: XReportPayments(cash: 1000, nonCash: 0, total: 1000, byMethod: []),
        refunds: XReportRefunds(cashRefunds: 0, nonCashRefunds: 0, totalRefunds: 0, byMethod: []),
        repayments: XReportRepayments(cashRepayments: 0, nonCashRepayments: 0, totalRepayments: 0, byMethod: []),
        cashDrawer: XReportCashDrawer(
          openingCash: 500,
          cashSales: 1000,
          cashRepayments: 0,
          cashRefunds: 0,
          cashIn: 0,
          paidIn: 0,
          cashOut: 0,
          paidOut: 0,
          expectedCash: 1500,
        ),
        cashReconciled: true,
      ),
    );
    _expectValidXlsx(zWb.encode(), mustContain: ['Z-2026-0001']);

    final eodWb = PosReportExcelBuilder.ownerEod(
      l10n: l10n,
      currency: 'USD',
      report: const OwnerEodReport(
        summary: EodSummary(eodDate: '2026-12-22', storeName: 'Main', netSalesToday: 500),
      ),
    );
    _expectValidXlsx(eodWb.encode(), mustContain: ['2026-12-22']);

    final plWb = PosReportExcelBuilder.profitLoss(
      l10n: l10n,
      language: AppLanguage.en,
      currency: 'USD',
      periodLabel: '2026-12-01 - 2026-12-23',
      report: const ProfitLossReport(salesRevenue: 1000, cogs: 400, grossProfit: 600, netProfit: 450),
    );
    _expectValidXlsx(plWb.encode(), mustContain: ['Summary']);
  });

  testWidgets('SalesSummaryReportScreen exports .xlsx via reportFileSaverProvider',
      (tester) async {
    final saver = _RecordingFileSaver();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(const User(
            id: 1,
            email: 'owner@test',
            fullName: 'Owner',
            roles: ['OWNER'],
            permissions: ['REPORTS_SALES_VIEW', 'REPORTS_SALES_EXPORT'],
          )),
          currencyCodeProvider.overrideWith((ref) async => 'KHR'),
          reportServiceProvider.overrideWithValue(_FakeReportService()),
          reportFileSaverProvider.overrideWithValue(saver),
        ],
        child: const MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: SalesSummaryReportScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('report-export-excel')));
    await tester.pumpAndSettle();

    expect(saver.saved, hasLength(1));
    expect(saver.saved.single.$1, endsWith('.xlsx'));
    _expectValidXlsx(saver.saved.single.$2, mustContain: ['2026-12-22']);
  });

  testWidgets('FinanceEntriesScreen exports .xlsx via reportFileSaverProvider',
      (tester) async {
    final saver = _RecordingFileSaver();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(const User(
            id: 1,
            email: 'owner@test',
            fullName: 'Owner',
            roles: ['OWNER'],
            permissions: ['FINANCE_EXPENSES_VIEW'],
          )),
          currencyCodeProvider.overrideWith((ref) async => 'KHR'),
          financeServiceProvider.overrideWithValue(_FakeFinanceService()),
          reportFileSaverProvider.overrideWithValue(saver),
        ],
        child: const MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: FinanceEntriesScreen(kind: FinanceKind.expense),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('finance-export-excel')));
    await tester.pumpAndSettle();

    expect(saver.saved, hasLength(1));
    expect(saver.saved.single.$1, startsWith('expenses_'));
    expect(saver.saved.single.$1, endsWith('.xlsx'));
    _expectValidXlsx(saver.saved.single.$2, mustContain: ['EXP-001', 'Electricity']);
  });

  test('PosReportExcelBuilder.shiftCash & shiftHistory generate valid .xlsx files', () {
    final l10n = AppLocalizationsEn();
    final shift = Shift(
      id: 42,
      status: 'OPEN',
      startTime: DateTime(2026, 12, 23, 8),
      openingFloat: 100000,
      expectedCash: 250000,
      storeName: 'Main Store',
      registerCode: 'REG-01',
      openedByName: 'Cashier A',
    );
    final events = [
      CashEvent(
        id: '10',
        type: CashEventType.cashIn,
        amount: 50000,
        reason: 'Change float',
        createdAt: DateTime(2026, 12, 23, 9),
      ),
    ];

    final cashBytes = PosReportExcelBuilder.shiftCash(
      l10n: l10n,
      currency: 'KHR',
      shift: shift,
      cashEvents: events,
    ).encode();
    _expectValidXlsx(cashBytes, mustContain: ['Main Store', 'REG-01', 'Change float']);

    final historyBytes = PosReportExcelBuilder.shiftHistory(
      l10n: l10n,
      currency: 'KHR',
      shifts: [shift],
    ).encode();
    _expectValidXlsx(historyBytes, mustContain: ['Cashier A', 'REG-01', 'OPEN']);
  });
}
