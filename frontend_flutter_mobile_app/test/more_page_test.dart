import 'fixtures/role_permissions.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/models/auth_models.dart';
import 'package:frontend_flutter_mobile_app/core/providers/currency_provider.dart';
import 'package:frontend_flutter_mobile_app/core/services/api_service.dart';
import 'package:frontend_flutter_mobile_app/core/services/auth_service.dart';
import 'package:frontend_flutter_mobile_app/features/shell/company_logo_avatar.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/store_settings_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/drawer_permissions.dart';
import 'package:frontend_flutter_mobile_app/features/shell/more_page.dart';
import 'package:frontend_flutter_mobile_app/features/shell/more_registry.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations_en.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';

/// Signs in as [user] without a backend: a token that never expires.
class _Auth extends AuthService {
  _Auth(this.user) : super(apiService);

  final User user;

  @override
  Future<String?> getToken() async {
    String b64(Object o) =>
        base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    return '${b64({'alg': 'none'})}.${b64({'exp': 4102444800})}.x';
  }

  @override
  Future<User?> getCurrentUser() async => user;
}

Future<void> _pump(WidgetTester tester, List<String> roles) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(360, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  FakeBackend({
    '/api/settings/company-profile': {
      'businessName': 'Test Shop',
      'logoUrl': '',
    },
    '/api/settings/business': {'businessName': 'Test Shop'},
  }).install();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authServiceProvider.overrideWithValue(
          _Auth(
            User(id: 1, email: 'a@b.c', fullName: 'Sok Dara', roles: roles, permissions: permissionsForRoles(roles)),
          ),
        ),
        currencyCodeProvider.overrideWith((ref) async => 'USD'),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const MorePage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _expandAll(WidgetTester tester) async {
  // expand every menu this user has (the ones they do not have are simply not there)
  for (final t in ['Shifts', 'Tables', 'Items', 'Customers', 'Inventory Management', 'Employees', 'Settings']) {
    final f = find.text(t);
    if (f.evaluate().isEmpty) continue;
    await tester.ensureVisible(f.first);
    await tester.tap(f.first);
    await tester.pumpAndSettle();
  }
}

bool _shown(String text) => find.text(text, skipOffstage: false).evaluate().isNotEmpty;

/// The More page's menu [id] is there - as a group, or (left with one entry) as that entry.
bool _group(String id) => find.byKey(ValueKey('more-group-$id'), skipOffstage: false).evaluate().isNotEmpty;

/// Lets the requests the page starts (company profile, the user's stores) finish before the test ends.
Future<void> _settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
}

List<String> _sections() => [
      for (final s in MoreRegistry.sections)
        if (find.byKey(ValueKey('more-section-${s.id}'), skipOffstage: false).evaluate().isNotEmpty) s.id,
    ];

