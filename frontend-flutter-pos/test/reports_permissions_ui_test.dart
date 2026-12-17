// Reports, the granular permissions (RBAC step 8.3): the hub shows a tile only to who may open it (its category's _VIEW; the profit and cost
// reports need REPORTS_PROFIT_VIEW), the Print / PDF / CSV / Download buttons of each report family disappear without that family's _EXPORT,
// and the Reports Hub is reachable from the drawer. The legacy REPORTS_VIEW / COST_VIEW pair no longer opens anything (purged).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/core/utils/reports_access.dart';
import 'package:frontend_flutter_pos/features/reports/providers/daily_report_provider.dart';
import 'package:frontend_flutter_pos/features/reports/screens/cashier_performance_screen.dart';
import 'package:frontend_flutter_pos/features/reports/screens/category_performance_screen.dart';
import 'package:frontend_flutter_pos/features/reports/screens/cogs_report_screen.dart';
import 'package:frontend_flutter_pos/features/reports/screens/daily_report_screen.dart';
import 'package:frontend_flutter_pos/features/reports/screens/discounts_screen.dart';
import 'package:frontend_flutter_pos/features/reports/screens/payment_mix_screen.dart';
import 'package:frontend_flutter_pos/features/reports/screens/reports_hub_screen.dart';
import 'package:frontend_flutter_pos/features/reports/screens/sales_summary_report_screen.dart';
import 'package:frontend_flutter_pos/features/reports/screens/stock_movement_screen.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'daily_report_stub.dart';
import 'test_l10n_helper.dart';

final _l10n = AppLocalizationsEn();

User _holding(List<String> permissions) => User(id: 1, email: 'u@k', fullName: 'U', roles: const ['STAFF'], permissions: permissions);

/// Every request waits forever: a report screen shows its chrome (app bar, buttons) and no data, which is all these tests look at.
class _NeverApi extends ApiService {
  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? queryParameters, T Function(Object? data)? fromJson}) => Completer<T>().future;
}

