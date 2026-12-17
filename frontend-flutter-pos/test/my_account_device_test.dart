import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/models/auth_models.dart';
import 'package:frontend_flutter_pos/core/providers/auth_provider.dart';
import 'package:frontend_flutter_pos/core/providers/company_provider.dart';
import 'package:frontend_flutter_pos/core/services/api_service.dart';
import 'package:frontend_flutter_pos/features/pos/screens/_pos_drawer.dart';
import 'package:frontend_flutter_pos/features/pos/screens/settings_modules_screen.dart';
import 'package:frontend_flutter_pos/features/pos/services/settings_service.dart';
import 'package:frontend_flutter_pos/l10n/generated/app_localizations_en.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/role_permissions.dart';
import 'test_l10n_helper.dart';

final _l10n = AppLocalizationsEn();

User _user(String role) => User(id: 1, email: '${role.toLowerCase()}@kaknnea.local', fullName: '$role Person', roles: [role], permissions: kRolePermissions[role]);

/// Any call to the store settings fails the test: "My account & device" must not touch them.
class _NoStoreSettings extends SettingsService {
  _NoStoreSettings() : super(ApiService());
  final List<String> calls = [];
  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls.add(invocation.memberName.toString());
    throw StateError('store settings must not be loaded by My account & device: ${invocation.memberName}');
  }
}

Future<void> _openDrawer(WidgetTester tester, User user) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1200, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [companyProfileProvider.overrideWith((ref) async => {}), currentUserProvider.overrideWithValue(user)],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: Scaffold(appBar: AppBar(title: const Text('POS')), drawer: const PosDrawer(), body: const SizedBox()),
    ),
  ));
  await tester.pumpAndSettle();
  tester.firstState<ScaffoldState>(find.byType(Scaffold)).openDrawer();
  await tester.pumpAndSettle();
}

void main() {
  group('the drawer entry is there for everyone who is signed in', () {
    for (final role in ['CASHIER', 'MANAGER', 'ACCOUNTANT', 'SYSTEM_ADMIN', 'OWNER']) {
      testWidgets(role, (tester) async {
        await _openDrawer(tester, _user(role));
        expect(find.descendant(of: find.byType(Drawer), matching: find.text(_l10n.myAccountDeviceTitle)), findsOneWidget);
      });
    }

    testWidgets('Settings stays behind SETTINGS_MANAGE: a cashier has My account & device but not Settings', (tester) async {
      await _openDrawer(tester, _user('CASHIER'));
      expect(find.descendant(of: find.byType(Drawer), matching: find.text(_l10n.myAccountDeviceTitle)), findsOneWidget);
      expect(find.descendant(of: find.byType(Drawer), matching: find.text(_l10n.navSettings)), findsNothing);
    });

    testWidgets('a system administrator has both', (tester) async {
      await _openDrawer(tester, _user('SYSTEM_ADMIN'));
      expect(find.descendant(of: find.byType(Drawer), matching: find.text(_l10n.myAccountDeviceTitle)), findsOneWidget);
      expect(find.descendant(of: find.byType(Drawer), matching: find.text(_l10n.navSettings)), findsOneWidget);
    });

    testWidgets('signed out: nothing', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(ProviderScope(
        overrides: [companyProfileProvider.overrideWith((ref) async => {}), currentUserProvider.overrideWithValue(null)],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Scaffold(appBar: AppBar(), drawer: const PosDrawer(), body: const SizedBox()),
        ),
      ));
      await tester.pumpAndSettle();
      tester.firstState<ScaffoldState>(find.byType(Scaffold)).openDrawer();
      await tester.pumpAndSettle();
      expect(find.text(_l10n.myAccountDeviceTitle), findsNothing);
    });
  });

  group('the screen', () {
    Future<_NoStoreSettings> pump(WidgetTester tester, User user) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final settings = _NoStoreSettings();
      await tester.pumpWidget(ProviderScope(
        overrides: [settingsServiceProvider.overrideWithValue(settings), currentUserProvider.overrideWithValue(user)],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: SettingsModulesScreen(deviceOnly: true),
        ),
      ));
      await tester.pumpAndSettle();
      return settings;
    }

    testWidgets('a cashier sees their account, change password, language, dark mode, main color and this device\'s printer', (tester) async {
      final settings = await pump(tester, _user('CASHIER'));
      expect(find.byKey(const ValueKey('my-account-device')), findsOneWidget);
      expect(find.text('CASHIER Person'), findsOneWidget);
      expect(find.text('cashier@kaknnea.local'), findsOneWidget);
      expect(find.text(_l10n.myAccountChangePasswordButton), findsOneWidget);
      expect(find.text(_l10n.settingsLanguage), findsOneWidget);
      expect(find.text(_l10n.settingsDarkMode), findsOneWidget);
      expect(find.text(_l10n.settingsMainColor), findsOneWidget);
      expect(find.text(_l10n.myAccountDevicePrinter), findsOneWidget);
      expect(find.text(_l10n.printerTransportType), findsWidgets);
      expect(settings.calls, isEmpty, reason: 'no store setting was loaded');
    });

    testWidgets('none of the store\'s settings are on it', (tester) async {
      await pump(tester, _user('CASHIER'));
      for (final storeOnly in [
        _l10n.settingsCompanyProfile,
        _l10n.settingsTax,
        _l10n.settingsPaymentMethods,
        _l10n.settingsPosSettings,
        _l10n.settingsCurrencies,
        _l10n.settingsPairing,
        _l10n.settingsDefaultLanguage,
        _l10n.settingsRequireShiftForSales,
      ]) {
        expect(find.text(storeOnly), findsNothing, reason: storeOnly);
      }
    });

    testWidgets('the language switch works for a cashier (a personal choice)', (tester) async {
      await pump(tester, _user('CASHIER'));
      await tester.tap(find.text(_l10n.languageKhmer));
      await tester.pumpAndSettle();
      expect(find.text(_l10n.languageKhmer), findsOneWidget);
    });
  });
}
