// Phase I: the POS app's landing and Dashboard on the phone - managers and owners land on Home (the Dashboard), cashiers on Register,
// anyone else on More; the Dashboard is stacked cards, follows the store switcher ("All stores" = Global Dashboard) and offers
// "Open Register" to a manager who may also sell.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/config/currency_utils.dart';
import 'package:frontend_flutter_mobile_app/core/models/auth_models.dart';
import 'package:frontend_flutter_mobile_app/core/providers/auth_provider.dart';
import 'package:frontend_flutter_mobile_app/core/providers/currency_provider.dart';
import 'package:frontend_flutter_mobile_app/core/providers/me_provider.dart';
import 'package:frontend_flutter_mobile_app/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_mobile_app/features/finance/models/finance_models.dart';
import 'package:frontend_flutter_mobile_app/features/finance/services/finance_service.dart';
import 'package:frontend_flutter_mobile_app/features/home/app_landing.dart';
import 'package:frontend_flutter_mobile_app/features/home/screens/home_dashboard_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/models/shift_model.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/held_ticket_service.dart';
import 'package:frontend_flutter_mobile_app/features/pos/services/shift_service.dart';
import 'package:frontend_flutter_mobile_app/features/reports/models/report_models.dart';
import 'package:frontend_flutter_mobile_app/features/reports/services/report_service.dart';
import 'package:frontend_flutter_mobile_app/features/shell/app_shell.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';
import 'support/fake_backend.dart';

final _l10n = AppLocalizationsEn();

User _user(String role, [List<String>? permissions]) =>
    User(id: 2, email: '${role.toLowerCase()}@k', fullName: role, roles: [role], permissions: permissions ?? kRolePermissions[role]);

/// Whether each read went out as "All stores" (what StoreScopedReads uses to leave the store off the request).
class _FakeReports extends Fake implements ReportService {
  final allStoresCalls = <bool>[];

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
  }) async {
    allStoresCalls.add(StoreScopedReads.allStoresView);
    return SalesSummaryReportResponse(totals: SalesSummaryTotals(totalSales: 1234.5, orders: 3));
  }

  @override
  Future<PurchaseSummaryReport> purchaseSummary({required String from, required String to}) async =>
      const PurchaseSummaryReport(purchaseOrders: 2, receivedValue: 80);
}

class _FakeShifts extends Fake implements ShiftService {
  Shift _shift(int id, String status) => Shift(id: id, status: status, startTime: DateTime(2026, 10, 29, 8), openingFloat: 0);

  @override
  Future<List<Shift>> getShiftHistory() async =>
      [_shift(1, 'OPEN'), _shift(2, 'OPEN'), _shift(3, 'CLOSED'), _shift(4, 'PENDING_APPROVAL')];
}

class _FakeHeld extends Fake implements HeldTicketService {
  @override
  Future<List<Map<String, dynamic>>> fetchHeldTickets() async => [{}, {}, {}, {}];
}

class _FakeFinance extends Fake implements FinanceService {
  @override
  Future<List<FinanceEntry>> list(FinanceKind kind, {required String from, required String to}) async {
    FinanceEntry e(double amount, [String status = 'APPROVED']) =>
        FinanceEntry(date: from, categoryId: 1, description: 'x', amount: amount, status: status);
    return kind == FinanceKind.expense ? [e(30), e(20), e(999, 'DRAFT')] : [e(5)];
  }
}

(AppTier, String) _landing(User? user, {bool allStores = false}) {
  final container = ProviderContainer(overrides: [
    currentUserProvider.overrideWithValue(user),
    storePolicyProvider.overrideWith((ref) => StorePolicy(allStoresAccess: allStores)),
  ]);
  addTearDown(container.dispose);
  return (container.read(appTierProvider), container.read(landingRouteProvider));
}

