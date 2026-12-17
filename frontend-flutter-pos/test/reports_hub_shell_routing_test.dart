// Every card of the Reports hub opens its report INSIDE the drawer shell (a sub-page with a back arrow), so the shell's store bar is on it,
// and every one of those routes is registered with the shell (app_routes.dart).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/app_routes.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/models/permitted_store.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/company_provider.dart';
import 'package:frontend_flutter_pos/core/providers/my_stores_provider.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/features/pos/screens/drawer_permissions.dart';
import 'package:frontend_flutter_pos/features/pos/screens/drawer_shell.dart';
import 'package:frontend_flutter_pos/features/reports/screens/reports_hub_screen.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';

final AppLocalizationsEn l10n = AppLocalizationsEn();

/// (card title, the shell route its card opens) - in the order of the hub.
final List<(String, String)> hubCards = [
  (l10n.reportsSalesSummary, '/report-sales-summary'),
  (l10n.reportsSalesByItem, '/report-sales-by-item'),
  (l10n.reportsSalesByCategory, '/report-sales-by-category'),
  (l10n.cashierPerformanceTitle, '/report-sales-by-employee'),
  (l10n.reportsSalesByPaymentType, '/report-sales-by-payment-type'),
  (l10n.navReceipts, '/report-receipts'),
  (l10n.reportsHubSalesByModifierTitle, '/report-sales-by-modifier'),
  (l10n.reportsDiscounts, '/report-discounts'),
  (l10n.reportsTaxes, '/report-taxes'),
  (l10n.xReportTitle, '/report-x'),
  (l10n.zReportTitle, '/report-z'),
  (l10n.reportsHubDailyReportTitle, '/report-daily'),
  (l10n.reportsHubTopProductsTitle, '/report-top-products'),
  (l10n.reportsHubMonthlySalesTitle, '/report-monthly'),
  (l10n.reportsHubStockMovementsTitle, '/report-stock-movements'),
  (l10n.reportsProfitLossTitle, '/report-profit-loss'),
  (l10n.reportsIncomeTitle, '/report-income'),
  (l10n.reportsCogsTitle, '/report-cogs'),
  (l10n.financeExpensesTitle, '/expenses'),
  (l10n.financeOtherIncomeTitle, '/other-income'),
  (l10n.reportsPurchaseCostTitle, '/report-purchase-cost'),
];

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StoreScopedReads.reset();
  });

  test('every route a hub card opens is registered with the shell (app_routes.dart) and has a permission rule', () {
    for (final (_, route) in hubCards) {
      expect(shellRoutes.containsKey(route), isTrue, reason: '$route is not in the shell routes');
      expect(DrawerPermissions.route.containsKey(route.substring(1)), isTrue, reason: '$route has no permission rule');
    }
  });

  test('every hub route has a store-bar mode, and the Reports hub itself has none', () {
    for (final (_, route) in hubCards) {
      expect(DrawerShell.storeBarMode(route), isNot(StoreBarMode.none), reason: route);
    }
    expect(DrawerShell.storeBarMode('/reports'), StoreBarMode.none);
  });

  for (final (title, route) in hubCards) {
    testWidgets('the "$title" card opens $route inside the shell', (tester) async {
      tester.view.physicalSize = const Size(1600, 7000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = ProviderContainer(overrides: [
        companyProfileProvider.overrideWith((ref) async => {}),
        myStoresProvider.overrideWith((ref) async => const [PermittedStore(id: 1, name: 'Store 1'), PermittedStore(id: 2, name: 'Store 2')]),
        storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
        currentUserProvider.overrideWithValue(User(id: 1, email: 'u@k', fullName: 'U', roles: const ['OWNER'], permissions: kOwnerPermissions)),
      ]);
      addTearDown(c.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate],
          supportedLocales: const [Locale('en')],
          home: DrawerShell(initialRoute: '/reports', routes: {
            '/reports': (c) => const ReportsHubScreen(),
            for (final (_, r) in hubCards) r: (c) => Scaffold(body: Center(child: Text('PAGE $r'))),
          }),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text(title).first);
      await tester.pumpAndSettle();
      expect(find.text('PAGE $route'), findsOneWidget);
      // a sub-page of the shell: the store bar is there for an owner
      expect(find.byKey(const ValueKey('shell-store-bar')), findsOneWidget);
    });
  }
}
