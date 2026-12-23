import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/models/auth_models.dart';
import 'package:frontend_flutter_mobile_app/core/providers/auth_provider.dart';
import 'package:frontend_flutter_mobile_app/core/providers/currency_provider.dart';
import 'package:frontend_flutter_mobile_app/core/providers/language_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/features/finance/models/finance_models.dart';
import 'package:frontend_flutter_mobile_app/features/finance/screens/finance_entries_screen.dart';
import 'package:frontend_flutter_mobile_app/features/finance/services/finance_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/cash_event_model.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/shift_model.dart';
import 'package:frontend_flutter_mobile_app/features/reports/models/report_models.dart';
import 'package:frontend_flutter_mobile_app/features/reports/screens/sales_summary_report_screen.dart';
import 'package:frontend_flutter_mobile_app/features/reports/services/report_excel_export_service.dart';
import 'package:frontend_flutter_mobile_app/features/reports/services/report_file_saver.dart';
import 'package:frontend_flutter_mobile_app/features/reports/services/report_service.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

void _expectZipBytes(List<int> bytes) {
  expect(bytes.length, greaterThan(100));
  expect(bytes.sublist(0, 4), [0x50, 0x4B, 0x03, 0x04]);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('MobileReportExcelBuilder builds valid .xlsx workbooks for reports, finance, and shifts', () {
    final l10n = AppLocalizationsEn();

    _expectZipBytes(MobileReportExcelBuilder.profitLoss(
      l10n: l10n,
      language: AppLanguage.en,
      currency: 'KHR',
      periodLabel: '2026-12-01 — 2026-12-23',
      report: const ProfitLossReport(
        salesRevenue: 60091,
        cogs: 43,
        grossProfit: 60049,
        expenses: 2500,
        operatingExpenses: 2500,
        netProfit: 57549,
      ),
    ).encode());

    _expectZipBytes(MobileReportExcelBuilder.purchaseCost(
      l10n: l10n,
      currency: 'KHR',
      periodLabel: '2026-12-23',
      basisLabel: 'Received',
      report: const PurchaseCostReport(
        costBasis: 'RECEIVED',
        ordered: 20,
        received: 20,
        supplierCost: 20,
        totalCost: 20,
      ),
    ).encode());

    _expectZipBytes(MobileReportExcelBuilder.shiftCash(
      l10n: l10n,
      currency: 'KHR',
      shift: Shift(
        id: 1,
        status: 'OPEN',
        startTime: DateTime(2026, 12, 23, 8),
        openingFloat: 100000,
        expectedCash: 200000,
      ),
      cashEvents: [
        CashEvent(
          id: '1',
          type: CashEventType.cashIn,
          amount: 50000,
          reason: 'Float',
          createdAt: DateTime(2026, 12, 23, 9),
        ),
      ],
    ).encode());

    _expectZipBytes(MobileReportExcelBuilder.shiftHistory(
      l10n: l10n,
      currency: 'KHR',
      shifts: [
        Shift(
          id: 1,
          status: 'CLOSED',
          startTime: DateTime(2026, 12, 22, 8),
          closedAt: DateTime(2026, 12, 22, 18),
          openingFloat: 100000,
          closingCash: 250000,
        ),
      ],
    ).encode());
  });

  testWidgets('Mobile SalesSummaryReportScreen exports .xlsx via reportFileSaverProvider',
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
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SalesSummaryReportScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('report-export-excel')));
    await tester.pumpAndSettle();

    expect(saver.saved, hasLength(1));
    expect(saver.saved.single.$1, endsWith('.xlsx'));
    _expectZipBytes(saver.saved.single.$2);
  });

  testWidgets('Mobile FinanceEntriesScreen exports .xlsx via reportFileSaverProvider',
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
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const FinanceEntriesScreen(kind: FinanceKind.expense),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('finance-export-excel')));
    await tester.pumpAndSettle();

    expect(saver.saved, hasLength(1));
    expect(saver.saved.single.$1, startsWith('expenses_'));
    expect(saver.saved.single.$1, endsWith('.xlsx'));
    _expectZipBytes(saver.saved.single.$2);
  });
}
