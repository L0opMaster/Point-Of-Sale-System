import 'package:admin_panel_flutter_web/core/auth/session_provider.dart';
import 'package:admin_panel_flutter_web/core/auth/session_store.dart';
import 'package:admin_panel_flutter_web/features/shell/admin_router.dart';
import 'package:admin_panel_flutter_web/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('AdminRouteInformationParser', () {
    const parser = AdminRouteInformationParser();

    test('parses known NavRegistry routes and maps root or unknown paths to empty string', () async {
      expect(await parser.parseRouteInformation(RouteInformation(uri: Uri.parse('/shift-history'))), 'shift-history');
      expect(await parser.parseRouteInformation(RouteInformation(uri: Uri.parse('/report-sales-summary/'))), 'report-sales-summary');
      expect(await parser.parseRouteInformation(RouteInformation(uri: Uri.parse('/'))), '');
      expect(await parser.parseRouteInformation(RouteInformation(uri: Uri.parse('/unknown-route'))), '');
    });

    test('restores route names back to browser URL paths', () {
      expect(parser.restoreRouteInformation('shift-history').uri.path, '/shift-history');
      expect(parser.restoreRouteInformation('').uri.path, '/');
    });
  });

  group('AdminPanelApp URL routing', () {
    Future<void> pumpAtUrl(
      WidgetTester tester, {
      required String initialPath,
      List<String> permissions = ownerPermissions,
    }) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.binding.platformDispatcher.defaultRouteNameTestValue = initialPath;
      addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);

      final backend = FakeBackend({
        ...backendRoutes(permissions: permissions),
        '/api/shifts/history': const <Object>[],
      });
      final store = MemorySessionStore(SavedSession(validToken, userJson(permissions: permissions)));
      await tester.pumpWidget(ProviderScope(
        overrides: [authServiceProvider.overrideWithValue(authWith(backend, store))],
        child: const AdminPanelApp(),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('reloading / deep-linking to /shift-history opens Shift History after session restore', (tester) async {
      await pumpAtUrl(tester, initialPath: '/shift-history');
      expect(tester.widget<Text>(find.byKey(const ValueKey('page-title'))).data, 'Shift History');
    });

    testWidgets('deep-linking to a route the user lacks permission for falls back to their landing page', (tester) async {
      await pumpAtUrl(tester, initialPath: '/useraccount', permissions: const ['REPORTS_SALES_VIEW']);
      expect(tester.widget<Text>(find.byKey(const ValueKey('page-title'))).data, 'Global Dashboard');
    });

    testWidgets('navigating via UI updates router configuration and browser Back returns to previous route', (tester) async {
      await pumpAtUrl(tester, initialPath: '/');
      expect(tester.widget<Text>(find.byKey(const ValueKey('page-title'))).data, 'Global Dashboard');

      await tester.tap(find.byKey(const ValueKey('dashboard-tile-sales')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const ValueKey('page-title'))).data, 'Sales Summary');

      final Router<Object> router = tester.widget<Router<Object>>(find.byType(Router<Object>));
      final delegate = router.routerDelegate as AdminRouterDelegate;
      expect(delegate.currentConfiguration, 'report-sales-summary');

      // Simulate browser Back button returning to /home
      await delegate.setNewRoutePath('home');
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const ValueKey('page-title'))).data, 'Global Dashboard');
      expect(delegate.currentConfiguration, 'home');
    });
  });
}
