// Phase G: the Dashboard (`/home`) - built only from existing endpoints, each tile behind its endpoint's permission, the Global Dashboard
// following top management's store switcher, a branch manager reading their locked store, and "Open Register" for dual-role managers.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/currency_utils.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/navigation/register_navigation.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/currency_provider.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/providers/store_context_provider.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/features/finance/models/finance_models.dart';
import 'package:frontend_flutter_pos/features/finance/services/finance_service.dart';
import 'package:frontend_flutter_pos/features/home/screens/home_dashboard_screen.dart';
import 'package:frontend_flutter_pos/features/inventory/services/inventory_all_stores_service.dart';
import 'package:frontend_flutter_pos/features/pos/models/shift_model.dart';
import 'package:frontend_flutter_pos/features/pos/screens/drawer_shell.dart';
import 'package:frontend_flutter_pos/features/pos/services/held_ticket_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/shift_service.dart';
import 'package:frontend_flutter_pos/features/reports/models/report_models.dart';
import 'package:frontend_flutter_pos/features/reports/services/report_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

final _l10n = AppLocalizationsEn();

User _user(String role, [List<String>? permissions]) => User(
      id: 7,
      email: '${role.toLowerCase()}@kaknnea.local',
      fullName: role,
      roles: [role],
      permissions: permissions ?? kRolePermissions[role],
    );

/// The store scope each read went out with (what StoreScopedReads adds to the request on the real ApiService).
class _Scope {
  _Scope() : store = StoreScopedReads.switcherStoreId, all = StoreScopedReads.allStoresView;
  final int? store;
  final bool all;
}

class _FakeReports extends Fake implements ReportService {
  final salesCalls = <_Scope>[];
  final purchaseCalls = <_Scope>[];
  bool failSales = false;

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
    salesCalls.add(_Scope());
    if (failSales) throw Exception('boom');
    return SalesSummaryReportResponse(totals: SalesSummaryTotals(totalSales: 1234.5, orders: 3));
  }

  @override
  Future<PurchaseSummaryReport> purchaseSummary({required String from, required String to, int? storeId}) async {
    purchaseCalls.add(_Scope());
    return const PurchaseSummaryReport(purchaseOrders: 2, receivedValue: 80);
  }
}

class _FakeAllStores extends Fake implements InventoryAllStoresService {
  int calls = 0;

  @override
  Future<PurchaseSummaryReport> allPurchaseSummary({required String from, required String to}) async {
    calls++;
    return const PurchaseSummaryReport(purchaseOrders: 9, receivedValue: 900);
  }
}

class _FakeShifts extends Fake implements ShiftService {
  int listCalls = 0;

  Shift _shift(int id, String status) => Shift(id: id, status: status, startTime: DateTime(2026, 10, 29, 8), openingFloat: 0);

  @override
  Future<List<Shift>> listShifts({int? storeId}) async {
    listCalls++;
    return [_shift(1, 'OPEN'), _shift(2, 'OPEN'), _shift(3, 'CLOSED')];
  }

  @override
  Future<List<Shift>> getPendingApproval() async => [_shift(4, 'PENDING_APPROVAL')];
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
    // a draft never counts
    return kind == FinanceKind.expense ? [e(30), e(20), e(999, 'DRAFT')] : [e(5)];
  }
}

class _Fakes {
  final reports = _FakeReports();
  final allStores = _FakeAllStores();
  final shifts = _FakeShifts();
}

