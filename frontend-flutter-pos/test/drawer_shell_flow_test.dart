import 'fixtures/role_permissions.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:flutter/material.dart';
import 'package:frontend_flutter_pos/core/providers/store_context_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/models/permitted_store.dart';
import 'package:frontend_flutter_pos/core/providers/company_provider.dart';
import 'package:frontend_flutter_pos/core/providers/my_stores_provider.dart';
import 'package:frontend_flutter_pos/core/services/store_scoped_reads.dart';
import 'package:frontend_flutter_pos/features/pos/screens/_pos_drawer.dart';
import 'package:frontend_flutter_pos/features/pos/screens/drawer_shell.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

final _routes = <String, WidgetBuilder>{
  '/open-tickets': (c) => const Scaffold(body: Text('HELD PAGE')),
  '/report-sales-summary': (c) => const Scaffold(body: Text('SUMMARY PAGE')),
};

/// Scrolls the open drawer until [finder] is on screen (its four sections are taller than the test window).
Future<void> _reveal(WidgetTester tester, Finder finder) => tester.scrollUntilVisible(
      finder,
      120,
      scrollable: find.descendant(of: find.byType(Drawer), matching: find.byType(Scrollable)).first,
    );

void main() {
  testWidgets('register -> held tickets -> register', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        companyProfileProvider.overrideWith((ref) async => {}),
        currentUserProvider.overrideWithValue(const User(
            id: 1,
            email: 'manager@k',
            fullName: 'Manager',
            roles: ['MANAGER'],
            permissions: kManagerPermissions)),
      ],
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en')],
        onGenerateRoute: (s) {
          if (!_routes.containsKey(s.name)) return null;
          return PageRouteBuilder<void>(
            settings: s,
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (c, _, __) =>
                DrawerShell(initialRoute: s.name!, routes: _routes),
          );
        },
        home: Scaffold(
          appBar: AppBar(title: const Text('POS')),
          drawer: const PosDrawer(),
          body: const Text('POS BODY'),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final scaffold = tester.firstState<ScaffoldState>(find.byType(Scaffold));
    scaffold.openDrawer();
    await tester.pumpAndSettle();
    // Held Tickets lives in the "Dining & Tickets" menu: open the menu first when it is not open yet
    if (find.text('Held Tickets').evaluate().isEmpty) {
      await tester.tap(find.text('Dining & Tickets'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Held Tickets'));
    await tester.pumpAndSettle();
    expect(find.text('HELD PAGE'), findsOneWidget);
    // The page must fill the window (a 0x0 Stack once blanked the app).
    expect(tester.getSize(find.byType(DrawerShell)), const Size(1600, 1000));
    expect(tester.getSize(find.text('HELD PAGE')).width, greaterThan(0));
    expect(
      tester.getSize(find.byKey(const ValueKey('/open-tickets'))),
      const Size(1600, 1000),
    );
    // Picking a destination closed the drawer.
    expect(find.text('Register'), findsNothing);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();
    expect(find.text('POS BODY'), findsOneWidget);
    // ...and the POS drawer is closed too.
    expect(find.text('Held Tickets'), findsNothing);

    // Second round trip, switching pages inside the shell first.
    scaffold.openDrawer();
    await tester.pumpAndSettle();
    await _reveal(tester, find.text('Reports'));
    await tester.tap(find.text('Reports'));
    await tester.pumpAndSettle();
    await _reveal(tester, find.text('Sales Summary'));
    await tester.tap(find.text('Sales Summary'));
    await tester.pumpAndSettle();
    expect(find.text('SUMMARY PAGE'), findsOneWidget);
    // A leaf pick closes the drawer; reopening shows it highlighted.
    expect(find.text('Register'), findsNothing);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    // the group of the page on screen (Reports) opened by itself
    await _reveal(tester, find.text('Sales Summary'));
    expect(
      tester
          .widget<ListTile>(find.widgetWithText(ListTile, 'Sales Summary'))
          .selected,
      isTrue,
    );
    // Held Tickets lives in the "Dining & Tickets" menu: open the menu first when it is not open yet
    await tester.scrollUntilVisible(find.text('Dining & Tickets'), -120,
        scrollable: find.descendant(of: find.byType(Drawer), matching: find.byType(Scrollable)).first);
    if (find.text('Held Tickets').evaluate().isEmpty) {
      await tester.tap(find.text('Dining & Tickets'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Held Tickets'));
    await tester.pumpAndSettle();
    expect(find.text('HELD PAGE'), findsOneWidget);
    expect(find.text('Register'), findsNothing);
    // Tapping the scrim closes an open drawer without navigating.
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(find.text('Register'), findsOneWidget);
    await tester.tapAt(const Offset(1200, 500));
    await tester.pumpAndSettle();
    expect(find.text('Register'), findsNothing);
    expect(find.text('HELD PAGE'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();
    expect(find.text('POS BODY'), findsOneWidget);
    expect(find.text('Register'), findsNothing);
  });

  group('back navigation', () {
    Future<void> pumpShell(WidgetTester tester,
        Map<String, WidgetBuilder> routes, String initial) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          companyProfileProvider.overrideWith((ref) async => {}),
          currentUserProvider.overrideWithValue(const User(
              id: 1,
              email: 'manager@k',
              fullName: 'Manager',
              roles: ['MANAGER'],
              permissions: kManagerPermissions)),
        ],
        child: MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en')],
          home: DrawerShell(initialRoute: initial, routes: routes),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets(
        'a sub-page opened from a page shows a back arrow that returns '
        'to it, keeping its state', (tester) async {
      final routes = <String, WidgetBuilder>{
        '/parent': (c) => Scaffold(
              body: Center(
                  child: Builder(
                builder: (c) => TextButton(
                  onPressed: () => DrawerShellScope.maybeOf(c)!.open('/child'),
                  child: const Text('GO CHILD'),
                ),
              )),
            ),
        '/child': (c) => const Scaffold(body: Text('CHILD PAGE')),
      };
      await pumpShell(tester, routes, '/parent');
      expect(find.byIcon(Icons.menu), findsOneWidget);

      await tester.tap(find.text('GO CHILD'));
      await tester.pumpAndSettle();
      expect(find.text('CHILD PAGE'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);
      expect(find.byIcon(Icons.menu), findsNothing);

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text('GO CHILD'), findsOneWidget);
      expect(find.byIcon(Icons.menu), findsOneWidget);
    });

    group('an app bar title is never drawn under the menu icon', () {
      final page = <String, WidgetBuilder>{
        '/titled': (c) => Scaffold(appBar: AppBar(title: const Text('PAGE TITLE'))),
      };
      double titleLeft(WidgetTester tester) => tester.getTopLeft(find.text('PAGE TITLE').last).dx;

      testWidgets('with the shell as the navigator root (no implied back button)', (tester) async {
        await pumpShell(tester, page, '/titled');
        expect(titleLeft(tester), kToolbarHeight + NavigationToolbar.kMiddleSpacing);
      });

      testWidgets('with the shell pushed (the implied back button keeps the title clear): the same place', (tester) async {
        await pumpShell(tester, page, '/titled');
        Navigator.of(tester.element(find.byType(DrawerShell))).push(PageRouteBuilder<void>(
              transitionDuration: Duration.zero,
              pageBuilder: (_, __, ___) => DrawerShell(initialRoute: '/titled', routes: page),
            ));
        await tester.pumpAndSettle();
        expect(titleLeft(tester), kToolbarHeight + NavigationToolbar.kMiddleSpacing);
      });

      testWidgets('a page with its own leading keeps the plain spacing it asks for', (tester) async {
        await pumpShell(tester, {
          '/titled': (c) => Scaffold(
                appBar: AppBar(
                  leading: const BackButton(),
                  titleSpacing: NavigationToolbar.kMiddleSpacing,
                  title: const Text('PAGE TITLE'),
                ),
              ),
        }, '/titled');
        expect(titleLeft(tester), kToolbarHeight + NavigationToolbar.kMiddleSpacing);
      });
    });

    testWidgets('system back pops the sub-page before leaving the shell',
        (tester) async {
      final routes = <String, WidgetBuilder>{
        '/parent': (c) => Scaffold(
              body: Center(
                  child: Builder(
                builder: (c) => TextButton(
                  onPressed: () => DrawerShellScope.maybeOf(c)!.open('/child'),
                  child: const Text('GO CHILD'),
                ),
              )),
            ),
        '/child': (c) => const Scaffold(body: Text('CHILD PAGE')),
      };
      await pumpShell(tester, routes, '/parent');
      await tester.tap(find.text('GO CHILD'));
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('GO CHILD'), findsOneWidget);
    });

    testWidgets('a page can claim the back arrow for its own navigation',
        (tester) async {
      var backs = 0;
      final routes = <String, WidgetBuilder>{
        '/page': (c) => Scaffold(
              body: Center(
                  child: Builder(
                builder: (c) => TextButton(
                  onPressed: () =>
                      DrawerShellScope.maybeOf(c)!.setPageBack(() => backs++),
                  child: const Text('CLAIM'),
                ),
              )),
            ),
      };
      await pumpShell(tester, routes, '/page');
      await tester.tap(find.text('CLAIM'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_back));
      expect(backs, 1);
    });
  });

  group('store context in the drawer header', () {
    Future<void> pump(WidgetTester tester, List<String> roles, void Function() onBuild) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(StoreScopedReads.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          companyProfileProvider.overrideWith((ref) async => {}),
          myStoresProvider.overrideWith((ref) async => const [
                PermittedStore(id: 1, name: 'Store 1'),
                PermittedStore(id: 2, name: 'Store 2'),
              ]),
          if (roles.contains('OWNER')) storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
          currentUserProvider.overrideWithValue(User(
              id: 1, email: 'u@k', fullName: 'U', roles: roles, permissions: kManagerPermissions)),
        ],
        child: MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en')],
          home: DrawerShell(initialRoute: '/page', routes: {
            '/page': (c) {
              onBuild();
              return const Scaffold(body: Center(child: Text('PAGE')));
            },
          }),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.menu)); // open the drawer: the store is in its header
      await tester.pumpAndSettle();
    }

    testWidgets('there is no store strip above the pages any more', (tester) async {
      await pump(tester, ['OWNER'], () {});
      expect(find.byKey(const ValueKey('store-bar')), findsNothing);
    });

    testWidgets('the drawer header has no store switcher, even for an owner', (tester) async {
      await pump(tester, ['OWNER'], () {});
      expect(find.byKey(const ValueKey('store-switcher')), findsNothing);
      expect(find.byKey(const ValueKey('store-badge-fixed')), findsNothing);
    });

    testWidgets('an owner with no remembered store starts on the first store, without opening the drawer', (tester) async {
      SharedPreferences.setMockInitialValues({});
      addTearDown(StoreScopedReads.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          companyProfileProvider.overrideWith((ref) async => {}),
          myStoresProvider.overrideWith((ref) async => const [PermittedStore(id: 1, name: 'Store 1'), PermittedStore(id: 2, name: 'Store 2')]),
          storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
          currentUserProvider.overrideWithValue(User(id: 1, email: 'u@k', fullName: 'U', roles: const ['OWNER'], permissions: kManagerPermissions)),
        ],
        child: MaterialApp(
          localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate],
          supportedLocales: const [Locale('en')],
          home: DrawerShell(initialRoute: '/page', routes: {'/page': (c) => const Scaffold(body: Center(child: Text('PAGE')))}),
        ),
      ));
      await tester.pumpAndSettle();
      expect(StoreScopedReads.switcherStoreId, 1);
    });

    testWidgets('an owner switching store reloads the page', (tester) async {
      var builds = 0;
      await pump(tester, ['OWNER'], () => builds++);
      final before = builds;

      ProviderScope.containerOf(tester.element(find.byType(DrawerShell))).read(storeContextProvider.notifier).select(2);
      await tester.pumpAndSettle();

      expect(StoreScopedReads.switcherStoreId, 2);
      expect(builds, greaterThan(before), reason: 'the page is rebuilt for the new store');
    });

    testWidgets('a cashier gets no switcher; the shell\'s locked-store strip names their register\'s store (not the drawer card)', (tester) async {
      StoreScopedReads.deviceStoreId = 1; // a cashier works at their register's store
      await pump(tester, ['CASHIER'], () {});
      expect(find.byKey(const ValueKey('store-switcher')), findsNothing);
      expect(find.descendant(of: find.byKey(const ValueKey('shell-locked-store-bar')), matching: find.byKey(const ValueKey('store-badge-fixed'))),
          findsOneWidget);
    });
  });
}