void main() {
  testWidgets('a cashier sees only the till menus: shifts, customers and reservations (no Items, Discounts, Audit Log, Employees, Settings)', (
    tester,
  ) async {
    await _pump(tester, ['CASHIER']);
    await _expandAll(tester);
    expect(find.text('Test Shop'), findsOneWidget);
    expect(_group('shifts'), isTrue, reason: 'a cashier has the current shift only, so the menu is that one entry');
    expect(_shown('Customers'), isTrue);
    expect(_shown('Reservations'), isTrue, reason: 'inside the Tables menu, which holds only this entry for a cashier');
    expect(_shown('Table List'), isFalse);
    for (final hidden in ['Items', 'Discounts', 'Order Audit Log', 'Employees', 'Settings', 'Reports', 'Inventory Management']) {
      expect(_shown(hidden), isFalse, reason: hidden);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a manager sees Items with Discounts, the Audit Log, Reports, their staff and Settings, but no role administration', (
    tester,
  ) async {
    await _pump(tester, ['MANAGER']);
    await _expandAll(tester);
    expect(find.text('Discounts'), findsOneWidget);
    expect(find.text('Order Audit Log'), findsOneWidget);
    expect(_shown('Reports'), isTrue);
    expect(_group('employees'), isTrue);
    expect(_shown('Role'), isFalse);
    expect(_shown('User Account'), isTrue, reason: 'their store\'s accounts (V186)');
    expect(_shown('Settings'), isTrue, reason: 'their store\'s settings (V186)');
    expect(tester.takeException(), isNull);
  });

  testWidgets('an owner sees everything, including Role and Settings', (
    tester,
  ) async {
    await _pump(tester, ['OWNER']);
    await _expandAll(tester);
    expect(find.text('Discounts'), findsOneWidget);
    expect(find.text('Order Audit Log'), findsOneWidget);
    expect(find.text('Role'), findsOneWidget);
    expect(_shown('Settings'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('"Company & store settings" is its own entry under Settings, for those who hold SETTINGS_MANAGE', (tester) async {
    await _pump(tester, ['OWNER']);
    await _expandAll(tester);
    expect(find.text('Company & store settings'), findsOneWidget);
    await tester.ensureVisible(find.text('Company & store settings'));
    await tester.tap(find.text('Company & store settings'));
    await tester.pumpAndSettle();
    expect(find.byType(StoreSettingsScreen), findsOneWidget);
  });

  testWidgets('a cashier has no Settings menu, so no "Company & store settings" either', (tester) async {
    await _pump(tester, ['CASHIER']);
    await _expandAll(tester);
    expect(_shown('Company & store settings'), isFalse);
  });

  testWidgets('a system administrator sees user accounts, roles and settings, and nothing of the till or reports', (
    tester,
  ) async {
    await _pump(tester, ['SYSTEM_ADMIN']);
    await _expandAll(tester);
    expect(find.text('Role'), findsOneWidget);
    expect(find.text('User Account'), findsOneWidget);
    expect(_shown('Settings'), isTrue);
    for (final hidden in ['Shifts', 'Customers', 'Reports', 'Inventory Management', 'Tables', 'Discounts']) {
      expect(_shown(hidden), isFalse, reason: hidden);
    }
    // the system administrator holds the unit rights (V194), so the Items menu offers Units and nothing else
    expect(_shown('Units'), isTrue);
    expect(_shown('Add Item'), isFalse);
  });

  testWidgets('an accountant sees reports (cost included) and the valuation entry of Inventory only', (
    tester,
  ) async {
    await _pump(tester, ['ACCOUNTANT']);
    await _expandAll(tester);
    expect(_shown('Reports'), isTrue);
    expect(_shown('Inventory Valuation'), isTrue);
    expect(_shown('Stock Lookup'), isFalse);
    expect(_shown('Items'), isFalse);
    expect(_shown('Shifts'), isFalse);
  });

  testWidgets('the logo avatar falls back to the icon with no logo', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: CompanyLogoAvatar(logoUrl: null))),
    );
    expect(find.byIcon(Icons.point_of_sale), findsOneWidget);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: CompanyLogoAvatar(logoUrl: '')),
      ),
    );
    expect(find.byIcon(Icons.point_of_sale), findsOneWidget);
  });

  group('the More registry (the POS drawer\'s four sections, progressive disclosure)', () {
    testWidgets('an owner sees the four fixed sections in order', (tester) async {
      await _pump(tester, ['OWNER']);
      await _settle(tester);
      expect(_sections(), ['operations', 'inventory-catalog', 'reports-finance', 'administration']);
      expect(find.text('OPERATIONS'), findsOneWidget);
      expect(find.ancestor(of: find.text('OPERATIONS'), matching: find.byType(ExpansionTile)), findsNothing, reason: 'never collapsible');
    });

    testWidgets('a cashier sees Operations only', (tester) async {
      await _pump(tester, ['CASHIER']);
      await _settle(tester);
      expect(_sections(), ['operations']);
    });

    testWidgets('a group left with one entry shows as that entry; with several it stays a collapsible group', (tester) async {
      await _pump(tester, ['SYSTEM_ADMIN']);
      await _settle(tester);
      // a system administrator holds the Units entry of Items only
      expect(_group('items'), isTrue);
      expect(find.descendant(of: find.byKey(const ValueKey('more-group-items')), matching: find.byType(ExpansionTile)), findsNothing);
      expect(find.byKey(const ValueKey('more-entry-units')), findsOneWidget);
      await _pump(tester, ['ACCOUNTANT']);
      await _settle(tester);
      // ... and both finance lists: a group
      expect(find.descendant(of: find.byKey(const ValueKey('more-group-finance')), matching: find.byType(ExpansionTile)), findsOneWidget);
    });

    testWidgets('the group of the page opened last opens by itself when the page is built again', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(360, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      FakeBackend({'/api/settings/company-profile': {'businessName': 'Test Shop', 'logoUrl': ''}}).install();
      final container = ProviderContainer(overrides: [
        authServiceProvider.overrideWithValue(
            _Auth(User(id: 1, email: 'a@b.c', fullName: 'O', roles: const ['OWNER'], permissions: permissionsForRoles(['OWNER'])))),
        currencyCodeProvider.overrideWith((ref) async => 'USD'),
      ]);
      addTearDown(container.dispose);
      Widget app(Widget home) => UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: home,
            ),
          );
      await tester.pumpWidget(app(const MorePage()));
      await _settle(tester);
      expect(find.byKey(const ValueKey('more-entry-units'), skipOffstage: false), findsNothing, reason: 'every group starts closed');

      // a page of Items was opened; the More page is built again (the tab came back after a permission change)
      container.read(moreLastRouteProvider.notifier).state = 'units';
      await tester.pumpWidget(app(const SizedBox()));
      await tester.pumpWidget(app(const MorePage()));
      await _settle(tester);
      expect(find.byKey(const ValueKey('more-entry-units'), skipOffstage: false), findsOneWidget, reason: 'the Items group is open');
      expect(find.byKey(const ValueKey('more-entry-suppliers'), skipOffstage: false), findsNothing, reason: 'Inventory stays closed');
    });

    test('every destination is listed once, each has a permission rule, and no section repeats a label', () {
      final routes = MoreRegistry.routes.toList();
      expect(routes.toSet().length, routes.length, reason: routes.toString());
      for (final r in routes) {
        expect(DrawerPermissions.route.containsKey(r), isTrue, reason: r);
      }
      final en = AppLocalizationsEn();
      for (final s in MoreRegistry.sections) {
        final labels = [
          for (final i in s.items) ...switch (i) {
            MoreEntry() => [i.label(en)],
            MoreGroup() => i.entries.map((e) => e.label(en)),
          },
        ];
        expect(labels.toSet().length, labels.length, reason: '${s.id}: $labels');
      }
    });

    test('the same four sections, in the same order, as the POS drawer', () {
      expect([for (final s in MoreRegistry.sections) s.id], ['operations', 'inventory-catalog', 'reports-finance', 'administration']);
    });
  });
}