Future<_FakeReports> _pumpDashboard(WidgetTester tester, User user,
    {bool allStores = false, int? storeCount, VoidCallback? onOpenRegister}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(390, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(StoreScopedReads.reset);
  final count = storeCount ?? (allStores ? 2 : 1);
  FakeBackend({
    '/api/users/me/stores': [
      for (var i = 1; i <= count; i++) {'id': i, 'name': 'Store $i', 'address': null},
    ],
  }, fallback: <Object>[]).install();
  final reports = _FakeReports();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      currentUserProvider.overrideWithValue(user),
      storePolicyProvider.overrideWith((ref) => StorePolicy(allStoresAccess: allStores)),
      currencyCodeProvider.overrideWith((ref) async => 'USD'),
      reportServiceProvider.overrideWithValue(reports),
      shiftServiceProvider.overrideWithValue(_FakeShifts()),
      heldTicketServiceProvider.overrideWithValue(_FakeHeld()),
      financeServiceProvider.overrideWithValue(_FakeFinance()),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: HomeDashboardScreen(onOpenRegister: onOpenRegister),
    ),
  ));
  await tester.pumpAndSettle();
  return reports;
}

Finder _tile(String id) => find.byKey(ValueKey('dashboard-tile-$id'));

void main() {
  group('AppTier and the landing tab (the POS app\'s rules)', () {
    test('owner (all stores) -> top management, Home', () => expect(_landing(_user('OWNER'), allStores: true), (AppTier.topManagement, '/home')));
    test('manager -> branch manager, Home', () => expect(_landing(_user('MANAGER')), (AppTier.branchManager, '/home')));
    test('accountant -> Home', () => expect(_landing(_user('ACCOUNTANT')).$2, '/home'));
    test('cashier -> staff, Register', () => expect(_landing(_user('CASHIER')), (AppTier.staff, '/pos')));
    test('the all-stores flag alone does not make a cashier top management', () {
      expect(_landing(_user('CASHIER'), allStores: true), (AppTier.staff, '/pos'));
    });
    test('a settings-only administrator -> More', () => expect(_landing(_user('SYSTEM_ADMIN')), (AppTier.none, '/more')));
    test('signed out -> none', () => expect(_landing(null).$1, AppTier.none));
  });

  group('the app opens on the landing tab', () {
    Future<String> openTab(WidgetTester tester, User user) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(412, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      FakeBackend({}, fallback: <Object>[]).install();
      await tester.pumpWidget(ProviderScope(
        overrides: [currentUserProvider.overrideWithValue(user), currencyCodeProvider.overrideWith((ref) async => 'USD')],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const AppShell(),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      return (bar.destinations[bar.selectedIndex] as NavigationDestination).label;
    }

    testWidgets('a manager opens on Home', (tester) async {
      expect(await openTab(tester, _user('MANAGER')), _l10n.navHome);
      expect(find.byType(HomeDashboardScreen), findsOneWidget);
    });

    testWidgets('a cashier opens on Register', (tester) async {
      expect(await openTab(tester, _user('CASHIER')), _l10n.posDrawerRegister);
    });

    testWidgets('"Open Register" on Home switches to the Register tab', (tester) async {
      await openTab(tester, _user('MANAGER'));
      await tester.tap(find.byKey(const ValueKey('dashboard-open-register-button')));
      await tester.pump(const Duration(milliseconds: 300));
      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect((bar.destinations[bar.selectedIndex] as NavigationDestination).label, _l10n.posDrawerRegister);
    });

    testWidgets('tapping the Register bottom-bar tab clears "All stores"', (tester) async {
      await openTab(tester, _user('OWNER'));
      final container = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
      container.read(allStoresViewProvider.notifier).state = true;
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text(_l10n.posDrawerRegister));
      await tester.pumpAndSettle();
      expect(container.read(allStoresViewProvider), isFalse);
    });
  });

  group('the Dashboard on a phone', () {
    testWidgets('branch manager: the Store Dashboard, every tile their permissions allow, stacked one per row', (tester) async {
      await _pumpDashboard(tester, _user('MANAGER'), onOpenRegister: () {});
      expect(find.text(_l10n.dashboardStoreTitle), findsOneWidget);
      final ids = ['sales', 'shifts', 'held', 'purchases', 'finance'];
      for (final id in ids) {
        await tester.ensureVisible(_tile(id));
        expect(_tile(id), findsOneWidget, reason: id);
      }
      await tester.pumpAndSettle();
      // stacked: every card spans the same column, each below the previous one
      final rects = [for (final id in ids) tester.getRect(_tile(id))];
      for (var i = 1; i < rects.length; i++) {
        expect(rects[i].left, rects[0].left);
        expect(rects[i].width, rects[0].width);
        expect(rects[i].top, greaterThan(rects[i - 1].top));
      }
      expect(rects[0].width, greaterThan(390 - 2 * 16 - 1), reason: 'full width of the phone, minus the padding');
      expect(find.text(formatAmount(1234.5, 'USD')), findsOneWidget);
      expect(find.text(_l10n.dashboardPendingApprovals(1)), findsOneWidget);
      expect(find.text(_l10n.dashboardExpensesLine(formatAmount(50, 'USD'))), findsOneWidget, reason: 'the draft is left out');
    });

    testWidgets('dual-role manager: "Open Register" calls the shell', (tester) async {
      var opened = 0;
      await _pumpDashboard(tester, _user('MANAGER'), onOpenRegister: () => opened++);
      await tester.tap(find.byKey(const ValueKey('dashboard-open-register-button')));
      expect(opened, 1);
    });

    testWidgets('accountant: no register button, no shifts or held tickets', (tester) async {
      await _pumpDashboard(tester, _user('ACCOUNTANT'), onOpenRegister: () {});
      expect(find.byKey(const ValueKey('dashboard-open-register')), findsNothing);
      expect(_tile('sales'), findsOneWidget);
      expect(_tile('shifts'), findsNothing);
      expect(_tile('held'), findsNothing);
    });

    testWidgets('top management on "All stores": the Global Dashboard, store-only tiles left out, reads go out for every store',
        (tester) async {
      final reports = await _pumpDashboard(tester, _user('OWNER'), allStores: true, onOpenRegister: () {});
      expect(find.text(_l10n.dashboardStoreTitle), findsOneWidget);
      expect(reports.allStoresCalls.last, isFalse);

      final container = ProviderScope.containerOf(tester.element(find.byType(HomeDashboardScreen)));
      container.read(allStoresViewProvider.notifier).state = true;
      await tester.pumpAndSettle();
      expect(find.text(_l10n.dashboardGlobalTitle), findsOneWidget);
      expect(_tile('shifts'), findsNothing);
      expect(_tile('held'), findsNothing);
      expect(find.byKey(const ValueKey('dashboard-pick-store-hint')), findsOneWidget);
      expect(reports.allStoresCalls.last, isTrue, reason: 'the switch reloads the tiles for every store');

      // "Open Register" leaves "All stores" (selling is one store)
      await tester.tap(find.byKey(const ValueKey('dashboard-open-register-button')));
      expect(container.read(allStoresViewProvider), isFalse);
    });

    testWidgets('a branch manager never gets the Global Dashboard, even with "All stores" set', (tester) async {
      await _pumpDashboard(tester, _user('MANAGER'), onOpenRegister: () {});
      final container = ProviderScope.containerOf(tester.element(find.byType(HomeDashboardScreen)));
      container.read(allStoresViewProvider.notifier).state = true;
      await tester.pumpAndSettle();
      expect(find.text(_l10n.dashboardStoreTitle), findsOneWidget);
      expect(_tile('shifts'), findsOneWidget);
    });

    testWidgets('an all-stores user with only one store stays on Store Dashboard even if "All stores" was set', (tester) async {
      await _pumpDashboard(tester, _user('OWNER'), allStores: true, storeCount: 1, onOpenRegister: () {});
      final container = ProviderScope.containerOf(tester.element(find.byType(HomeDashboardScreen)));
      container.read(allStoresViewProvider.notifier).state = true;
      await tester.pumpAndSettle();
      expect(find.text(_l10n.dashboardStoreTitle), findsOneWidget);
      expect(find.text(_l10n.dashboardGlobalTitle), findsNothing);
      expect(_tile('shifts'), findsOneWidget);
    });
  });
}