Future<_Fakes> _pump(
  WidgetTester tester,
  User user, {
  bool allStoresAccess = false,
  _Fakes? fakes,
  List<String>? shown,
  List<String>? pushed,
}) async {
  SharedPreferences.setMockInitialValues({});
  final f = fakes ?? _Fakes();
  tester.view.physicalSize = const Size(1280, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      currentUserProvider.overrideWithValue(user),
      storePolicyProvider.overrideWith((ref) => StorePolicy(allStoresAccess: allStoresAccess)),
      currencyCodeProvider.overrideWith((ref) async => 'USD'),
      reportServiceProvider.overrideWithValue(f.reports),
      inventoryAllStoresServiceProvider.overrideWithValue(f.allStores),
      shiftServiceProvider.overrideWithValue(f.shifts),
      heldTicketServiceProvider.overrideWithValue(_FakeHeld()),
      financeServiceProvider.overrideWithValue(_FakeFinance()),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      onGenerateRoute: (s) {
        pushed?.add(s.name!);
        return MaterialPageRoute<void>(settings: s, builder: (_) => Scaffold(body: Text('ROUTE ${s.name}')));
      },
      home: DrawerShellScope(
        route: '/home',
        show: (r) => shown?.add(r),
        open: (_) {},
        setPageBack: (_) {},
        child: const HomeDashboardScreen(),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return f;
}

ProviderContainer _container(WidgetTester tester) => ProviderScope.containerOf(tester.element(find.byType(HomeDashboardScreen)));

bool _tile(String id) => find.byKey(ValueKey('dashboard-tile-$id')).evaluate().isNotEmpty;

void main() {
  tearDown(() {
    StoreScopedReads.reset();
    RegisterNavigation.rootRoute = null;
  });

  testWidgets('branch manager: the Store Dashboard of their store, every tile their permissions allow, with real figures', (tester) async {
    await _pump(tester, _user('MANAGER'));
    expect(find.text(_l10n.dashboardStoreTitle), findsOneWidget);
    expect(find.byKey(const ValueKey('dashboard-global-subtitle')), findsNothing);
    for (final id in ['sales', 'shifts', 'held', 'purchases', 'finance']) {
      expect(_tile(id), isTrue, reason: id);
    }
    expect(find.text(formatAmount(1234.5, 'USD')), findsOneWidget);
    expect(find.text(_l10n.dashboardOrdersCount(3)), findsOneWidget);
    expect(find.text('2'), findsOneWidget, reason: 'two of the three shifts are open');
    expect(find.text(_l10n.dashboardPendingApprovals(1)), findsOneWidget);
    expect(find.text('4'), findsOneWidget, reason: 'held tickets');
    expect(find.text(_l10n.dashboardExpensesLine(formatAmount(50, 'USD'))), findsOneWidget, reason: 'the draft is left out');
    expect(find.text(_l10n.dashboardIncomeLine(formatAmount(5, 'USD'))), findsOneWidget);
  });

  testWidgets('a branch manager cannot widen the scope: every read goes out with no switcher store and never "All stores"', (tester) async {
    final f = await _pump(tester, _user('MANAGER'));
    // the switcher is top management's only; a locked user's reads carry their device / picked store (added by StoreScopedReads)
    _container(tester).read(storeContextProvider.notifier).selectAllStores();
    await tester.pumpAndSettle();
    expect(f.reports.salesCalls.every((c) => !c.all && c.store == null), isTrue);
    expect(find.text(_l10n.dashboardStoreTitle), findsOneWidget);
  });

  testWidgets('dual-role manager: "Open Register" opens the Register over the Dashboard', (tester) async {
    RegisterNavigation.rootRoute = '/home';
    final pushed = <String>[];
    await _pump(tester, _user('MANAGER'), pushed: pushed);
    await tester.tap(find.byKey(const ValueKey('dashboard-open-register-button')));
    await tester.pumpAndSettle();
    expect(pushed, ['/pos']);
  });

  testWidgets('accountant: reports and finance only - no register button, no shifts or held tickets', (tester) async {
    await _pump(tester, _user('ACCOUNTANT'));
    expect(find.byKey(const ValueKey('dashboard-open-register')), findsNothing);
    expect(_tile('sales'), isTrue);
    expect(_tile('purchases'), isTrue);
    expect(_tile('finance'), isTrue);
    expect(_tile('shifts'), isFalse);
    expect(_tile('held'), isFalse);
  });

  testWidgets('each tile needs its own view: only sales', (tester) async {
    await _pump(tester, _user('X', ['REPORTS_SALES_VIEW']));
    expect([for (final id in ['sales', 'shifts', 'held', 'purchases', 'finance']) if (_tile(id)) id], ['sales']);
  });

  testWidgets('pending approvals are counted only for whoever decides them', (tester) async {
    await _pump(tester, _user('X', ['SHIFTS_HISTORY_VIEW']));
    expect(_tile('shifts'), isTrue);
    expect(find.text(_l10n.dashboardPendingApprovals(1)), findsNothing);
  });

  testWidgets('a failing read marks its own tile only', (tester) async {
    final f = _Fakes()..reports.failSales = true;
    await _pump(tester, _user('MANAGER'), fakes: f);
    expect(find.descendant(of: find.byKey(const ValueKey('dashboard-tile-sales')), matching: find.text(_l10n.dashboardTileFailed)), findsOneWidget);
    expect(find.text('4'), findsOneWidget, reason: 'the held tickets tile still shows');
  });

  testWidgets('a tile opens its details page in the shell', (tester) async {
    final shown = <String>[];
    await _pump(tester, _user('MANAGER'), shown: shown);
    await tester.tap(find.byKey(const ValueKey('dashboard-tile-sales')));
    await tester.tap(find.byKey(const ValueKey('dashboard-tile-held')));
    expect(shown, ['/report-sales-summary', '/open-tickets']);
  });

  group('top management: the Global Dashboard follows the store switcher', () {
    testWidgets('"All stores" turns it into the Global Dashboard; picking a store turns it back and reloads for that store', (tester) async {
      final f = await _pump(tester, _user('OWNER'), allStoresAccess: true);
      final store = _container(tester).read(storeContextProvider.notifier);

      store.select(3);
      await tester.pumpAndSettle();
      expect(find.text(_l10n.dashboardStoreTitle), findsOneWidget);
      expect(f.reports.salesCalls.last.store, 3);
      expect(f.reports.salesCalls.last.all, isFalse);

      final salesBefore = f.reports.salesCalls.length;
      store.selectAllStores();
      await tester.pumpAndSettle();
      expect(find.text(_l10n.dashboardGlobalTitle), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-global-subtitle')), findsOneWidget);
      expect(f.reports.salesCalls.length, greaterThan(salesBefore), reason: 'the switch reloads the tiles');
      expect(f.reports.salesCalls.last.all, isTrue, reason: 'every store added up');
      expect(f.allStores.calls, greaterThan(0), reason: 'purchasing asks for every store explicitly');
      // shifts and held tickets belong to one store: left out, with a hint
      expect(_tile('shifts'), isFalse);
      expect(_tile('held'), isFalse);
      expect(find.byKey(const ValueKey('dashboard-pick-store-hint')), findsOneWidget);
      expect(find.text(formatAmount(900, 'USD')), findsOneWidget);

      store.select(5);
      await tester.pumpAndSettle();
      expect(find.text(_l10n.dashboardStoreTitle), findsOneWidget);
      expect(f.reports.salesCalls.last.store, 5);
      expect(f.reports.salesCalls.last.all, isFalse);
      expect(_tile('shifts'), isTrue);
    });

    testWidgets('"Open Register" from the Global Dashboard leaves "All stores" first (selling is one store)', (tester) async {
      RegisterNavigation.rootRoute = '/home';
      final pushed = <String>[];
      await _pump(tester, _user('OWNER'), allStoresAccess: true, pushed: pushed);
      final container = _container(tester);
      container.read(storeContextProvider.notifier)
        ..select(2)
        ..selectAllStores();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('dashboard-open-register-button')));
      await tester.pumpAndSettle();
      expect(container.read(storeContextProvider).allStores, isFalse);
      expect(container.read(storeContextProvider).selectedId, 2);
      expect(pushed, ['/pos']);
    });
  });
}
