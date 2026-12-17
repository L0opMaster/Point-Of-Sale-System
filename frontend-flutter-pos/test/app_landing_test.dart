// Phase F: where each user lands after sign-in, and the route guard (a page the user may not open shows "No access", whether it is pushed
// by name or swapped in inside the drawer shell).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/app_routes.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/navigation/register_navigation.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/features/home/app_landing.dart';
import 'package:frontend_flutter_pos/features/home/screens/no_access_screen.dart';
import 'package:frontend_flutter_pos/features/home/widgets/route_guard.dart';
import 'package:frontend_flutter_pos/features/pos/screens/drawer_permissions.dart';
import 'package:frontend_flutter_pos/features/pos/screens/drawer_shell.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

User _user(String role, [List<String>? permissions]) => User(
      id: 1,
      email: '${role.toLowerCase()}@kaknnea.local',
      fullName: role,
      roles: [role],
      permissions: permissions ?? kRolePermissions[role],
    );

/// The tier and landing route the providers compute for [user] (with the server's all-stores flag [allStores]).
(AppTier, String) _landing(User? user, {bool allStores = false}) {
  final container = ProviderContainer(overrides: [
    currentUserProvider.overrideWithValue(user),
    storePolicyProvider.overrideWith((ref) => StorePolicy(allStoresAccess: allStores)),
  ]);
  addTearDown(container.dispose);
  return (container.read(appTierProvider), container.read(landingRouteProvider));
}