Future<void> _pump(WidgetTester tester, Widget home, List<String> permissions) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1200, 4000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  // a fresh scope per call: a test may pump several users one after another and each must build its screen from scratch
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [
      apiServiceProvider.overrideWithValue(_NeverApi()),
      dailyReportServiceProvider.overrideWithValue(StubDailyReportService()),
      currencyCodeProvider.overrideWith((ref) async => 'USD'),
      currentUserProvider.overrideWithValue(_holding(permissions)),
    ],
    child: MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: home,
    ),
  ));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  // ───────────────────────────── the helper ─────────────────────────────

  group('ReportsAccess: the granular permission only; the purged REPORTS_VIEW opens nothing', () {
    test('the categories', () {
      final cases = <String, bool Function(User?)>{
        ReportsAccess.salesView: ReportsAccess.canViewSales,
        ReportsAccess.staffView: ReportsAccess.canViewStaff,
        ReportsAccess.dailyView: ReportsAccess.canViewDaily,
        ReportsAccess.taxesView: ReportsAccess.canViewTaxes,
        ReportsAccess.inventoryView: ReportsAccess.canViewInventory,
        ReportsAccess.financeView: ReportsAccess.canViewFinance,
        ReportsAccess.auditView: ReportsAccess.canViewAudit,
      };
      for (final e in cases.entries) {
        expect(e.value(_holding([e.key])), isTrue, reason: e.key);
        expect(e.value(_holding(['PERM_${e.key}'])), isTrue, reason: 'PERM_ prefix');
        expect(e.value(_holding(['REPORTS_VIEW'])), isFalse, reason: '${e.key}: REPORTS_VIEW was purged');
        for (final other in cases.keys.where((k) => k != e.key)) {
          expect(e.value(_holding([other])), isFalse, reason: '$other must not open ${e.key}');
        }
        expect(e.value(_holding(['COST_VIEW', 'SETTINGS_MANAGE'])), isFalse, reason: e.key);
        expect(e.value(null), isFalse);
      }
    });

    test('inventory also accepts INV_SUMMARY_VIEW, nothing else does', () {
      expect(ReportsAccess.canViewInventory(_holding(['INV_SUMMARY_VIEW'])), isTrue);
      expect(ReportsAccess.canExportInventory(_holding(['INV_SUMMARY_VIEW'])), isTrue);
      for (final f in [ReportsAccess.canViewSales, ReportsAccess.canViewStaff, ReportsAccess.canViewDaily, ReportsAccess.canViewTaxes,
        ReportsAccess.canViewFinance, ReportsAccess.canViewAudit, ReportsAccess.canViewProfit, ReportsAccess.canExportSales, ReportsAccess.canExportDaily]) {
        expect(f(_holding(['INV_SUMMARY_VIEW'])), isFalse);
      }
    });

    test('profit and cost: REPORTS_PROFIT_VIEW only - REPORTS_VIEW with COST_VIEW no longer, and never either alone', () {
      expect(ReportsAccess.canViewProfit(_holding(['REPORTS_PROFIT_VIEW'])), isTrue);
      expect(ReportsAccess.canViewProfit(_holding(['REPORTS_VIEW', 'COST_VIEW'])), isFalse);
      expect(ReportsAccess.canViewProfit(_holding(['REPORTS_VIEW'])), isFalse);
      expect(ReportsAccess.canViewProfit(_holding(['COST_VIEW'])), isFalse, reason: 'the old drawer showed these for COST_VIEW alone; the server refused');
      expect(ReportsAccess.canViewProfit(_holding(['REPORTS_FINANCE_VIEW', 'COST_VIEW'])), isFalse);
      expect(ReportsAccess.canViewProfit(_holding(['REPORTS_PROFIT_EXPORT'])), isFalse);
      expect(ReportsAccess.canExportProfit(_holding(['REPORTS_PROFIT_EXPORT'])), isTrue);
      expect(ReportsAccess.canExportProfit(_holding(['REPORTS_VIEW', 'COST_VIEW'])), isFalse);
      expect(ReportsAccess.canExportProfit(_holding(['REPORTS_VIEW'])), isFalse);
      expect(ReportsAccess.canExportProfit(_holding(['COST_VIEW'])), isFalse);
      expect(ReportsAccess.canExportProfit(_holding(['REPORTS_PROFIT_VIEW'])), isFalse, reason: 'viewing is not exporting');
    });

    test('exports: their own permission only (REPORTS_VIEW no longer exports); the category view does not export', () {
      expect(ReportsAccess.canExportSales(_holding(['REPORTS_SALES_EXPORT'])), isTrue);
      expect(ReportsAccess.canExportSales(_holding(['REPORTS_VIEW'])), isFalse);
      expect(ReportsAccess.canExportSales(_holding(['REPORTS_SALES_VIEW'])), isFalse);
      expect(ReportsAccess.canExportSales(_holding(['REPORTS_DAILY_EXPORT'])), isFalse);
      expect(ReportsAccess.canExportDaily(_holding(['REPORTS_DAILY_EXPORT'])), isTrue);
      expect(ReportsAccess.canExportDaily(_holding(['REPORTS_DAILY_VIEW'])), isFalse);
      expect(ReportsAccess.canExportInventory(_holding(['REPORTS_INVENTORY_EXPORT'])), isTrue);
      expect(ReportsAccess.canExportInventory(_holding(['REPORTS_INVENTORY_VIEW'])), isFalse);
    });

    test('the hub: any category view; an export alone, COST_VIEW alone, INV_SUMMARY_VIEW alone or the purged REPORTS_VIEW do not open it', () {
      for (final p in ['REPORTS_SALES_VIEW', 'REPORTS_STAFF_VIEW', 'REPORTS_DAILY_VIEW', 'REPORTS_TAXES_VIEW', 'REPORTS_INVENTORY_VIEW',
        'REPORTS_FINANCE_VIEW', 'REPORTS_PROFIT_VIEW', 'REPORTS_AUDIT_VIEW']) {
        expect(ReportsAccess.canOpenHub(_holding([p])), isTrue, reason: p);
      }
      for (final p in ['REPORTS_SALES_EXPORT', 'REPORTS_DAILY_EXPORT', 'REPORTS_INVENTORY_EXPORT', 'REPORTS_PROFIT_EXPORT', 'COST_VIEW', 'INV_SUMMARY_VIEW',
        'OWNER_REPORT_VIEW', 'EXPENSE_VIEW', 'REPORTS_VIEW']) {
        expect(ReportsAccess.canOpenHub(_holding([p])), isFalse, reason: p);
      }
    });
  });

  // ───────────────────────────── the hub ─────────────────────────────

  group('the Reports Hub shows a tile only to who may open it', () {
    Future<void> pumpHub(WidgetTester tester, List<String> permissions) => _pump(tester, const ReportsHubScreen(), permissions);

    Finder tile(String title) => find.text(title);

    List<String> shown() => [
          for (final e in {
            'summary': _l10n.reportsSalesSummary,
            'item': _l10n.reportsSalesByItem,
            'category': _l10n.reportsSalesByCategory,
            'cashier': _l10n.cashierPerformanceTitle,
            'payment': _l10n.reportsSalesByPaymentType,
            'receipts': _l10n.navReceipts,
            'modifier': _l10n.reportsHubSalesByModifierTitle,
            'discounts': _l10n.reportsDiscounts,
            'taxes': _l10n.reportsTaxes,
            'x': _l10n.xReportTitle,
            'z': _l10n.zReportTitle,
            'daily': _l10n.reportsHubDailyReportTitle,
            'top': _l10n.reportsHubTopProductsTitle,
            'monthly': _l10n.reportsHubMonthlySalesTitle,
            'stock': _l10n.reportsHubStockMovementsTitle,
            'pnl': _l10n.reportsProfitLossTitle,
            'income': _l10n.reportsIncomeTitle,
            'cogs': _l10n.reportsCogsTitle,
            'expenses': _l10n.financeExpensesTitle,
            'otherIncome': _l10n.financeOtherIncomeTitle,
            'purchaseCost': _l10n.reportsPurchaseCostTitle,
          }.entries)
            if (find.text(e.value).evaluate().isNotEmpty) e.key,
        ];

    testWidgets('the purged REPORTS_VIEW (alone, or with COST_VIEW) opens no tile at all', (tester) async {
      await pumpHub(tester, ['REPORTS_VIEW']);
      expect(shown(), isEmpty);
      await pumpHub(tester, ['REPORTS_VIEW', 'COST_VIEW']);
      expect(shown(), isEmpty);
    });

    testWidgets('every category view together: every report tile but the profit and cost ones and the X report', (tester) async {
      await pumpHub(tester, ['REPORTS_SALES_VIEW', 'REPORTS_STAFF_VIEW', 'REPORTS_DAILY_VIEW', 'REPORTS_TAXES_VIEW', 'REPORTS_INVENTORY_VIEW', 'REPORTS_FINANCE_VIEW', 'REPORTS_AUDIT_VIEW']);
      expect(shown(), ['summary', 'item', 'category', 'cashier', 'payment', 'receipts', 'modifier', 'discounts', 'taxes', 'daily', 'top', 'monthly', 'stock', 'income']);
    });

    testWidgets('REPORTS_PROFIT_VIEW alone: exactly the three profit and cost tiles', (tester) async {
      await pumpHub(tester, ['REPORTS_PROFIT_VIEW']);
      expect(shown(), ['pnl', 'cogs', 'purchaseCost']);
    });

    testWidgets('COST_VIEW alone opens nothing (and an empty hub draws no section header)', (tester) async {
      await pumpHub(tester, ['COST_VIEW']);
      expect(shown(), isEmpty);
      for (final header in [_l10n.reportsHubSalesReportsSection, _l10n.reportsHubOtherReportsSection, _l10n.reportsHubPerformanceSection, _l10n.reportsHubProfitCostSection]) {
        expect(find.text(header), findsNothing, reason: header);
      }
    });

    testWidgets('REPORTS_TAXES_VIEW alone: only the Taxes tile, and only its section header', (tester) async {
      await pumpHub(tester, ['REPORTS_TAXES_VIEW']);
      expect(shown(), ['taxes']);
      expect(find.text(_l10n.reportsHubSalesReportsSection), findsOneWidget);
      expect(find.text(_l10n.reportsHubOtherReportsSection), findsNothing);
      expect(find.text(_l10n.reportsHubProfitCostSection), findsNothing);
    });

    testWidgets('REPORTS_SALES_VIEW: the sales tiles, top products and monthly - not cashier, discounts, taxes or daily', (tester) async {
      await pumpHub(tester, ['REPORTS_SALES_VIEW']);
      expect(shown(), ['summary', 'item', 'category', 'payment', 'receipts', 'modifier', 'top', 'monthly']);
    });

    testWidgets('REPORTS_STAFF_VIEW: cashier performance and discounts', (tester) async {
      await pumpHub(tester, ['REPORTS_STAFF_VIEW']);
      expect(shown(), ['cashier', 'discounts']);
    });

    testWidgets('REPORTS_DAILY_VIEW: the Daily Report', (tester) async {
      await pumpHub(tester, ['REPORTS_DAILY_VIEW']);
      expect(shown(), ['daily']);
    });

    testWidgets('REPORTS_INVENTORY_VIEW and the legacy INV_SUMMARY_VIEW: stock movements', (tester) async {
      await pumpHub(tester, ['REPORTS_INVENTORY_VIEW']);
      expect(shown(), ['stock']);
      await pumpHub(tester, ['INV_SUMMARY_VIEW']);
      expect(shown(), ['stock']);
      expect(tile(_l10n.navInventory), findsOneWidget);
    });

    testWidgets('REPORTS_FINANCE_VIEW: the income report only (the expenses keep their own permission)', (tester) async {
      await pumpHub(tester, ['REPORTS_FINANCE_VIEW']);
      expect(shown(), ['income']);
      await pumpHub(tester, ['REPORTS_FINANCE_VIEW', 'FINANCE_EXPENSES_VIEW', 'FINANCE_INCOME_VIEW']);
      expect(shown(), ['income', 'expenses', 'otherIncome']);
      await pumpHub(tester, ['REPORTS_FINANCE_VIEW', 'EXPENSE_VIEW']);
      expect(shown(), ['income'], reason: 'the purged EXPENSE_VIEW opens no expenses tile');
    });

    testWidgets('the X and Z reports follow Shifts & Cash, not the reports permissions', (tester) async {
      await pumpHub(tester, ['SHIFTS_XREPORT_VIEW', 'SHIFTS_ZREPORT_VIEW']);
      expect(shown(), ['x', 'z']);
    });

    testWidgets('a user with no report permission sees an empty hub', (tester) async {
      await pumpHub(tester, ['SETTINGS_TAX_VIEW']);
      expect(shown(), isEmpty);
    });
  });

  // ───────────────────────────── the export buttons ─────────────────────────────

  group('Print / PDF / CSV / Download buttons need the family\'s export permission', () {
    final Finder print = find.byKey(const ValueKey('report-print'));

    testWidgets('Sales screens: Print is offered with REPORTS_SALES_EXPORT, and gone with the view alone or the purged REPORTS_VIEW', (tester) async {
      final screens = <Widget>[
        const SalesSummaryReportScreen(),
        const CategoryPerformanceScreen(),
        const PaymentMixScreen(),
        const DiscountsScreen(),
        const CashierPerformanceScreen(),
      ];
      for (final screen in screens) {
        await _pump(tester, screen, ['REPORTS_SALES_VIEW', 'REPORTS_STAFF_VIEW']);
        expect(print, findsNothing, reason: '${screen.runtimeType} with the view only');
        expect(find.byIcon(Icons.refresh), findsOneWidget, reason: 'the screen itself is still there');
        await _pump(tester, screen, ['REPORTS_SALES_VIEW', 'REPORTS_SALES_EXPORT']);
        expect(print, findsOneWidget, reason: '${screen.runtimeType} with the export permission');
        await _pump(tester, screen, ['REPORTS_VIEW']);
        expect(print, findsNothing, reason: '${screen.runtimeType}: REPORTS_VIEW was purged');
        await _pump(tester, screen, ['REPORTS_DAILY_EXPORT', 'REPORTS_INVENTORY_EXPORT', 'REPORTS_PROFIT_EXPORT']);
        expect(print, findsNothing, reason: '${screen.runtimeType}: another family\'s export is not the sales export');
      }
    });

    testWidgets('Stock movements: Print needs REPORTS_INVENTORY_EXPORT or INV_SUMMARY_VIEW (REPORTS_VIEW no longer)', (tester) async {
      await _pump(tester, const StockMovementScreen(), ['REPORTS_INVENTORY_VIEW']);
      expect(print, findsNothing);
      await _pump(tester, const StockMovementScreen(), ['REPORTS_VIEW']);
      expect(print, findsNothing);
      for (final p in ['REPORTS_INVENTORY_EXPORT', 'INV_SUMMARY_VIEW']) {
        await _pump(tester, const StockMovementScreen(), [p]);
        expect(print, findsOneWidget, reason: p);
      }
      await _pump(tester, const StockMovementScreen(), ['REPORTS_SALES_EXPORT']);
      expect(print, findsNothing);
    });

    testWidgets('Daily Report: the whole print / export bar (80 mm, A4, CSV, PDF) needs REPORTS_DAILY_EXPORT', (tester) async {
      final keys = ['daily-report-print-80mm', 'daily-report-print-a4', 'daily-report-export-csv', 'daily-report-export-pdf'];
      await _pump(tester, const DailyReportScreen(), ['REPORTS_DAILY_VIEW']);
      await tester.pump(const Duration(seconds: 1));
      for (final k in keys) {
        expect(find.byKey(ValueKey(k)), findsNothing, reason: '$k with the view only');
      }
      expect(find.byKey(const ValueKey('daily-report-no-export')), findsOneWidget);
      for (final p in ['REPORTS_DAILY_EXPORT']) {
        await _pump(tester, const DailyReportScreen(), ['REPORTS_DAILY_VIEW', p]);
        await tester.pump(const Duration(seconds: 1));
        for (final k in keys) {
          expect(find.byKey(ValueKey(k)), findsOneWidget, reason: '$k with $p');
        }
      }
      await _pump(tester, const DailyReportScreen(), ['REPORTS_DAILY_VIEW', 'REPORTS_SALES_EXPORT']);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('daily-report-export-csv')), findsNothing, reason: 'the sales export is not the daily export');
    });

    testWidgets('Profit and cost screens: Print and PDF need REPORTS_PROFIT_EXPORT (REPORTS_VIEW with COST_VIEW no longer)', (tester) async {
      final buttons = [find.byKey(const ValueKey('export-print')), find.byKey(const ValueKey('export-pdf'))];
      for (final perms in <List<String>>[
        ['REPORTS_PROFIT_VIEW'],
        ['REPORTS_VIEW'],
        ['REPORTS_VIEW', 'COST_VIEW'],
        ['COST_VIEW'],
        ['REPORTS_SALES_EXPORT', 'REPORTS_DAILY_EXPORT', 'REPORTS_INVENTORY_EXPORT'],
      ]) {
        await _pump(tester, const CogsReportScreen(), perms);
        for (final b in buttons) {
          expect(b, findsNothing, reason: perms.join('+'));
        }
      }
      for (final perms in <List<String>>[
        ['REPORTS_PROFIT_VIEW', 'REPORTS_PROFIT_EXPORT'],
      ]) {
        await _pump(tester, const CogsReportScreen(), perms);
        for (final b in buttons) {
          expect(b, findsOneWidget, reason: perms.join('+'));
        }
      }
    });
  });
}
