import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/company_provider.dart';
import 'package:frontend_flutter_pos/core/providers/me_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/screens/drawer_shell.dart';
import 'package:frontend_flutter_pos/features/pos/screens/settings_modules_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/settings_service.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

class FakeApiService extends ApiService {
  final Map<String, dynamic> getResponses = {};
  final List<String> calls = [];
  bool failNextPut = false;

  @override
  Future<T> get<T>(String path,
      {Map<String, dynamic>? queryParameters,
      T Function(Object? data)? fromJson}) async {
    calls.add('GET $path');
    return (getResponses[path] ?? <String, dynamic>{}) as T;
  }

  @override
  Future<T> put<T>(String path,
      {Object? data,
      Map<String, dynamic>? queryParameters,
      T Function(Object? data)? fromJson}) async {
    calls.add('PUT $path $data');
    if (failNextPut) {
      throw ApiException('Business name is required', statusCode: 400);
    }
    return (data as Map).cast<String, dynamic>() as T;
  }

  @override
  Future<T> patch<T>(String path,
      {Object? data,
      Map<String, dynamic>? queryParameters,
      T Function(Object? data)? fromJson}) async {
    calls.add('PATCH $path $data');
    return <String, dynamic>{} as T;
  }
}

void main() {
  late FakeApiService fakeApi;

  setUp(() {
    fakeApi = FakeApiService();
    fakeApi.getResponses['/api/settings/general'] = {
      'defaultLanguage': 'en',
      'currency': 'USD',
      'receiptFooter': 'General footer',
      'showKhqr': false,
      'requireShiftForSales': false,
    };
    fakeApi.getResponses['/api/settings/company-profile'] = {
      'businessName': 'Kaknnea Cafe',
      'address': 'Phnom Penh',
      'phone': '012345678',
      'website': 'www.kaknnea.com',
    };
    fakeApi.getResponses['/api/settings/tax'] = {
      'taxRate': 0.1,
      'taxEnabled': true,
      'showTax': true,
    };
    fakeApi.getResponses['/api/settings/printers'] = {
      'printerName': 'Front desk',
      'printerType': 'thermal',
      'printerAddress': '192.168.1.50',
      'invoiceFooter': 'Printer-only footer',
    };
    fakeApi.getResponses['/api/settings/payment-methods'] = {
      'content': [
        {'id': 1, 'code': 'CASH', 'name': 'Cash', 'active': true},
      ],
    };
    fakeApi.getResponses['/api/settings/currencies'] = {
      'content': [
        {
          'id': 2,
          'code': 'USD',
          'symbol': r'$',
          'name': 'US Dollar',
          'active': true,
          'defaultCurrency': true,
        },
      ],
    };
  });

  // The company-wide settings are the owner's ("king"); a branch manager gets the store view (see store_only_settings_test.dart).
  Widget buildScreen() {
    return ProviderScope(
      overrides: [
        settingsServiceProvider.overrideWithValue(SettingsService(fakeApi)),
        currentUserProvider.overrideWithValue(const User(
            id: 1, email: 'owner@k', fullName: 'Owner', roles: ['OWNER'], permissions: kOwnerPermissions)),
        // /api/auth/me flags the owner as an all-stores caller; with a permission that writes company data that is "top management"
        storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
      ],
      child: const MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: SettingsModulesScreen(),
      ),
    );
  }

  Future<void> openCategory(WidgetTester tester, String category) async {
    await tester.tap(find.byKey(ValueKey('settings-category-$category')));
    await tester.pumpAndSettle();
  }

  // The settings ListView is taller than every section combined; the default
  // 800x600 test surface clips most of it. Grow the surface so every save
  // button and toggle is on-screen without needing scroll gestures. 2600
  // used to be enough, but Payment Methods/Currencies sections added since
  // pushed the total content past it — a plain ListView(children: [...])
  // still only builds elements within the viewport + cache extent, not
  // every child unconditionally, so anything below that line is genuinely
  // absent from the tree, not just scrolled out of sight.
  //
  // The settings screen is now a category hub: at this width (>= 900) it lays
  // out as list + detail, so [category] (a `_SettingsCategory` name) is tapped
  // to show the sections under test.
  Future<void> pumpScreen(WidgetTester tester,
      [Widget? widget, String? category]) async {
    tester.view.physicalSize = const Size(1400, 5000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(widget ?? buildScreen());
    await tester.pumpAndSettle();
    if (category != null) await openCategory(tester, category);
  }

  testWidgets(
      'Settings -> General no longer has the "Send order to kitchen" switch (it moved to POS Settings, default off)',
      (tester) async {
    await pumpScreen(tester, null, 'general');

    expect(find.widgetWithText(SwitchListTile, 'Send order to kitchen'), findsNothing);
    // Saving General never carries the kitchen setting any more; pos_settings_kitchen_toggle_test.dart covers the new place.
    await tester.tap(find.text('Save General'));
    await tester.pumpAndSettle();
    expect(fakeApi.calls.any((c) => c.startsWith('PUT /api/settings/general') && c.contains('kitchenSendEnabled')), isFalse);
  });

  testWidgets(
      'printer invoice footer loads its own value, distinct from the general receipt footer',
      (tester) async {
    await pumpScreen(tester, null, 'general');
    expect(find.text('General footer'), findsOneWidget);

    await openCategory(tester, 'hardware');
    expect(find.text('Printer-only footer'), findsOneWidget);
  });

  // The Tax card is now two switches that behave as a single either/or choice
  // (turning one on turns the other off), plus a third state where both are
  // off and nothing is taxed at all. Each item's own Taxable switch/rate live
  // on the item — see item_management_screen.dart; the rate field here is
  // only for Global Tax mode.
  testWidgets(
      'turning Item Tax on sends itemTaxModeEnabled true and turns Global Tax off',
      (tester) async {
    fakeApi.getResponses['/api/settings/tax'] = {
      'taxRate': 0.1,
      'itemTaxModeEnabled': false,
      'globalTaxModeEnabled': true,
    };
    await pumpScreen(tester, null, 'business');

    await tester.tap(find.widgetWithText(SwitchListTile, 'Item Tax'));
    await tester.tap(find.text('Save Tax'));
    await tester.pumpAndSettle();

    expect(
      fakeApi.calls,
      contains(
        'PUT /api/settings/tax {itemTaxModeEnabled: true, globalTaxModeEnabled: false, taxRate: 0.1}',
      ),
    );
  });

  testWidgets(
      'turning Global Tax on turns Item Tax off and sends the entered rate',
      (tester) async {
    await pumpScreen(tester, null, 'business');

    await tester.tap(find.widgetWithText(SwitchListTile, 'Global Tax'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Global tax rate'),
      '5',
    );
    await tester.tap(find.text('Save Tax'));
    await tester.pumpAndSettle();

    expect(
      fakeApi.calls,
      contains(
        'PUT /api/settings/tax {itemTaxModeEnabled: false, globalTaxModeEnabled: true, taxRate: 0.05}',
      ),
    );
  });

  testWidgets('turning both switches off shows the "no tax charged" hint',
      (tester) async {
    await pumpScreen(tester, null, 'business');

    await tester.tap(find.widgetWithText(SwitchListTile, 'Item Tax'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Both off'), findsOneWidget);
  });

  testWidgets(
      'a backend that only reports the old showTax name still loads as Item Tax on',
      (tester) async {
    fakeApi.getResponses['/api/settings/tax'] = {'taxRate': 0.1, 'showTax': false};

    await pumpScreen(tester, null, 'business');

    final itemTile = tester
        .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, 'Item Tax'));
    final globalTile = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Global Tax'));
    expect(itemTile.value, isFalse);
    expect(globalTile.value, isFalse);
  });

  testWidgets('shows the backend error message when a save fails',
      (tester) async {
    fakeApi.failNextPut = true;
    await pumpScreen(tester, null, 'business');

    await tester.tap(find.text('Save Company'));
    await tester.pumpAndSettle();

    expect(find.text('Business name is required'), findsOneWidget);
  });

  group('Company Profile — Website field', () {
    testWidgets('the existing saved website loads into the field',
        (tester) async {
      await pumpScreen(tester, null, 'business');

      expect(find.text('www.kaknnea.com'), findsOneWidget);
    });

    testWidgets(
        'editing and saving sends the new (trimmed) value via PUT, and '
        'reopening (reloading) the screen shows the saved value — not the '
        'old one, not blank', (tester) async {
      await pumpScreen(tester, null, 'business');

      await tester.enterText(
        find.widgetWithText(TextField, 'Website'),
        '  pos.example.com  ',
      );
      await tester.tap(find.text('Save Company'));
      await tester.pumpAndSettle();

      expect(
        fakeApi.calls.any((c) =>
            c.startsWith('PUT /api/settings/company-profile') &&
            c.contains('website: pos.example.com') &&
            !c.contains('website:   pos.example.com  ')),
        isTrue,
        reason: 'website must be sent trimmed',
      );

      // Simulate "close and reopen Settings": pumping a differently-shaped
      // widget first forces Flutter to actually dispose the old
      // SettingsModulesScreen State (otherwise pumpWidget would just diff
      // against and reuse it in place, never re-running initState()/_load()
      // — the same widget type at the same tree position doesn't remount).
      // The fake backend now has the new value (the PUT handler in this
      // harness echoes back what was sent), so the fresh screen instance
      // must load THAT, not the original fixture value.
      fakeApi.getResponses['/api/settings/company-profile'] = {
        'businessName': 'Kaknnea Cafe',
        'address': 'Phnom Penh',
        'phone': '012345678',
        'website': 'pos.example.com',
      };
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpScreen(tester, buildScreen(), 'business');

      expect(find.text('pos.example.com'), findsOneWidget);
      expect(find.text('www.kaknnea.com'), findsNothing);
    });

    testWidgets('an emptied website still saves successfully (no forced '
        'default/placeholder)', (tester) async {
      await pumpScreen(tester, null, 'business');

      await tester.enterText(find.widgetWithText(TextField, 'Website'), '');
      await tester.tap(find.text('Save Company'));
      await tester.pumpAndSettle();

      final putCall = fakeApi.calls.firstWhere(
          (c) => c.startsWith('PUT /api/settings/company-profile'));
      // Sent as an empty string, not omitted and not the old fixture value —
      // proves the field can genuinely be cleared, not just left as-is.
      expect(putCall, contains('website: ,'));
      expect(putCall.contains('www.kaknnea.com'), isFalse);
    });
  });

  testWidgets('toggling a payment method calls the status PATCH endpoint',
      (tester) async {
    await pumpScreen(tester, null, 'payments');

    // The payment-methods list renders each row as a plain ListTile with a
    // trailing Switch (_PaymentMethodTile), not a SwitchListTile.
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Cash'),
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      fakeApi.calls,
      contains('PATCH /api/settings/payment-methods/1/status {active: false}'),
    );
  });

  testWidgets(
      'narrow screens show the category list; a category opens in place and '
      'back returns to the list', (tester) async {
    tester.view.physicalSize = const Size(600, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('settings-category-hardware')),
        findsOneWidget);
    expect(find.text('Save Tax'), findsNothing);

    await openCategory(tester, 'business');
    expect(find.text('Save Tax'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-category-hardware')),
        findsNothing);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-category-business')),
        findsOneWidget);
  });

  testWidgets(
      'inside the drawer shell: a category and a drill-down page each get a '
      'back arrow in place of the menu icon', (tester) async {
    tester.view.physicalSize = const Size(600, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        settingsServiceProvider.overrideWithValue(SettingsService(fakeApi)),
        companyProfileProvider.overrideWith((ref) async => {}),
        currentUserProvider.overrideWithValue(const User(
            id: 1, email: 'owner@k', fullName: 'Owner', roles: ['OWNER'], permissions: kOwnerPermissions)),
        // /api/auth/me flags the owner as an all-stores caller; with a permission that writes company data that is "top management"
        storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
      ],
      child: MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: DrawerShell(initialRoute: '/settings', routes: {
          '/settings': (c) => const SettingsModulesScreen(),
          '/pos-settings': (c) =>
              const Scaffold(body: Center(child: Text('POS SETTINGS PAGE'))),
        }),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.menu), findsOneWidget);

    // Category open -> arrow returns to the list.
    await openCategory(tester, 'pos');
    expect(find.byIcon(Icons.arrow_back), findsWidgets);
    expect(find.byIcon(Icons.menu), findsNothing);

    // Drill-down page -> arrow returns to the category, not the list.
    await tester.tap(find.byIcon(Icons.grid_view));
    await tester.pumpAndSettle();
    expect(find.text('POS SETTINGS PAGE'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsWidgets);
    // The shell's arrow is drawn last (on top of this screen's own).
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.grid_view), findsOneWidget);

    // The shell's arrow is drawn last (on top of this screen's own).
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-category-pos')), findsOneWidget);
    expect(find.byIcon(Icons.menu), findsOneWidget);
  });

  testWidgets('shows a retry button when the initial load fails',
      (tester) async {
    final erroringApi = _ThrowingApiService();
    await pumpScreen(
      tester,
      ProviderScope(
        overrides: [
          settingsServiceProvider
              .overrideWithValue(SettingsService(erroringApi)),
          currentUserProvider.overrideWithValue(const User(
            id: 1, email: 'owner@k', fullName: 'Owner', roles: ['OWNER'], permissions: kOwnerPermissions)),
          storePolicyProvider.overrideWith((ref) => const StorePolicy(allStoresAccess: true)),
        ],
        child: const MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: SettingsModulesScreen(),
      ),
      ),
    );

    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Connection lost'), findsOneWidget);
  });
}

class _ThrowingApiService extends ApiService {
  @override
  Future<T> get<T>(String path,
      {Map<String, dynamic>? queryParameters,
      T Function(Object? data)? fromJson}) async {
    throw ApiException('Connection lost');
  }
}