void main() {
  group('every route is guarded', () {
    test('every shell route (and the Register) has a rule in DrawerPermissions', () {
      final unmapped = [
        for (final name in [...shellRoutes.keys, RegisterNavigation.registerRoute])
          if (!DrawerPermissions.route.containsKey(name.substring(1)) && !DrawerPermissions.everyone.contains(name.substring(1))) name,
      ];
      expect(unmapped, isEmpty, reason: 'a page without a rule would be refused to everyone; map it on purpose');
    });

    test('the guarded routes are exactly the shell routes', () {
      expect(guardedShellRoutes.keys, unorderedEquals(shellRoutes.keys));
      expect(shellRoutes.keys, containsAll(['/home', '/no-access']));
    });
  });

  group('AppTier and the landing route (permissions and the server\'s all-stores flag; no role name)', () {
    test('owner (all stores) -> top management, the Dashboard', () {
      expect(_landing(_user('OWNER'), allStores: true), (AppTier.topManagement, '/home'));
    });

    test('manager (one store) -> branch manager, the Dashboard', () {
      expect(_landing(_user('MANAGER')), (AppTier.branchManager, '/home'));
    });

    test('the same permissions with the all-stores flag -> top management', () {
      expect(_landing(_user('MANAGER'), allStores: true).$1, AppTier.topManagement);
    });

    test('accountant (reports and finance, no register) -> the Dashboard', () {
      expect(_landing(_user('ACCOUNTANT')), (AppTier.branchManager, '/home'));
    });

    test('cashier -> staff, the Register', () {
      expect(_landing(_user('CASHIER')), (AppTier.staff, '/pos'));
    });

    test('the all-stores flag alone does not make a cashier top management', () {
      expect(_landing(_user('CASHIER'), allStores: true), (AppTier.staff, '/pos'));
    });

    test('held tickets alone do not open the Dashboard (a cashier holds them)', () {
      expect(_landing(_user('X', ['DINING_TICKETS_VIEW', 'POS_REGISTER_VIEW'])).$2, '/pos');
    });

    test('a settings-only administrator lands on the first page of the drawer they may open, not on "No access"', () {
      final (tier, route) = _landing(_user('SYSTEM_ADMIN'));
      expect(tier, AppTier.none);
      expect(route, isNot('/no-access'));
      expect(RouteAccess.canOpen(_user('SYSTEM_ADMIN'), route), isTrue, reason: route);
    });

    test('someone who may open nothing lands on "No access"', () {
      expect(_landing(_user('X', ['POS_SALE'])), (AppTier.none, '/no-access'));
      expect(_landing(_user('X', const [])), (AppTier.none, '/no-access'));
      expect(_landing(null), (AppTier.none, '/no-access'));
    });
  });

  group('RouteAccess', () {
    test('follows the drawer rules', () {
      expect(RouteAccess.canOpen(_user('CASHIER'), '/pos'), isTrue);
      expect(RouteAccess.canOpen(_user('CASHIER'), '/home'), isFalse);
      expect(RouteAccess.canOpen(_user('CASHIER'), '/report-cogs'), isFalse);
      expect(RouteAccess.canOpen(_user('OWNER'), '/report-cogs'), isTrue);
      expect(RouteAccess.canOpen(_user('CASHIER'), '/no-access'), isTrue);
      expect(RouteAccess.canOpen(_user('CASHIER'), '/not-a-route'), isFalse);
    });

    test('setup exception: binding a device opens the device setup pages even without the registers view', () {
      final binder = _user('X', ['SHIFTS_REGISTERS_BIND_DEVICE']);
      expect(DrawerPermissions.canOpen(binder, 'register-device'), isFalse, reason: 'the drawer still hides it');
      expect(RouteAccess.canOpen(binder, '/register-device'), isTrue);
      expect(RouteAccess.canOpen(binder, '/stores-registers'), isTrue);
      expect(RouteAccess.canOpen(binder, '/report-cogs'), isFalse);
    });
  });

  group('onGenerateRoute guard', () {
    testWidgets('a page the user may not open opens the shell on "No access"; one they may open opens as asked', (tester) async {
      await tester.pumpWidget(const SizedBox());
      final context = tester.element(find.byType(SizedBox));
      DrawerShell shellFor(String name, User user) =>
          (generateShellRoute(RouteSettings(name: name), user)! as PageRouteBuilder<void>)
              .pageBuilder(context, kAlwaysCompleteAnimation, kAlwaysCompleteAnimation) as DrawerShell;

      expect(shellFor('/report-cogs', _user('CASHIER')).initialRoute, '/no-access');
      expect(shellFor('/report-cogs', _user('OWNER')).initialRoute, '/report-cogs');
      expect(shellFor('/home', _user('CASHIER')).initialRoute, '/no-access');
      expect(shellFor('/home', _user('MANAGER')).initialRoute, '/home');
      expect(generateShellRoute(const RouteSettings(name: '/not-a-route'), _user('OWNER')), isNull);
      final easyModeOwner = User(
        id: 1,
        email: 'owner@kaknnea.local',
        fullName: 'Owner',
        roles: const ['OWNER'],
        permissions: kRolePermissions['OWNER'],
        showPosDeviceControls: false,
      );
      expect(shellFor('/register-device', easyModeOwner).initialRoute, '/no-access');
      expect(shellFor('/devices', easyModeOwner).initialRoute, '/no-access');
    });
  });

  group('RouteGuard (pages swapped inside the shell)', () {
    Future<void> pump(WidgetTester tester, User user, String route) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [currentUserProvider.overrideWithValue(user)],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: RouteGuard(route: route, child: const Scaffold(body: Text('THE PAGE'))),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('shows the page to a user who may open it', (tester) async {
      await pump(tester, _user('OWNER'), '/report-cogs');
      expect(find.text('THE PAGE'), findsOneWidget);
      expect(find.byType(NoAccessScreen), findsNothing);
    });

    testWidgets('shows "No access" (with a way to the start page and Logout) to anyone else', (tester) async {
      await pump(tester, _user('CASHIER'), '/report-cogs');
      expect(find.text('THE PAGE'), findsNothing);
      expect(find.byType(NoAccessScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('no-access-go-start')), findsOneWidget);
      expect(find.byKey(const ValueKey('no-access-logout')), findsOneWidget);
    });

    testWidgets('a user with no page at all gets no start-page button', (tester) async {
      await pump(tester, _user('X', const ['POS_SALE']), '/report-cogs');
      expect(find.byType(NoAccessScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('no-access-go-start')), findsNothing);
    });

    test('RouteAccess obeys module gates on setup routes', () {
      const noModules = User(
        id: 1,
        email: 'o@k',
        fullName: 'O',
        roles: ['OWNER'],
        permissions: ['SHIFTS_REGISTERS_VIEW', 'SHIFTS_REGISTERS_MANAGE', 'SHIFTS_REGISTERS_BIND_DEVICE'],
        enabledModules: [],
      );
      expect(RouteAccess.canOpen(noModules, '/register-device', showPosDeviceControls: true), isFalse);
      expect(RouteAccess.canOpen(noModules, '/devices', showPosDeviceControls: true), isFalse);
      expect(RouteAccess.canOpen(noModules, '/stores-registers', showPosDeviceControls: true), isFalse);

      const branchesOnly = User(
        id: 1,
        email: 'o@k',
        fullName: 'O',
        roles: ['OWNER'],
        permissions: ['SHIFTS_REGISTERS_VIEW'],
        enabledModules: ['SELF_SERVICE_BRANCHES'],
      );
      expect(RouteAccess.canOpen(branchesOnly, '/stores-registers', showPosDeviceControls: true), isTrue);
      expect(RouteAccess.canOpen(branchesOnly, '/devices', showPosDeviceControls: true), isFalse);
    });
  });
}
